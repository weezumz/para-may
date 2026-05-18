import 'package:flutter/material.dart';
import '../ui/para_colors.dart';
import '../services/commuter_prefs_service.dart';

class _Slide {
  final IconData icon;
  final String title;
  final String description;
  final List<String> callouts;
  const _Slide({
    required this.icon,
    required this.title,
    required this.description,
    this.callouts = const [],
  });
}

const _slides = [
  _Slide(
    icon: Icons.search_rounded,
    title: 'Plan Your Route',
    description:
        'Tap the bus tab at the bottom, then enter where you are and where you\'re going.',
    callouts: [
      'Tap "Choose starting point" to set origin',
      'Tap the locate icon to use your GPS',
      'Swap button reverses origin & destination',
    ],
  ),
  _Slide(
    icon: Icons.alt_route,
    title: 'Pick the Best Option',
    description:
        'Para shows multiple routes ranked by travel time, fare, and number of transfers.',
    callouts: [
      'Each card shows estimated time & fare',
      'Tap a card to see the full route on the map',
      'Fares adjust for your commuter type automatically',
    ],
  ),
  _Slide(
    icon: Icons.navigation_rounded,
    title: 'Navigate Step by Step',
    description:
        'Tap "Start Commute" to enter navigation mode. Follow each leg — board, ride, alight — one at a time.',
    callouts: [
      '"Next Step" advances to the next vehicle',
      '"I\'ve Arrived" ends the commute',
      'Map auto-pans to your current leg',
    ],
  ),
  _Slide(
    icon: Icons.route,
    title: 'Browse All Routes',
    description:
        'Explore every jeepney, bus, train, and tricycle route. Filter by type and save your favourites.',
    callouts: [
      'Filter chips: Jeepney · UV · Bus · Train · Tricycle',
      'Tap ♡ on a route card to save it',
      'Nearby routes shown based on your location',
    ],
  ),
  _Slide(
    icon: Icons.map_outlined,
    title: 'Map Tools',
    description:
        'Two quick-access buttons live in the top-right corner of the map.',
    callouts: [
      'Traffic layer — see live road conditions',
      'Share Location — send a live link to anyone',
      'Both can be toggled at any time',
    ],
  ),
  _Slide(
    icon: Icons.manage_accounts_outlined,
    title: 'Profile & Settings',
    description:
        'Set your commuter type so discounts are applied to every fare estimate automatically.',
    callouts: [
      'Change commuter type in Profile → Settings',
      'Sign in only to sync saved locations across devices',
      'Access Help & Tutorial anytime from Profile',
    ],
  ),
];

class _CommuterOption {
  final String key;
  final IconData icon;
  final String title;
  final String description;

  const _CommuterOption({
    required this.key,
    required this.icon,
    required this.title,
    required this.description,
  });
}

const _options = [
  _CommuterOption(
    key: 'student',
    icon: Icons.school,
    title: 'Student',
    description: '50% off trains, 20% off jeepneys & buses',
  ),
  _CommuterOption(
    key: 'regular',
    icon: Icons.person,
    title: 'Regular commuter',
    description: 'Standard fares, no discounts',
  ),
  _CommuterOption(
    key: 'senior',
    icon: Icons.elderly,
    title: 'Senior citizen',
    description: '20% discount on all PUVs',
  ),
  _CommuterOption(
    key: 'pwd',
    icon: Icons.accessible,
    title: 'Person with disability',
    description: '20% discount on all PUVs',
  ),
];

class OnboardingPage extends StatefulWidget {
  final Future<void> Function() onDone;
  final bool isLoading;

