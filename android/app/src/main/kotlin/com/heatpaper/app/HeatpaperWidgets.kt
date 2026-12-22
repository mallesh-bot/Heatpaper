package com.heatpaper.app

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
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
import android.text.style.StrikethroughSpan
import android.text.style.StyleSpan
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import org.json.JSONArray
import org.json.JSONObject
import java.text.DateFormat
import java.time.LocalDate
import java.util.Date
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Home Screen widgets. They read what the app saved for the live wallpaper
 * (lib/src/platform/wallpaper_bridge.dart): the heatmap snapshot, today's tasks and the newest notes.
 * The app asks for a refresh after every change; Android also refreshes every 30 minutes
 * so the tracker moves on to the new day.
 */
object HeatpaperWidgets {
    const val NOTES_KEY = "flutter.heatpaper_notes_v1"
    const val TASKS_KEY = "flutter.heatpaper_tasks_v1"
    const val EXTRA_TAB = "heatpaper_tab"

    fun refreshAll(context: Context) {
        val m = AppWidgetManager.getInstance(context)
        for (cls in listOf(TrackerWidget::class.java, NotesWidget::class.java, TasksWidget::class.java, ComboWidget::class.java)) {
            val ids = m.getAppWidgetIds(ComponentName(context, cls))
            if (ids.isEmpty()) continue
            context.sendBroadcast(
                Intent(context, cls).setAction(AppWidgetManager.ACTION_APPWIDGET_UPDATE)
                    .putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
            )
        }
    }

    /** Colours for one widget: a solid header block with white text, over paper or the wallpaper. */
    class Colors(val block: Int, val paper: Int, val ink: Int, val faded: Int, val pen: Int)

    fun colors(context: Context, s: Snapshot): Colors {
        val l = s.look ?: return Colors(s.shades[1], s.bg, s.label, s.label, s.shades[3])
        val night = context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES
        val c = if (night) l.dark else l.light
        return Colors(l.block, c[0], c[1], c[2], c[3])
    }

    fun json(context: Context, key: String): String? =
        context.getSharedPreferences(HeatmapWallpaperService.PREFS_FILE, Context.MODE_PRIVATE).getString(key, null)

