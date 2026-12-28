package com.example.fitter

import android.net.Uri
import androidx.activity.result.contract.ActivityResultContracts
import androidx.fragment.app.FragmentActivity
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

/** Documents selected by the user remain accessible after uninstall. */
class BackupDocuments(private val activity: FragmentActivity) {
    private var pending: MethodChannel.Result? = null
    private var output: ByteArray? = null
    private val limit = 32 * 1024 * 1024
    private val create = activity.registerForActivityResult(
        ActivityResultContracts.CreateDocument("application/json"), ::selected
    )
    private val open = activity.registerForActivityResult(
        ActivityResultContracts.OpenDocument(), ::selected
    )

    fun register(channel: MethodChannel) {
        channel.setMethodCallHandler { call, result ->
            if (pending != null) {
                result.error("BUSY", null, null)
                return@setMethodCallHandler
            }
            pending = result
            try {
                when (call.method) {
                    "save" -> {
                        output = requireNotNull(call.argument<ByteArray>("bytes"))
                        require(output!!.size <= limit)
                        create.launch(requireNotNull(call.argument<String>("name")))
                    }
                    "open" -> open.launch(arrayOf("*/*"))
                    else -> finish { it.notImplemented() }
                }
            } catch (e: Exception) {
                finish { it.error("PICKER", null, null) }
            }
        }
    }

    private fun finish(reply: (MethodChannel.Result) -> Unit) {
        val result = pending ?: return
        pending = null
        output = null
        reply(result)
    }

    private fun read(uri: Uri): ByteArray {
        val data = ByteArrayOutputStream()
        requireNotNull(activity.contentResolver.openInputStream(uri)).use { input ->
            val buffer = ByteArray(8192)
            while (true) {
                val count = input.read(buffer)
                if (count < 0) break
                require(data.size() + count <= limit)
                data.write(buffer, 0, count)
            }
        }
        return data.toByteArray()
    }

    private fun selected(uri: Uri?) {
        if (pending == null) return
        if (uri == null) return finish { it.success(null) }
        val bytes = output
        Thread {
            try {
                require(uri.scheme == "content")
                if (bytes != null) {
                    requireNotNull(activity.contentResolver.openOutputStream(uri, "wt"))
                        .use { it.write(bytes) }
                    check(bytes.contentEquals(read(uri)))
                    activity.runOnUiThread { finish { it.success(true) } }
                } else {
                    val data = read(uri)
                    activity.runOnUiThread { finish { it.success(data) } }
                }
            } catch (e: Exception) {
                activity.runOnUiThread { finish { it.error("DOCUMENT", null, null) } }
            }
        }.start()
    }
}
