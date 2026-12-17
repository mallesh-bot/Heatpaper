import 'package:flutter/painting.dart';

/// Wallpaper colours. shades[0..3] = 1-25%, 26-50%, 51-80%, 81-100% of the day's tasks done.
class Palette {
  const Palette({
    required this.id,
    required this.name,
    required this.background,
    required this.future,
    required this.missed,
    required this.filler,
    required this.label,
    required this.ring,
    required this.shades,
  });

  final String id;
  final String name;
  final Color background;
  final Color future; // day still ahead
  final Color missed; // day over, nothing done
  final Color filler; // outside the goal range, keeps the grid rectangular
  final Color label;
  final Color ring; // today
  final List<Color> shades;

  Color get accent => shades[2];
}

const palettes = <Palette>[
  Palette(
    id: 'arctic',
    name: 'Arctic Blue',
    background: Color(0xFF334155),
    future: Color(0xFF64748B),
    missed: Color(0xFF000000),
    filler: Color(0xFF3A4960),
    label: Color(0xFFCBD5E1),
    ring: Color(0xFFFFFFFF),
    shades: [Color(0xFF172554), Color(0xFF1D4ED8), Color(0xFF3B82F6), Color(0xFF93C5FD)],
  ),
  Palette(
    id: 'green',
    name: 'Classic Green',
    background: Color(0xFF0D1117),
    future: Color(0xFF30363D),
    missed: Color(0xFF000000),
    filler: Color(0xFF161B22),
    label: Color(0xFF8B949E),
    ring: Color(0xFFFFA657),
    shades: [Color(0xFF0E4429), Color(0xFF006D32), Color(0xFF26A641), Color(0xFF39D353)],
  ),
  Palette(
    id: 'violet',
    name: 'Violet',
    background: Color(0xFF1E1B2E),
    future: Color(0xFF4A4560),
    missed: Color(0xFF000000),
    filler: Color(0xFF26223A),
    label: Color(0xFFB8B2D1),
    ring: Color(0xFFFFFFFF),
    shades: [Color(0xFF3B2A6B), Color(0xFF6D4BD1), Color(0xFF9B7BFF), Color(0xFFD4C2FF)],
  ),
  Palette(
    id: 'sunset',
    name: 'Sunset',
    background: Color(0xFF2A1F1D),
    future: Color(0xFF5A4A45),
    missed: Color(0xFF000000),
    filler: Color(0xFF332623),
    label: Color(0xFFE7CFC6),
    ring: Color(0xFFFFFFFF),
    shades: [Color(0xFF7C2D12), Color(0xFFC2410C), Color(0xFFF97316), Color(0xFFFDBA74)],
  ),
  Palette(
    id: 'mono',
    name: 'Mono',
    background: Color(0xFF18181B),
    future: Color(0xFF3F3F46),
    missed: Color(0xFF000000),
    filler: Color(0xFF202024),
    label: Color(0xFFA1A1AA),
    ring: Color(0xFFFACC15),
    shades: [Color(0xFF52525B), Color(0xFF8A8A93), Color(0xFFC4C4CC), Color(0xFFFAFAFA)],
  ),
];

Palette paletteById(String id) => palettes.firstWhere((p) => p.id == id, orElse: () => palettes.first);

/// A palette built from one colour the user picked: dark-to-light shades of its hue.
Palette customPalette(Color c) {
  final h = HSLColor.fromColor(c);
  Color tone(double sat, double light) => HSLColor.fromAHSL(1, h.hue, (h.saturation * sat).clamp(0, 1), light).toColor();
  return Palette(
    id: 'custom',
    name: 'Custom',
    background: tone(.25, .14),
    future: tone(.15, .30),
    missed: const Color(0xFF000000),
    filler: tone(.2, .17),
    label: tone(.15, .80),
    ring: const Color(0xFFFFFFFF),
    shades: [tone(1, .20), tone(1, .34), tone(1, .50), tone(1, .70)],
  );
}
