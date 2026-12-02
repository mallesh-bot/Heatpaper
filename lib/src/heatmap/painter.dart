import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';

import '../models.dart';
import 'logic.dart';
import 'palette.dart';

const _monthNames = [
  'JANUARY', 'FEBRUARY', 'MARCH', 'APRIL', 'MAY', 'JUNE',
  'JULY', 'AUGUST', 'SEPTEMBER', 'OCTOBER', 'NOVEMBER', 'DECEMBER',
];

/// Draws the wallpaper. Landscape canvases get a GitHub-style grid (weeks as columns)
/// or 4 month blocks per row; portrait canvases get an upright grid or 2 month blocks per row.
class HeatmapPainter extends CustomPainter {
  HeatmapPainter({
    required this.settings,
    required this.palette,
    required this.today,
    required this.progressOf,
    required this.layout,
    this.revision = 0,
  });

  final Settings settings;
  final Palette palette;
  final DateTime today;
  final Progress Function(DateTime) progressOf;
  final HeatmapLayout layout;
  final int revision; // bump to force a repaint when tasks change

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = palette.background);
    if (layout == HeatmapLayout.grid) {
      _paintGrid(canvas, size);
    } else {
      _paintMonths(canvas, size);
    }
  }

  Color _color(DateTime d) => dayColor(d, dateOnly(today), settings, palette, progressOf);

  void _cell(Canvas canvas, double x, double y, double pitch, DateTime d) {
    final cell = pitch * 0.80;
    final r = Radius.circular(pitch * 0.18);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, y, cell, cell), r), Paint()..color = _color(d));
    if (d == dateOnly(today) && !d.isBefore(settings.start) && !d.isAfter(settings.end)) {
      final pad = cell * 0.17;
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(x - pad, y - pad, cell + 2 * pad, cell + 2 * pad), Radius.circular(pitch * 0.18 + pad)),
        Paint()
          ..color = palette.ring
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.5, cell * 0.07),
      );
    }
  }

  DateTime get _firstSunday => addDays(settings.start, -(settings.start.weekday % 7));

  void _paintGrid(Canvas canvas, Size size) {
    final first = _firstSunday;
    final weeks = daysBetween(first, settings.end) ~/ 7 + 1;
    final landscape = size.width >= size.height;
    final cols = landscape ? weeks : 7;
    final rows = landscape ? 7 : weeks;
    final pitch = landscape
        ? math.min(size.width * 0.80 / cols, size.height * 0.60 / rows)
        : math.min(size.width * 0.70 / cols, size.height * 0.66 / rows);
    final off = pitch * 0.10;
    final gx = (size.width - cols * pitch) / 2 + off;
    final gy = (size.height - rows * pitch) / 2 + off;
    for (var w = 0; w < weeks; w++) {
      for (var wd = 0; wd < 7; wd++) {
        final d = addDays(first, w * 7 + wd);
        final c = landscape ? w : wd, r = landscape ? wd : w;
        _cell(canvas, gx + c * pitch, gy + r * pitch, pitch, d);
      }
    }
  }

  void _paintMonths(Canvas canvas, Size size) {
    // collect months in range
    final months = <({int year, int month, List<DateTime> days, int rowMin, int rows})>[];
    var y = settings.start.year, m = settings.start.month;
    while (y < settings.end.year || (y == settings.end.year && m <= settings.end.month)) {
      final first = DateTime(y, m, 1);
      final lead = first.weekday - 1; // Monday-first
      final n = DateTime(y, m + 1, 0).day;
      final days = [
        for (var i = 1; i <= n; i++)
          if (!DateTime(y, m, i).isBefore(settings.start) && !DateTime(y, m, i).isAfter(settings.end)) DateTime(y, m, i)
      ];
      final rowsIdx = days.map((d) => (d.day - 1 + lead) ~/ 7);
      final rMin = rowsIdx.reduce(math.min), rMax = rowsIdx.reduce(math.max);
      months.add((year: y, month: m, days: days, rowMin: rMin, rows: rMax - rMin + 1));
      m++;
      if (m == 13) {
        m = 1;
        y++;
      }
    }

    final landscape = size.width >= size.height;
    final perRow = landscape ? math.min(4, months.length) : math.min(2, months.length);
    final groups = [for (var i = 0; i < months.length; i += perRow) months.sublist(i, math.min(i + perRow, months.length))];
    final rowsTotal = groups.fold<int>(0, (a, g) => a + g.map((x) => x.rows).reduce(math.max));

    // everything measured in units of pitch: label 1.3, gap between block rows 0.9, gap between blocks 1.8
    const labelU = 1.3, gapU = 0.9, colGapU = 1.8;
    final unitsH = rowsTotal + groups.length * labelU + (groups.length - 1) * gapU;
    final unitsW = perRow * 7 + (perRow - 1) * colGapU;
    final pitch = math.min(size.width * (landscape ? 0.80 : 0.84) / unitsW, size.height * (landscape ? 0.78 : 0.74) / unitsH);

    var top = (size.height - unitsH * pitch) / 2;
    final labelStyle = TextStyle(
      color: palette.label,
      fontSize: pitch * 0.42,
      fontWeight: FontWeight.w700,
      letterSpacing: pitch * 0.02,
    );

    for (final g in groups) {
      final h = g.map((x) => x.rows).reduce(math.max);
      final rowW = (g.length * 7 + (g.length - 1) * colGapU) * pitch;
      final left = (size.width - rowW) / 2 + pitch * 0.10;
      for (var i = 0; i < g.length; i++) {
        final mo = g[i];
        final x0 = left + i * (7 + colGapU) * pitch;
        final tp = TextPainter(
          text: TextSpan(text: _monthNames[mo.month - 1], style: labelStyle),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x0, top + labelU * pitch - tp.height - pitch * 0.25));
        final lead = DateTime(mo.year, mo.month, 1).weekday - 1;
        for (final d in mo.days) {
          final row = (d.day - 1 + lead) ~/ 7 - mo.rowMin;
          _cell(canvas, x0 + (d.weekday - 1) * pitch, top + labelU * pitch + row * pitch, pitch, d);
        }
      }
      top += (labelU + h + gapU) * pitch;
    }
  }

  @override
  bool shouldRepaint(HeatmapPainter old) =>
      old.revision != revision ||
      old.palette != palette ||
      old.layout != layout ||
      old.today != today ||
      old.settings.start != settings.start ||
      old.settings.end != settings.end;
}

/// Render the wallpaper to PNG bytes (used for desktop wallpapers and exports).
Future<Uint8List> renderWallpaperPng(HeatmapPainter painter, Size size) async {
  final recorder = ui.PictureRecorder();
  painter.paint(Canvas(recorder), size);
  final image = await recorder.endRecording().toImage(size.width.round(), size.height.round());
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}
