import 'dart:ui' show Color;

import '../models.dart';
import 'palette.dart';

/// 0 = nothing done, 1..4 = share of the day's tasks completed.
int level(Progress p) {
  if (p.total == 0 || p.done == 0) return 0;
  final r = p.done / p.total;
  if (r <= 0.25) return 1;
  if (r <= 0.50) return 2;
  if (r <= 0.80) return 3;
  return 4;
}

Color dayColor(DateTime d, DateTime today, Settings s, Palette pal, Progress Function(DateTime) progressOf) {
  if (d.isBefore(s.start) || d.isAfter(s.end)) return pal.filler;
  final l = level(progressOf(d));
  if (l > 0) return pal.shades[l - 1];
  return d.isBefore(today) ? pal.missed : pal.future;
}

class Stats {
  const Stats({
    required this.totalDays,
    required this.dayNumber,
    required this.daysLeft,
    required this.productiveDays,
    required this.currentStreak,
    required this.bestStreak,
    required this.averageCompletion,
  });

  final int totalDays;
  final int dayNumber; // 0 before the goal starts
  final int daysLeft;
  final int productiveDays;
  final int currentStreak;
  final int bestStreak;
  final double averageCompletion; // 0..1 over days that had tasks, up to today
}

Stats computeStats(Settings s, DateTime today, Progress Function(DateTime) progressOf) {
  today = dateOnly(today);
  final total = daysBetween(s.start, s.end) + 1;
  final dayNo = (daysBetween(s.start, today) + 1).clamp(0, total);
  final left = daysBetween(today, s.end).clamp(0, total);

  var productive = 0, best = 0, run = 0, planned = 0;
  var sum = 0.0;
  final last = today.isBefore(s.end) ? today : s.end;
  for (var d = s.start; !d.isAfter(last); d = addDays(d, 1)) {
    final p = progressOf(d);
    if (p.total > 0) {
      planned++;
      sum += p.done / p.total;
    }
    if (level(p) > 0) {
      productive++;
      run++;
      if (run > best) best = run;
    } else if (d != today) {
      run = 0; // an unfinished today doesn't break the streak yet
    }
  }

  // current streak: back from today, or from yesterday if today isn't productive yet
  var cur = 0;
  var d = level(progressOf(today)) > 0 ? today : addDays(today, -1);
  while (!d.isBefore(s.start) && !d.isAfter(s.end) && level(progressOf(d)) > 0) {
    cur++;
    d = addDays(d, -1);
  }

  return Stats(
    totalDays: total,
    dayNumber: dayNo,
    daysLeft: left,
    productiveDays: productive,
    currentStreak: cur,
    bestStreak: best,
    averageCompletion: planned == 0 ? 0 : sum / planned,
  );
}
