package com.heatpaper.app

import android.content.Context
import android.content.SharedPreferences
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface
import android.os.Handler
import android.os.Looper
import android.service.wallpaper.WallpaperService
import android.view.SurfaceHolder
import org.json.JSONObject
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.temporal.ChronoUnit
import kotlin.math.max
import kotlin.math.min

/**
 * Live wallpaper that draws the heatmap straight from the app's saved data.
 * Redraws when tasks change, when the wallpaper becomes visible, and just after midnight,
 * so it is always current without any background jobs or downloads.
 *
 * The Flutter side writes a snapshot (see lib/src/platform/wallpaper_bridge.dart) under the
 * shared_preferences key "heatmap_wallpaper_v1".
 */
class HeatmapWallpaperService : WallpaperService() {
    override fun onCreateEngine(): Engine = HeatmapEngine()

    inner class HeatmapEngine : Engine(), SharedPreferences.OnSharedPreferenceChangeListener {
        private val handler = Handler(Looper.getMainLooper())
        private val prefs = getSharedPreferences(PREFS_FILE, Context.MODE_PRIVATE)
        private var visible = false
        private val midnight = Runnable { draw(); scheduleMidnight() }

        override fun onCreate(surfaceHolder: SurfaceHolder) {
            super.onCreate(surfaceHolder)
            prefs.registerOnSharedPreferenceChangeListener(this)
            scheduleMidnight()
        }

        override fun onDestroy() {
            prefs.unregisterOnSharedPreferenceChangeListener(this)
            handler.removeCallbacks(midnight)
            super.onDestroy()
        }

        override fun onVisibilityChanged(v: Boolean) {
            visible = v
            if (v) draw()
        }

        override fun onSurfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) {
            super.onSurfaceChanged(holder, format, width, height)
            draw()
        }

        override fun onSharedPreferenceChanged(p: SharedPreferences?, key: String?) {
            if (key == null || key == SNAPSHOT_KEY) draw()
        }

        private fun scheduleMidnight() {
            handler.removeCallbacks(midnight)
            val now = LocalDateTime.now()
            val next = now.toLocalDate().plusDays(1).atStartOfDay().plusSeconds(5)
            handler.postDelayed(midnight, ChronoUnit.MILLIS.between(now, next))
        }

        private fun draw() {
            val holder = surfaceHolder ?: return
            var canvas: Canvas? = null
            try {
                canvas = holder.lockCanvas() ?: return
                val snapshot = Snapshot.load(prefs.getString(SNAPSHOT_KEY, null))
                HeatmapDrawer(snapshot, LocalDate.now()).draw(canvas, canvas.width.toFloat(), canvas.height.toFloat())
            } finally {
                if (canvas != null) holder.unlockCanvasAndPost(canvas)
            }
        }
    }

    companion object {
        const val PREFS_FILE = "FlutterSharedPreferences"
        const val SNAPSHOT_KEY = "flutter.heatmap_wallpaper_v1"
    }
}

/** What the wallpaper needs: date range, layout, colours, and a level (0-4) per day. */
data class Snapshot(
    val start: LocalDate,
    val end: LocalDate,
    val grid: Boolean,
    val bg: Int,
    val future: Int,
    val missed: Int,
    val filler: Int,
    val label: Int,
    val ring: Int,
    val shades: IntArray,
    val levels: Map<LocalDate, Int>,
    val today: Today? = null,
    /** Widget colours from the app; null until the updated app has been opened once. */
    val look: Look? = null,
) {
    class Look(val block: Int, val light: IntArray, val dark: IntArray)

    /** Today's task count, as of the last time the app saved (the widgets ignore it once the day passes). */
    data class Today(val date: LocalDate, val done: Int, val total: Int)

    companion object {
        fun load(json: String?): Snapshot {
            val today = LocalDate.now()
            if (json == null) return default(today)
            return try {
                val j = JSONObject(json)
                val c = j.getJSONObject("colors")
                val sh = c.getJSONArray("shades")
                val lv = j.getJSONObject("levels")
                val levels = HashMap<LocalDate, Int>()
                lv.keys().forEach { k -> levels[LocalDate.parse(k)] = lv.getInt(k) }
                Snapshot(
                    start = LocalDate.parse(j.getString("start")),
                    end = LocalDate.parse(j.getString("end")),
                    grid = j.optString("layout") == "grid",
                    bg = c.getLong("bg").toInt(),
                    future = c.getLong("future").toInt(),
                    missed = c.getLong("missed").toInt(),
                    filler = c.getLong("filler").toInt(),
                    label = c.getLong("label").toInt(),
                    ring = c.getLong("ring").toInt(),
                    shades = IntArray(4) { sh.getLong(it).toInt() },
                    levels = levels,
                    today = j.optJSONObject("today")?.let { t ->
                        Today(LocalDate.parse(t.getString("date")), t.optInt("done"), t.optInt("total"))
                    },
                    look = j.optJSONObject("look")?.let { l ->
                        fun four(k: String) = l.getJSONArray(k).let { a -> IntArray(4) { a.getLong(it).toInt() } }
                        Look(l.getLong("block").toInt(), four("light"), four("dark"))
                    },
                )
            } catch (e: Exception) {
                default(today)
            }
        }

        // Shown before the app has been opened once: Arctic Blue, next 180 days.
        private fun default(today: LocalDate) = Snapshot(
            today, today.plusDays(179), false,
            0xFF334155.toInt(), 0xFF64748B.toInt(), 0xFF000000.toInt(), 0xFF3A4960.toInt(),
            0xFFCBD5E1.toInt(), 0xFFFFFFFF.toInt(),
            intArrayOf(0xFF172554.toInt(), 0xFF1D4ED8.toInt(), 0xFF3B82F6.toInt(), 0xFF93C5FD.toInt()),
            emptyMap(),
        )
    }
}

