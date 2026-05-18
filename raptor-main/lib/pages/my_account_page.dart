import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../ui/para_colors.dart';
import '../main.dart' show supabase;

class MyAccountPage extends StatefulWidget {
  final User user;
  const MyAccountPage({super.key, required this.user});

  @override
  State<MyAccountPage> createState() => _MyAccountPageState();
}

class _MyAccountPageState extends State<MyAccountPage> {
  late final TextEditingController _usernameCtrl;
  bool _loading = false;
  String? _error;
  String? _success;

  @override
  void initState() {
    super.initState();
    final current = widget.user.userMetadata?['username'] as String? ??
        (widget.user.email ?? '').split('@').first;
    _usernameCtrl = TextEditingController(text: current);
  }

  @override
  void dispose() {
    _usernameCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _usernameCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Display name cannot be empty.');
      return;
    }
    setState(() { _loading = true; _error = null; _success = null; });
    try {
      await supabase.auth.updateUser(
        UserAttributes(data: {'username': name}),
      );
      if (mounted) setState(() => _success = 'Display name updated!');
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'An unexpected error occurred.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: const BackButton(color: Colors.white),
        title: const Text('My Account', style: TextStyle(color: Colors.white)),
        backgroundColor: ParaColors.primary,
        elevation: 0,
      ),
      backgroundColor: ParaColors.surface,
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const SizedBox(height: 8),
          const Text(
            'Email',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ParaColors.textSecondary),
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            decoration: BoxDecoration(
              color: ParaColors.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: ParaColors.border),
            ),
            child: Row(
              children: [
                const Icon(Icons.email_outlined, size: 18, color: ParaColors.textTertiary),
                const SizedBox(width: 10),
                Text(
                  widget.user.email ?? '—',
                  style: const TextStyle(fontSize: 15, color: ParaColors.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            'Display Name',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ParaColors.textSecondary),
          ),
          const SizedBox(height: 6),
          TextField(
            controller: _usernameCtrl,
            style: const TextStyle(fontSize: 15, color: ParaColors.textPrimary),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.alternate_email, size: 18),
              hintText: 'Display name',
              hintStyle: const TextStyle(color: ParaColors.textTertiary),
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: ParaColors.border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: ParaColors.border),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: ParaColors.primary, width: 1.5),
              ),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: ParaColors.redLight,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: ParaColors.red.withValues(alpha: 0.4)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.error_outline, size: 16, color: ParaColors.red),
                  const SizedBox(width: 8),
                  Expanded(child: Text(_error!, style: const TextStyle(fontSize: 13, color: ParaColors.red))),
                ],
              ),
            ),
          ],
          if (_success != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: ParaColors.greenLight,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: ParaColors.green.withValues(alpha: 0.4)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.check_circle_outline, size: 16, color: ParaColors.green),
                  const SizedBox(width: 8),
                  Expanded(child: Text(_success!, style: const TextStyle(fontSize: 13, color: ParaColors.green))),
                ],
              ),
            ),
          ],
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton(
              onPressed: _loading ? null : _save,
              style: ElevatedButton.styleFrom(
                backgroundColor: ParaColors.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: _loading
                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Text('Save Changes', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            ),
          ),
          const SizedBox(height: 32),
        ],
      ),
    );
  }
}
