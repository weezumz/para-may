import 'package:flutter/material.dart';
import '../ui/para_colors.dart';
import '../main.dart' show supabase;

class ReportsPage extends StatefulWidget {
  final String? prefilledRoute;
  const ReportsPage({super.key, this.prefilledRoute});

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  String _category = 'Wrong Route Info';
  final _detailsCtrl = TextEditingController();
  bool _loading = false;
  bool _submitted = false;

  static const _categories = [
    'Wrong Route Info',
    'Missing Route',
    'Fare Discrepancy',
    'Road Obstruction / Heavy Traffic',
    'App Bug',
    'Safety Concern',
    'Other',
  ];

  @override
  void dispose() {
    _detailsCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final details = _detailsCtrl.text.trim();
    if (details.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please describe the issue.')),
      );
      return;
    }
    setState(() => _loading = true);
    try {
      await supabase.from('reports').insert({
        'category': _category,
        'description': details,
        if (widget.prefilledRoute != null) 'route_name': widget.prefilledRoute,
        'user_id': supabase.auth.currentUser?.id,
        'created_at': DateTime.now().toIso8601String(),
      });
      if (mounted) setState(() => _submitted = true);
    } catch (e) {
      debugPrint('Error submitting report: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to submit: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Reports',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        backgroundColor: Colors.white,
        foregroundColor: ParaColors.textPrimary,
        elevation: 0,
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(height: 1, color: ParaColors.divider),
        ),
      ),
      backgroundColor: ParaColors.surface,
      body: _submitted ? _buildSuccess() : _buildForm(),
    );
  }

  Widget _buildForm() {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const SizedBox(height: 8),
        const Text(
          'Report an Issue',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.bold,
            color: ParaColors.textPrimary,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Help us improve Para by reporting inaccurate routes, bugs, or safety concerns.',
          style: TextStyle(fontSize: 14, color: ParaColors.textSecondary),
        ),
        if (widget.prefilledRoute != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: ParaColors.red.withValues(alpha: 0.07),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: ParaColors.red.withValues(alpha: 0.25)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.flag_outlined,
                  size: 16,
                  color: ParaColors.red,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Reporting issue on: ${widget.prefilledRoute}',
                    style: const TextStyle(
                      fontSize: 13,
                      color: ParaColors.red,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 28),
        const Text(
          'CATEGORY',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: ParaColors.textSecondary,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 8),
        Card(
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          elevation: 0,
          child: Column(
            children: [
              for (int i = 0; i < _categories.length; i++) ...[
                ListTile(
                  leading: Icon(
                    _category == _categories[i]
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                    color: _category == _categories[i]
                        ? ParaColors.primary
                        : ParaColors.textSecondary,
                    size: 20,
                  ),
                  title: Text(
                    _categories[i],
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: _category == _categories[i]
                          ? ParaColors.primary
                          : ParaColors.textPrimary,
                    ),
                  ),
                  onTap: () => setState(() => _category = _categories[i]),
                  dense: true,
                ),
                if (i < _categories.length - 1)
                  const Divider(
                    height: 1,
                    indent: 52,
                    color: ParaColors.divider,
                  ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 24),
        const Text(
          'DETAILS',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: ParaColors.textSecondary,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _detailsCtrl,
          maxLines: 5,
          maxLength: 500,
          decoration: InputDecoration(
            hintText: 'Describe the issue in detail…',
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
              borderSide: const BorderSide(
                color: ParaColors.primary,
                width: 1.5,
              ),
            ),
          ),
        ),
        const SizedBox(height: 24),
        SizedBox(
          width: double.infinity,
          height: 50,
          child: ElevatedButton(
            onPressed: _loading ? null : _submit,
            style: ElevatedButton.styleFrom(
              backgroundColor: ParaColors.primary,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: _loading
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Text(
                    'Submit Report',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
          ),
        ),
        const SizedBox(height: 32),
      ],
    );
  }

  Widget _buildSuccess() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: const BoxDecoration(
                color: ParaColors.greenLight,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.check_circle_outline,
                size: 36,
                color: ParaColors.green,
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              'Report Submitted!',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: ParaColors.textPrimary,
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'Thank you for helping us improve Para. We\'ll review your report shortly.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                color: ParaColors.textSecondary,
                height: 1.6,
              ),
            ),
            const SizedBox(height: 32),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: () => setState(() {
                  _submitted = false;
                  _detailsCtrl.clear();
                  _category = _categories.first;
                }),
                style: OutlinedButton.styleFrom(
                  foregroundColor: ParaColors.primary,
                  side: const BorderSide(color: ParaColors.primary),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text('Submit Another'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