  const OnboardingPage({
    super.key,
    required this.onDone,
    required this.isLoading,
  });

  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage>
    with TickerProviderStateMixin {
  final _pageController = PageController();
  int _currentPage = 0;
  String _selected = 'regular';
  bool _submitting = false;

  late AnimationController _slideAnimCtrl;
  late Animation<double> _fadeAnim;
  late Animation<Offset> _slideAnim;

  static const _totalPages = 7; // 6 intro slides + commuter type page

  @override
  void initState() {
    super.initState();
    _slideAnimCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
    _fadeAnim = CurvedAnimation(parent: _slideAnimCtrl, curve: Curves.easeOut);
    _slideAnim =
        Tween<Offset>(
          begin: const Offset(0, 0.06),
          end: Offset.zero,
        ).animate(
          CurvedAnimation(parent: _slideAnimCtrl, curve: Curves.easeOutCubic),
        );
    _slideAnimCtrl.forward();
  }

  @override
  void dispose() {
    _pageController.dispose();
    _slideAnimCtrl.dispose();
    super.dispose();
  }

  Future<void> _getStarted() async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      await CommuterPrefsService.setCommuterType(_selected);
      await CommuterPrefsService.setOnboardingDone();
      await widget.onDone();
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  void _nextPage() {
    _pageController.nextPage(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  }

  void _previousPage() {
    if (_currentPage <= 0) return;
    _pageController.previousPage(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  }

  void _skipToCommuter() {
    _pageController.animateToPage(
      _slides.length,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  }

  void _onPageChanged(int i) {
    setState(() => _currentPage = i);
    _slideAnimCtrl.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final isLastPage = _currentPage == _slides.length;

    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Stack(
          children: [
            PageView(
              controller: _pageController,
              physics: const NeverScrollableScrollPhysics(),
              onPageChanged: _onPageChanged,
              children: [
                ..._slides.map(_buildSlidePage),
                _buildCommuterTypePage(),
              ],
            ),
            if (!isLastPage)
              Positioned(
                top: 8,
                right: 16,
                child: TextButton(
                  onPressed: _skipToCommuter,
                  child: const Text(
                    'Skip',
                    style: TextStyle(color: ParaColors.primary, fontSize: 14),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSlidePage(_Slide slide) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Column(
        children: [
          const SizedBox(height: 64),
          FadeTransition(
            opacity: _fadeAnim,
            child: SlideTransition(
              position: _slideAnim,
              child: Container(
                width: 110,
                height: 110,
                decoration: const BoxDecoration(
                  color: ParaColors.primaryLight,
                  shape: BoxShape.circle,
                ),
                child: Icon(slide.icon, size: 52, color: ParaColors.primary),
              ),
            ),
          ),
          const SizedBox(height: 32),
          FadeTransition(
            opacity: _fadeAnim,
            child: SlideTransition(
              position: _slideAnim,
              child: Text(
                slide.title,
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                  color: ParaColors.textPrimary,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ),
          const SizedBox(height: 12),
          FadeTransition(
            opacity: _fadeAnim,
            child: SlideTransition(
              position: _slideAnim,
              child: Text(
                slide.description,
                style: const TextStyle(
                  fontSize: 15,
                  color: ParaColors.textSecondary,
                  height: 1.5,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ),
          if (slide.callouts.isNotEmpty) ...[
            const SizedBox(height: 24),
            FadeTransition(
              opacity: _fadeAnim,
              child: SlideTransition(
                position: _slideAnim,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0F4FF),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFDCE4F5)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: slide.callouts
                        .map(
                          (c) => Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(
                                  Icons.check_circle_outline_rounded,
                                  size: 16,
                                  color: ParaColors.primary,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    c,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      color: ParaColors.textSecondary,
                                      height: 1.4,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ),
              ),
            ),
          ],
          const Spacer(),
          _buildDotIndicators(),
          const SizedBox(height: 24),
          Row(
            children: [
              if (_currentPage > 0) ...[
                Expanded(
                  child: SizedBox(
                    height: 52,
                    child: OutlinedButton(
                      onPressed: _previousPage,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: ParaColors.textSecondary,
                        side: const BorderSide(color: ParaColors.border),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 16),
                      ),
                      child: const Text(
                        'Back',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: SizedBox(
                  height: 52,
                  child: ElevatedButton(
                    onPressed: _nextPage,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: ParaColors.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                    child: const Text(
                      'Next',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  Widget _buildCommuterTypePage() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        children: [
          const SizedBox(height: 48),
          FadeTransition(
            opacity: _fadeAnim,
            child: SlideTransition(
              position: _slideAnim,
              child: Container(
                width: 68,
                height: 68,
                decoration: const BoxDecoration(
                  color: ParaColors.primaryLight,
                  shape: BoxShape.circle,
                ),
                padding: const EdgeInsets.all(10),
                child: Image.asset('assets/logo.png', fit: BoxFit.contain),
              ),
            ),
          ),
          const SizedBox(height: 20),
          FadeTransition(
            opacity: _fadeAnim,
            child: SlideTransition(
              position: _slideAnim,
              child: const Column(
                children: [
                  Text(
                    'Welcome to Para',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w500,
                      color: ParaColors.textPrimary,
                    ),
                  ),
                  SizedBox(height: 6),
                  Text(
                    'Your Metro Manila commute buddy',
                    style: TextStyle(
                      fontSize: 14,
                      color: ParaColors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 28),
          const Divider(color: ParaColors.divider),
          const SizedBox(height: 20),
          const Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Are you a...',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w500,
                color: ParaColors.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: ListView.separated(
              itemCount: _options.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final option = _options[index];
                final isSelected = _selected == option.key;
                return GestureDetector(
                  onTap: () => setState(() => _selected = option.key),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? ParaColors.primaryLight
                          : Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isSelected
                            ? ParaColors.primary
                            : ParaColors.border,
                        width: isSelected ? 2 : 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          option.icon,
                          size: 24,
                          color: isSelected
                              ? ParaColors.primary
                              : ParaColors.textSecondary,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                option.title,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w500,
                                  color: isSelected
                                      ? ParaColors.primary
                                      : ParaColors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                option.description,
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: ParaColors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (isSelected)
                          const Icon(
                            Icons.check_circle,
                            color: ParaColors.primary,
                            size: 22,
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 16),
          _buildDotIndicators(),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 48,
                  child: OutlinedButton(
                    onPressed: _submitting ? null : _previousPage,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: ParaColors.textSecondary,
                      side: const BorderSide(color: ParaColors.border),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text(
                      'Back',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: SizedBox(
                  height: 48,
                  child: ElevatedButton(
                    onPressed: _submitting ? null : _getStarted,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: ParaColors.primary,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: ParaColors.primary.withValues(
                        alpha: 0.5,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: _submitting
                        ? const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              ),
                              SizedBox(width: 10),
                              Text('Opening...'),
                            ],
                          )
                        : const Text(
                            'Get Started',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                  ),
                ),
              ),
            ],
          ),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            child: widget.isLoading
                ? const Padding(
                    key: ValueKey('setup_msg'),
                    padding: EdgeInsets.only(top: 12),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        SizedBox(
                          width: 10,
                          height: 10,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.5,
                            color: ParaColors.textTertiary,
                          ),
                        ),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Finishing setup in the background...',
                            style: TextStyle(
                              fontSize: 12,
                              color: ParaColors.textTertiary,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ],
                    ),
                  )
                : const SizedBox(key: ValueKey('no_msg'), height: 12),
          ),
          const Text(
            'You can change this in Profile\nsettings anytime.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: ParaColors.textTertiary),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _buildDotIndicators() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(_totalPages, (i) {
        final isActive = i == _currentPage;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          margin: const EdgeInsets.symmetric(horizontal: 4),
          width: isActive ? 20 : 8,
          height: 8,
          decoration: BoxDecoration(
            color: isActive ? ParaColors.primary : ParaColors.border,
            borderRadius: BorderRadius.circular(4),
          ),
        );
      }),
    );
  }
}
