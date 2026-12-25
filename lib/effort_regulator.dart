import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/models.dart';
import 'motion.dart';

class EffortRegulator extends StatefulWidget {
  const EffortRegulator({
    super.key,
    required this.levels,
    required this.initialEffort,
    required this.allowOff,
    required this.onChanged,
  });

  final List<Effort> levels;
  final Effort? initialEffort;
  final bool allowOff;
  final ValueChanged<Effort?> onChanged;

  @override
  State<EffortRegulator> createState() => _EffortRegulatorState();
}

class _EffortRegulatorState extends State<EffortRegulator> {
  late Effort? _selected = widget.initialEffort;

  void _select(Effort? effort) {
    if (_selected == effort) return;
    setState(() => _selected = effort);
    HapticFeedback.selectionClick();
    widget.onChanged(effort);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    const steps = Effort.regulatorLevels;
    final active = _selected ?? Effort.off;
    final stop = steps.indexOf(active);
    final duration = fluxMotion(context, const Duration(milliseconds: 230));
    final fallback = widget.allowOff ? Effort.off : null;
    final fallbackLabel = widget.allowOff ? 'Off' : 'Model default';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ExcludeSemantics(
            child: SizedBox(
              width: 216,
              height: 112,
              child: Stack(
                alignment: Alignment.bottomCenter,
                children: [
                  Positioned.fill(
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(
                        end: stop < 0 ? 0 : stop / (steps.length - 1),
                      ),
                      duration: duration,
                      curve: Curves.easeOutCubic,
                      builder: (context, progress, _) => CustomPaint(
                        painter: _EffortDial(
                          progress: progress,
                          active: stop >= 0,
                          accent: colors.primary,
                          track: colors.surfaceContainerHighest,
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: AnimatedSwitcher(
                      duration: duration,
                      child: Text(
                        _selected?.label ?? fallbackLabel,
                        key: ValueKey(_selected),
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (widget.levels.length > 1)
            Semantics(
              label: 'Effort regulator',
              child: Slider(
                value: math.max(0, widget.levels.indexOf(active)).toDouble(),
                max: (widget.levels.length - 1).toDouble(),
                divisions: widget.levels.length - 1,
                semanticFormatterCallback: (value) =>
                    widget.levels[value.round()].label,
                onChanged: (value) => _select(widget.levels[value.round()]),
              ),
            ),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final effort in steps)
                Tooltip(
                  message: !widget.levels.contains(effort)
                      ? 'Unavailable for this model'
                      : effort == Effort.medium
                      ? 'Default effort'
                      : effort.label,
                  child: ChoiceChip(
                    label: Text(effort.label),
                    selected: _selected == effort,
                    onSelected: widget.levels.contains(effort)
                        ? (_) => _select(effort)
                        : null,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              ChoiceChip(
                label: Text(fallbackLabel),
                selected: _selected == fallback || _selected == null,
                onSelected: (_) => _select(fallback),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Done'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EffortDial extends CustomPainter {
  const _EffortDial({
    required this.progress,
    required this.active,
    required this.accent,
    required this.track,
  });

  final double progress;
  final bool active;
  final Color accent;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height - 10);
    final radius = math.min(size.width / 2, size.height) - 12;
    if (radius <= 0) return;
    final arc = Rect.fromCircle(center: center, radius: radius);
    final stroke = Paint()
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    const segment = math.pi / 5;
    const gap = 0.15;
    final dialAngle = segment / 2 + progress * (math.pi - segment);
    for (var i = 0; i < 5; i++) {
      final start = i * segment + gap / 2;
      final sweep = segment - gap;
      canvas.drawArc(arc, math.pi + start, sweep, false, stroke..color = track);
      final fill = (dialAngle - start).clamp(0.0, sweep).toDouble();
      if (active && fill > 0) {
        canvas.drawArc(
          arc,
          math.pi + start,
          fill,
          false,
          stroke..color = accent,
        );
      }
    }
    if (!active) return;
    final angle = math.pi + dialAngle;
    final marker = center + Offset(math.cos(angle), math.sin(angle)) * radius;
    canvas.drawCircle(
      marker,
      11,
      Paint()..color = accent.withValues(alpha: .20),
    );
    canvas.drawCircle(marker, 5, Paint()..color = accent);
  }

  @override
  bool shouldRepaint(covariant _EffortDial old) =>
      old.progress != progress ||
      old.active != active ||
      old.accent != accent ||
      old.track != track;
}