    /** The shared colour-block frame: big [title] and + on the block, [list] on the paper below. */
    fun block(context: Context, c: Colors, title: String, list: CharSequence, tab: String, addTab: String, addLabel: String, request: Int, heightDp: Int, headerDp: Int): RemoteViews {
        val v = RemoteViews(context.packageName, R.layout.widget_block)
        v.setInt(R.id.block_paper, "setColorFilter", c.paper)
        v.setInt(R.id.block_top, "setColorFilter", c.block)
        v.setTextViewText(R.id.block_title, title)
        v.setTextViewText(R.id.block_list, list)
        v.setTextColor(R.id.block_list, c.ink)
        // Only whole lines: 15sp text plus 5dp spacing, in what the header leaves free.
        val dm = context.resources.displayMetrics
        val line = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, 17.6f, dm) + 5 * dm.density
        v.setInt(R.id.block_list, "setMaxLines", max(1, ((heightDp - headerDp - 18) * dm.density / line).toInt()))
        v.setContentDescription(R.id.block_add, addLabel)
        v.setOnClickPendingIntent(R.id.block_root, openApp(context, tab, request))
        v.setOnClickPendingIntent(R.id.block_add, openApp(context, addTab, request + 1))
        return v
    }

    /** The last seven days as squares on the block, brighter for fuller days. */
    fun lastDays(s: Snapshot, today: LocalDate): Bitmap {
        val cell = 48
        val gap = 12
        val bmp = Bitmap.createBitmap(7 * cell + 6 * gap, cell, Bitmap.Config.ARGB_8888)
        val c = Canvas(bmp)
        val p = Paint(Paint.ANTI_ALIAS_FLAG)
        val alpha = intArrayOf(0x38, 0x70, 0x9C, 0xCC, 0xFF)
        for (i in 0 until 7) {
            p.color = (alpha[(s.levels[today.minusDays(6L - i)] ?: 0).coerceIn(0, 4)] shl 24) or 0xFFFFFF
            val x = (i * (cell + gap)).toFloat()
            c.drawRoundRect(RectF(x, 0f, x + cell, cell.toFloat()), 13f, 13f, p)
        }
        return bmp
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

    fun heightDp(options: Bundle): Int = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT).takeIf { it > 0 } ?: 110

    /** Widget size in pixels (portrait width x height), capped to keep the bitmap small. */
    fun sizePx(context: Context, options: Bundle): Pair<Int, Int> {
        val d = context.resources.displayMetrics.density
        val wDp = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH).takeIf { it > 0 } ?: 250
        val hDp = heightDp(options)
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
        manager.updateAppWidget(id, views(context, HeatpaperWidgets.snapshot(context), w, h))
    }

    companion object {
        /** [countShown]: the tasks half of a combo already says what's left, so lead with the streak. */
        fun views(context: Context, s: Snapshot, w: Int, h: Int, countShown: Boolean = false): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.widget_tracker)
            views.setImageViewBitmap(R.id.widget_image, draw(s, HeatpaperWidgets.colors(context, s).block, w, h, LocalDate.now(), countShown))
            views.setContentDescription(R.id.widget_image, "Heatmap. ${headline(s, LocalDate.now())}")
            views.setOnClickPendingIntent(R.id.widget_image, HeatpaperWidgets.openApp(context, "today", 1))
            return views
        }

        fun streak(s: Snapshot, today: LocalDate): Int {
            var d = if ((s.levels[today] ?: 0) > 0) today else today.minusDays(1)
            var n = 0
            while ((s.levels[d] ?: 0) > 0) { n++; d = d.minusDays(1) }
            return n
        }

        fun headline(s: Snapshot, today: LocalDate): String {
            val t = s.today?.takeIf { it.date == today }
            return when {
                t == null || t.total == 0 -> "No tasks yet"
                t.done == t.total -> "All done"
                else -> "${t.total - t.done} left"
            }
        }

        fun draw(s: Snapshot, block: Int, w: Int, h: Int, today: LocalDate, countShown: Boolean): Bitmap {
            val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
            val c = Canvas(bmp)
            val radius = min(min(w, h) * 0.14f, 55f)
            c.clipPath(Path().apply { addRoundRect(RectF(0f, 0f, w.toFloat(), h.toFloat()), radius, radius, Path.Direction.CW) })
            c.drawColor(s.bg)

            val header = (h * 0.3f).coerceIn(34f, 130f)
            c.drawRect(0f, 0f, w.toFloat(), header, Paint().apply { color = block })
            val pad = max(header * 0.28f, radius * 0.6f)
            val text = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = 0xFFFFFFFF.toInt()
                textSize = header * 0.5f
                typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
            }
            val st = streak(s, today)
            val streakText = if (st > 0) "$st day streak" else ""
            val title = if (countShown) streakText.ifEmpty { "Heatmap" } else headline(s, today)
            val mid = header * 0.5f
            c.drawText(title, pad, mid - (text.ascent() + text.descent()) / 2, text)
            val titleEnd = pad + text.measureText(title)
            text.textSize = header * 0.26f
            val labelW = text.measureText(streakText)
            if (!countShown && titleEnd + pad + labelW + pad <= w) {
                c.drawText(streakText, w - pad - labelW, mid - (text.ascent() + text.descent()) / 2, text)
            }

            // The most recent weeks, Monday to Sunday down, as many as fit; today is in the last column.
            val top = header + pad * 0.7f
            val pitch = min((h - top - pad * 0.5f) / 7f, (w - 2 * pad) / 8f)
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

