package com.heatpaper.app

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Typeface
import android.os.Bundle
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.style.ForegroundColorSpan
import android.text.style.RelativeSizeSpan
import android.text.style.StyleSpan
import android.widget.RemoteViews
import org.json.JSONArray
import java.text.DateFormat
import java.time.LocalDate
import java.util.Date
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Home Screen widgets. Both read what the app saved for the live wallpaper
 * (lib/src/platform/wallpaper_bridge.dart): the heatmap snapshot and the newest notes.
 * The app asks for a refresh after every change; Android also refreshes every 30 minutes
 * so the tracker moves on to the new day.
 */
object HeatpaperWidgets {
    const val NOTES_KEY = "flutter.heatpaper_notes_v1"
    const val EXTRA_TAB = "heatpaper_tab"

    fun refreshAll(context: Context) {
        val m = AppWidgetManager.getInstance(context)
        for (cls in listOf(TrackerWidget::class.java, NotesWidget::class.java)) {
            val ids = m.getAppWidgetIds(ComponentName(context, cls))
            if (ids.isEmpty()) continue
            context.sendBroadcast(
                Intent(context, cls).setAction(AppWidgetManager.ACTION_APPWIDGET_UPDATE)
                    .putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
            )
        }
    }

    fun openApp(context: Context, tab: String, request: Int): PendingIntent {
        val intent = Intent(context, MainActivity::class.java)
            .putExtra(EXTRA_TAB, tab)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        return PendingIntent.getActivity(context, request, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    fun snapshot(context: Context): Snapshot {
        val prefs = context.getSharedPreferences(HeatmapWallpaperService.PREFS_FILE, Context.MODE_PRIVATE)
        return Snapshot.load(prefs.getString(HeatmapWallpaperService.SNAPSHOT_KEY, null))
    }

    /** Widget size in pixels (portrait width x height), capped to keep the bitmap small. */
    fun sizePx(context: Context, options: Bundle): Pair<Int, Int> {
        val d = context.resources.displayMetrics.density
        val wDp = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH).takeIf { it > 0 } ?: 250
        val hDp = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT).takeIf { it > 0 } ?: 110
        val scale = min(d, 2.5f)
        return Pair((wDp * scale).roundToInt().coerceIn(80, 1200), (hDp * scale).roundToInt().coerceIn(80, 1400))
    }
}

/** The heatmap with today's count and streak. */
class TrackerWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) render(context, manager, id)
    }

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, newOptions: Bundle) {
        render(context, manager, id)
    }

    private fun render(context: Context, manager: AppWidgetManager, id: Int) {
        val (w, h) = HeatpaperWidgets.sizePx(context, manager.getAppWidgetOptions(id))
        val s = HeatpaperWidgets.snapshot(context)
        val views = RemoteViews(context.packageName, R.layout.widget_tracker)
        views.setImageViewBitmap(R.id.widget_image, draw(s, w, h, LocalDate.now()))
        views.setContentDescription(R.id.widget_image, headline(s, LocalDate.now()))
        views.setOnClickPendingIntent(R.id.widget_image, HeatpaperWidgets.openApp(context, "today", 1))
        manager.updateAppWidget(id, views)
    }

    companion object {
        fun streak(s: Snapshot, today: LocalDate): Int {
            var d = if ((s.levels[today] ?: 0) > 0) today else today.minusDays(1)
            var n = 0
            while ((s.levels[d] ?: 0) > 0) { n++; d = d.minusDays(1) }
            return n
        }

        fun headline(s: Snapshot, today: LocalDate): String {
            val t = s.today?.takeIf { it.date == today }
            return when {
                t == null || t.total == 0 -> "No tasks yet today"
                t.done == t.total -> "All ${t.total} done today"
                else -> "Today ${t.done} of ${t.total}"
            }
        }

        fun draw(s: Snapshot, w: Int, h: Int, today: LocalDate): Bitmap {
            val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
            val c = Canvas(bmp)
            val radius = min(w, h) * 0.12f
            c.clipPath(Path().apply { addRoundRect(RectF(0f, 0f, w.toFloat(), h.toFloat()), radius, radius, Path.Direction.CW) })
            c.drawColor(s.bg)

            val header = (h * 0.2f).coerceIn(28f, 90f)
            val pad = header * 0.45f
            val text = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = s.label
                textSize = header * 0.5f
                typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
            }
            c.drawText(headline(s, today), pad, header * 0.78f, text)
            val st = streak(s, today)
            if (st > 0) {
                val label = "🔥 $st"
                c.drawText(label, w - pad - text.measureText(label), header * 0.78f, text)
            }

            // The most recent weeks, Monday to Sunday down, as many as fit; today is in the last column.
            val top = header + pad * 0.2f
            val pitch = min((h - top - pad) / 7f, (w - 2 * pad) / 8f)
            val cols = ((w - 2 * pad) / pitch).toInt().coerceAtLeast(1)
            val left = (w - cols * pitch) / 2 + pitch * 0.1f
            val monday = today.minusDays((today.dayOfWeek.value - 1).toLong())
            val first = monday.minusWeeks((cols - 1).toLong())
            val fill = Paint(Paint.ANTI_ALIAS_FLAG)
            val ring = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; color = s.ring; strokeWidth = max(1.5f, pitch * 0.07f) }
            for (col in 0 until cols) for (row in 0 until 7) {
                val d = first.plusDays((col * 7 + row).toLong())
                if (d.isAfter(today)) continue
                val x = left + col * pitch
                val y = top + row * pitch
                val size = pitch * 0.8f
                val r = pitch * 0.18f
                val l = s.levels[d] ?: 0
                fill.color = when {
                    d.isBefore(s.start) || d.isAfter(s.end) -> s.filler
                    l > 0 -> s.shades[min(l, 4) - 1]
                    d.isBefore(today) -> s.missed
                    else -> s.future
                }
                c.drawRoundRect(RectF(x, y, x + size, y + size), r, r, fill)
                if (d == today) c.drawRoundRect(RectF(x - 2, y - 2, x + size + 2, y + size + 2), r + 2, r + 2, ring)
            }
            return bmp
        }
    }
}

