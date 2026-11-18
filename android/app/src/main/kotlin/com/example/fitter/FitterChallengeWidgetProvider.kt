package com.example.fitter

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.widget.RemoteViews
import org.json.JSONArray
import org.json.JSONObject

/**
 * Ein Widget pro gewählter Challenge. Kein Hintergrunddienst: Android ruft
 * onUpdate höchstens alle 30 Minuten auf; beim Starten/Ändern in Flutter
 * erfolgt zusätzlich ein sofortiger Refresh.
 */
class FitterChallengeWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        manager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        appWidgetIds.forEach { render(context, manager, it) }
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        manager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: android.os.Bundle
    ) {
        super.onAppWidgetOptionsChanged(context, manager, appWidgetId, newOptions)
        render(context, manager, appWidgetId)
    }

    override fun onDeleted(context: Context, appWidgetIds: IntArray) {
        super.onDeleted(context, appWidgetIds)
        val editor = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
        appWidgetIds.forEach { editor.remove("choice_$it") }
        editor.apply()
    }

    companion object {
        private const val PREFS = "fitter_challenge_widget_preferences"
        private const val CHALLENGES = "challenges"
        private const val EXPANDED_HEIGHT_DP = 95

        fun challenges(context: Context): List<JSONObject> {
            val raw = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                .getString(CHALLENGES, "[]") ?: "[]"
            return try {
                val arr = JSONArray(raw)
                (0 until arr.length()).mapNotNull { arr.optJSONObject(it) }
            } catch (_: Exception) {
                emptyList()
            }
        }

        /** Die Flutter-Seite kann ausschließlich über MethodChannel synchronisieren. */
        fun storeChallenges(context: Context, data: List<Map<String, Any?>>) {
            val array = JSONArray()
            for (map in data) {
                val id = map["id"] as? String ?: continue
                val title = (map["title"] as? String)?.trim() ?: continue
                val startedMs = (map["startedAtMs"] as? Number)?.toLong() ?: continue
                val duration = (map["durationMinutes"] as? Number)?.toLong() ?: continue
                if (id.isBlank() || title.isBlank() || duration <= 0L) continue
                array.put(JSONObject().apply {
                    put("id", id)
                    put("title", title)
                    put("startedMs", startedMs)
                    put("durationMinutes", duration)
                })
            }
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                .putString(CHALLENGES, array.toString())
                .apply()
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, FitterChallengeWidgetProvider::class.java))
            ids.forEach { render(context, manager, it) }
        }

        fun assignChallenge(context: Context, widgetId: Int, challengeId: String) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                .putString("choice_$widgetId", challengeId).apply()
            render(context, AppWidgetManager.getInstance(context), widgetId)
        }

        fun render(context: Context, manager: AppWidgetManager, widgetId: Int) {
            val options = manager.getAppWidgetOptions(widgetId)
            val wide = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 0) >= EXPANDED_HEIGHT_DP
            val layout = if (wide) R.layout.fitter_challenge_widget_wide
                         else R.layout.fitter_challenge_widget_small
            val views = RemoteViews(context.packageName, layout)
            val preferences = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val chosenId = preferences.getString("choice_$widgetId", null)
            val challenge = challenges(context).firstOrNull { it.optString("id") == chosenId }

            if (challenge == null) {
                views.setTextViewText(R.id.challenge_widget_title,
                    if (chosenId == null) "Challenge wählen" else "Challenge gelöscht")
                views.setTextViewText(R.id.challenge_widget_elapsed, "–")
                views.setTextViewText(R.id.challenge_widget_status, "Fitter öffnen")
                views.setProgressBar(R.id.challenge_widget_progress, 100, 0, false)
            } else {
                val duration = challenge.optLong("durationMinutes", 0).coerceAtLeast(1L)
                val elapsed = ((System.currentTimeMillis() - challenge.optLong("startedMs")) / 60_000L)
                    .coerceIn(0L, duration)
                val days = elapsed / 1_440
                val hours = (elapsed % 1_440) / 60
                val minutes = elapsed % 60
                val completed = elapsed >= duration
                val progress = (elapsed * 100 / duration).toInt().coerceIn(0, 100)
                views.setTextViewText(R.id.challenge_widget_title, challenge.optString("title"))
                views.setTextViewText(R.id.challenge_widget_elapsed, if (wide)
                    "$days Tage  ${pad(hours)} Std.  ${pad(minutes)} Min."
                    else "${days}T ${pad(hours)}H ${pad(minutes)}M")
                views.setTextViewText(R.id.challenge_widget_status, if (completed)
                    "Geschafft!" else if (wide) "$progress % geschafft" else "$progress %")
                views.setProgressBar(R.id.challenge_widget_progress, 100, progress, false)
            }

            val open = Intent(context, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                (if (Build.VERSION.SDK_INT >= 23) PendingIntent.FLAG_IMMUTABLE else 0)
            val pending = PendingIntent.getActivity(context, widgetId, open, flags)
            views.setOnClickPendingIntent(R.id.challenge_widget_root, pending)
            manager.updateAppWidget(widgetId, views)
        }

        private fun pad(value: Long) = value.toString().padStart(2, '0')
    }
}
