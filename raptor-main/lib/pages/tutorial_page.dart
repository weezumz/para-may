import 'package:flutter/material.dart';
import '../ui/guided_tour.dart';
import '../ui/para_colors.dart';

class TutorialPage extends StatelessWidget {
  const TutorialPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: const BackButton(color: Colors.white),
        title: const Text(
          'App Tutorial',
          style: TextStyle(color: Colors.white),
        ),
        backgroundColor: ParaColors.primary,
        elevation: 0,
      ),
      backgroundColor: ParaColors.surface,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 40),
        children: [
          // Hero banner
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
            child: const Row(
              children: [
                Icon(Icons.school_rounded, color: Colors.white, size: 36),
                SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'How to Use Para',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'A complete guide to every feature in the app.',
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
          ),
          const SizedBox(height: 20),
          _buildInteractiveTourButton(context),
          const SizedBox(height: 20),

          // ── Commute Tab ──────────────────────────────────────────────────
          _section(
            icon: Icons.directions_bus_rounded,
            title: 'Commute Tab',
            color: ParaColors.primary,
            steps: const [
              _Step(
                icon: Icons.touch_app_outlined,
                label: 'Open the Commute tab',
                detail: 'Tap the bus icon in the bottom navigation bar.',
              ),
              _Step(
                icon: Icons.trip_origin,
                label: 'Set your origin',
                detail:
                    'Tap "Choose starting point" and type your address — or tap the locate icon (📍) to fill in your current GPS location automatically.',
              ),
              _Step(
                icon: Icons.location_on_outlined,
                label: 'Set your destination',
                detail:
                    'Tap "Choose destination" and type where you\'re going.',
              ),
              _Step(
                icon: Icons.swap_vert,
                label: 'Swap origin & destination',
                detail:
                    'Tap the swap arrows button between the two fields to instantly reverse your trip.',
              ),
              _Step(
                icon: Icons.bookmark_outline,
                label: 'Use saved addresses',
                detail:
                    'If you\'ve saved Home, Work, or School addresses in Settings, they appear as quick-tap shortcuts below the search fields.',
              ),
            ],
          ),
          const SizedBox(height: 14),

          // ── Route Results ────────────────────────────────────────────────
          _section(
            icon: Icons.alt_route,
            title: 'Understanding Route Results',
            color: const Color(0xFF0891B2),
            steps: const [
              _Step(
                icon: Icons.layers_outlined,
                label: 'Multiple route options',
                detail:
                    'Para shows several routes ranked by travel time, estimated fare, and number of transfers. Scroll to compare them.',
              ),
              _Step(
                icon: Icons.info_outline,
                label: 'Reading a route card',
                detail:
                    'Each card shows the total travel time, estimated fare, number of vehicle changes, and the transit lines used (e.g. Jeepney 01 Bacoor–Pasay → MRT-3).',
              ),
              _Step(
                icon: Icons.map_outlined,
                label: 'See the route on the map',
                detail:
                    'Tap any route card to expand a full map view showing the path, stops, and walking segments.',
              ),
              _Step(
                icon: Icons.payments_outlined,
                label: 'Fare estimates',
                detail:
                    'Fares are based on LTFRB published rates and adjust automatically for your commuter type (student, senior, or PWD discounts applied if set).',
              ),
            ],
          ),
          const SizedBox(height: 14),

          // ── Navigation Mode ──────────────────────────────────────────────
          _section(
            icon: Icons.navigation_rounded,
            title: 'Navigation Mode',
            color: const Color(0xFF059669),
            steps: const [
              _Step(
                icon: Icons.play_circle_outline,
                label: 'Start a commute',
                detail:
                    'Tap "Start Commute" on the expanded route card. The app enters navigation mode and zooms the map to your first leg.',
              ),
              _Step(
                icon: Icons.directions_outlined,
                label: 'Follow the on-screen instruction',
                detail:
                    'A banner at the top tells you what to do — e.g. "Board Jeepney 01 Bacoor–Pasay at Stop A". The map highlights the path for the current leg.',
              ),
              _Step(
                icon: Icons.arrow_forward_ios_rounded,
                label: '"Next Step" button',
                detail:
                    'Tap "Next Step" once you\'ve boarded and are ready to move to the next leg. The map advances to the next vehicle or walking segment.',
              ),
              _Step(
                icon: Icons.check_circle_outline,
                label: '"I\'ve Arrived" button',
                detail:
                    'On the final leg, tap "I\'ve Arrived" to end the commute. The app will ask for quick feedback and log the trip to your history.',
              ),
              _Step(
                icon: Icons.help_outline,
                label: '"Can\'t find this vehicle?" button',
                detail:
                    'If the PUV for your current leg isn\'t available, tap this button to see alternative routes for the remaining journey.',
              ),
              _Step(
                icon: Icons.close,
                label: 'Exit navigation',
                detail:
                    'Tap the X button in the top-right corner at any time to stop navigation and return to the route planning screen.',
              ),
            ],
          ),
          const SizedBox(height: 14),

          // ── Routes Tab ───────────────────────────────────────────────────
          _section(
            icon: Icons.route,
            title: 'Routes Tab',
            color: const Color(0xFF7C3AED),
            steps: const [
              _Step(
                icon: Icons.touch_app_outlined,
                label: 'Open the Routes tab',
                detail: 'Tap the route icon in the bottom navigation bar.',
              ),
              _Step(
                icon: Icons.search,
                label: 'Search for a route',
                detail:
                    'Type a route name, number, or destination in the search bar at the top (e.g. "Bacoor" or "MRT-3").',
              ),
              _Step(
                icon: Icons.filter_list,
                label: 'Filter by vehicle type',
                detail:
                    'Use the filter chips just below the search bar to show only Jeepney, Bus, Train, or Tricycle routes.',
              ),
              _Step(
                icon: Icons.favorite_border,
                label: 'Save a favourite route',
                detail:
                    'Tap the heart icon ♡ on any route card to save it. Saved routes appear at the top for quick access.',
              ),
              _Step(
                icon: Icons.near_me_outlined,
                label: 'Nearby routes',
                detail:
                    'Routes that pass within 1 km of your current location are highlighted in a "Nearby" section at the top of the list.',
              ),
              _Step(
                icon: Icons.map_outlined,
                label: 'View a route on the map',
                detail:
                    'Tap any route card to open a full map view showing all stops and the route path.',
              ),
            ],
          ),
          const SizedBox(height: 14),

          // ── Map Features ─────────────────────────────────────────────────
          _section(
            icon: Icons.map_rounded,
            title: 'Map Features',
            color: const Color(0xFFD97706),
            steps: const [
              _Step(
                icon: Icons.traffic_outlined,
                label: 'Traffic layer',
                detail:
                    'Tap the traffic light icon in the top-right corner of the map to toggle a live traffic overlay. Green = clear, orange = slow, red = heavy.',
              ),
              _Step(
                icon: Icons.share_location_outlined,
                label: 'Share your location',
                detail:
                    'Tap the share icon in the top-right corner to generate a live-tracking link. Send it to anyone — they can open it in a browser to see your real-time position. Sharing auto-expires after 2 hours.',
              ),
              _Step(
                icon: Icons.my_location,
                label: 'Re-centre the map',
                detail:
                    'Tap the locate-me button to snap the map back to your current GPS position at any time.',
              ),
            ],
          ),
          const SizedBox(height: 14),

          // ── Profile & Settings ───────────────────────────────────────────
          _section(
            icon: Icons.manage_accounts_rounded,
            title: 'Profile & Settings',
            color: const Color(0xFFDB2777),
            steps: const [
              _Step(
                icon: Icons.tune,
                label: 'Set your commuter type',
                detail:
                    'Go to Profile → Settings → Commuter Type. Choose Regular, Student, Senior, or PWD. This automatically applies the correct discount to every fare estimate.',
              ),
              _Step(
                icon: Icons.bookmark_border,
                label: 'Saved Routes',
                detail:
                    'Profile → Saved Routes shows all routes you\'ve starred. Tap one to jump straight to its map view.',
              ),
              _Step(
                icon: Icons.history,
                label: 'Commute History',
                detail:
                    'Profile → Commute History shows a log of every trip you\'ve completed. Requires signing in to persist across sessions.',
              ),
              _Step(
                icon: Icons.flag_outlined,
                label: 'Report an Issue',
                detail:
                    'Found a wrong route or incorrect fare? Go to Profile → Report an Issue to send a report directly to the Para team.',
              ),
              _Step(
                icon: Icons.person_add_outlined,
                label: 'Create an account',
                detail:
                    'Sign in or create a free account to sync your saved routes, commute history, and settings across devices.',
              ),
            ],
          ),
          const SizedBox(height: 14),

          // ── Fare Discounts ───────────────────────────────────────────────
          _section(
            icon: Icons.discount_outlined,
            title: 'Fare Discounts',
            color: const Color(0xFF0D9488),
            steps: const [
              _Step(
                icon: Icons.person_outline,
                label: 'Regular',
                detail:
                    'Standard LTFRB-published fare rates. No discount applied.',
              ),
              _Step(
                icon: Icons.school_outlined,
                label: 'Student',
                detail:
                    '20% discount on road PUVs (jeepneys & buses) and 50% discount on rail (MRT/LRT). Valid school ID required when boarding.',
              ),
              _Step(
                icon: Icons.elderly,
                label: 'Senior Citizen',
                detail:
                    '20% discount on all PUVs including trains. Valid Senior Citizen ID required when boarding.',
              ),
              _Step(
                icon: Icons.accessible,
                label: 'Person with Disability (PWD)',
                detail:
                    '20% discount on all PUVs. Valid PWD ID required when boarding.',
              ),
              _Step(
                icon: Icons.settings_outlined,
                label: 'How to apply your discount',
                detail:
                    'Go to Profile → Settings → Commuter Type and select your category. Para will apply the correct discount automatically to all fare estimates.',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildInteractiveTourButton(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton.icon(
        onPressed: () {
          Navigator.of(context).pop();
          Future<void>.delayed(const Duration(milliseconds: 220), () {
            guidedTourRequestNotifier.value++;
          });
        },
        icon: const Icon(Icons.tips_and_updates_outlined),
        label: const Text('Start Interactive Tour'),
        style: ElevatedButton.styleFrom(
          backgroundColor: ParaColors.textPrimary,
          foregroundColor: ParaColors.gold,
          padding: const EdgeInsets.symmetric(vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    );
  }

  static Widget _section({
    required IconData icon,
    required String title,
    required Color color,
    required List<_Step> steps,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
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
          // Section header
          Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.08),
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(16),
              ),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, size: 20, color: color),
                ),
                const SizedBox(width: 12),
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
              ],
            ),
          ),
          // Steps
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              children: [
                for (int i = 0; i < steps.length; i++) ...[
                  _buildStep(steps[i], stepNumber: i + 1, accentColor: color),
                  if (i < steps.length - 1)
                    Padding(
                      padding: const EdgeInsets.only(left: 18),
                      child: Container(
                        height: 16,
                        width: 2,
                        color: const Color(0xFFE5E7EB),
                        margin: const EdgeInsets.symmetric(vertical: 2),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  static Widget _buildStep(
    _Step step, {
    required int stepNumber,
    required Color accentColor,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: accentColor.withValues(alpha: 0.1),
            shape: BoxShape.circle,
          ),
          child: Icon(step.icon, size: 18, color: accentColor),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  step.label,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: ParaColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  step.detail,
                  style: const TextStyle(
                    fontSize: 13,
                    color: ParaColors.textSecondary,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _Step {
  final IconData icon;
  final String label;
  final String detail;
  const _Step({required this.icon, required this.label, required this.detail});
}
