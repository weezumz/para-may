import 'package:flutter/material.dart';
import '../ui/para_colors.dart';

class PrivacyPage extends StatelessWidget {
  const PrivacyPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: const BackButton(color: Colors.white),
        title: const Text('Privacy Policy', style: TextStyle(color: Colors.white)),
        backgroundColor: ParaColors.primary,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 40),
        children: [
          // Header card
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: const Color(0xFFF0F4FF),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFDCE4F5)),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.lock_outline, color: ParaColors.primary, size: 22),
                    SizedBox(width: 10),
                    Text('Privacy Policy', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: ParaColors.textPrimary)),
                  ],
                ),
                SizedBox(height: 8),
                Text('Effective: April 2026', style: TextStyle(fontSize: 13, color: ParaColors.textSecondary)),
                SizedBox(height: 6),
                Text(
                  'Your privacy is important to us. This policy explains what data Para collects, '
                  'how we use it, and your rights under Philippine law.',
                  style: TextStyle(fontSize: 14, color: ParaColors.textSecondary, height: 1.5),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          _cardWithBullets('1. Information We Collect', Icons.storage_outlined,
              'Para collects minimal information to provide its services:', [
            'Device location (only when you grant permission)',
            'Account information (email, display name) if you create an account',
            'Saved routes and commute preferences stored locally on your device',
            'Anonymous usage data to improve the app (no personally identifiable information)',
          ]),

          _cardWithBullets('2. Live Location Sharing', Icons.share_location_outlined,
              'When you use the Live Location Sharing feature:', [
            'Your GPS coordinates are transmitted to our servers in real time',
            'Location data is linked to a temporary, randomly generated session ID',
            'Sessions automatically expire after 2 hours',
            'Location data is deleted from our servers when the session ends',
            'We do not track or store historical location trails',
          ]),

          _cardWithBullets('3. How We Use Your Information', Icons.assignment_outlined,
              'We use the information we collect to:', [
            'Provide route suggestions based on your current location',
            'Enable the Live Location Sharing feature',
            'Authenticate your account and personalise your experience',
            'Improve the accuracy and performance of the app',
          ], footer: 'We do not sell, trade, or rent your personal information to third parties.'),

          _cardWithBullets('4. Data Sharing', Icons.people_outline,
              'We only share data with third parties in the following circumstances:', [
            'With mapping service providers (Mapbox) to render the in-app map — governed by their privacy policy',
            'When required by law or to protect our legal rights',
            'With your explicit consent',
          ], footer: 'Transit data (routes, stops, schedules) is sourced from publicly available GTFS feeds.'),

          _cardWithBullets('5. Your Rights Under the Data Privacy Act of 2012', Icons.verified_user_outlined,
              'As a user in the Philippines, you have the right to:', [
            'Be informed about how your data is collected and used',
            'Access the personal data we hold about you',
            'Correct inaccurate data',
            'Request deletion of your personal data',
            'Object to the processing of your data',
          ], footer: 'To exercise these rights, contact us at support.para@gmail.com.'),

          _cardWithBullets('6. Data Retention', Icons.schedule_outlined,
              'We retain your data only for as long as necessary:', [
            'Account data: retained until you delete your account',
            'Location sharing sessions: deleted immediately after the session ends',
            'Locally stored data (saved routes, preferences): remains on your device until you clear it or uninstall the app',
          ]),

          _card('7. Children\'s Privacy', Icons.child_care_outlined,
              'Para is not directed to children under 13 years of age. We do not knowingly collect personal '
              'information from children. If you believe we have inadvertently collected information from a child, '
              'please contact us at support.para@gmail.com and we will delete it promptly.'),

          _card('8. Changes to This Policy', Icons.update_outlined,
              'We may update this Privacy Policy from time to time. We will notify you of significant changes '
              'through the app or via email. Your continued use of Para after changes are posted constitutes '
              'your acceptance of the updated policy.'),

          _card('9. Contact Us', Icons.mail_outline,
              'If you have any questions, concerns, or requests regarding this Privacy Policy, '
              'please contact us at:\n\nsupport.para@gmail.com'),
        ],
      ),
    );
  }

  static Widget _card(String title, IconData icon, String body) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: const [BoxShadow(color: Color(0x0A000000), blurRadius: 8, offset: Offset(0, 2))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: ParaColors.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: ParaColors.textPrimary)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(body, style: const TextStyle(fontSize: 14, color: ParaColors.textSecondary, height: 1.6)),
        ],
      ),
    );
  }

  static Widget _cardWithBullets(String title, IconData icon, String intro, List<String> bullets, {String? footer}) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: const [BoxShadow(color: Color(0x0A000000), blurRadius: 8, offset: Offset(0, 2))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: ParaColors.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: ParaColors.textPrimary)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(intro, style: const TextStyle(fontSize: 14, color: ParaColors.textSecondary, height: 1.6)),
          const SizedBox(height: 10),
          for (final b in bullets)
            Padding(
              padding: const EdgeInsets.only(left: 8, bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('•  ', style: TextStyle(fontSize: 14, color: ParaColors.primary, fontWeight: FontWeight.bold)),
                  Expanded(child: Text(b, style: const TextStyle(fontSize: 14, color: ParaColors.textSecondary, height: 1.5))),
                ],
              ),
            ),
          if (footer != null) ...[
            const SizedBox(height: 8),
            Text(footer, style: const TextStyle(fontSize: 13, color: ParaColors.textSecondary, fontStyle: FontStyle.italic, height: 1.5)),
          ],
        ],
      ),
    );
  }
}
