package com.example.fitter

import com.google.mlkit.genai.common.DownloadStatus
import com.google.mlkit.genai.common.FeatureStatus
import com.google.mlkit.genai.common.GenAiException
import com.google.mlkit.genai.prompt.Generation
import com.google.mlkit.genai.prompt.GenerativeModel
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * Brücke zwischen Flutter und Googles ML Kit GenAI Prompt API (Gemini Nano über AICore).
 * Alle Antworten werden komplett lokal auf dem Gerät erzeugt.
 */
class OnDeviceAiBridge {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private var model: GenerativeModel? = null
    private var downloadJob: Job? = null
    private var generationJob: Job? = null
    private var downloadedBytes: Long = 0L
    private var totalBytes: Long = 0L
    private var lastDetail: String? = null

    private fun getOrCreateModel(): GenerativeModel =
        model ?: Generation.getClient().also { model = it }

    fun register(channel: MethodChannel) {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "checkStatus" -> handleCheckStatus(result)
                "download" -> {
                    val forceRestart = call.argument<Boolean>("forceRestart") == true
                    handleDownload(channel, result, forceRestart)
                }
                "warmup" -> handleWarmup(result)
                "generate" -> {
                    val prompt = call.argument<String>("prompt")?.trim().orEmpty()
                    if (prompt.isEmpty()) {
                        result.error("INVALID", "Prompt darf nicht leer sein.", null)
                    } else {
                        handleGenerate(prompt, result)
                    }
                }
                "cancelGeneration" -> {
                    generationJob?.cancel()
                    generationJob = null
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun formatGenAiError(e: GenAiException, fallback: String): String {
        val msg = e.message?.trim().orEmpty()
        return if (msg.isNotEmpty()) {
            "AICore-Fehler (${e.errorCode}): $msg"
        } else {
            "$fallback (Code ${e.errorCode})"
        }
    }

    private fun handleCheckStatus(result: MethodChannel.Result) {
        scope.launch {
            try {
                val client = getOrCreateModel()
                val status = withContext(Dispatchers.IO) { client.checkStatus() }
                val statusName = when (status) {
                    FeatureStatus.AVAILABLE -> "available"
                    FeatureStatus.DOWNLOADABLE -> "downloadable"
                    FeatureStatus.DOWNLOADING -> "downloading"
                    else -> "unavailable"
                }
                val modelName = if (status == FeatureStatus.AVAILABLE) {
                    withContext(Dispatchers.IO) {
                        runCatching { client.getBaseModelName() }.getOrNull()
                    }
                } else {
                    null
                }
                if (status == FeatureStatus.AVAILABLE) {
                    lastDetail = null
                }
                result.success(
                    mapOf(
                        "status" to statusName,
                        "modelName" to modelName,
                        "downloadedBytes" to downloadedBytes,
                        "totalBytes" to totalBytes,
                        "error" to lastDetail,
                    ),
                )
            } catch (e: CancellationException) {
                throw e
            } catch (e: GenAiException) {
                result.success(
                    mapOf(
                        "status" to "unavailable",
                        "error" to formatGenAiError(
                            e,
                            "ML Kit GenAI ist auf diesem Gerät nicht verfügbar.",
                        ),
                    ),
                )
            } catch (e: Throwable) {
                result.success(
                    mapOf(
                        "status" to "unavailable",
                        "error" to (e.message ?: "On-Device KI konnte nicht geprüft werden."),
                    ),
                )
            }
        }
    }

    private fun handleWarmup(result: MethodChannel.Result) {
        scope.launch {
            try {
                val client = getOrCreateModel()
                withContext(Dispatchers.IO) { client.warmup() }
                val status = withContext(Dispatchers.IO) { client.checkStatus() }
                val modelName = withContext(Dispatchers.IO) {
                    runCatching { client.getBaseModelName() }.getOrNull()
                }
                lastDetail = null
                result.success(
                    mapOf(
                        "status" to if (status == FeatureStatus.AVAILABLE || modelName != null) {
                            "available"
                        } else {
                            when (status) {
                                FeatureStatus.DOWNLOADABLE -> "downloadable"
                                FeatureStatus.DOWNLOADING -> "downloading"
                                else -> "unavailable"
                            }
                        },
                        "modelName" to modelName,
                        "downloadedBytes" to downloadedBytes,
                        "totalBytes" to totalBytes,
                    ),
                )
            } catch (e: CancellationException) {
                throw e
            } catch (e: GenAiException) {
                val msg = formatGenAiError(e, "Modell konnte noch nicht initialisiert werden.")
                lastDetail = msg
                val status = withContext(Dispatchers.IO) {
                    runCatching { getOrCreateModel().checkStatus() }.getOrNull()
                }
                val statusName = when (status) {
                    FeatureStatus.AVAILABLE -> "available"
                    FeatureStatus.DOWNLOADABLE -> "downloadable"
                    FeatureStatus.DOWNLOADING -> "downloading"
                    else -> "unavailable"
                }
                result.success(
                    mapOf(
                        "status" to statusName,
                        "downloadedBytes" to downloadedBytes,
                        "totalBytes" to totalBytes,
                        "error" to msg,
                    ),
                )
            } catch (e: Throwable) {
                val msg = e.message ?: "Modell konnte noch nicht gestartet werden."
                lastDetail = msg
                result.success(
                    mapOf(
                        "status" to "downloading",
                        "downloadedBytes" to downloadedBytes,
                        "totalBytes" to totalBytes,
                        "error" to msg,
                    ),
                )
            }
        }
    }

    private fun handleDownload(
        channel: MethodChannel,
        result: MethodChannel.Result,
        forceRestart: Boolean,
    ) {
        if (forceRestart) {
            downloadJob?.cancel()
            downloadJob = null
        } else if (downloadJob?.isActive == true) {
            result.success(
                mapOf(
                    "status" to "downloading",
                    "downloadedBytes" to downloadedBytes,
                    "totalBytes" to totalBytes,
                    "error" to (lastDetail ?: "Download läuft bereits über AICore."),
                ),
            )
            return
        }

        downloadJob = scope.launch {
            var replied = false
            try {
                val client = getOrCreateModel()
                val currentStatus = withContext(Dispatchers.IO) { client.checkStatus() }
                if (currentStatus == FeatureStatus.AVAILABLE) {
                    val modelName = withContext(Dispatchers.IO) {
                        runCatching { client.getBaseModelName() }.getOrNull()
                    }
                    lastDetail = null
                    replied = true
                    result.success(
                        mapOf(
                            "status" to "available",
                            "modelName" to modelName,
                        ),
                    )
                    return@launch
                }
                if (currentStatus == FeatureStatus.UNAVAILABLE) {
                    replied = true
                    result.error(
                        "UNAVAILABLE",
                        "Gemini Nano wird auf diesem Gerät aktuell nicht von AICore unterstützt.",
                        null,
                    )
                    return@launch
                }

                downloadedBytes = 0L
                totalBytes = 0L
                lastDetail = "Warte auf Rückmeldung von Android AICore…"

                client.download()
                    .flowOn(Dispatchers.IO)
                    .collect { downloadStatus ->
                        when (downloadStatus) {
                            is DownloadStatus.DownloadStarted -> {
                                totalBytes = downloadStatus.bytesToDownload
                                downloadedBytes = 0L
                                lastDetail = if (totalBytes > 0L) {
                                    "AICore-Download gestartet (${formatMb(totalBytes)})."
                                } else {
                                    "AICore-Download gestartet…"
                                }
                                channel.invokeMethod(
                                    "downloadProgress",
                                    mapOf(
                                        "bytes" to downloadedBytes,
                                        "totalBytes" to totalBytes,
                                        "detail" to lastDetail,
                                    ),
                                )
                            }
                            is DownloadStatus.DownloadProgress -> {
                                downloadedBytes = downloadStatus.totalBytesDownloaded
                                lastDetail = if (totalBytes > 0L) {
                                    "Lade über AICore: ${formatMb(downloadedBytes)} / ${formatMb(totalBytes)}"
                                } else {
                                    "Lade über AICore: ${formatMb(downloadedBytes)}"
                                }
                                channel.invokeMethod(
                                    "downloadProgress",
                                    mapOf(
                                        "bytes" to downloadedBytes,
                                        "totalBytes" to totalBytes,
                                        "detail" to lastDetail,
                                    ),
                                )
                            }
                            DownloadStatus.DownloadCompleted -> {
                                lastDetail = null
                                if (!replied) {
                                    replied = true
                                    val modelName = withContext(Dispatchers.IO) {
                                        runCatching { client.getBaseModelName() }.getOrNull()
                                    }
                                    result.success(
                                        mapOf(
                                            "status" to "available",
                                            "modelName" to modelName,
                                            "downloadedBytes" to downloadedBytes,
                                            "totalBytes" to totalBytes,
                                        ),
                                    )
                                }
                            }
                            is DownloadStatus.DownloadFailed -> {
                                val msg = formatGenAiError(
                                    downloadStatus.e,
                                    "Modell-Download fehlgeschlagen.",
                                )
                                lastDetail = msg
                                if (!replied) {
                                    replied = true
                                    result.error("DOWNLOAD_FAILED", msg, null)
                                }
                            }
                        }
                    }

                if (!replied) {
                    val finalStatus = withContext(Dispatchers.IO) { client.checkStatus() }
                    val modelName = if (finalStatus == FeatureStatus.AVAILABLE) {
                        withContext(Dispatchers.IO) {
                            runCatching { client.getBaseModelName() }.getOrNull()
                        }
                    } else {
                        null
                    }
                    replied = true
                    result.success(
                        mapOf(
                            "status" to when (finalStatus) {
                                FeatureStatus.AVAILABLE -> "available"
                                FeatureStatus.DOWNLOADABLE -> "downloadable"
                                FeatureStatus.DOWNLOADING -> "downloading"
                                else -> "unavailable"
                            },
                            "modelName" to modelName,
                            "downloadedBytes" to downloadedBytes,
                            "totalBytes" to totalBytes,
                            "error" to lastDetail,
                        ),
                    )
                }
            } catch (e: CancellationException) {
                if (!replied) {
                    replied = true
                    result.success(
                        mapOf(
                            "status" to "downloading",
                            "downloadedBytes" to downloadedBytes,
                            "totalBytes" to totalBytes,
                            "error" to "Download wird neu gestartet…",
                        ),
                    )
                }
                throw e
            } catch (e: GenAiException) {
                val msg = formatGenAiError(e, "Download fehlgeschlagen.")
                lastDetail = msg
                if (!replied) {
                    replied = true
                    result.error("GENAI_ERROR", msg, null)
                }
            } catch (e: Throwable) {
                val msg = e.message ?: "Download fehlgeschlagen."
                lastDetail = msg
                if (!replied) {
                    replied = true
                    result.error("DOWNLOAD_ERROR", msg, null)
                }
            }
        }
    }

    private fun handleGenerate(prompt: String, result: MethodChannel.Result) {
        generationJob?.cancel()
        generationJob = scope.launch {
            try {
                val client = getOrCreateModel()
                val status = withContext(Dispatchers.IO) { client.checkStatus() }
                if (status == FeatureStatus.UNAVAILABLE) {
                    result.error(
                        "UNAVAILABLE",
                        "Gemini Nano ist auf diesem Gerät nicht verfügbar.",
                        null,
                    )
                    return@launch
                }
                val response = withContext(Dispatchers.IO) {
                    client.generateContent(prompt)
                }
                val text = response.candidates.firstOrNull()?.text.orEmpty().trim()
                result.success(text)
            } catch (e: CancellationException) {
                throw e
            } catch (e: GenAiException) {
                result.error(
                    "GENAI_ERROR",
                    formatGenAiError(e, "Lokale KI-Antwort fehlgeschlagen."),
                    null,
                )
            } catch (e: Throwable) {
                result.error(
                    "GENERATE_ERROR",
                    e.message ?: "Lokale KI-Antwort fehlgeschlagen.",
                    null,
                )
            }
        }
    }

    private fun formatMb(bytes: Long): String {
        val mb = bytes.toDouble() / (1024.0 * 1024.0)
        return String.format(java.util.Locale.GERMAN, "%.1f MB", mb)
    }

    fun close() {
        generationJob?.cancel()
        downloadJob?.cancel()
        scope.cancel()
        runCatching { model?.close() }
        model = null
    }
}