/** Mirrors lib/src/heatmap/painter.dart so the wallpaper matches the in-app preview. */
class HeatmapDrawer(private val s: Snapshot, private val today: LocalDate) {
    private val fill = Paint(Paint.ANTI_ALIAS_FLAG)
    private val ringPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE }
    private val text = Paint(Paint.ANTI_ALIAS_FLAG).apply { typeface = Typeface.DEFAULT_BOLD }

    fun draw(c: Canvas, w: Float, h: Float) {
        c.drawColor(s.bg)
        if (s.grid) grid(c, w, h) else months(c, w, h)
    }

    private fun color(d: LocalDate): Int {
        if (d.isBefore(s.start) || d.isAfter(s.end)) return s.filler
        val l = s.levels[d] ?: 0
        if (l > 0) return s.shades[min(l, 4) - 1]
        return if (d.isBefore(today)) s.missed else s.future
    }

    private fun cell(c: Canvas, x: Float, y: Float, pitch: Float, d: LocalDate) {
        val size = pitch * 0.80f
        val r = pitch * 0.18f
        fill.color = color(d)
        c.drawRoundRect(RectF(x, y, x + size, y + size), r, r, fill)
        if (d == today && !d.isBefore(s.start) && !d.isAfter(s.end)) {
            val pad = size * 0.17f
            ringPaint.color = s.ring
            ringPaint.strokeWidth = max(1.5f, size * 0.07f)
            c.drawRoundRect(RectF(x - pad, y - pad, x + size + pad, y + size + pad), r + pad, r + pad, ringPaint)
        }
    }

    private fun grid(c: Canvas, w: Float, h: Float) {
        val first = s.start.minusDays((s.start.dayOfWeek.value % 7).toLong()) // back to Sunday
        val weeks = (ChronoUnit.DAYS.between(first, s.end) / 7 + 1).toInt()
        val landscape = w >= h
        val cols = if (landscape) weeks else 7
        val rows = if (landscape) 7 else weeks
        val pitch = if (landscape) min(w * 0.80f / cols, h * 0.60f / rows) else min(w * 0.70f / cols, h * 0.66f / rows)
        val off = pitch * 0.10f
        val gx = (w - cols * pitch) / 2 + off
        val gy = (h - rows * pitch) / 2 + off
        for (wk in 0 until weeks) for (wd in 0 until 7) {
            val d = first.plusDays((wk * 7 + wd).toLong())
            val cx = if (landscape) wk else wd
            val cy = if (landscape) wd else wk
            cell(c, gx + cx * pitch, gy + cy * pitch, pitch, d)
        }
    }

    private class Month(val year: Int, val month: Int, val days: List<LocalDate>, val rowMin: Int, val rows: Int)

    private fun months(c: Canvas, w: Float, h: Float) {
        val months = ArrayList<Month>()
        var m = s.start.withDayOfMonth(1)
        while (!m.isAfter(s.end)) {
            val lead = m.dayOfWeek.value - DayOfWeek.MONDAY.value
            val days = (1..m.lengthOfMonth()).map { m.withDayOfMonth(it) }.filter { !it.isBefore(s.start) && !it.isAfter(s.end) }
            val idx = days.map { (it.dayOfMonth - 1 + lead) / 7 }
            months.add(Month(m.year, m.monthValue, days, idx.min(), idx.max() - idx.min() + 1))
            m = m.plusMonths(1)
        }
        val landscape = w >= h
        val perRow = min(if (landscape) 4 else 2, months.size)
        val groups = months.chunked(perRow)
        val rowsTotal = groups.sumOf { g -> g.maxOf { it.rows } }

        val labelU = 1.3f; val gapU = 0.9f; val colGapU = 1.8f
        val unitsH = rowsTotal + groups.size * labelU + (groups.size - 1) * gapU
        val unitsW = perRow * 7 + (perRow - 1) * colGapU
        val pitch = min(w * (if (landscape) 0.80f else 0.84f) / unitsW, h * (if (landscape) 0.78f else 0.74f) / unitsH)

        text.color = s.label
        text.textSize = pitch * 0.42f
        text.letterSpacing = 0.05f
        var top = (h - unitsH * pitch) / 2
        for (g in groups) {
            val rh = g.maxOf { it.rows }
            val rowW = (g.size * 7 + (g.size - 1) * colGapU) * pitch
            val left = (w - rowW) / 2 + pitch * 0.10f
            g.forEachIndexed { i, mo ->
                val x0 = left + i * (7 + colGapU) * pitch
                c.drawText(MONTHS[mo.month - 1], x0, top + labelU * pitch - pitch * 0.35f, text)
                val lead = LocalDate.of(mo.year, mo.month, 1).dayOfWeek.value - 1
                for (d in mo.days) {
                    val row = (d.dayOfMonth - 1 + lead) / 7 - mo.rowMin
                    cell(c, x0 + (d.dayOfWeek.value - 1) * pitch, top + labelU * pitch + row * pitch, pitch, d)
                }
            }
            top += (labelU + rh + gapU) * pitch
        }
    }

    companion object {
        private val MONTHS = arrayOf(
            "JANUARY", "FEBRUARY", "MARCH", "APRIL", "MAY", "JUNE",
            "JULY", "AUGUST", "SEPTEMBER", "OCTOBER", "NOVEMBER", "DECEMBER",
        )
    }
}
