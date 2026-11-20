// WICHTIG: Paketnamen an deine vorhandene MainActivity.kt anpassen.
package com.example.fitter

import android.app.*
import android.content.Intent
import android.content.Context
import android.media.AudioAttributes
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTrack
import android.os.*
import android.util.Log
import androidx.core.app.NotificationCompat
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger
import kotlin.math.PI
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/**
 * Der Timer läuft unabhängig von Flutter als Android-Vordergrunddienst.
 *
 * AudioTrack erzeugt echte Medien-Audiodaten (statt ToneGenerator-Systemtöne).
 * Bei verbundenen Medien-Kopfhörern werden Signale ausschließlich dorthin
 * geroutet; ohne Kopfhörer wird der eingebaute Smartphone-Lautsprecher genutzt.
 * Vor hörbaren Samples wird die tatsächliche Android-Audioroute geprüft.
 */
class IntervalTimerService : Service() {
    companion object {
        const val START = "fitter.timer.START"
        const val STOP = "fitter.timer.STOP"
        const val PREVIEW = "fitter.timer.PREVIEW"
        private const val CHANNEL = "fitter_interval_running"
        private const val NOTIFICATION_ID = 413
        private const val SAMPLE_RATE = 44100
        private const val PREPARATION_SECONDS = 5

        @Volatile private var state: Map<String, Any> = mapOf("running" to false)
        @Volatile private var audioRoute = "Noch nicht getestet"
        fun status(): Map<String, Any> = state + mapOf("audioRoute" to audioRoute)

        private const val COMPLETED_PREFS = "fitter_interval_completed"
        private const val PENDING_KEY = "pending"

        fun pendingCompletions(context: Context): String =
            context.getSharedPreferences(COMPLETED_PREFS, Context.MODE_PRIVATE)
                .getString(PENDING_KEY, "[]") ?: "[]"

        fun acknowledgeCompletions(context: Context, ids: List<String>) {
            if (ids.isEmpty()) return
            val remaining = JSONArray()
            val values = JSONArray(pendingCompletions(context))
            val accepted = ids.toSet()
            for (index in 0 until values.length()) {
                val event = values.optJSONObject(index) ?: continue
                if (!accepted.contains(event.optString("id"))) remaining.put(event)
            }
            context.getSharedPreferences(COMPLETED_PREFS, Context.MODE_PRIVATE)
                .edit().putString(PENDING_KEY, remaining.toString()).commit()
        }
    }

    private val handler = Handler(Looper.getMainLooper())
    private val audioExecutor = Executors.newSingleThreadExecutor { task ->
        Thread(task, "Fitter-Interval-Audio")
    }
    private val audioGeneration = AtomicInteger()
    @Volatile private var activeTrack: AudioTrack? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var work = 45
    private var rest = 15
    private var rounds = 8
    private var autoLog = false
    private var autoSport = ""
    private var autoExercise = ""
    private var round = 1
    // prepare -> work -> rest -> work ...; jede Phase wird nach Echtzeit berechnet.
    private var phase = "prepare"
    private var countdownStarted = false
    private var phaseEnd = 0L
    private var running = false
    private var lastShown = -1

