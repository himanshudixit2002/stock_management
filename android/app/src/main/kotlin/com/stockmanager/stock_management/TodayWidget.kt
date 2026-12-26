package com.stockmanager.stock_management

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Today's sale on the home screen of the phone, with a button for a new bill.
 *
 * It says what the app knew when it was last open on this phone, and at what time that
 * was. On another day it says nothing about money: yesterday's sale is not today's. The
 * other half is lib/services/today_widget.dart.
 */
class TodayWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) manager.updateAppWidget(id, views(context))
    }

    companion object {
        /** What the button of the widget asks the app for. */
        const val NEW_BILL = "new_bill"
        const val ACTION = "com.stockmanager.stock_management.OPEN"
        const val WHAT = "what"

        private const val STORE = "today_widget"

        /** Keeps what the app says, and shows it. Without [words] the shop is gone. */
        fun show(context: Context, words: Map<String, String>?) {
            val store = context.getSharedPreferences(STORE, Context.MODE_PRIVATE).edit().clear()
            words?.forEach { (key, value) -> store.putString(key, value) }
            store.apply()
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, TodayWidget::class.java))
            for (id in ids) manager.updateAppWidget(id, views(context))
        }

        private fun today(): String = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())

        private fun views(context: Context): RemoteViews {
            val store = context.getSharedPreferences(STORE, Context.MODE_PRIVATE)
            val isToday = store.getString("day", null) == today()
            val title = store.getString("title", null)
                ?: context.getString(R.string.today_widget_title)
            val amount = store.getString("amount", null)?.takeIf { isToday }
                ?: context.getString(R.string.today_widget_open)
            val line = store.getString("line", null)?.takeIf { isToday }.orEmpty()
            return RemoteViews(context.packageName, R.layout.today_widget).apply {
                setTextViewText(R.id.today_title, title)
                setTextViewText(R.id.today_amount, amount)
                setTextViewText(R.id.today_line, line)
                setContentDescription(
                    android.R.id.background,
                    listOf(title, amount, line).filter { it.isNotEmpty() }.joinToString(", "),
                )
                setOnClickPendingIntent(android.R.id.background, open(context, null))
                setOnClickPendingIntent(R.id.today_new_bill, open(context, NEW_BILL))
            }
        }

        private fun open(context: Context, what: String?): PendingIntent {
            val intent = Intent(context, MainActivity::class.java)
                .setAction(ACTION)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            if (what != null) intent.putExtra(WHAT, what)
            return PendingIntent.getActivity(
                context,
                if (what == null) 0 else 1,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }
    }
}

/** The app tells the widget what was sold, and the widget tells the app what was tapped. */
class TodayWidgetChannel(messenger: BinaryMessenger, private val context: Context) {
    private val channel = MethodChannel(messenger, "smartshelfkart/today_widget")

    /** Tapped before the app was ready to hear of it. */
    private var waiting: String? = null
    private var isHeard = false

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "show" -> {
                    @Suppress("UNCHECKED_CAST")
                    TodayWidget.show(context, call.arguments as? Map<String, String>)
                    result.success(null)
                }
                "listen" -> {
                    isHeard = true
                    result.success(waiting)
                    waiting = null
                }
                else -> result.notImplemented()
            }
        }
    }

    fun opened(intent: Intent?) {
        if (intent?.action != TodayWidget.ACTION) return
        // From the list of last used apps, not from the widget.
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return
        val what = intent.getStringExtra(TodayWidget.WHAT) ?: return
        // Else turning the phone would ask for the same again.
        intent.removeExtra(TodayWidget.WHAT)
        if (isHeard) channel.invokeMethod("tapped", what) else waiting = what
    }
}
