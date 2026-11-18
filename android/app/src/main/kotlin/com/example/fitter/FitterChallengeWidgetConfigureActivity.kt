package com.example.fitter

import android.app.Activity
import android.appwidget.AppWidgetManager
import android.content.Intent
import android.graphics.Color
import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.widget.Button
import android.widget.LinearLayout
import android.widget.RadioButton
import android.widget.RadioGroup
import android.widget.ScrollView
import android.widget.TextView

/** Die Auswahl erscheint automatisch beim Platzieren des Homescreen-Widgets. */
class FitterChallengeWidgetConfigureActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setResult(RESULT_CANCELED)

        val widgetId = intent?.getIntExtra(
            AppWidgetManager.EXTRA_APPWIDGET_ID,
            AppWidgetManager.INVALID_APPWIDGET_ID
        ) ?: AppWidgetManager.INVALID_APPWIDGET_ID
        if (widgetId == AppWidgetManager.INVALID_APPWIDGET_ID) {
            finish()
            return
        }

        val entries = FitterChallengeWidgetProvider.challenges(this)
        val dp = resources.displayMetrics.density
        fun px(value: Int) = (value * dp + 0.5f).toInt()

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(px(22), px(22), px(22), px(18))
        }
        val heading = TextView(this).apply {
            text = "Challenge auswählen"
            textSize = 23f
            setTextColor(Color.rgb(29, 40, 54))
            setPadding(0, 0, 0, px(12))
        }
        root.addView(heading)
        val hint = TextView(this).apply {
            text = if (entries.isEmpty())
                "Noch keine Challenge vorhanden. Erstelle zuerst eine Challenge in Fitter."
                else "Welche Challenge soll auf diesem Homescreen-Widget stehen?"
            textSize = 15f
            setPadding(0, 0, 0, px(16))
        }
        root.addView(hint)

        val group = RadioGroup(this).apply { orientation = RadioGroup.VERTICAL }
        entries.forEachIndexed { index, entry ->
            val radio = RadioButton(this).apply {
                id = View.generateViewId()
                text = entry.optString("title")
                textSize = 16f
                setPadding(px(4), px(9), px(4), px(9))
                tag = index
            }
            group.addView(radio)
        }
        val scroll = ScrollView(this).apply {
            addView(group)
        }
        root.addView(scroll, LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f))

        val add = Button(this).apply {
            text = "Widget hinzufügen"
            isEnabled = false
            setOnClickListener {
                val selected = group.findViewById<RadioButton>(group.checkedRadioButtonId)
                val index = selected?.tag as? Int ?: return@setOnClickListener
                val chosen = entries.getOrNull(index)?.optString("id") ?: return@setOnClickListener
                FitterChallengeWidgetProvider.assignChallenge(this@FitterChallengeWidgetConfigureActivity, widgetId, chosen)
                val result = Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, widgetId)
                setResult(RESULT_OK, result)
                finish()
            }
        }
        group.setOnCheckedChangeListener { _, id -> add.isEnabled = id != -1 }
        root.addView(add, LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT, px(56)))
        setContentView(root)
    }
}