    private val ticker = object : Runnable {
        override fun run() {
            if (!running) return
            var now = SystemClock.elapsedRealtime()
            var passedBoundary = false
            while (running && now >= phaseEnd) {
                if (phase == "work" && round == rounds) {
                    finishWithFourLongBeeps()
                    return
                }
                when (phase) {
                    "prepare" -> {
                        phase = "work"
                        phaseEnd += work * 1000L
                    }
                    "work" -> {
                        if (rest > 0) {
                            phase = "rest"
                            phaseEnd += rest * 1000L
                        } else {
                            phase = "work"
                            round++
                            phaseEnd += work * 1000L
                        }
                    }
                    else -> {
                        phase = "work"
                        round++
                        phaseEnd += work * 1000L
                    }
                }
                countdownStarted = false
                passedBoundary = true
                now = SystemClock.elapsedRealtime()
            }
            // Bei sehr kurzen Intervallen hat der Sekundencountdown Vorrang:
            // sonst würde das Umschaltsignal sofort wieder abgebrochen.
            if (passedBoundary && phaseEnd - now > 5000L) playTwoLongBeeps()

            val remaining = max(0, ((phaseEnd - now + 999L) / 1000L).toInt())
            // Im Vorlauf läuft die Folge bereits seit START. Für Training und
            // Pause eine Folge mit einem kurzen Piepton je verbleibender Sekunde.
            // Startet anhand der Monotonic Clock, nicht anhand der UI-Pollingrate.
            if (phase != "prepare" && !countdownStarted && remaining in 1..5) {
                countdownStarted = true
                playCountdownBeeps(remaining)
            }

            // Restliche Gesamtdauer: aktuelles Intervall sowie sämtliche
            // folgenden Trainingsintervalle und Pausen. Nur für die App-UI;
            // die Benachrichtigung verwendet weiterhin 'remaining'.
            val totalRemaining = when (phase) {
                "prepare" -> remaining + rounds * work + (rounds - 1) * rest
                "work" -> remaining + (rounds - round) * (work + rest)
                else -> remaining + (rounds - round) * work +
                    max(0, rounds - round - 1) * rest
            }
            state = mapOf("running" to true, "phase" to phase,
                "round" to round, "rounds" to rounds,
                "remaining" to remaining, "totalRemaining" to totalRemaining)
            if (lastShown != remaining || passedBoundary) {
                lastShown = remaining
                (getSystemService(NOTIFICATION_SERVICE) as NotificationManager)
                    .notify(NOTIFICATION_ID, notification(remaining))
            }
            handler.postDelayed(this, 250)
        }
    }

