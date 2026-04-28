import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import '../ui/para_colors.dart';
import '../services/commuter_prefs_service.dart';
import '../services/supabase_gtfs_service.dart';
import '../services/transit_engine_service.dart';
import '../main.dart' show supabase;

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool _loaded = false;
  String _commuterType = 'regular';
  bool _deletingAccount = false;

  static const _commuterOptions = [
    ('regular', 'Regular', 'Standard LTFRB fare rates'),
    ('student', 'Student', '20% discount on road PUVs, 50% on rail (with valid ID)'),
    ('senior', 'Senior Citizen', '20% discount on all PUV fares'),
    ('pwd', 'PWD', '20% discount on all PUV fares'),
  ];

  @override
  void initState() {
    super.initState();
    CommuterPrefsService.getCommuterType().then((t) {
      if (mounted) setState(() { _commuterType = t; _loaded = true; });
    });
  }

  Future<void> _setType(String type) async {
    await CommuterPrefsService.setCommuterType(type);
    if (mounted) setState(() => _commuterType = type);
  }

  Future<void> _clearCache() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Clear cached data?'),
        content: const Text(
          'Transit data will be re-downloaded from the server on next launch. '
          'This won\'t delete your saved routes or account.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear', style: TextStyle(color: ParaColors.red)),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    final dir = await getApplicationDocumentsDirectory();
    const files = [
      'gtfs_stops.json', 'gtfs_routes.json', 'gtfs_trips.json',
      'gtfs_stop_times.json', 'gtfs_shapes.json', 'gtfs_cache_version.txt',
    ];
    for (final name in files) {
      final f = File('${dir.path}/$name');
      if (await f.exists()) await f.delete();
    }
    SupabaseGtfsService().clearMemoryCache();
    TransitEngineService().clear();

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cache cleared. Data will refresh on next launch.')),
      );
    }
  }

  Future<void> _confirmDeleteAccount() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete Account?'),
        content: const Text(
          'This will permanently delete your account and all saved data. '
          'This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: ParaColors.red),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _deletingAccount = true);
    try {
      // Call the server-side function that deletes user data + auth record
      await supabase.rpc('delete_own_account');
      await supabase.auth.signOut();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Your account has been permanently deleted.')),
        );
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error deleting account: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _deletingAccount = false);
    }
  }

  Widget _sectionHeader(String title) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
    child: Text(
      title,
      style: const TextStyle(
        fontSize: 11, fontWeight: FontWeight.w600,
        color: ParaColors.textSecondary, letterSpacing: 0.8,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final isSignedIn = supabase.auth.currentUser != null;

    return Scaffold(
      appBar: AppBar(
        leading: const BackButton(color: Colors.white),
        title: const Text('Settings', style: TextStyle(color: Colors.white)),
        backgroundColor: ParaColors.primary,
        elevation: 0,
      ),
      backgroundColor: ParaColors.surface,
      body: _loaded
          ? ListView(
              children: [
                _sectionHeader('FARE TYPE'),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  child: Text(
                    'Student, Senior Citizen, and PWD riders receive a 20% discount on all PUV fares.',
                    style: const TextStyle(fontSize: 12, color: ParaColors.textSecondary),
                  ),
                ),
                const SizedBox(height: 8),
                Card(
                  margin: const EdgeInsets.symmetric(horizontal: 16),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  elevation: 0,
                  child: Column(
                    children: [
                      for (int i = 0; i < _commuterOptions.length; i++) ...[
                        ListTile(
                          leading: Icon(
                            _commuterType == _commuterOptions[i].$1
                                ? Icons.radio_button_checked
                                : Icons.radio_button_off,
                            color: _commuterType == _commuterOptions[i].$1
                                ? ParaColors.primary
                                : ParaColors.textSecondary,
                          ),
                          title: Text(
                            _commuterOptions[i].$2,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                              color: _commuterType == _commuterOptions[i].$1
                                  ? ParaColors.primary
                                  : ParaColors.textPrimary,
                            ),
                          ),
                          subtitle: Text(
                            _commuterOptions[i].$3,
                            style: const TextStyle(fontSize: 12, color: ParaColors.textTertiary),
                          ),
                          onTap: () => _setType(_commuterOptions[i].$1),
                        ),
                        if (i < _commuterOptions.length - 1)
                          const Divider(height: 1, indent: 52, color: ParaColors.divider),
                      ],
                    ],
                  ),
                ),

                _sectionHeader('DATA'),
                Card(
                  margin: const EdgeInsets.symmetric(horizontal: 16),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  elevation: 0,
                  child: ListTile(
                    leading: const Icon(Icons.delete_outline, color: ParaColors.textSecondary),
                    title: const Text(
                      'Clear cached data',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
                    ),
                    subtitle: const Text(
                      'Free up storage by re-downloading transit data on next launch',
                      style: TextStyle(fontSize: 12, color: ParaColors.textTertiary),
                    ),
                    trailing: const Icon(Icons.chevron_right, color: ParaColors.textSecondary),
                    onTap: _clearCache,
                  ),
                ),

                if (isSignedIn) ...[
                  _sectionHeader('ACCOUNT'),
                  Card(
                    margin: const EdgeInsets.symmetric(horizontal: 16),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    elevation: 0,
                    child: ListTile(
                      leading: const Icon(Icons.delete_forever_outlined, color: ParaColors.red),
                      title: const Text(
                        'Delete Account',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: ParaColors.red),
                      ),
                      subtitle: const Text(
                        'Permanently remove your account and data',
                        style: TextStyle(fontSize: 12, color: ParaColors.textTertiary),
                      ),
                      trailing: _deletingAccount
                          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.chevron_right, color: ParaColors.red),
                      onTap: _deletingAccount ? null : _confirmDeleteAccount,
                    ),
                  ),
                ],
                const SizedBox(height: 32),
              ],
            )
          : const Center(child: CircularProgressIndicator()),
    );
  }
}
