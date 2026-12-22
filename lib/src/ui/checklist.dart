import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../models.dart';

/// Note text where a line starting with "☐ " or "☑ " is a tick-box item.
///
/// Items are plain characters in the note, so sync, the widgets and older app versions all keep
/// working. The two marker characters are hidden while editing; the page draws a box in the margin.
class ChecklistController extends TextEditingController {
  ChecklistController({super.text});

  static int _lineStart(String t, int offset) => offset <= 0 ? 0 : t.lastIndexOf('\n', offset - 1) + 1;

  /// Start offset and state of every tick-box line.
  static List<(int, bool)> itemsOf(String t) => [
        for (final m in checkItem.allMatches(t)) (m.start, m[0] == checkDone),
      ];

  static bool _isItem(String t, int at) => t.startsWith(checkOpen, at) || t.startsWith(checkDone, at);

  void toggleAt(int lineStart) {
    final now = text.startsWith(checkDone, lineStart) ? checkOpen : checkDone;
    value = value.copyWith(text: text.replaceRange(lineStart, lineStart + 2, now), composing: TextRange.empty);
  }

  /// Turns the lines touched by the cursor into tick-box items, or back into plain text.
  void toggleList() {
    final sel = selection.isValid ? selection : TextSelection.collapsed(offset: text.length);
    final from = _lineStart(text, sel.start);
    var to = text.indexOf('\n', sel.end);
    if (to < 0) to = text.length;
    final lines = text.substring(from, to).split('\n');
    final all = lines.every((l) => _isItem(l, 0));
    final out = lines.map((l) => all ? l.substring(2) : (_isItem(l, 0) ? l : '$checkOpen$l')).join('\n');
    value = TextEditingValue(
      text: text.replaceRange(from, to, out),
      selection: TextSelection.collapsed(offset: (sel.end + out.length - (to - from)).clamp(from, from + out.length)),
    );
  }

  /// Keeps the cursor out of the hidden marker characters.
  @override
  set value(TextEditingValue v) {
    final sel = v.selection;
    if (sel.isValid && sel.isCollapsed) {
      final start = _lineStart(v.text, sel.start);
      if (sel.start < start + 2 && _isItem(v.text, start)) {
        final steppedLeft = v.text == text && selection.isCollapsed && selection.start == start + 2 && sel.start == start + 1;
        v = v.copyWith(selection: TextSelection.collapsed(offset: steppedLeft && start > 0 ? start - 1 : start + 2));
      }
    }
    super.value = v;
  }

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    final scheme = Theme.of(context).colorScheme;
    const hidden = TextStyle(fontSize: .1, letterSpacing: 0, color: Colors.transparent);
    final done = TextStyle(color: scheme.onSurfaceVariant, decoration: TextDecoration.lineThrough, decorationColor: scheme.primary);
    final spans = <TextSpan>[];
    var at = 0;
    for (final (start, checked) in itemsOf(text)) {
      if (start > at) spans.add(TextSpan(text: text.substring(at, start)));
      var end = text.indexOf('\n', start);
      if (end < 0) end = text.length;
      spans
        ..add(TextSpan(text: text.substring(start, start + 2), style: hidden))
        ..add(TextSpan(text: text.substring(start + 2, end), style: checked ? done : null));
      at = end;
    }
    if (at < text.length) spans.add(TextSpan(text: text.substring(at)));
    return TextSpan(style: style, children: spans);
  }
}

/// Enter continues a list (or ends it on an empty item); backspace at the start of an item removes its box.
class ChecklistFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final sel = newValue.selection;
    if (!sel.isValid || !sel.isCollapsed) return newValue;
    final t = newValue.text;
    final caret = sel.start;

    TextEditingValue result(String text, int offset) =>
        TextEditingValue(text: text, selection: TextSelection.collapsed(offset: offset));

    if (t.length == oldValue.text.length + 1 && caret > 0 && t[caret - 1] == '\n') {
      final start = ChecklistController._lineStart(t, caret - 1);
      if (!ChecklistController._isItem(t, start)) return newValue;
      final emptyItem = caret - 1 == start + 2 && (caret == t.length || t[caret] == '\n');
      return emptyItem
          ? result(t.replaceRange(start, caret, ''), start)
          : result(t.replaceRange(caret, caret, checkOpen), caret + 2);
    }
    if (t.length == oldValue.text.length - 1) {
      final start = ChecklistController._lineStart(t, caret);
      if (caret == start + 1 &&
          oldValue.selection.isCollapsed &&
          oldValue.selection.start == start + 2 &&
          ChecklistController._isItem(oldValue.text, start)) {
        return result(t.replaceRange(start, start + 1, ''), start);
      }
    }
    return newValue;
  }
}

const _line = 32.0;

/// The writing area of a note: ruled lines that scroll with the text, and tick boxes in the margin.
class RuledTextField extends StatefulWidget {
  const RuledTextField({
    super.key,
    required this.controller,
    required this.onChanged,
    required this.gutter,
    required this.textStart,
    this.hint,
  });

