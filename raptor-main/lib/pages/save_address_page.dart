import 'dart:async';
import 'package:flutter/material.dart';
import 'address_search_page.dart';
import '../services/places_service.dart';
import '../services/saved_places_service.dart';
import '../widgets/app_text_field.dart';
import '../ui/para_colors.dart';

/// Result returned by [SaveAddressPage].
/// Either [place] is set (saved/updated) or [deleted] is true.
class SavedPlaceAction {
  final SavedPlace? place;
  final bool deleted;
  const SavedPlaceAction.saved(this.place) : deleted = false;
  const SavedPlaceAction.delete() : place = null, deleted = true;
}

class SaveAddressPage extends StatefulWidget {
  final SavedPlaceType type;
  final SavedPlace? existing;
  final bool allowDelete;

  const SaveAddressPage({
    super.key,
    required this.type,
    this.existing,
    this.allowDelete = false,
  });

  @override
  State<SaveAddressPage> createState() => _SaveAddressPageState();
}

class _SaveAddressPageState extends State<SaveAddressPage> {
  late final TextEditingController _nameController;
  final TextEditingController _addressController = TextEditingController();
  final FocusNode _addressFocus = FocusNode();

  AddressResult? _selectedAddress;
  List<PlacesPrediction> _suggestions = [];
  bool _searching = false;
  bool _locating = false;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(
      text: widget.existing?.label ?? widget.type.label,
    );
    if (widget.existing != null) {
      _selectedAddress = widget.existing!.address;
      _addressController.text = widget.existing!.address.name;
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _nameController.dispose();
    _addressController.dispose();
    _addressFocus.dispose();
    super.dispose();
  }

  void _onAddressChanged(String query) {
    _debounce?.cancel();
    setState(() => _selectedAddress = null);
    if (query.trim().length < 3) {
      setState(() => _suggestions = []);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 400), () => _fetchSuggestions(query.trim()));
  }

  Future<void> _fetchSuggestions(String query) async {
    setState(() => _searching = true);
    final results = await PlacesService.autocomplete(query);
    if (mounted) setState(() { _suggestions = results; _searching = false; });
  }

  Future<void> _selectPrediction(PlacesPrediction pred) async {
    setState(() => _searching = true);
    final result = await PlacesService.geocode(pred);
    if (mounted) setState(() => _searching = false);
    if (result != null) {
      setState(() {
        _selectedAddress = result;
        _addressController.text = result.name;
        _suggestions = [];
      });
      _addressFocus.unfocus();
    }
  }

  Future<void> _useCurrentLocation() async {
    setState(() => _locating = true);
    final result = await PlacesService.currentLocation();
    if (mounted) setState(() => _locating = false);
    if (result != null) {
      setState(() {
        _selectedAddress = result;
        _addressController.text = result.name;
        _suggestions = [];
      });
    }
  }

  void _save() {
    final name = _nameController.text.trim();
    if (name.isEmpty || _selectedAddress == null) return;
    final place = SavedPlace(
      type: widget.type,
      label: name,
      address: _selectedAddress!,
    );
    Navigator.pop(context, SavedPlaceAction.saved(place));
  }

  void _delete() {
    Navigator.pop(context, const SavedPlaceAction.delete());
  }

  bool get _canSave =>
      _nameController.text.trim().isNotEmpty && _selectedAddress != null;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
                          backgroundColor: ParaColors.primary,
        foregroundColor: Colors.white,
        title: Text('Save ${widget.type.label}'),
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                // Name field
                Text(
                  'Name *',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 6),
                AppTextField(
                  controller: _nameController,
                  hint: widget.type.label,
                  textCapitalization: TextCapitalization.words,
                  onChanged: (_) => setState(() {}),
                  suffixIcon: _nameController.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear, size: 18),
                          onPressed: () {
                            _nameController.clear();
                            setState(() {});
                          },
                        )
                      : null,
                ),

                const SizedBox(height: 20),

                // Address field
                Text(
                  'Address',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 6),
                AppTextField(
                  controller: _addressController,
                  focusNode: _addressFocus,
                  hint: 'Search for an address',
                  prefixIcon: const Icon(Icons.search),
                  onChanged: _onAddressChanged,
                  suffixIcon: _addressController.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear, size: 18),
                          onPressed: () {
                            _addressController.clear();
                            setState(() {
                              _selectedAddress = null;
                              _suggestions = [];
                            });
                          },
                        )
                      : null,
                ),

                // Confirmed address indicator
                if (_selectedAddress != null && _suggestions.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      children: [
                        Icon(Icons.check_circle, color: scheme.primary, size: 16),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            _selectedAddress!.name,
                            style: TextStyle(fontSize: 12, color: scheme.primary),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),

                const SizedBox(height: 16),

                // Use current location
                OutlinedButton.icon(
                  onPressed: _locating ? null : _useCurrentLocation,
                  icon: _locating
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.my_location, size: 18),
                  label: const Text('Set to Current Location'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),

                // Suggestions
                if (_searching)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_suggestions.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(top: 12),
                    decoration: BoxDecoration(
                      color: scheme.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: scheme.outlineVariant),
                    ),
                    child: ListView.separated(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: _suggestions.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final s = _suggestions[i];
                        return ListTile(
                          leading: const Icon(Icons.location_on_outlined),
                          title: Text(s.description, maxLines: 1, overflow: TextOverflow.ellipsis, softWrap: false),
                          onTap: () => _selectPrediction(s),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),

          // Save / Cancel / Delete buttons
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(context),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: const Text('Cancel'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: _canSave ? _save : null,
                        style: FilledButton.styleFrom(
                                            backgroundColor: ParaColors.primary,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: const Text('Save'),
                      ),
                    ),
                  ],
                ),
                if (widget.allowDelete) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _delete,
                      icon: const Icon(Icons.delete_outline, size: 18),
                      label: const Text('Delete Save'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.red,
                        side: const BorderSide(color: Colors.red),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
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
}
