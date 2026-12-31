// IMPORTANT: Replace the package declaration with the package from your existing MainActivity.kt.
package com.example.fitter

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private var onDeviceAiBridge: OnDeviceAiBridge? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        BackupDocuments(this).register(MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fitter/backup"))
        onDeviceAiBridge?.close()
        onDeviceAiBridge = OnDeviceAiBridge().also { bridge ->
            bridge.register(MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fitter/on_device_ai"))
        }
        // Synchronisiert die Challenges für Android-Homescreen-Widgets.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fitter/challenge_widget")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setChallenges" -> {
                        @Suppress("UNCHECKED_CAST")
                        val list = call.arguments as? List<Map<String, Any?>>
                        if (list == null) {
                            result.error("INVALID", "Challenge-Daten fehlen", null)
                        } else {
                            try {
                                FitterChallengeWidgetProvider.storeChallenges(this, list)
                                result.success(null)
                            } catch (e: Exception) {
                                result.error("SYNC_FAILED", e.message, null)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fitter/interval_timer")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> {
                        val work = call.argument<Int>("work") ?: 45
                        val rest = call.argument<Int>("rest") ?: 15
                        val rounds = call.argument<Int>("rounds") ?: 8
                        if (work !in 1..3600 || rest !in 0..3600 || rounds !in 1..200) {
                            result.error("INVALID", "Ungültige Timerwerte", null)
                        } else {
                            if (Build.VERSION.SDK_INT >= 33 &&
                                checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 201)
                            }
                            val intent = Intent(this, IntervalTimerService::class.java).apply {
                                action = IntervalTimerService.START
                                putExtra("work", work)
                                putExtra("rest", rest)
                                putExtra("rounds", rounds)
                                putExtra("autoLog", call.argument<Boolean>("autoLog") == true)
                                putExtra("autoSport", call.argument<String>("autoSport") ?: "")
                                putExtra("autoExercise", call.argument<String>("autoExercise") ?: "")
                            }
                            try {
                                androidx.core.content.ContextCompat.startForegroundService(this, intent)
                                result.success(null)
                            } catch (e: Exception) {
                                result.error("START_FAILED", e.message, null)
                            }
                        }
                    }
                    "stop" -> {
                        startService(Intent(this, IntervalTimerService::class.java).apply {
                            action = IntervalTimerService.STOP
                        })
                        result.success(null)
                    }
                    "status" -> result.success(IntervalTimerService.status())
                    "getCompletedSessions" -> result.success(
                        IntervalTimerService.pendingCompletions(this))
                    "ackCompletedSessions" -> {
                        val ids = call.argument<List<String>>("ids") ?: emptyList()
                        IntervalTimerService.acknowledgeCompletions(this, ids)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        onDeviceAiBridge?.close()
        onDeviceAiBridge = null
        super.onDestroy()
    }
}