/** The newest notes (pinned first), with their reminders. */
class NotesWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val s = HeatpaperWidgets.snapshot(context)
        for (id in ids) manager.updateAppWidget(id, views(context, s, HeatpaperWidgets.heightDp(manager.getAppWidgetOptions(id))))
    }

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, newOptions: Bundle) =
        onUpdate(context, manager, intArrayOf(id))

    companion object {
        fun views(context: Context, s: Snapshot, heightDp: Int): RemoteViews {
            val c = HeatpaperWidgets.colors(context, s)
            val notes = try { JSONArray(HeatpaperWidgets.json(context, HeatpaperWidgets.NOTES_KEY) ?: "[]") } catch (e: Exception) { JSONArray() }
            val text = SpannableStringBuilder()
            fun add(t: String, vararg spans: Any) {
                val at = text.length
                text.append(t)
                for (x in spans) text.setSpan(x, at, text.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            }
            if (notes.length() == 0) add("Tap + to write your first note.", ForegroundColorSpan(c.faded))
            val time = DateFormat.getTimeInstance(DateFormat.SHORT)
            val day = DateFormat.getDateInstance(DateFormat.MEDIUM)
            for (i in 0 until min(notes.length(), 12)) {
                val n = notes.getJSONObject(i)
                if (text.isNotEmpty()) text.append("\n")
                if (n.has("c")) add("■  ", ForegroundColorSpan(n.getLong("c").toInt()))
                add(n.optString("t"), StyleSpan(Typeface.BOLD))
                val body = n.optString("b")
                if (body.isNotEmpty()) add("\n$body", RelativeSizeSpan(0.9f), ForegroundColorSpan(c.faded))
                if (n.has("r")) {
                    val at = Date(n.getLong("r"))
                    add("\n${day.format(at)}, ${time.format(at)}", RelativeSizeSpan(0.85f), ForegroundColorSpan(c.pen))
                }
            }
            return HeatpaperWidgets.block(context, c, "Notes", text, "notes", "new_note", "New note", 2, heightDp, 58)
        }
    }
}

