import 'dart:async';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/commuter_prefs_service.dart';
import '../services/commute_history_service.dart';
import '../ui/guided_tour.dart';
import '../ui/para_colors.dart';
import 'sign_in_page.dart';
import 'create_account_page.dart';
import 'settings_page.dart';
import 'my_account_page.dart';
import 'terms_page.dart';
import 'privacy_page.dart';
import 'saved_routes_page.dart';
import 'saved_locations_page.dart';
import 'reports_page.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  User? _user;
  bool _loading = true;
  StreamSubscription<AuthState>? _authSub;

  @override
  void initState() {
    super.initState();
    _user = Supabase.instance.client.auth.currentUser;
    _load();
    _authSub = Supabase.instance.client.auth.onAuthStateChange.listen((data) {
      if (mounted) setState(() => _user = data.session?.user);
    });
  }

  @override
  void dispose() {
    _authSub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    await CommuterPrefsService.getCommuterType();
    if (mounted) {
      setState(() {
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Profile',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        backgroundColor: ParaColors.primary,
        elevation: 0,
        automaticallyImplyLeading: false,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _user == null
          ? _buildGuestView()
          : _buildSignedInView(),
    );
  }

  // ─── Guest View ──────────────────────────────────────────────────────────────

  Widget _buildGuestView() {
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        _buildGuestHeader(),
        const SizedBox(height: 20),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildSignInUnlockCard(),
              const SizedBox(height: 12),
              _buildSignInButton(),
              const SizedBox(height: 8),
              _buildCreateAccountButton(),
              const SizedBox(height: 28),
              _buildSectionHeader('ROUTES'),
              const SizedBox(height: 8),
              RepaintBoundary(
                child: _buildMenuCard([
                  _MenuItem(
                    Icons.bookmark_border,
                    'Saved Routes',
                    _openSavedRoutes,
                  ),
                  _MenuItem(
                    Icons.place_outlined,
                    'Saved Locations',
                    _openSavedLocations,
                  ),
                ]),
              ),
              const SizedBox(height: 20),
              _buildSectionHeader('SUPPORT'),
              const SizedBox(height: 8),
              RepaintBoundary(
                child: _buildMenuCard([
                  _MenuItem(
                    Icons.school_outlined,
                    'App Tutorial',
                    _goToTutorial,
                    tourKey: GuidedTourTargets.profileTutorial,
                  ),
                  _MenuItem(
                    Icons.chat_bubble_outline,
                    'Help & Support',
                    _showHelpDialog,
                  ),
                  _MenuItem(
                    Icons.description_outlined,
                    'Terms of Service',
                    _goToTerms,
                  ),
                  _MenuItem(Icons.lock_outline, 'Privacy Policy', _goToPrivacy),
                ]),
              ),
              const SizedBox(height: 32),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildGuestHeader() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
      decoration: const BoxDecoration(
        color: ParaColors.primary,
        borderRadius: BorderRadius.only(
          bottomLeft: Radius.circular(32),
          bottomRight: Radius.circular(32),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black12,
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(4),
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white,
              boxShadow: [
                BoxShadow(
                  color: Colors.black12,
                  blurRadius: 8,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            child: const CircleAvatar(
              radius: 46,
              backgroundColor: Colors.white,
              child: Icon(
                Icons.person_outline,
                size: 46,
                color: ParaColors.primary,
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'Guest',
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Browsing without an account',
            style: TextStyle(
              fontSize: 14,
              color: const Color(0xCCFFFFFF), // white @ 80% opacity
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSignInUnlockCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(
          0x0F2563EB,
        ), // ParaColors.primary @ 6% opacity — pre-computed
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0x382563EB)), // @ 22% opacity
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Sign in to unlock',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: ParaColors.primary,
            ),
          ),
          const SizedBox(height: 12),
          _unlockRow(Icons.bookmark_border, 'Save favourite routes'),
          const SizedBox(height: 8),
          _unlockRow(Icons.history, 'Sync commute history'),
        ],
      ),
    );
  }

  Widget _unlockRow(IconData icon, String label) {
    return Row(
      children: [
        Icon(icon, size: 18, color: ParaColors.primary),
        const SizedBox(width: 10),
        Text(
          label,
          style: const TextStyle(fontSize: 14, color: ParaColors.textPrimary),
        ),
      ],
    );
  }

  Widget _buildSignInButton() {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton(
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const SignInPage()),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: ParaColors.primary,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: const Text(
          'Sign In',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
        ),
      ),
    );
  }

  Widget _buildCreateAccountButton() {
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton(
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const CreateAccountPage()),
        ),
        style: OutlinedButton.styleFrom(
          foregroundColor: ParaColors.primary,
          side: const BorderSide(color: ParaColors.primary),
          padding: const EdgeInsets.symmetric(vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: const Text(
          'Create Account',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
        ),
      ),
    );
  }

  // ─── Signed-In View ──────────────────────────────────────────────────────────

  Widget _buildSignedInView() {
    final username =
        _user?.userMetadata?['username'] as String? ?? _user?.email ?? 'User';
    final email = _user?.email ?? '';
    final initial = username.isNotEmpty ? username[0].toUpperCase() : 'U';

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        _buildSignedInHeader(initial, username, email),
        const SizedBox(height: 20),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildSectionHeader('ACCOUNT'),
              const SizedBox(height: 8),
              RepaintBoundary(
                child: _buildMenuCard([
                  _MenuItem(Icons.person_outline, 'My Account', _goToMyAccount),
                  _MenuItem(Icons.settings_outlined, 'Settings', _goToSettings),
                  _MenuItem(
                    Icons.bookmark_border,
                    'Saved Routes',
                    _openSavedRoutes,
                  ),
                  _MenuItem(
                    Icons.place_outlined,
                    'Saved Locations',
                    _openSavedLocations,
                  ),
                  _MenuItem(
                    Icons.history,
                    'Commute History',
                    _openCommuteHistory,
                  ),
                ]),
              ),
              const SizedBox(height: 20),
              _buildSectionHeader('REPORTS'),
              const SizedBox(height: 8),
              RepaintBoundary(
                child: _buildMenuCard([
                  _MenuItem(
                    Icons.flag_outlined,
                    'Report an Issue',
                    _goToReports,
                    iconColor: ParaColors.red,
                  ),
                ]),
              ),
              const SizedBox(height: 20),
              _buildSectionHeader('MORE'),
              const SizedBox(height: 8),
              RepaintBoundary(
                child: _buildMenuCard([
                  _MenuItem(
                    Icons.school_outlined,
                    'App Tutorial',
                    _goToTutorial,
                    tourKey: GuidedTourTargets.profileTutorial,
                  ),
                  _MenuItem(
                    Icons.chat_bubble_outline,
                    'Help & Support',
                    _showHelpDialog,
                  ),
                  _MenuItem(
                    Icons.description_outlined,
                    'Terms of Service',
                    _goToTerms,
                  ),
                  _MenuItem(Icons.lock_outline, 'Privacy Policy', _goToPrivacy),
                ]),
              ),
              const SizedBox(height: 20),
              _buildSignOutButton(),
              const SizedBox(height: 32),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSignedInHeader(String initial, String username, String email) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
      decoration: const BoxDecoration(
        color: ParaColors.primary,
        borderRadius: BorderRadius.only(
          bottomLeft: Radius.circular(32),
          bottomRight: Radius.circular(32),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black12,
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(4),
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white,
              boxShadow: [
                BoxShadow(
                  color: Colors.black12,
                  blurRadius: 8,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            child: CircleAvatar(
              radius: 46,
              backgroundColor: Colors.white,
              child: Text(
                initial,
                style: const TextStyle(
                  fontSize: 36,
                  fontWeight: FontWeight.bold,
                  color: ParaColors.primary,
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            '@$username',
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 4),
          Text(
            email,
            style: TextStyle(
              fontSize: 14,
              color: const Color(0xCCFFFFFF), // white @ 80% opacity
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSignOutButton() {
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        onPressed: () async {
          await Supabase.instance.client.auth.signOut();
        },
        icon: const Icon(Icons.logout),
        label: const Text(
          'Sign Out',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
        ),
        style: OutlinedButton.styleFrom(
          foregroundColor: ParaColors.red,
          side: const BorderSide(color: ParaColors.red),
          padding: const EdgeInsets.symmetric(vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    );
  }

  // ─── Shared ──────────────────────────────────────────────────────────────────

  Widget _buildSectionHeader(String title) {
    return Text(
      title,
      style: const TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w600,
        color: ParaColors.textSecondary,
        letterSpacing: 0.8,
      ),
    );
  }

  Widget _buildMenuCard(List<_MenuItem> items) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: const Color(0x0A000000), // black @ 4% opacity
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          for (int i = 0; i < items.length; i++) ...[
            KeyedSubtree(
              key: items[i].tourKey,
              child: ListTile(
                leading: Icon(
                  items[i].icon,
                  color: items[i].iconColor ?? ParaColors.textSecondary,
                ),
                title: Text(
                  items[i].label,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    color: ParaColors.textPrimary,
                  ),
                ),
                trailing: const Icon(
                  Icons.chevron_right,
                  color: ParaColors.textSecondary,
                ),
                onTap: items[i].onTap,
              ),
            ),
            if (i < items.length - 1)
              const Divider(height: 1.0, indent: 52, color: ParaColors.divider),
          ],
        ],
      ),
    );
  }

  // ─── Actions ─────────────────────────────────────────────────────────────────

  void _showHelpDialog() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const _HelpPage()),
    );
  }

  Future<void> _goToTutorial() async {
    final openTour = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Open app tutorial?'),
        content: const Text(
          'This will replay the interactive spotlight tour and briefly switch between the main tabs.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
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
            child: const Text('Start Tour'),
          ),
        ],
      ),
    );

    if (openTour != true || !mounted) return;
    guidedTourRequestNotifier.value++;
  }

  void _goToTerms() => Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => const TermsPage()),
  );
  void _goToPrivacy() => Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => const PrivacyPage()),
  );
  void _goToReports() => Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => const ReportsPage()),
  );

  void _goToMyAccount() {
    if (_user == null) return;
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => MyAccountPage(user: _user!)),
    );
  }

  void _goToSettings() => Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => const SettingsPage()),
  );

  void _openSavedRoutes() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const SavedRoutesPage()),
    );
  }

  void _openSavedLocations() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const SavedLocationsPage()),
    );
  }

  void _openCommuteHistory() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const _CommuteHistoryPage()),
    );
  }
}

