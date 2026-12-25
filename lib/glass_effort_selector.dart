import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

class GlassEffortSelector extends StatefulWidget {
  const GlassEffortSelector({
    super.key,
    required this.options,
    required this.selectedIndex,
    required this.onChanged,
  });

  final List<String> options;
  final int selectedIndex;
  final ValueChanged<int> onChanged;

  @override
  State<GlassEffortSelector> createState() => _GlassEffortSelectorState();
}

class _GlassEffortSelectorState extends State<GlassEffortSelector>
    with TickerProviderStateMixin {
  static const _padding = 5.0;
  late final _left = AnimationController.unbounded(
    vsync: this,
    value: widget.selectedIndex.toDouble(),
  );
  late final _right = AnimationController.unbounded(
    vsync: this,
    value: widget.selectedIndex + 1.0,
  );
  late final _edges = Listenable.merge([_left, _right]);
  double _dragPosition = 0;

  @override
  void didUpdateWidget(covariant GlassEffortSelector oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedIndex != widget.selectedIndex) {
      _moveTo(widget.selectedIndex);
    }
  }

  @override
  void dispose() {
    _left.dispose();
    _right.dispose();
    super.dispose();
  }

  void _moveTo(int index) {
    final target = index.toDouble();
    if (MediaQuery.disableAnimationsOf(context)) {
      _left.value = target;
      _right.value = target + 1;
      return;
    }
    final forward = target >= _left.value;
    // The leading edge moves first and the trailing edge catches up.
    _spring(_left, target, leading: !forward);
    _spring(_right, target + 1, leading: forward);
  }

  void _spring(AnimationController edge, double end, {required bool leading}) {
    edge.animateWith(
      SpringSimulation(
        SpringDescription.withDampingRatio(
          mass: 1,
          stiffness: leading ? 420 : 190,
          ratio: leading ? .65 : .82,
        ),
        edge.value,
        end,
        0,
      ),
    );
  }

  void _select(int index) {
    if (index != widget.selectedIndex) {
      HapticFeedback.selectionClick();
      widget.onChanged(index);
    }
    _moveTo(index);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final last = widget.options.length - 1;
    final radius = BorderRadius.circular(26);
    return Material(
      color: colors.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: colors.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        height: 52,
        child: Padding(
          padding: const EdgeInsets.all(_padding),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final segment = constraints.maxWidth / widget.options.length;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragStart: (_) {
                  _left.stop();
                  _right.stop();
                  _dragPosition = _left.value.clamp(0.0, last.toDouble());
                },
                onHorizontalDragUpdate: (details) {
                  _dragPosition = (_dragPosition + details.delta.dx / segment)
                      .clamp(0.0, last.toDouble());
                  _left.value = _dragPosition;
                  _right.value = _dragPosition + 1;
                },
                onHorizontalDragEnd: (details) {
                  final velocity = (details.primaryVelocity ?? 0) / segment;
                  _select(
                    (_dragPosition + velocity * .06).round().clamp(0, last),
                  );
                },
                onHorizontalDragCancel: () => _moveTo(widget.selectedIndex),
                child: AnimatedBuilder(
                  animation: _edges,
                  builder: (context, _) {
                    final left =
                        _left.value.clamp(0.0, last.toDouble()) * segment;
                    final right = _right.value.clamp(1.0, last + 1.0) * segment;
                    final width = (right - left).clamp(
                      segment * .60,
                      segment * 3,
                    );
                    final squash = ((width / segment - 1) * 3).clamp(0.0, 4.0);
                    final lens = Rect.fromLTWH(
                      left,
                      squash,
                      width,
                      constraints.maxHeight - squash * 2,
                    );
                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        if (widget.selectedIndex >= 0)
                          Positioned.fromRect(
                            rect: lens,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: radius,
                                border: Border.all(
                                  color: colors.primary.withValues(alpha: .65),
                                ),
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Color.alphaBlend(
                                      Colors.white24,
                                      colors.primary,
                                    ),
                                    colors.primary,
                                  ],
                                ),
                              ),
                            ),
                          ),
                        Row(
                          children: [
                            for (var i = 0; i <= last; i++)
                              Expanded(
                                child: Semantics(
                                  selected: widget.selectedIndex == i,
                                  child: InkWell(
                                    borderRadius: radius,
                                    onTap: () => _select(i),
                                    child: Center(
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 3,
                                        ),
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Text(
                                            widget.options[i],
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w700,
                                              color:
                                                  widget.selectedIndex >= 0 &&
                                                      lens.contains(
                                                        Offset(
                                                          (i + .5) * segment,
                                                          lens.center.dy,
                                                        ),
                                                      )
                                                  ? colors.onPrimary
                                                  : colors.onSurfaceVariant,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
