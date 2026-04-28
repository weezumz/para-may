import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'para_colors.dart';

final ValueNotifier<int> guidedTourRequestNotifier = ValueNotifier<int>(0);

class GuidedTourTargets {
  GuidedTourTargets._();

  static const bottomNav = ValueKey<String>('tourBottomNav');
  static const tripPlanner = ValueKey<String>('tourTripPlanner');
  static const mapTools = ValueKey<String>('tourMapTools');
  static const routesSearch = ValueKey<String>('tourRoutesSearch');
  static const routesFilters = ValueKey<String>('tourRoutesFilters');
  static const profileTutorial = ValueKey<String>('tourProfileTutorial');
}

class GuidedTourStep {
  final String title;
  final String content;
  final Key? targetKey;
  final int tabIndex;
  final String actionLabel;

  const GuidedTourStep({
    required this.title,
    required this.content,
    this.targetKey,
    required this.tabIndex,
    required this.actionLabel,
  });
}

List<GuidedTourStep> buildParaGuidedTourSteps() {
  return [
    const GuidedTourStep(
      title: 'Welcome to Para',
      content:
          'Take a quick tour of the main tools for planning a commute, browsing PUV routes, and finding support.',
      tabIndex: 0,
      actionLabel: 'Start Tour',
    ),
    GuidedTourStep(
      title: 'Move Between Tabs',
      content:
          'Use the bottom navigation to switch between commute planning, route browsing, and your profile.',
      targetKey: GuidedTourTargets.bottomNav,
      tabIndex: 0,
      actionLabel: 'Next',
    ),
    GuidedTourStep(
      title: 'Plan Your Trip',
      content:
          'Tap the origin and destination fields to choose where you are and where you are going. Para searches for matching commute options after both places are set.',
      targetKey: GuidedTourTargets.tripPlanner,
      tabIndex: 0,
      actionLabel: 'Got it',
    ),
    GuidedTourStep(
      title: 'Use Map Tools',
      content:
          'The quick buttons on the map let you share your live location and toggle traffic when route results are available.',
      targetKey: GuidedTourTargets.mapTools,
      tabIndex: 0,
      actionLabel: 'Next',
    ),
    GuidedTourStep(
      title: 'Search Routes Directly',
      content:
          'Know a route name, number, or destination? Search from the Routes tab and open a route to see its stops and path.',
      targetKey: GuidedTourTargets.routesSearch,
      tabIndex: 1,
      actionLabel: 'Next',
    ),
    GuidedTourStep(
      title: 'Filter and Save Routes',
      content:
          'Use the route type filters to narrow the list, then tap the heart on a route card to save frequent rides.',
      targetKey: GuidedTourTargets.routesFilters,
      tabIndex: 1,
      actionLabel: 'Got it',
    ),
    GuidedTourStep(
      title: 'Profile and Help',
      content:
          'Profile holds settings, saved items, support pages, issue reporting, and this tutorial so you can replay the guide later.',
      targetKey: GuidedTourTargets.profileTutorial,
      tabIndex: 2,
      actionLabel: 'Nice',
    ),
    const GuidedTourStep(
      title: 'You Are All Set',
      content:
          'Plan a trip, compare the route options, then start commute mode when you are ready to travel.',
      tabIndex: 0,
      actionLabel: 'Finish',
    ),
  ];
}

class GuidedTourOverlay extends StatefulWidget {
  final List<GuidedTourStep> steps;
  final VoidCallback onFinish;
  final ValueChanged<GuidedTourStep>? onStepChanged;

  const GuidedTourOverlay({
    super.key,
    required this.steps,
    required this.onFinish,
    this.onStepChanged,
  });

  @override
  State<GuidedTourOverlay> createState() => _GuidedTourOverlayState();
}

class _GuidedTourOverlayState extends State<GuidedTourOverlay> {
  int _index = 0;
  Rect? _targetRect;
  Timer? _measureTimer;