// ─── Helper ───────────────────────────────────────────────────────────────────

class _MenuItem {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? iconColor;
  final Key? tourKey;

  const _MenuItem(
    this.icon,
    this.label,
    this.onTap, {
    this.iconColor,
    this.tourKey,
  });
}

// ─── Help Page ────────────────────────────────────────────────────────────────

class _HelpPage extends StatelessWidget {
  const _HelpPage();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: const BackButton(color: Colors.white),
        title: const Text(
          'Help & Support',
          style: TextStyle(color: Colors.white),
        ),
        backgroundColor: ParaColors.primary,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 40),
        children: [
          // Hero card
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [ParaColors.primary, Color(0xFF1E40AF)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white.withAlpha(38),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.directions_bus,
                        color: Colors.white,
                        size: 28,
                      ),
                    ),
                    const SizedBox(width: 14),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Para',
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'PUV Navigation App',
                            style: TextStyle(
                              fontSize: 13,
                              color: Color(0xCCFFFFFF),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                const Text(
                  'Find the best public transit routes across Cavite and Metro Manila. '
                  'Para covers jeepneys, buses, trains, and tricycles.',
                  style: TextStyle(
                    fontSize: 14,
                    color: Color(0xE6FFFFFF),
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          _helpSection('Getting Started', Icons.play_circle_outline, [
            _helpItem(
              '1.',
              'Open the Commute tab and enter your origin and destination.',
            ),
            _helpItem(
              '2.',
              'Para will calculate the best PUV routes for you — fastest, cheapest, and least transfers.',
            ),
            _helpItem(
              '3.',
              'Tap a route option to see the step-by-step journey with fares and walking directions.',
            ),
            _helpItem('4.', 'Tap "Start commute" to begin live navigation.'),
          ]),
          const SizedBox(height: 16),

          _helpSection('Features', Icons.star_outline, [
            _helpItem(
              '🗺️',
              'Commute — Find multi-leg PUV routes between any two points.',
            ),
            _helpItem(
              '🚌',
              'Routes — Browse all available jeepney, bus, train, and tricycle routes.',
            ),
            _helpItem(
              '📍',
              'Live location sharing — Share your real-time location with family or friends.',
            ),
            _helpItem(
              '⭐',
              'Favourites — Save frequently used routes for quick access.',
            ),
            _helpItem(
              '🚦',
              'Traffic layer — See real-time traffic conditions on the map.',
            ),
          ]),
          const SizedBox(height: 16),

          _helpSection('Fare Discounts', Icons.discount_outlined, [
            _helpItem('Regular', 'Standard LTFRB fare rates.'),
            _helpItem(
              'Student',
              '20% discount on road PUVs, 50% on rail (with valid ID).',
            ),
            _helpItem(
              'Senior / PWD',
              '20% discount on all PUVs (with valid ID).',
            ),
          ]),
          const SizedBox(height: 16),

          _helpSection('Troubleshooting', Icons.build_outlined, [
            _helpItem(
              '•',
              'If routes don\'t load, check your internet connection and tap Retry.',
            ),
            _helpItem(
              '•',
              'If your location isn\'t detected, make sure GPS is enabled and location permission is granted.',
            ),
            _helpItem(
              '•',
              'If fare estimates seem off, go to Settings and verify your commuter type is set correctly.',
            ),
            _helpItem(
              '•',
              'For map issues, try closing and reopening the app.',
            ),
          ]),
          const SizedBox(height: 16),

          _helpSection('Contact Us', Icons.mail_outline, [
            _helpItem('Email', 'support.para@gmail.com'),
            _helpItem('', 'We typically respond within 24–48 hours.'),
          ]),
        ],
      ),
    );
  }

  Widget _helpSection(String title, IconData icon, List<Widget> children) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A000000),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Row(
              children: [
                Icon(icon, size: 20, color: ParaColors.primary),
                const SizedBox(width: 10),
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: ParaColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: ParaColors.divider),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(children: children),
          ),
        ],
      ),
    );
  }

  Widget _helpItem(String bullet, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (bullet.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Text(
                bullet,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: ParaColors.primary,
                ),
              ),
            ),
          ],
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 14,
                color: ParaColors.textSecondary,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Commute History Page ─────────────────────────────────────────────────────