/** What's left today on top, ticked tasks crossed out below. */
class TasksWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val s = HeatpaperWidgets.snapshot(context)
        for (id in ids) {
            val h = HeatpaperWidgets.heightDp(manager.getAppWidgetOptions(id))
            manager.updateAppWidget(id, views(context, s, h, days = true))
        }
    }

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, newOptions: Bundle) =
        onUpdate(context, manager, intArrayOf(id))

    companion object {
        fun views(context: Context, s: Snapshot, heightDp: Int, days: Boolean = false): RemoteViews {
            val c = HeatpaperWidgets.colors(context, s)
            val j = try { JSONObject(HeatpaperWidgets.json(context, HeatpaperWidgets.TASKS_KEY) ?: "{}") } catch (e: Exception) { JSONObject() }
            // Saved yesterday and not opened since: today has no tasks yet.
            val saved = if (j.optString("date") == LocalDate.now().toString()) j.optJSONArray("tasks") ?: JSONArray() else JSONArray()
            // Unfinished first, so a small widget shows what still needs doing.
            val tasks = (0 until saved.length()).map { saved.getJSONObject(it) }.sortedBy { it.optBoolean("d") }
            val left = tasks.count { !it.optBoolean("d") }
            val text = SpannableStringBuilder()
            if (tasks.isEmpty()) {
                text.append("Tap + to plan your day.")
                text.setSpan(ForegroundColorSpan(c.faded), 0, text.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            }
            for (t in tasks) {
                if (text.isNotEmpty()) text.append("\n")
                val done = t.optBoolean("d")
                val start = text.length
                text.append(if (done) "✓  " else "□  ").append(t.optString("t"))
                text.setSpan(ForegroundColorSpan(c.pen), start, start + 1, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                if (done) {
                    text.setSpan(ForegroundColorSpan(c.faded), start + 3, text.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                    text.setSpan(StrikethroughSpan(), start + 3, text.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
                }
            }
            val title = if (tasks.isEmpty()) "Today" else if (left == 0) "All done" else "$left left"
            val v = HeatpaperWidgets.block(context, c, title, text, "today", "today", "Add a task", 4, heightDp, if (days) 82 else 58)
            if (days) {
                v.setViewVisibility(R.id.block_days, View.VISIBLE)
                v.setImageViewBitmap(R.id.block_days, HeatpaperWidgets.lastDays(s, LocalDate.now()))
            }
            return v
        }
    }
}

/** Any two of the heatmap, today's tasks and notes, one above the other. Picked in ComboWidgetConfig. */
class ComboWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) render(context, manager, id)
    }

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, newOptions: Bundle) {
        render(context, manager, id)
    }

    override fun onDeleted(context: Context, ids: IntArray) {
        val e = prefs(context).edit()
        for (id in ids) e.remove("$id")
        e.apply()
    }

    companion object {
        val PARTS = listOf("tracker" to "Heatmap", "tasks" to "Today's tasks", "notes" to "Notes")

        fun prefs(context: Context) = context.getSharedPreferences("heatpaper_combo", Context.MODE_PRIVATE)

        fun parts(context: Context, id: Int): List<String> =
            prefs(context).getString("$id", null)?.split(",")?.takeIf { it.size == 2 } ?: listOf("tracker", "tasks")

        fun render(context: Context, manager: AppWidgetManager, id: Int) {
            val (w, h) = HeatpaperWidgets.sizePx(context, manager.getAppWidgetOptions(id))
            val gap = (6 * context.resources.displayMetrics.density).roundToInt()
            val s = HeatpaperWidgets.snapshot(context)
            val views = RemoteViews(context.packageName, R.layout.widget_combo)
            val half = max(80, (h - gap) / 2)
            val halfDp = (HeatpaperWidgets.heightDp(manager.getAppWidgetOptions(id)) - 6) / 2
            val parts = parts(context, id)
            parts.forEachIndexed { i, part ->
                val child = when (part) {
                    "tracker" -> TrackerWidget.views(context, s, w, half, countShown = "tasks" in parts)
                    "notes" -> NotesWidget.views(context, s, halfDp)
                    else -> TasksWidget.views(context, s, halfDp)
                }
                views.addView(if (i == 0) R.id.combo_top else R.id.combo_bottom, child)
            }
            manager.updateAppWidget(id, views)
        }
    }
}

/** Shown when a combo widget is added (or reconfigured): pick which two parts it shows. */
class ComboWidgetConfig : android.app.Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val id = intent?.extras?.getInt(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID)
            ?: AppWidgetManager.INVALID_APPWIDGET_ID
        val result = Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id)
        setResult(RESULT_CANCELED, result)
        if (id == AppWidgetManager.INVALID_APPWIDGET_ID) { finish(); return }

        val keys = ComboWidget.PARTS.map { it.first }
        val current = ComboWidget.parts(this, id)
        val chosen = BooleanArray(keys.size) { keys[it] in current }
        lateinit var dialog: android.app.AlertDialog
        fun check() { dialog.getButton(android.app.AlertDialog.BUTTON_POSITIVE)?.isEnabled = chosen.count { it } == 2 }
        dialog = android.app.AlertDialog.Builder(this, android.R.style.Theme_DeviceDefault_Dialog_Alert)
            .setTitle("Pick two to show")
            .setMultiChoiceItems(ComboWidget.PARTS.map { it.second }.toTypedArray(), chosen) { _, which, on ->
                chosen[which] = on
                check()
            }
            .setPositiveButton("Done") { _, _ ->
                ComboWidget.prefs(this).edit().putString("$id", keys.filterIndexed { i, _ -> chosen[i] }.joinToString(",")).apply()
                ComboWidget.render(this, AppWidgetManager.getInstance(this), id)
                setResult(RESULT_OK, result)
                finish()
            }
            .setNegativeButton(android.R.string.cancel) { _, _ -> finish() }
            .setOnCancelListener { finish() }
            .create()
        dialog.show()
        check()
    }
}
