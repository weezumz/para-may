import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart';
import 'services/commuter_prefs_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'pages/commute_page.dart';
import 'pages/onboarding_page.dart';
import 'pages/routes_page.dart';
import 'pages/profile_page.dart';
import 'services/saved_routes_service.dart';
import 'services/transit_engine_service.dart';
import 'services/notification_service.dart';
import 'ui/guided_tour.dart';
import 'ui/para_colors.dart';
import 'ui/safety_dialog.dart';

final ValueNotifier<int> currentTabNotifier = ValueNotifier(0);
final ValueNotifier<SavedRoute?> searchRequestNotifier = ValueNotifier(null);
final ValueNotifier<bool> commuteActiveNotifier = ValueNotifier(false);

String get mapboxAccessToken => dotenv.env['MAPBOX_ACCESS_TOKEN']!;
String get googleMapsApiKey => dotenv.env['GOOGLE_MAPS_API_KEY']!;
String? get websiteBaseUrl => _optionalEnv('WEBSITE_BASE_URL');
String? get passwordResetRedirectUrl =>
    _optionalEnv('PASSWORD_RESET_REDIRECT_URL');

SupabaseClient get supabase => Supabase.instance.client;

String? _optionalEnv(String key) {
  final value = dotenv.env[key]?.trim();
  return value == null || value.isEmpty ? null : value;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  await dotenv.load(fileName: ".env");
  runApp(const ParaApp());
}

class ParaApp extends StatelessWidget {
  const ParaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Para',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.light(useMaterial3: true).copyWith(
        colorScheme: ColorScheme.fromSeed(
          seedColor: ParaColors.primary,
          brightness: Brightness.light,
          primary: ParaColors.primary,
          error: ParaColors.red,
        ),
        scaffoldBackgroundColor: Colors.white,
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: Colors.white,
          indicatorColor: ParaColors.primaryLight,
          labelTextStyle: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: ParaColors.primary,
              );
            }
            return const TextStyle(
              fontSize: 11,
              color: ParaColors.textSecondary,
            );
          }),
          iconTheme: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return const IconThemeData(color: ParaColors.primary);
            }
            return const IconThemeData(color: ParaColors.textSecondary);
          }),
        ),
        pageTransitionsTheme: const PageTransitionsTheme(
          builders: {
            TargetPlatform.android: _FastPageTransitionBuilder(),
            TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          },
        ),
      ),
      home: const _Launcher(),
    );
  }
}

/// Required before pages that use Mapbox/Supabase are shown.
Future<void> _initCoreServices() async {
  MapboxOptions.setAccessToken(mapboxAccessToken);
  try {
    await Supabase.initialize(
      url: dotenv.env['SUPABASE_URL']!,
      anonKey: dotenv.env['SUPABASE_ANON_KEY']!,
      authOptions: const FlutterAuthClientOptions(
        authFlowType: AuthFlowType.implicit,
      ),
    );
  } catch (e) {
    debugPrint('Supabase init failed: $e');
  }
  try {
    await NotificationService.init();
  } catch (e) {
    debugPrint('Notification init failed: $e');
  }
}

void _prewarmTransitData() {
  unawaited(
    (() async {
      try {
        await TransitEngineService().load();
      } catch (e) {
        debugPrint('GTFS prewarm failed: $e');
      }
    })(),
  );
}

/// 180ms fade + subtle upward slide - snappier than the default transition.
class _FastPageTransitionBuilder extends PageTransitionsBuilder {
  const _FastPageTransitionBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
    );
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.04),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      ),
    );
  }
}

/// Decides which path to show: onboarding (first launch) or splash (returning).
class _Launcher extends StatefulWidget {
  const _Launcher();

  @override
  State<_Launcher> createState() => _LauncherState();
}

class _LauncherState extends State<_Launcher> {
  // null = still deciding, true = first launch, false = returning user
  bool? _isFirstLaunch;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    final seen = await CommuterPrefsService.isOnboardingDone();
    if (mounted) setState(() => _isFirstLaunch = !seen);
  }

  @override
  Widget build(BuildContext context) {
    if (_isFirstLaunch == null) {
      // Blank scaffold while SharedPreferences resolves (instant on most devices)
      return Scaffold(backgroundColor: ParaColors.primary);
    }
    if (_isFirstLaunch!) {
      return const _OnboardingLauncher();
    }
    return const _SplashScreen();
  }
}

// ─── First-launch path ────────────────────────────────────────────────────────

/// Shows onboarding slides while core services initialise in the background.
/// Push notifications are fire-and-forget so they cannot trap first-time users
/// on the welcome screen.
class _OnboardingLauncher extends StatefulWidget {
  const _OnboardingLauncher();

  @override
  State<_OnboardingLauncher> createState() => _OnboardingLauncherState();
}

class _OnboardingLauncherState extends State<_OnboardingLauncher> {
  bool _isLoading = true;
  late final Future<void> _servicesInit;

  @override
  void initState() {
    super.initState();
    _servicesInit = _initServices();
  }

  Future<void> _initServices() async {
    await _initCoreServices();
    _prewarmTransitData();
    if (mounted) setState(() => _isLoading = false);
  }