class _CommuteHistoryPage extends StatefulWidget {
  const _CommuteHistoryPage();

  @override
  State<_CommuteHistoryPage> createState() => _CommuteHistoryPageState();
}

class _CommuteHistoryPageState extends State<_CommuteHistoryPage> {
  List<CommuteHistoryEntry> _history = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final entries = await CommuteHistoryService.load();
    if (mounted) {
      setState(() {
        _history = entries;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: const BackButton(color: Colors.white),
        title: const Text(
          'Commute History',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        backgroundColor: ParaColors.primary,
        elevation: 0,
        actions: [
          if (!_loading && _history.isNotEmpty)
            TextButton(
              onPressed: () async {
                final confirm = await showDialog<bool>(
                  context: context,
                  builder: (_) => AlertDialog(
                    title: const Text('Clear History?'),
                    content: const Text('This cannot be undone.'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('Cancel'),
                      ),
                      TextButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text(
                          'Clear',
                          style: TextStyle(color: ParaColors.red),
                        ),
                      ),
                    ],
                  ),
                );
                if (confirm == true) {
                  await CommuteHistoryService.clear();
                  _load();
                }
              },
              child: const Text(
                'Clear',
                style: TextStyle(color: Colors.white70),
              ),
            ),
        ],
      ),
      backgroundColor: ParaColors.surface,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _history.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'No commutes yet.\nComplete a commute to see your history here.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: ParaColors.textTertiary,
                    fontSize: 14,
                  ),
                ),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: _history.length,
              itemBuilder: (context, i) => _buildCard(_history[i]),
            ),
    );
  }

  Widget _buildCard(CommuteHistoryEntry entry) {
    final dateStr =
        '${entry.commutedAt.day}/${entry.commutedAt.month}/${entry.commutedAt.year}';
    final timeStr =
        '${entry.commutedAt.hour.toString().padLeft(2, '0')}:${entry.commutedAt.minute.toString().padLeft(2, '0')}';
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: ParaColors.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.trip_origin,
                  size: 14,
                  color: ParaColors.green,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    entry.originName.split(',').first,
                    style: const TextStyle(
                      fontSize: 13,
                      color: ParaColors.textSecondary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: Container(height: 12, width: 2, color: ParaColors.border),
            ),
            Row(
              children: [
                const Icon(Icons.location_on, size: 14, color: ParaColors.red),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    entry.destinationName.split(',').first,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: ParaColors.textPrimary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(
                  Icons.schedule,
                  size: 12,
                  color: ParaColors.textTertiary,
                ),
                const SizedBox(width: 4),
                Text(
                  '$dateStr at $timeStr',
                  style: const TextStyle(
                    fontSize: 11,
                    color: ParaColors.textTertiary,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
