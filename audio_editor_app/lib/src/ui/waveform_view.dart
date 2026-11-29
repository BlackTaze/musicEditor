import 'dart:math' as math;

import 'package:audio_editor/audio_editor.dart';
import 'package:material_ui/material_ui.dart';

import 'common.dart';

/// Волна трека с фрагментами. Проведите пальцем — выделится диапазон;
/// нажмите на фрагмент — он выберется (или выбор снимется).
class WaveformView extends StatefulWidget {
  const WaveformView({
    super.key,
    required this.waveform,
    required this.fragments,
    required this.pendingRange,
    required this.pendingIsValid,
    required this.onRangeSelected,
    required this.onFragmentTap,
    required this.onEmptyTap,
    this.height = 168,
  });

  final Waveform waveform;
  final List<AudioFragment> fragments;
  final TimeRange? pendingRange;
  final bool pendingIsValid;
  final ValueChanged<TimeRange> onRangeSelected;
  final ValueChanged<AudioFragment> onFragmentTap;
  final VoidCallback onEmptyTap;
  final double height;

  @override
  State<WaveformView> createState() => _WaveformViewState();
}

class _WaveformViewState extends State<WaveformView> {
  double? _dragStart;

  Duration _timeAt(double x, double width) {
    final fraction = (x / width).clamp(0.0, 1.0);
    final ms = (widget.waveform.duration.inMicroseconds * fraction / 1000).round();
    return Duration(milliseconds: ms);
  }

  void _emitRange(double a, double b, double width) {
    final start = _timeAt(math.min(a, b), width);
    final end = _timeAt(math.max(a, b), width);
    if (end - start >= const Duration(milliseconds: 10)) {
      widget.onRangeSelected(TimeRange(start, end));
    }
  }

  AudioFragment? _fragmentAt(double x, double width) {
    final time = _timeAt(x, width);
    for (final fragment in widget.fragments) {
      if (fragment.range.contains(time)) return fragment;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final duration = widget.waveform.duration;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            return Semantics(
              label: 'Волна трека. Проведите пальцем, чтобы выделить фрагмент',
              child: GestureDetector(
                key: const Key('waveform'),
                behavior: HitTestBehavior.opaque,
                onHorizontalDragStart: (d) => _dragStart = d.localPosition.dx,
                onHorizontalDragUpdate: (d) {
                  final start = _dragStart;
                  if (start != null) _emitRange(start, d.localPosition.dx, width);
                },
                onHorizontalDragEnd: (_) => _dragStart = null,
                onTapUp: (d) {
                  final fragment = _fragmentAt(d.localPosition.dx, width);
                  fragment == null ? widget.onEmptyTap() : widget.onFragmentTap(fragment);
                },
                child: CustomPaint(
                  size: Size(width, widget.height),
                  painter: _WaveformPainter(
                    waveform: widget.waveform,
                    fragments: widget.fragments,
                    pending: widget.pendingRange,
                    pendingIsValid: widget.pendingIsValid,
                    scheme: scheme,
                    labelStyle: Theme.of(context).textTheme.labelSmall!,
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 4),
        DefaultTextStyle(
          style: Theme.of(context).textTheme.labelSmall!.copyWith(color: scheme.onSurfaceVariant),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('0:00'),
              Text(formatShort(duration ~/ 4)),
              Text(formatShort(duration ~/ 2)),
              Text(formatShort(duration * 3 ~/ 4)),
              Text(formatShort(duration)),
            ],
          ),
        ),
      ],
    );
  }
}

class _WaveformPainter extends CustomPainter {
  _WaveformPainter({
    required this.waveform,
    required this.fragments,
    required this.pending,
    required this.pendingIsValid,
    required this.scheme,
    required this.labelStyle,
  });

  final Waveform waveform;
  final List<AudioFragment> fragments;
  final TimeRange? pending;
  final bool pendingIsValid;
  final ColorScheme scheme;
  final TextStyle labelStyle;

  double _x(Duration t, Size size) => size.width * t.inMicroseconds / waveform.duration.inMicroseconds;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(12));
    canvas.drawRRect(bounds, Paint()..color = scheme.surfaceContainerHighest);
    canvas.save();
    canvas.clipRRect(bounds);

    // Фрагменты.
    for (final fragment in fragments) {
      final rect = Rect.fromLTRB(_x(fragment.range.start, size), 0, _x(fragment.range.end, size), size.height);
      final color = fragment.isSelected ? scheme.primary : scheme.tertiary;
      canvas.drawRect(rect, Paint()..color = color.withValues(alpha: fragment.isSelected ? 0.22 : 0.12));
      if (fragment.isSelected) {
        canvas.drawRect(
          rect.deflate(1),
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      }
      final label = TextPainter(
        text: TextSpan(
          text: fragment.id,
          style: labelStyle.copyWith(color: color, fontWeight: FontWeight.w700),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      if (rect.width > label.width + 6) label.paint(canvas, Offset(rect.left + 4, 4));
    }

    // Волна: по столбцу на пиксель, минимум/максимум соответствующих интервалов.
    final mid = size.height / 2;
    // Тихие записи растягиваются по высоте (усиление не больше ×20, чтобы не раздувать тишину).
    final amplitude = mid * 0.9 / math.max(waveform.peak, 0.05);
    final columns = size.width.floor();
    final normal = Paint()
      ..color = scheme.onSurfaceVariant.withValues(alpha: 0.75)
      ..strokeWidth = 1;
    final highlighted = Paint()
      ..color = scheme.primary
      ..strokeWidth = 1;
    final selected = [
      for (final f in fragments)
        if (f.isSelected) f.range,
    ];
    for (var px = 0; px < columns; px++) {
      final from = px * waveform.length ~/ columns;
      final to = math.max(from + 1, (px + 1) * waveform.length ~/ columns);
      var lo = 0.0, hi = 0.0;
      for (var i = from; i < to && i < waveform.length; i++) {
        lo = math.min(lo, waveform.min[i]);
        hi = math.max(hi, waveform.max[i]);
      }
      final time = Duration(microseconds: waveform.duration.inMicroseconds * (px + 0.5) ~/ columns);
      final inSelection = selected.any((r) => r.contains(time));
      final x = px + 0.5;
      canvas.drawLine(
        Offset(x, mid - hi * amplitude - 0.5),
        Offset(x, mid - lo * amplitude + 0.5),
        inSelection ? highlighted : normal,
      );
    }

    // Выделение пальцем.
    final range = pending;
    if (range != null) {
      final color = pendingIsValid ? scheme.secondary : scheme.error;
      final rect = Rect.fromLTRB(_x(range.start, size), 0, _x(range.end, size), size.height);
      canvas.drawRect(rect, Paint()..color = color.withValues(alpha: 0.25));
      final edge = Paint()
        ..color = color
        ..strokeWidth = 2;
      canvas.drawLine(rect.topLeft, rect.bottomLeft, edge);
      canvas.drawLine(rect.topRight, rect.bottomRight, edge);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_WaveformPainter old) =>
      old.waveform != waveform ||
      old.fragments != fragments ||
      old.pending != pending ||
      old.pendingIsValid != pendingIsValid ||
      old.scheme != scheme;
}
