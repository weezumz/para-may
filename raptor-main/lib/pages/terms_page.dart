import 'package:flutter/material.dart';
import '../ui/para_colors.dart';

class TermsPage extends StatelessWidget {
  const TermsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: const BackButton(color: Colors.white),
        title: const Text(
          'Terms of Service',
          style: TextStyle(color: Colors.white),
        ),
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
                    Icon(
                      Icons.gavel_rounded,
                      color: ParaColors.primary,
                      size: 22,
                    ),
                    SizedBox(width: 10),
                    Text(
                      'Terms of Service',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: ParaColors.textPrimary,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 8),
                Text(
                  'Effective: April 2026',
                  style: TextStyle(
                    fontSize: 13,
                    color: ParaColors.textSecondary,
                  ),
                ),
                SizedBox(height: 6),
                Text(
                  'By using Para, you agree to these terms. Please read them carefully.',
                  style: TextStyle(
                    fontSize: 14,
                    color: ParaColors.textSecondary,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          _card(
            '1. Acceptance of Terms',
            Icons.check_circle_outline,
            'By accessing or using the Para application, you agree to be bound by these Terms of Service. '
                'If you do not agree to these terms, please do not use our service.',
          ),

          _card(
            '2. Description of Service',
            Icons.directions_bus_outlined,
            'Para is a public utility vehicle (PUV) navigation application that helps commuters in the Philippines '
                'find routes, estimate fares, and navigate using public transportation including jeepneys, buses, trains, '
                'and tricycles. The app currently uses public GTFS transit data published by Sakay.ph, together with '
                'mapping and routing services from third-party providers.',
          ),

          _cardWithBullets(
            '3. Accuracy of Information',
            Icons.info_outline,
            'Para provides route and fare information based on available data, which may not always reflect '
                'real-time conditions. We do not guarantee:',
            [
              'The accuracy of route information',
              'Real-time vehicle availability',
              'Current fare rates (subject to LTFRB changes)',
              'Traffic or schedule updates',
            ],
            footer:
                'Always verify critical information with official sources or transport operators.',
          ),

          _card(
            '4. Location Services',
            Icons.location_on_outlined,
            'Para may request access to your device\'s location to provide accurate route suggestions and '
                'navigation. Location data is processed locally on your device and is not stored on our servers '
                'unless you explicitly use the Live Location Sharing feature.',
          ),

          _cardWithBullets(
            '5. Live Location Sharing',
            Icons.share_location_outlined,
            'The Live Location Sharing feature allows you to voluntarily share your real-time location with '
                'people you choose. By using this feature:',
            [
              'You consent to sharing your location data',
              'Shared location is accessible only via a unique link you generate',
              'Sharing sessions expire automatically after 2 hours',
              'You can stop sharing at any time',
            ],
          ),

          _cardWithBullets(
            '6. User Accounts',
            Icons.person_outline,
            'You may create an account to access additional features. You are responsible for:',
            [
              'Maintaining the confidentiality of your credentials',
              'All activity that occurs under your account',
              'Providing accurate registration information',
            ],
            footer:
                'We reserve the right to suspend accounts that violate these terms.',
          ),

          _cardWithBullets(
            '7. Prohibited Uses',
            Icons.block_outlined,
            'You agree not to:',
            [
              'Use Para for any unlawful purpose',
              'Attempt to reverse-engineer or tamper with the application',
              'Use the app to harass, stalk, or harm others',
              'Misuse the location sharing feature to deceive others',
            ],
          ),

          _card(
            '8. Intellectual Property',
            Icons.copyright_outlined,
            'Para and its original content, features, and functionality are owned by the Para development team. '
                'Transit data is currently sourced from Sakay.ph public GTFS feeds. Map tiles and routing services '
                'are provided by Mapbox under their respective licenses. Sakay.ph and Mapbox retain ownership of '
                'their own data, content, trademarks, and services.',
          ),

          _card(
            '9. Disclaimers',
            Icons.warning_amber_outlined,
            'Para is provided "as is" without warranties of any kind, either express or implied. We disclaim all '
                'warranties including merchantability, fitness for a particular purpose, and non-infringement.',
          ),

          _card(
            '10. Limitation of Liability',
            Icons.shield_outlined,
            'To the maximum extent permitted by law, Para and its developers shall not be liable for any indirect, '
                'incidental, special, consequential, or punitive damages resulting from your use of the service.',
          ),

          _card(
            '11. Changes to Terms',
            Icons.update_outlined,
            'We reserve the right to modify these terms at any time. We will notify users of significant changes '
                'through the app. Continued use of Para after changes constitutes acceptance of the new terms.',
          ),

          _card(
            '12. Governing Law',
            Icons.account_balance_outlined,
            'These terms shall be governed by and construed in accordance with the laws of the Republic of the '
                'Philippines, without regard to its conflict of law provisions.',
          ),

          _card(
            '13. Contact',
            Icons.mail_outline,
            'If you have questions about these Terms, please contact us at:\n\nsupport.para@gmail.com',
          ),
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
          Row(
            children: [
              Icon(icon, size: 18, color: ParaColors.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: ParaColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            body,
            style: const TextStyle(
              fontSize: 14,
              color: ParaColors.textSecondary,
              height: 1.6,
            ),
          ),
        ],
      ),
    );
  }

  static Widget _cardWithBullets(
    String title,
    IconData icon,
    String intro,
    List<String> bullets, {
    String? footer,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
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
          Row(
            children: [
              Icon(icon, size: 18, color: ParaColors.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: ParaColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            intro,
            style: const TextStyle(
              fontSize: 14,
              color: ParaColors.textSecondary,
              height: 1.6,
            ),
          ),
          const SizedBox(height: 10),
          for (final b in bullets)
            Padding(
              padding: const EdgeInsets.only(left: 8, bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '•  ',
                    style: TextStyle(
                      fontSize: 14,
                      color: ParaColors.primary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      b,
                      style: const TextStyle(
                        fontSize: 14,
                        color: ParaColors.textSecondary,
                        height: 1.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (footer != null) ...[
            const SizedBox(height: 8),
            Text(
              footer,
              style: const TextStyle(
                fontSize: 13,
                color: ParaColors.textSecondary,
                fontStyle: FontStyle.italic,
                height: 1.5,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
