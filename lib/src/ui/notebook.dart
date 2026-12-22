import 'dart:math';

import 'package:flutter/material.dart';

import '../heatmap/palette.dart';

/// The notebook look: ruled paper with a margin line, inked in the chosen heatmap palette.
///
/// Where the pieces live in the ColorScheme: surface = paper, onSurface = ink,
/// primary = pen, outlineVariant = ruled lines, tertiary = the margin line.

/// Width left of the margin line. Checkboxes, icons and page tabs sit here.
const gutter = 52.0;

/// Where text starts, just right of the margin line.
const textStart = gutter + 14;

/// Height of one ruled row.
const rowHeight = 52.0;

const _serif = 'Georgia';
const _serifFallback = ['Noto Serif', 'serif'];

double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (max(x, y) + .05) / (min(x, y) + .05);
}

/// [c] moved darker or lighter, keeping its hue, until it can be read on [paper].
Color inkOn(Color paper, Color c) {
  final step = paper.computeLuminance() > .4 ? -.02 : .02;
  var h = HSLColor.fromColor(c);
  while (contrast(paper, h.toColor()) < 4.5 && h.lightness > 0 && h.lightness < 1) {
    h = h.withLightness((h.lightness + step).clamp(0, 1));
  }
  return h.toColor();
}

/// Solid colour behind white text: the header of the Home Screen widgets.
Color blockColor(Palette p) => inkOn(Colors.white, p.shades[1]);

ThemeData notebookTheme(Palette p, Brightness b) {
  final dark = b == Brightness.dark;
  final base = HSLColor.fromColor(p.accent);
  final s = min(base.saturation, .7);
  Color tone(double sat, double light) => HSLColor.fromAHSL(1, base.hue, s * sat, light).toColor();

  final paper = dark ? tone(.35, .09) : tone(.5, .985);
  final ink = dark ? tone(.2, .93) : tone(.6, .14);
  final faded = inkOn(paper, dark ? tone(.2, .70) : tone(.3, .36));
  final rule = dark ? tone(.3, .21) : tone(.5, .87);
  final tint = dark ? tone(.45, .19) : tone(.8, .92);
  final pen = inkOn(paper, dark ? p.shades[2] : p.shades[1]);

  final scheme = ColorScheme.fromSeed(seedColor: p.accent, brightness: b).copyWith(
    primary: pen,
    onPrimary: contrast(pen, Colors.white) >= 4.5 ? Colors.white : Colors.black,
    primaryContainer: tint,
    onPrimaryContainer: ink,
    secondaryContainer: tint,
    onSecondaryContainer: ink,
    tertiary: p.accent.withValues(alpha: dark ? .55 : .7),
    surface: paper,
    onSurface: ink,
    onSurfaceVariant: faded,
    outline: dark ? tone(.2, .5) : tone(.25, .55),
    outlineVariant: rule,
    surfaceContainerLowest: paper,
    surfaceContainerLow: dark ? tone(.35, .12) : tone(.5, .965),
    surfaceContainer: dark ? tone(.35, .13) : tone(.5, .96),
    surfaceContainerHigh: dark ? tone(.35, .15) : tone(.5, .955),
    surfaceContainerHighest: dark ? tone(.35, .19) : tone(.5, .92),
    surfaceTint: Colors.transparent,
  );

  final t = ThemeData(useMaterial3: true, colorScheme: scheme, visualDensity: VisualDensity.standard);
  TextStyle serif(TextStyle? style, double size) => style!.copyWith(
      fontFamily: _serif, fontFamilyFallback: _serifFallback, fontSize: size, height: 1.2, letterSpacing: -.3, color: ink);
  final text = t.textTheme.copyWith(
    displaySmall: serif(t.textTheme.displaySmall, 34),
    headlineMedium: serif(t.textTheme.headlineMedium, 30),
    headlineSmall: serif(t.textTheme.headlineSmall, 26),
    titleLarge: serif(t.textTheme.titleLarge, 21),
    bodyLarge: t.textTheme.bodyLarge!.copyWith(fontSize: 16, letterSpacing: 0),
  );
  final control = RoundedRectangleBorder(borderRadius: BorderRadius.circular(10));
  return t.copyWith(
    textTheme: text,
    scaffoldBackgroundColor: paper,
    dividerTheme: DividerThemeData(color: rule, space: 1, thickness: 1),
    appBarTheme: AppBarTheme(backgroundColor: paper, scrolledUnderElevation: 0, titleTextStyle: text.titleLarge),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: paper,
      indicatorColor: tint,
      indicatorShape: control,
      height: 68,
    ),
    navigationRailTheme: NavigationRailThemeData(backgroundColor: paper, indicatorColor: tint, indicatorShape: control),
    checkboxTheme: CheckboxThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
      side: BorderSide(color: pen, width: 1.6),
    ),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(shape: control)),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(shape: control)),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(shape: control)),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(shape: control, side: BorderSide(color: rule), selectedBackgroundColor: tint),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: pen,
      foregroundColor: scheme.onPrimary,
      elevation: 0,
      highlightElevation: 0,
      focusElevation: 0,
      hoverElevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: paper,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      titleTextStyle: text.titleLarge,
    ),
  );
}

