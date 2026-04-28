import 'package:flutter/material.dart';
import '../ui/para_colors.dart';

// ─────────────────────────────────────────────────────────────────────────────
// SafetyDialog
// Shown every time the app launches. Night-time slides + general awareness.
// ─────────────────────────────────────────────────────────────────────────────

class SafetyDialog {
  SafetyDialog._();

  /// Shows the safety awareness dialog.
  /// Night (10 PM – 5 AM): 3 night slides + 1 general slide.
  /// Day: 1 general awareness slide.
  static Future<void> show(BuildContext context) async {
    final hour = DateTime.now().hour;
    final isNight = hour >= 22 || hour < 5;

    final slides = <_SafetySlide>[];

    if (isNight) {
      slides.addAll([
        const _SafetySlide(
          icon: Icons.nightlight_round,
          iconColor: Color(0xFFFF9800),
          iconBgColor: Color(0xFFFFF3E0),
          title: 'Night Travel Warning',
          description:
              'Walking at night is extremely dangerous. Stay alert, stick to well-lit areas, and avoid isolated streets.',
        ),
        const _SafetySlide(
          icon: Icons.schedule,
          iconColor: Color(0xFFE65100),
          iconBgColor: Color(0xFFFBE9E7),
          title: 'Limited PUVs Available',
          description:
              'Public vehicles are very limited at this hour. Expect longer waits and fewer route options. Plan your trip carefully.',
        ),
        const _SafetySlide(
          icon: Icons.share_location,
          iconColor: Color(0xFF1565C0),
          iconBgColor: Color(0xFFE3F2FD),
          title: 'Notify Someone',
          description:
              'Share your whereabouts with a trusted contact in case of emergency. Use the share location feature in the Commute tab.',
        ),
      ]);
    }

    // General awareness slide — shown at ALL times
    slides.add(const _SafetySlide(
      icon: Icons.warning_amber_rounded,
      iconColor: Color(0xFF1A73E8),
      iconBgColor: Color(0xFFE8F0FE),
      title: 'Stay Aware of Your Surroundings',
      description:
          'Avoid using your phone while walking near roads and train tracks. Stay alert — your safety comes first.',
    ));

    if (!context.mounted) return;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => _SafetyDialogWidget(slides: slides, isNight: isNight),
    );
  }
}

// ── Data class ───────────────────────────────────────────────────────────────

class _SafetySlide {
  final IconData icon;
  final Color iconColor;
  final Color iconBgColor;
  final String title;
  final String description;

  const _SafetySlide({
    required this.icon,
    required this.iconColor,
    required this.iconBgColor,
    required this.title,
    required this.description,
  });
}

// ── Dialog widget ────────────────────────────────────────────────────────────

class _SafetyDialogWidget extends StatefulWidget {
  final List<_SafetySlide> slides;
  final bool isNight;

  const _SafetyDialogWidget({required this.slides, required this.isNight});

  @override
  State<_SafetyDialogWidget> createState() => _SafetyDialogWidgetState();
}

class _SafetyDialogWidgetState extends State<_SafetyDialogWidget> {
  late final PageController _pageController;
  int _currentPage = 0;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  bool get _isLastPage => _currentPage >= widget.slides.length - 1;

  void _next() {
    if (_isLastPage) {
      Navigator.of(context).pop();
    } else {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final safeTop = MediaQuery.of(context).padding.top;

    return Dialog(
      insetPadding: EdgeInsets.zero,
      backgroundColor: Colors.transparent,
      child: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: BoxDecoration(
          color: widget.isNight ? const Color(0xFF1A1A2E) : Colors.white,
        ),
        child: SafeArea(
          child: Column(
            children: [
              SizedBox(height: safeTop > 0 ? 8 : 24),

              // ── Page View ───────────────────────────────────────────────
              Expanded(
                child: PageView.builder(
                  controller: _pageController,
                  itemCount: widget.slides.length,
                  onPageChanged: (i) => setState(() => _currentPage = i),
                  itemBuilder: (context, index) {
                    final slide = widget.slides[index];
                    return _buildSlide(slide);
                  },
                ),
              ),

              // ── Page dots ──────────────────────────────────────────────
              if (widget.slides.length > 1) ...[
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(widget.slides.length, (i) {
                    final isActive = i == _currentPage;
                    return AnimatedContainer(
                      duration: const Duration(milliseconds: 250),
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      width: isActive ? 24 : 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: isActive
                            ? (widget.isNight
                                ? const Color(0xFFFF9800)
                                : ParaColors.primary)
                            : (widget.isNight
                                ? Colors.white24
                                : const Color(0xFFE0E0E0)),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    );
                  }),
                ),
              ],

              // ── Button ─────────────────────────────────────────────────
              const SizedBox(height: 24),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton(
                    onPressed: _next,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: widget.isNight
                          ? const Color(0xFFFF9800)
                          : ParaColors.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      elevation: 0,
                    ),
                    child: Text(
                      _isLastPage ? 'Got it' : 'Continue',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 32),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSlide(_SafetySlide slide) {
    final isDark = widget.isNight;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // Icon container
          Container(
            width: 100,
            height: 100,
            decoration: BoxDecoration(
              color: isDark
                  ? slide.iconColor.withValues(alpha: 0.15)
                  : slide.iconBgColor,
              shape: BoxShape.circle,
            ),
            child: Icon(
              slide.icon,
              size: 48,
              color: isDark
                  ? slide.iconColor
                  : slide.iconColor,
            ),
          ),
          const SizedBox(height: 32),

          // Title
          Text(
            slide.title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: isDark ? Colors.white : const Color(0xFF1A1A1A),
              height: 1.3,
            ),
          ),
          const SizedBox(height: 14),

          // Description
          Text(
            slide.description,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15,
              color: isDark ? Colors.white70 : const Color(0xFF757575),
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }
}