  Future<void> _onDone() async {
    await _servicesInit;
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        pageBuilder: (_, _, _) => const MainNavigation(),
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
        transitionDuration: const Duration(milliseconds: 400),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return OnboardingPage(isLoading: _isLoading, onDone: _onDone);
  }
}

// ─── Returning-user path ──────────────────────────────────────────────────────

class _SplashScreen extends StatefulWidget {
  const _SplashScreen();

  @override
  State<_SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<_SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fade;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _fade = CurvedAnimation(parent: _controller, curve: Curves.easeIn);
    _scale = Tween<double>(begin: 0.8, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutBack),
    );

    _controller.forward();
    _initialize();
  }

  Future<void> _initialize() async {
    await Future.wait([
      _initServices(),
      Future.delayed(const Duration(milliseconds: 1500)),
    ]);
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        pageBuilder: (_, _, _) => const MainNavigation(),
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
        transitionDuration: const Duration(milliseconds: 400),
      ),
    );
  }

  Future<void> _initServices() async {
    await _initCoreServices();
    _prewarmTransitData();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ParaColors.primary,
      body: Center(
        child: FadeTransition(
          opacity: _fade,
          child: ScaleTransition(
            scale: _scale,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 100,
                  height: 100,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(24),
                  ),
                  padding: const EdgeInsets.all(16),
                  child: Image.asset('assets/logo.png', width: 68, height: 68),
                ),
                const SizedBox(height: 24),
                const Text(
                  'Para',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 28,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.2,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Your commute, simplified.',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.75),
                    fontSize: 14,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ─── Main navigation shell ────────────────────────────────────────────────────

class MainNavigation extends StatefulWidget {
  const MainNavigation({super.key});

  @override
  State<MainNavigation> createState() => _MainNavigationState();
}

class _MainNavigationState extends State<MainNavigation> {
  final List<Widget> _pages = [
    const CommutePage(),
    const RoutesPage(),
    const ProfilePage(),
  ];
  late final List<GuidedTourStep> _tourSteps;
  bool _tourActive = false;

  @override
  void initState() {
    super.initState();
    _tourSteps = buildParaGuidedTourSteps();
    currentTabNotifier.addListener(_onTabChanged);
    guidedTourRequestNotifier.addListener(_onGuidedTourRequested);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _runStartupOverlays();
    });
  }

  @override
  void dispose() {
    currentTabNotifier.removeListener(_onTabChanged);
    guidedTourRequestNotifier.removeListener(_onGuidedTourRequested);
    super.dispose();
  }

  void _onTabChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _runStartupOverlays() async {
    if (!mounted) return;
    await SafetyDialog.show(context);
    if (!mounted) return;

    final hasSeenTour = await CommuterPrefsService.isGuidedTourDone();
    if (hasSeenTour || !mounted) return;

    final startTour = await _showGuidedTourPrompt();
    if (!mounted) return;

    if (startTour == true) {
      _startGuidedTour();
    } else {
      await CommuterPrefsService.setGuidedTourDone();
    }
  }

  Future<bool?> _showGuidedTourPrompt() {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
          contentPadding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
          actionsPadding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          title: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: ParaColors.primaryLight,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Image.asset('assets/logo.png', fit: BoxFit.contain),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'Welcome to Para',
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    color: ParaColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          content: const Text(
            'Take a short spotlight tour to learn the commute planner, route search, map tools, and profile shortcuts.',
            style: TextStyle(
              fontSize: 14,
              color: ParaColors.textSecondary,
              height: 1.45,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Skip'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: ElevatedButton.styleFrom(
                backgroundColor: ParaColors.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: const Text('Take a Tour First'),
            ),
          ],
        );
      },
    );
  }

  void _onGuidedTourRequested() {
    _startGuidedTour();
  }

  void _startGuidedTour() {
    if (!mounted) return;
    currentTabNotifier.value = 0;
    setState(() => _tourActive = true);
  }

  void _handleTourStepChanged(GuidedTourStep step) {
    if (currentTabNotifier.value != step.tabIndex) {
      currentTabNotifier.value = step.tabIndex;
    }
  }

  Future<void> _finishGuidedTour() async {
    await CommuterPrefsService.setGuidedTourDone();
    if (!mounted) return;
    setState(() => _tourActive = false);
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Scaffold(
          body: IndexedStack(
            index: currentTabNotifier.value,
            children: _pages,
          ),
          bottomNavigationBar: NavigationBar(
            key: GuidedTourTargets.bottomNav,
            selectedIndex: currentTabNotifier.value,
            onDestinationSelected: (index) {
              currentTabNotifier.value = index;
            },
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.directions_bus_outlined),
                selectedIcon: Icon(Icons.directions_bus),
                label: 'Commute',
              ),
              NavigationDestination(
                icon: Icon(Icons.route_outlined),
                selectedIcon: Icon(Icons.route),
                label: 'Routes',
              ),
              NavigationDestination(
                icon: Icon(Icons.person_outline),
                selectedIcon: Icon(Icons.person),
                label: 'Profile',
              ),
            ],
          ),
        ),
        if (_tourActive)
          GuidedTourOverlay(
            steps: _tourSteps,
            onStepChanged: _handleTourStepChanged,
            onFinish: () => unawaited(_finishGuidedTour()),
          ),
      ],
    );
  }
}