  final ChecklistController controller;
  final VoidCallback onChanged;
  final double gutter, textStart;
  final String? hint;

  @override
  State<RuledTextField> createState() => _RuledTextFieldState();
}

class _RuledTextFieldState extends State<RuledTextField> {
  final _field = GlobalKey();
  final _paper = GlobalKey();
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Where the line holding text offset [i] sits on the paper, once laid out.
  Rect? _rectAt(int i) {
    final field = _field.currentState as TextSelectionGestureDetectorBuilderDelegate?;
    final edit = field?.editableTextKey.currentState?.renderEditable;
    final paper = _paper.currentContext?.findRenderObject() as RenderBox?;
    if (edit == null || paper == null || !edit.hasSize) return null;
    final r = edit.getLocalRectForCaret(TextPosition(offset: i));
    final top = edit.localToGlobal(Offset(0, r.center.dy - _line / 2), ancestor: paper).dy;
    return Rect.fromLTWH(0, top, widget.gutter, _line);
  }

  List<(Rect, int, bool)> _boxes() => [
        for (final (start, checked) in ChecklistController.itemsOf(widget.controller.text))
          if (_rectAt(start + 2) case final r?) (r, start, checked),
      ];

  void _toggle(int start) {
    HapticFeedback.selectionClick();
    widget.controller.toggleAt(start);
    widget.onChanged();
  }

  void _tapMargin(TapUpDetails d) {
    for (final (rect, start, _) in _boxes()) {
      if (rect.contains(d.localPosition)) return _toggle(start);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final style = t.textTheme.bodyLarge!.copyWith(fontSize: 17, height: _line / 17, leadingDistribution: TextLeadingDistribution.even);
    return ListenableBuilder(
      listenable: Listenable.merge([widget.controller, _scroll]),
      builder: (context, field) => CustomPaint(key: _paper, painter: _Paper(this, t.colorScheme), child: field),
      child: Stack(fit: StackFit.expand, children: [
        Padding(
          padding: EdgeInsets.only(left: widget.textStart, right: 20),
          child: TextField(
            key: _field,
            controller: widget.controller,
            scrollController: _scroll,
            maxLines: null,
            expands: true,
            inputFormatters: [ChecklistFormatter()],
            textAlignVertical: TextAlignVertical.top,
            textCapitalization: TextCapitalization.sentences,
            keyboardType: TextInputType.multiline,
            style: style,
            strutStyle: const StrutStyle(fontSize: 17, height: _line / 17, forceStrutHeight: true),
            cursorHeight: 22,
            decoration: InputDecoration(
              hintText: widget.hint,
              hintStyle: style.copyWith(color: t.colorScheme.onSurfaceVariant),
              border: InputBorder.none,
              isCollapsed: true,
            ),
            onChanged: (_) => widget.onChanged(),
          ),
        ),
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: widget.gutter,
          child: GestureDetector(behavior: HitTestBehavior.opaque, excludeFromSemantics: true, onTapUp: _tapMargin),
        ),
      ]),
    );
  }
}

class _Paper extends CustomPainter {
  _Paper(this.state, this.scheme);

  final _RuledTextFieldState state;
  final ColorScheme scheme;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final first = state._rectAt(0)?.bottom ?? _line;
    final rule = Paint()..color = scheme.outlineVariant;
    for (var y = first % _line; y < size.height; y += _line) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), rule);
    }
    for (final (rect, _, checked) in state._boxes()) {
      final box = RRect.fromRectAndRadius(Rect.fromCenter(center: rect.center, width: 18, height: 18), const Radius.circular(5));
      final stroke = Paint()..style = PaintingStyle.stroke;
      if (!checked) {
        canvas.drawRRect(
            box.deflate(.8),
            stroke
              ..strokeWidth = 1.6
              ..color = scheme.primary);
        continue;
      }
      canvas.drawRRect(box, Paint()..color = scheme.primary);
      final c = rect.center;
      canvas.drawPath(
        Path()
          ..moveTo(c.dx - 4.5, c.dy + .2)
          ..lineTo(c.dx - 1.2, c.dy + 3.5)
          ..lineTo(c.dx + 4.8, c.dy - 3.5),
        stroke
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = scheme.onPrimary,
      );
    }
  }

  @override
  bool shouldRepaint(_Paper old) => true; // rebuilt only when the text, scroll or colours change

  @override
  SemanticsBuilderCallback get semanticsBuilder => (size) => [
        for (final (rect, start, checked) in state._boxes())
          CustomPainterSemantics(
            rect: rect,
            properties: SemanticsProperties(
              checked: checked,
              label: state.widget.controller.text.substring(start + 2).split('\n').first,
              textDirection: TextDirection.ltr,
              onTap: () => state._toggle(start),
            ),
          ),
      ];

  @override
  bool shouldRebuildSemantics(_Paper old) => true;
}