/** The newest notes, with their reminders. */
class NotesWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val s = HeatpaperWidgets.snapshot(context)
        val prefs = context.getSharedPreferences(HeatmapWallpaperService.PREFS_FILE, Context.MODE_PRIVATE)
        val notes = try { JSONArray(prefs.getString(HeatpaperWidgets.NOTES_KEY, "[]")) } catch (e: Exception) { JSONArray() }
        val accent = s.shades[3]
        val text = SpannableStringBuilder()
        if (notes.length() == 0) {
            text.append("No notes yet. Tap to write one.")
        }
        val time = DateFormat.getTimeInstance(DateFormat.SHORT)
        val day = DateFormat.getDateInstance(DateFormat.MEDIUM)
        for (i in 0 until min(notes.length(), 12)) {
            val n = notes.getJSONObject(i)
            if (text.isNotEmpty()) text.append("\n")
            val start = text.length
            text.append(n.optString("t"))
            text.setSpan(StyleSpan(Typeface.BOLD), start, text.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            if (n.has("r")) {
                val at = Date(n.getLong("r"))
                val s0 = text.length
                text.append("  ⏰ ${day.format(at)} ${time.format(at)}")
                text.setSpan(ForegroundColorSpan(accent), s0, text.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                text.setSpan(RelativeSizeSpan(0.85f), s0, text.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            }
            val body = n.optString("b")
            if (body.isNotEmpty()) {
                val s1 = text.length
                text.append("\n").append(body)
                text.setSpan(RelativeSizeSpan(0.9f), s1, text.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                text.setSpan(ForegroundColorSpan((s.label and 0x00FFFFFF) or (0xB0 shl 24)), s1, text.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            }
        }
        for (id in ids) {
            val views = RemoteViews(context.packageName, R.layout.widget_notes)
            views.setInt(R.id.notes_bg, "setColorFilter", s.bg)
            views.setTextColor(R.id.notes_title, s.label)
            views.setTextColor(R.id.notes_add, accent)
            views.setTextColor(R.id.notes_list, s.label)
            views.setTextViewText(R.id.notes_list, text)
            views.setOnClickPendingIntent(R.id.notes_root, HeatpaperWidgets.openApp(context, "notes", 2))
            views.setOnClickPendingIntent(R.id.notes_add, HeatpaperWidgets.openApp(context, "new_note", 3))
            manager.updateAppWidget(id, views)
        }
    }
}