/// A page of the notebook: content in a centred column with the margin line running top to bottom.
class NotebookPage extends StatelessWidget {
  const NotebookPage({super.key, required this.child, this.maxWidth = 640});

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _MarginLine(Theme.of(context).colorScheme.tertiary, maxWidth),
        child: SafeArea(
          child: Center(child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth), child: child)),
        ),
      );
}

class _MarginLine extends CustomPainter {
  _MarginLine(this.color, this.maxWidth);

  final Color color;
  final double maxWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final x = max(0.0, (size.width - maxWidth) / 2) + gutter;
    canvas.drawLine(Offset(x, 0), Offset(x, size.height), Paint()..color = color..strokeWidth = 1.2);
  }

  @override
  bool shouldRepaint(_MarginLine old) => old.color != color || old.maxWidth != maxWidth;
}

/// Page heading, right of the margin line.
class PageTitle extends StatelessWidget {
  const PageTitle(this.title, {super.key, this.subtitle, this.actions = const []});

  final String title;
  final String? subtitle;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(textStart, 20, 8, 12),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(title, style: t.textTheme.displaySmall)),
            if (subtitle != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(subtitle!, style: TextStyle(color: t.colorScheme.onSurfaceVariant)),
              ),
          ]),
        ),
        ...actions,
      ]),
    );
  }
}

/// One ruled line of the page: something small in the margin, text to its right.
class RuledRow extends StatelessWidget {
  const RuledRow({super.key, this.margin, required this.child, this.onTap, this.onLongPress});

  final Widget? margin;
  final Widget child;
  final VoidCallback? onTap, onLongPress;

  @override
  Widget build(BuildContext context) => Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Container(
            constraints: const BoxConstraints(minHeight: rowHeight),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Theme.of(context).colorScheme.outlineVariant))),
            child: Row(children: [
              SizedBox(width: gutter, child: Center(child: margin)),
              const SizedBox(width: textStart - gutter),
              Expanded(child: child),
            ]),
          ),
        ),
      );
}

/// Empty ruled lines filling the rest of a page.
class BlankLines extends StatelessWidget {
  const BlankLines({super.key, required this.height});

  final double height;

  @override
  Widget build(BuildContext context) => CustomPaint(
        painter: _Rules(Theme.of(context).colorScheme.outlineVariant),
        size: Size(double.infinity, max(0, height)),
      );
}

class _Rules extends CustomPainter {
  _Rules(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    for (var y = rowHeight - .5; y < size.height; y += rowHeight) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
    }
  }

  @override
  bool shouldRepaint(_Rules old) => old.color != color;
}

/// Note colours 1-5, spread evenly around the wheel from the palette's own hue so they suit it.
const noteColors = 5;
Color noteColor(Palette p, int i) {
  final h = HSLColor.fromColor(p.accent);
  return HSLColor.fromAHSL(1, (h.hue + (i - 1) * 360 / noteColors) % 360, h.saturation.clamp(.35, .58), .54).toColor();
}