  GuidedTourStep get _step => widget.steps[_index];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.onStepChanged?.call(_step);
      _measureTarget();
    });
    _measureTimer = Timer.periodic(
      const Duration(milliseconds: 120),
      (_) => _measureTarget(),
    );
  }

  @override
  void dispose() {
    _measureTimer?.cancel();
    super.dispose();
  }

  void _next() {
    if (_index >= widget.steps.length - 1) {
      widget.onFinish();
      return;
    }
    setState(() {
      _index += 1;
      _targetRect = null;
    });
    widget.onStepChanged?.call(_step);
    WidgetsBinding.instance.addPostFrameCallback((_) => _measureTarget());
  }

  void _measureTarget() {
    if (!mounted) return;
    final nextRect = _resolveTargetRect();
    if (_rectEquals(_targetRect, nextRect)) return;
    setState(() => _targetRect = nextRect);
  }

  Rect? _resolveTargetRect() {
    final key = _step.targetKey;
    final targetContext = key == null ? null : _findContextForKey(key);
    final renderObject = targetContext?.findRenderObject();
    if (renderObject is! RenderBox ||
        !renderObject.attached ||
        !renderObject.hasSize) {
      return null;
    }
    final topLeft = renderObject.localToGlobal(Offset.zero);
    return topLeft & renderObject.size;
  }

  BuildContext? _findContextForKey(Key key) {
    BuildContext? match;

    void visit(Element element) {
      if (match != null) return;
      if (element.widget.key == key) {
        match = element;
        return;
      }
      element.visitChildren(visit);
    }

    WidgetsBinding.instance.rootElement?.visitChildren(visit);
    return match;
  }

  bool _rectEquals(Rect? a, Rect? b) {
    if (a == null || b == null) return a == b;
    return (a.left - b.left).abs() < 0.5 &&
        (a.top - b.top).abs() < 0.5 &&
        (a.width - b.width).abs() < 0.5 &&
        (a.height - b.height).abs() < 0.5;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.steps.isEmpty) return const SizedBox.shrink();

    return Positioned.fill(
      child: Material(
        color: Colors.transparent,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final size = Size(constraints.maxWidth, constraints.maxHeight);
            final target = _targetRect;
            return Stack(
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: _SpotlightPainter(targetRect: target),
                  ),
                ),
                if (target != null) _buildHighlight(target),
                _buildCard(context, size, target),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildHighlight(Rect target) {
    final rect = target.inflate(8);
    return Positioned(
      left: rect.left,
      top: rect.top,
      width: rect.width,
      height: rect.height,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: ParaColors.primary, width: 4),
            boxShadow: [
              BoxShadow(
                color: ParaColors.primary.withValues(alpha: 0.6),
                blurRadius: 24,
                spreadRadius: 1,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCard(BuildContext context, Size size, Rect? target) {
    final padding = MediaQuery.of(context).padding;
    final edge = 16.0;
    final cardWidth = math.min(360.0, size.width - edge * 2);
    final estimatedHeight = math.min(260.0, size.height * 0.46);
    final topLimit = padding.top + edge;
    final bottomLimit = size.height - padding.bottom - edge;

    double left = (size.width - cardWidth) / 2;
    double top = (size.height - estimatedHeight) / 2;

    if (target != null) {
      left = _clampDouble(
        target.center.dx - cardWidth / 2,
        edge,
        math.max(edge, size.width - cardWidth - edge),
      );
      final below = target.bottom + 14;
      final above = target.top - estimatedHeight - 14;
      if (below + estimatedHeight <= bottomLimit) {
        top = below;
      } else if (above >= topLimit) {
        top = above;
      } else {
        top = target.center.dy < size.height / 2
            ? bottomLimit - estimatedHeight
            : topLimit;
      }
    }

    top = _clampDouble(
      top,
      topLimit,
      math.max(topLimit, bottomLimit - estimatedHeight),
    );

    return Positioned(
      left: left,
      top: top,
      width: cardWidth,
      child: _TourCard(
        step: _step,
        stepNumber: _index + 1,
        totalSteps: widget.steps.length,
        onSkip: widget.onFinish,
        onNext: _next,
      ),
    );
  }

  double _clampDouble(double value, double min, double max) {
    if (max < min) return min;
    return value.clamp(min, max).toDouble();
  }
}

class _TourCard extends StatelessWidget {
  final GuidedTourStep step;
  final int stepNumber;
  final int totalSteps;
  final VoidCallback onSkip;
  final VoidCallback onNext;

  const _TourCard({
    required this.step,
    required this.stepNumber,
    required this.totalSteps,
    required this.onSkip,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    final progress = stepNumber / totalSteps;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: ParaColors.primary, width: 3),
        boxShadow: const [
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 24,
            offset: Offset(0, 12),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: progress,
              child: Container(height: 6, color: ParaColors.primary),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: ParaColors.primaryLight,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'Commuter Guide - $stepNumber/$totalSteps',
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: ParaColors.primaryDark,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                    const Spacer(),
                    InkWell(
                      onTap: onSkip,
                      borderRadius: BorderRadius.circular(16),
                      child: const Padding(
                        padding: EdgeInsets.all(2),
                        child: Icon(
                          Icons.close,
                          size: 18,
                          color: ParaColors.textTertiary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  step.title,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: ParaColors.textPrimary,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 112),
                  child: SingleChildScrollView(
                    child: Text(
                      step.content,
                      style: const TextStyle(
                        fontSize: 13,
                        color: ParaColors.textSecondary,
                        height: 1.45,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    TextButton(
                      onPressed: onSkip,
                      style: TextButton.styleFrom(
                        foregroundColor: ParaColors.textTertiary,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      child: const Text(
                        'Skip',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: onNext,
                        iconAlignment: IconAlignment.end,
                        icon: const Icon(Icons.arrow_forward, size: 16),
                        label: Text(step.actionLabel),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: ParaColors.primary,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          textStyle: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SpotlightPainter extends CustomPainter {
  final Rect? targetRect;

  const _SpotlightPainter({required this.targetRect});

  @override
  void paint(Canvas canvas, Size size) {
    final overlay = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size);

    final target = targetRect;
    if (target != null) {
      overlay.addRRect(
        RRect.fromRectAndRadius(target.inflate(8), const Radius.circular(18)),
      );
    }

    canvas.drawPath(
      overlay,
      Paint()..color = const Color(0x990F172A),
    );
  }

  @override
  bool shouldRepaint(covariant _SpotlightPainter oldDelegate) {
    return oldDelegate.targetRect != targetRect;
  }
}