    override fun onCreate() {
        super.onCreate()
        val manager = getSystemService(NOTIFICATION_SERVICE) as NotificationManager
        manager.createNotificationChannel(NotificationChannel(
            CHANNEL, "Intervall-Timer", NotificationManager.IMPORTANCE_LOW).apply {
            description = "Laufender Intervall-Timer"
            setSound(null, null)
        })
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            STOP -> { finishNow(); return START_NOT_STICKY }
            PREVIEW -> {
                if (!running) {
                    playTwoLongBeeps(onDone = { if (!running) stopSelf() })
                }
                return START_NOT_STICKY
            }
            START -> {
                cancelCues()
                work = intent.getIntExtra("work", 45).coerceIn(1, 3600)
                rest = intent.getIntExtra("rest", 15).coerceIn(0, 3600)
                rounds = intent.getIntExtra("rounds", 8).coerceIn(1, 200)
                autoLog = intent.getBooleanExtra("autoLog", false)
                autoSport = intent.getStringExtra("autoSport")?.trim() ?: ""
                autoExercise = intent.getStringExtra("autoExercise")?.trim() ?: ""
                round = 1
                phase = "prepare"
                running = true
                lastShown = -1
                countdownStarted = true
                phaseEnd = SystemClock.elapsedRealtime() + PREPARATION_SECONDS * 1000L
                handler.removeCallbacks(ticker)
                if (wakeLock?.isHeld != true) {
                    wakeLock = (getSystemService(POWER_SERVICE) as PowerManager)
                        .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Fitter:IntervalTimer")
                    wakeLock?.acquire(12 * 60 * 60 * 1000L)
                }
                startForeground(NOTIFICATION_ID, notification(PREPARATION_SECONDS))
                // Vor dem eigentlichen Training immer fünf Sekunden vorbereiten.
                playCountdownBeeps(PREPARATION_SECONDS)
                ticker.run()
            }
        }
        return START_NOT_STICKY
    }

    private fun hms(seconds: Int): String = "%02d:%02d:%02d".format(
        seconds / 3600, (seconds % 3600) / 60, seconds % 60)

    private fun notification(remaining: Int, completed: Boolean = false): Notification {
        val open = packageManager.getLaunchIntentForPackage(packageName)
            ?: Intent(this, MainActivity::class.java)
        val pending = PendingIntent.getActivity(this, 0, open,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val stop = PendingIntent.getService(this, 1,
            Intent(this, IntervalTimerService::class.java).apply { action = STOP },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val title = when (phase) {
            "prepare" -> "Vorbereiten"
            "rest" -> "Pause"
            else -> "Training"
        }
        val builder = NotificationCompat.Builder(this, CHANNEL)
            .setSmallIcon(android.R.drawable.ic_media_play)
            .setContentTitle(if (completed) "Fitter · Training abgeschlossen"
                else if (phase == "prepare") "Fitter · Vorbereiten"
                else "Fitter · $title · Runde $round/$rounds")
            .setContentText(if (completed) "Alle $rounds Runden geschafft"
                else "Noch ${hms(remaining)}")
            .setContentIntent(pending)
            .setOngoing(!completed)
            .setOnlyAlertOnce(true)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setCategory(NotificationCompat.CATEGORY_STOPWATCH)
        if (!completed) builder.addAction(android.R.drawable.ic_media_pause,
            "Beenden", stop)
        return builder.build()
    }

    private fun cancelCues() {
        audioGeneration.incrementAndGet()
        // Laufende Ausgabe unverzüglich unterbrechen. Freigabe erfolgt auf
        // dem Audiothread, sodass es kein doppeltes release() gibt.
        activeTrack?.let { track ->
            try { track.pause(); track.flush() } catch (_: IllegalStateException) { }
        }
    }

    /** Fünf kurze Pieptöne im Sekundentakt, bzw. kürzer bei kurzer Phase. */
    private fun playCountdownBeeps(seconds: Int) =
        playSequence(count = seconds.coerceIn(1, 5), durationMs = 180, gapMs = 820,
            frequencies = intArrayOf(980))

    /** Beim Phasenwechsel genau zwei 600-ms-Töne mit hörbarer Pause. */
    private fun playTwoLongBeeps(onDone: (() -> Unit)? = null) =
        playSequence(count = 2, durationMs = 600, gapMs = 200,
            frequencies = intArrayOf(880, 880), onDone = onDone)

    /** Speichert einen vollständigen Durchlauf für die spätere Flutter-Übernahme.
     * Android hält die Einträge auch dann vor, wenn die App geschlossen ist.
     */
    private fun queueCompletedSession() {
        if (!autoLog || autoSport.isBlank() || autoExercise.isBlank()) return
        val values = JSONArray(pendingCompletions(this))
        values.put(JSONObject().apply {
            put("id", UUID.randomUUID().toString())
            put("sport", autoSport)
            put("exercise", autoExercise)
            put("completedAtMs", System.currentTimeMillis())
            put("work", work)
            put("rest", rest)
            put("rounds", rounds)
        })
        val stored = getSharedPreferences(COMPLETED_PREFS, Context.MODE_PRIVATE)
            .edit().putString(PENDING_KEY, values.toString()).commit()
        if (!stored) Log.e("FitterTimer", "Abgeschlossene Aktivität konnte nicht gespeichert werden")
    }

    /** Am Trainingsende vier deutlich längere Töne mit anderer Melodie. */
    private fun finishWithFourLongBeeps() {
        queueCompletedSession()
        running = false
        handler.removeCallbacks(ticker)
        state = mapOf("running" to false, "completed" to true)
        (getSystemService(NOTIFICATION_SERVICE) as NotificationManager)
            .notify(NOTIFICATION_ID, notification(0, completed = true))
        playSequence(count = 4, durationMs = 850, gapMs = 240,
            frequencies = intArrayOf(740, 620, 500, 370), onDone = { finishNow() })
    }

    /**
     * Erzeugt eine komplette Tonfolge als PCM und spielt sie seriell ab.
     * write() läuft im Hintergrund und blockiert nie den Timer-Hauptthread.
     * onDone wird erst nach tatsächlich abgelaufener Audiowiedergabe ausgelöst.
     */
    private fun playSequence(count: Int, durationMs: Int, gapMs: Int,
            frequencies: IntArray, onDone: (() -> Unit)? = null) {
        cancelCues()
        audioRoute = "Prüfe Audioausgabe …"
        val generation = audioGeneration.get()
        audioExecutor.execute {
            try {
                playThroughSelectedOutput(generation, count, durationMs, gapMs, frequencies)
            } catch (e: Exception) {
                audioRoute = "Audiowiedergabe fehlgeschlagen – Signal stumm"
                Log.w("FitterAudio", "Intervall-Signal konnte nicht abgespielt werden", e)
            } finally {
                if (onDone != null && generation == audioGeneration.get()) {
                    handler.post {
                        if (generation == audioGeneration.get()) onDone()
                    }
                }
            }
        }
    }

    /** Telefon-SCO ist keine Medienroute; bevorzugt echte Medien-Kopfhörer. */
    private fun isHeadphone(device: AudioDeviceInfo): Boolean = when (device.type) {
        AudioDeviceInfo.TYPE_WIRED_HEADPHONES,
        AudioDeviceInfo.TYPE_WIRED_HEADSET,
        AudioDeviceInfo.TYPE_BLUETOOTH_A2DP -> true
        else -> (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                device.type == AudioDeviceInfo.TYPE_USB_HEADSET) ||
                (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P &&
                device.type == AudioDeviceInfo.TYPE_HEARING_AID) ||
                (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                device.type == AudioDeviceInfo.TYPE_BLE_HEADSET)
    }

    /** Kopfhörer, wenn vorhanden; ansonsten ausschließlich der Handy-Lautsprecher. */
    private fun selectedOutput(): AudioDeviceInfo? {
        val audio = getSystemService(AUDIO_SERVICE) as AudioManager
        val devices = audio.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
        return devices.firstOrNull(::isHeadphone)
            ?: devices.firstOrNull { it.type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER }
            ?: devices.firstOrNull {
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.R &&
                    it.type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER_SAFE
            }
    }

    private fun playThroughSelectedOutput(generation: Int, count: Int,
            durationMs: Int, gapMs: Int, frequencies: IntArray) {
        val target = selectedOutput() ?: run {
            audioRoute = "Keine unterstützte Audioausgabe – Ton stumm"
            return
        }
        val outputName = if (isHeadphone(target)) "Kopfhörer" else "Lautsprecher"
        val minBuffer = AudioTrack.getMinBufferSize(SAMPLE_RATE,
            AudioFormat.CHANNEL_OUT_MONO, AudioFormat.ENCODING_PCM_16BIT)
        if (minBuffer <= 0 || generation != audioGeneration.get()) return

        val track = AudioTrack.Builder()
            .setAudioAttributes(AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build())
            .setAudioFormat(AudioFormat.Builder()
                .setSampleRate(SAMPLE_RATE)
                .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                .setChannelMask(AudioFormat.CHANNEL_OUT_MONO).build())
            .setBufferSizeInBytes(max(minBuffer, 8192))
            .setTransferMode(AudioTrack.MODE_STREAM)
            .build()
        try {
            if (track.state != AudioTrack.STATE_INITIALIZED) {
                audioRoute = "Audiogerät konnte nicht gestartet werden"
                return
            }
            activeTrack = track
            if (!track.setPreferredDevice(target)) {
                audioRoute = "$outputName als Ausgabegerät abgelehnt – Ton stumm"
                return
            }
            if (generation != audioGeneration.get()) return
            track.play()

            // Vor hörbaren Samples zunächst die tatsächliche Route prüfen.
            // Bis zu ca. 1,1 s Stille (BT benötigt teils Anlaufzeit).
            // Bei anderer Route oder fehlender Ausgabe bleibt das Signal stumm.
            val silence = ShortArray(2048)
            var routed = false
            var silentFrames = 0
            for (attempt in 0 until 24) {
                if (generation != audioGeneration.get()) return
                val written = track.write(silence, 0, silence.size, AudioTrack.WRITE_BLOCKING)
                if (written <= 0) return
                silentFrames += written
                if (track.routedDevice?.id == target.id) {
                    routed = true
                    break
                }
            }
            if (!routed) {
                audioRoute = "Medienausgabe nicht über $outputName – Ton stumm"
                Log.w("FitterAudio", "Keine bestätigte $outputName-Route; Signal stumm")
                return
            }
            audioRoute = "$outputName-Ausgabe bestätigt"

            val pcm = makeCueSamples(count, durationMs, gapMs, frequencies)
            var offset = 0
            while (offset < pcm.size && generation == audioGeneration.get()) {
                // Bei Trennung/Umleitung während des Signals abbrechen.
                if (track.routedDevice?.id != target.id) {
                    audioRoute = "$outputName-Route unterbrochen – Signal stumm"
                    return
                }
                val length = min(2048, pcm.size - offset)
                val written = track.write(pcm, offset, length, AudioTrack.WRITE_BLOCKING)
                if (written <= 0) return
                offset += written
            }
            if (generation != audioGeneration.get()) return

            // Verhindert Abschneiden des vierten Tons durch stopSelf().
            val finalFrame = (silentFrames + pcm.size - 128).toLong()
            val deadline = SystemClock.elapsedRealtime() +
                count * durationMs + (count - 1) * gapMs + 1400L
            while (generation == audioGeneration.get() &&
                    SystemClock.elapsedRealtime() < deadline &&
                    track.playState == AudioTrack.PLAYSTATE_PLAYING &&
                    track.playbackHeadPosition.toLong() < finalFrame) {
                if (track.routedDevice?.id != target.id) return
                SystemClock.sleep(25)
            }
        } finally {
            if (activeTrack === track) activeTrack = null
            try { track.stop() } catch (_: IllegalStateException) { }
            track.release()
        }
    }

    /** Monophone Sinustöne mit kurzen Ein-/Ausblendungen gegen Knackser. */
    private fun makeCueSamples(count: Int, durationMs: Int,
            gapMs: Int, frequencies: IntArray): ShortArray {
        val beepFrames = SAMPLE_RATE * durationMs / 1000
        val gapFrames = SAMPLE_RATE * gapMs / 1000
        val pcm = ShortArray(count * beepFrames + (count - 1) * gapFrames)
        val fadeFrames = SAMPLE_RATE * 15 / 1000
        for (beep in 0 until count) {
            val frequency = frequencies[beep % frequencies.size].toDouble()
            val start = beep * (beepFrames + gapFrames)
            for (i in 0 until beepFrames) {
                val fade = min(1.0,
                    min(i.toDouble(), (beepFrames - i - 1).toDouble()) / fadeFrames)
                val wave = sin(2.0 * PI * frequency * i / SAMPLE_RATE)
                pcm[start + i] = (wave * fade * Short.MAX_VALUE * 0.38).toInt().toShort()
            }
        }
        return pcm
    }

    private fun finishNow() {
        running = false
        handler.removeCallbacks(ticker)
        cancelCues()
        state = mapOf("running" to false)
        wakeLock?.let { if (it.isHeld) it.release() }
        wakeLock = null
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onDestroy() {
        running = false
        handler.removeCallbacks(ticker)
        cancelCues()
        wakeLock?.let { if (it.isHeld) it.release() }
        wakeLock = null
        audioExecutor.shutdownNow()
        state = mapOf("running" to false)
        super.onDestroy()
    }

    override fun onBind(intent: Intent?) = null
}
