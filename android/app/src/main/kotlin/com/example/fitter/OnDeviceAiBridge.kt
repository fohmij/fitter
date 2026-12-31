package com.example.fitter

import com.google.mlkit.genai.common.DownloadStatus
import com.google.mlkit.genai.common.FeatureStatus
import com.google.mlkit.genai.common.GenAiException
import com.google.mlkit.genai.prompt.Generation
import com.google.mlkit.genai.prompt.GenerativeModel
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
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

    private fun getOrCreateModel(): GenerativeModel =
        model ?: Generation.getClient().also { model = it }

    fun register(channel: MethodChannel) {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "checkStatus" -> handleCheckStatus(result)
                "download" -> handleDownload(channel, result)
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
                result.success(
                    mapOf(
                        "status" to statusName,
                        "modelName" to modelName,
                    ),
                )
            } catch (e: GenAiException) {
                result.success(
                    mapOf(
                        "status" to "unavailable",
                        "error" to (e.message ?: "ML Kit GenAI ist auf diesem Gerät nicht verfügbar."),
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

    private fun handleDownload(channel: MethodChannel, result: MethodChannel.Result) {
        if (downloadJob?.isActive == true) {
            result.error("BUSY", "Der Modell-Download läuft bereits.", null)
            return
        }
        downloadJob = scope.launch {
            var replied = false
            try {
                val client = getOrCreateModel()
                val currentStatus = withContext(Dispatchers.IO) { client.checkStatus() }
                if (currentStatus == FeatureStatus.AVAILABLE) {
                    replied = true
                    result.success(mapOf("status" to "available"))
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

                client.download().collect { downloadStatus ->
                    when (downloadStatus) {
                        is DownloadStatus.DownloadStarted -> {
                            channel.invokeMethod("downloadProgress", mapOf("bytes" to 0L))
                        }
                        is DownloadStatus.DownloadProgress -> {
                            channel.invokeMethod(
                                "downloadProgress",
                                mapOf("bytes" to downloadStatus.totalBytesDownloaded),
                            )
                        }
                        DownloadStatus.DownloadCompleted -> {
                            if (!replied) {
                                replied = true
                                val modelName = withContext(Dispatchers.IO) {
                                    runCatching { client.getBaseModelName() }.getOrNull()
                                }
                                result.success(
                                    mapOf(
                                        "status" to "available",
                                        "modelName" to modelName,
                                    ),
                                )
                            }
                        }
                        is DownloadStatus.DownloadFailed -> {
                            if (!replied) {
                                replied = true
                                result.error(
                                    "DOWNLOAD_FAILED",
                                    downloadStatus.e.message
                                        ?: "Modell-Download fehlgeschlagen.",
                                    null,
                                )
                            }
                        }
                    }
                }
                if (!replied) {
                    val finalStatus = withContext(Dispatchers.IO) { client.checkStatus() }
                    replied = true
                    result.success(
                        mapOf(
                            "status" to if (finalStatus == FeatureStatus.AVAILABLE) {
                                "available"
                            } else {
                                "downloading"
                            },
                        ),
                    )
                }
            } catch (e: GenAiException) {
                if (!replied) {
                    replied = true
                    result.error("GENAI_ERROR", e.message ?: "Download fehlgeschlagen.", null)
                }
            } catch (e: Throwable) {
                if (!replied) {
                    replied = true
                    result.error("DOWNLOAD_ERROR", e.message ?: "Download fehlgeschlagen.", null)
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
                if (status != FeatureStatus.AVAILABLE) {
                    result.error(
                        "NOT_READY",
                        "Gemini Nano ist noch nicht bereit (Status: $status).",
                        null,
                    )
                    return@launch
                }
                val response = withContext(Dispatchers.IO) {
                    client.generateContent(prompt)
                }
                val text = response.candidates.firstOrNull()?.text.orEmpty().trim()
                result.success(text)
            } catch (e: GenAiException) {
                result.error(
                    "GENAI_ERROR",
                    e.message ?: "Lokale KI-Antwort fehlgeschlagen.",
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

    fun close() {
        generationJob?.cancel()
        downloadJob?.cancel()
        scope.cancel()
        runCatching { model?.close() }
        model = null
    }
}
