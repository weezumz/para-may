import 'dart:async';

import 'package:flutter/material.dart';

import '../services/favorites_service.dart';
import '../services/places_service.dart';
import '../services/saved_places_service.dart';
import '../ui/para_colors.dart';
import '../widgets/app_text_field.dart';
import 'address_search_page.dart';
import 'save_address_page.dart';

class SavedLocationsPage extends StatefulWidget {
  const SavedLocationsPage({super.key});

  @override
  State<SavedLocationsPage> createState() => _SavedLocationsPageState();
}

class _SavedLocationsPageState extends State<SavedLocationsPage> {
  Map<String, SavedPlace> _savedPlaces = {};
  List<FavoriteAddress> _favorites = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final results = await Future.wait([
      SavedPlacesService.load(),
      FavoritesService.load(),
    ]);
    if (!mounted) return;
    setState(() {
      _savedPlaces = results[0] as Map<String, SavedPlace>;
      _favorites = results[1] as List<FavoriteAddress>;
      _loading = false;
    });
  }

  Future<void> _editSavedPlace(SavedPlaceType type) async {
    final existing = _savedPlaces[type.key];
    final messenger = ScaffoldMessenger.of(context);
    final result = await Navigator.push<SavedPlaceAction>(
      context,
      MaterialPageRoute(
        builder: (_) => SaveAddressPage(
          type: type,
          existing: existing,
          allowDelete: existing != null,
        ),
      ),
    );

    if (result == null || !mounted) return;

    if (result.deleted) {
      await SavedPlacesService.remove(type);
      setState(() => _savedPlaces.remove(type.key));
      messenger.showSnackBar(
        SnackBar(content: Text('${type.label} removed.')),
      );
      return;
    }

    final place = result.place;
    if (place == null) return;
    await SavedPlacesService.save(type, place);
    setState(() => _savedPlaces[type.key] = place);
    messenger.showSnackBar(
      SnackBar(content: Text('${place.label} saved.')),
    );
  }

  Future<void> _addFavorite() async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await Navigator.push<_FavoriteAddressAction>(
      context,
      MaterialPageRoute(builder: (_) => const _FavoriteAddressEditorPage()),
    );
    if (result?.address == null || !mounted) return;

    await FavoritesService.add(result!.address!);
    setState(() {
      _favorites.removeWhere((f) => f.name == result.address!.name);
      _favorites.insert(0, result.address!);
      if (_favorites.length > 10) _favorites.removeLast();
    });
    messenger.showSnackBar(const SnackBar(content: Text('Favorite added.')));
  }

  Future<void> _editFavorite(FavoriteAddress favorite) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await Navigator.push<_FavoriteAddressAction>(
      context,
      MaterialPageRoute(
        builder: (_) => _FavoriteAddressEditorPage(existing: favorite),
      ),
    );

    if (result == null || !mounted) return;

    if (result.deleted) {
      await FavoritesService.remove(favorite.name);
      setState(() => _favorites.removeWhere((f) => f.name == favorite.name));
      messenger.showSnackBar(
        const SnackBar(content: Text('Favorite removed.')),
      );
      return;
    }

    final updated = result.address;
    if (updated == null) return;
    await FavoritesService.update(favorite.name, updated);
    setState(() {
      _favorites.removeWhere(
        (f) => f.name == favorite.name || f.name == updated.name,
      );
      _favorites.insert(0, updated);
      if (_favorites.length > 10) _favorites.removeLast();
    });
    messenger.showSnackBar(
      const SnackBar(content: Text('Favorite updated.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: const BackButton(color: Colors.white),
        title: const Text(
          'Saved Locations',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        backgroundColor: ParaColors.primary,
        elevation: 0,
        actions: [
          IconButton(
            tooltip: 'Add favorite',
            onPressed: _addFavorite,
            icon: const Icon(
              Icons.add_location_alt_outlined,
              color: Colors.white,
            ),
          ),
        ],
      ),
      backgroundColor: ParaColors.surface,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 32),
                children: [
                  _sectionHeader('SAVED PLACES'),
                  const SizedBox(height: 8),
                  _savedPlacesCard(),
                  const SizedBox(height: 22),
                  _sectionHeader('FAVORITES'),
                  const SizedBox(height: 8),
                  _favoritesCard(),
                ],
              ),
            ),
    );
  }

  Widget _sectionHeader(String title) {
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

  Widget _savedPlacesCard() {
    return _card(
      children: [
        for (int i = 0; i < SavedPlaceType.values.length; i++) ...[
          _savedPlaceTile(SavedPlaceType.values[i]),
          if (i < SavedPlaceType.values.length - 1)
            const Divider(height: 1, indent: 64, color: ParaColors.divider),
        ],
      ],
    );
  }

  Widget _savedPlaceTile(SavedPlaceType type) {
    final place = _savedPlaces[type.key];
    final icon = switch (type) {
      SavedPlaceType.home => Icons.home_outlined,
      SavedPlaceType.work => Icons.work_outline,
      SavedPlaceType.school => Icons.school_outlined,
    };

    return ListTile(
      leading: Icon(icon, color: ParaColors.primary),
      title: Text(
        place?.label ?? type.label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: ParaColors.textPrimary,
        ),
      ),
      subtitle: Text(
        place?.address.name ?? 'Not set',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: place == null
              ? ParaColors.textTertiary
              : ParaColors.textSecondary,
        ),
      ),
      trailing: Icon(
        place == null ? Icons.add : Icons.edit_outlined,
        color: ParaColors.textSecondary,
      ),
      onTap: () => _editSavedPlace(type),
    );
  }

  Widget _favoritesCard() {
    if (_favorites.isEmpty) {
      return _card(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
            child: Column(
              children: [
                const Icon(
                  Icons.star_border,
                  size: 34,
                  color: ParaColors.textTertiary,
                ),
                const SizedBox(height: 8),
                const Text(
                  'No favorite locations yet.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: ParaColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Add one here or star a location while planning a commute.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    color: ParaColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _addFavorite,
                  icon: const Icon(Icons.add_location_alt_outlined, size: 18),
                  label: const Text('Add Favorite'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: ParaColors.primary,
                    side: const BorderSide(color: ParaColors.primary),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    return _card(
      children: [
        for (int i = 0; i < _favorites.length; i++) ...[
          _favoriteTile(_favorites[i]),
          if (i < _favorites.length - 1)
            const Divider(height: 1, indent: 64, color: ParaColors.divider),
        ],
      ],
    );
  }

  Widget _favoriteTile(FavoriteAddress favorite) {
    return ListTile(
      leading: const Icon(Icons.star, color: ParaColors.gold),
      title: Text(
        favorite.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: ParaColors.textPrimary,
        ),
      ),
      subtitle: Text(
        '${favorite.lat.toStringAsFixed(5)}, ${favorite.lon.toStringAsFixed(5)}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: ParaColors.textSecondary),
      ),
      trailing: const Icon(
        Icons.edit_outlined,
        color: ParaColors.textSecondary,
      ),
      onTap: () => _editFavorite(favorite),
    );
  }

  Widget _card({required List<Widget> children}) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: ParaColors.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(children: children),
    );
  }
}

class _FavoriteAddressAction {
  final FavoriteAddress? address;
  final bool deleted;

  const _FavoriteAddressAction.saved(this.address) : deleted = false;
  const _FavoriteAddressAction.delete() : address = null, deleted = true;
}

class _FavoriteAddressEditorPage extends StatefulWidget {
  final FavoriteAddress? existing;

  const _FavoriteAddressEditorPage({this.existing});

  @override
  State<_FavoriteAddressEditorPage> createState() =>
      _FavoriteAddressEditorPageState();
}

class _FavoriteAddressEditorPageState
    extends State<_FavoriteAddressEditorPage> {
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
    final existing = widget.existing;
    if (existing != null) {
      _selectedAddress = AddressResult(
        name: existing.name,
        lat: existing.lat,
        lon: existing.lon,
      );
      _addressController.text = existing.name;
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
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
    _debounce = Timer(
      const Duration(milliseconds: 400),
      () => _fetchSuggestions(query.trim()),
    );
  }

  Future<void> _fetchSuggestions(String query) async {
    setState(() => _searching = true);
    final results = await PlacesService.autocomplete(query);
    if (!mounted) return;
    setState(() {
      _suggestions = results;
      _searching = false;
    });
  }

  Future<void> _selectPrediction(PlacesPrediction prediction) async {
    setState(() => _searching = true);
    final result = await PlacesService.geocode(prediction);
    if (!mounted) return;
    setState(() => _searching = false);
    if (result == null) return;
    setState(() {
      _selectedAddress = result;
      _addressController.text = result.name;
      _suggestions = [];
    });
    _addressFocus.unfocus();
  }

  Future<void> _useCurrentLocation() async {
    setState(() => _locating = true);
    final result = await PlacesService.currentLocation();
    if (!mounted) return;
    setState(() => _locating = false);
    if (result == null) return;
    setState(() {
      _selectedAddress = result;
      _addressController.text = result.name;
      _suggestions = [];
    });
  }

  void _save() {
    final selected = _selectedAddress;
    if (selected == null) return;
    Navigator.pop(
      context,
      _FavoriteAddressAction.saved(
        FavoriteAddress(
          name: selected.name,
          lat: selected.lat,
          lon: selected.lon,
        ),
      ),
    );
  }

  void _delete() {
    Navigator.pop(context, const _FavoriteAddressAction.delete());
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.existing != null;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        leading: const BackButton(color: Colors.white),
        title: Text(
          editing ? 'Edit Favorite' : 'Add Favorite',
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
          ),
        ),
        backgroundColor: ParaColors.primary,
        elevation: 0,
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text(
                  'Location',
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
                  hint: 'Search for a location',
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
                if (_selectedAddress != null && _suggestions.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      children: [
                        Icon(
                          Icons.check_circle,
                          color: scheme.primary,
                          size: 16,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            _selectedAddress!.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 16),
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
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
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
                        final suggestion = _suggestions[i];
                        return ListTile(
                          leading: const Icon(Icons.location_on_outlined),
                          title: Text(
                            suggestion.description,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            softWrap: false,
                          ),
                          onTap: () => _selectPrediction(suggestion),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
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
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: const Text('Cancel'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: _selectedAddress == null ? null : _save,
                        style: FilledButton.styleFrom(
                          backgroundColor: ParaColors.primary,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: const Text('Save'),
                      ),
                    ),
                  ],
                ),
                if (editing) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _delete,
                      icon: const Icon(Icons.delete_outline, size: 18),
                      label: const Text('Delete Favorite'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: ParaColors.red,
                        side: const BorderSide(color: ParaColors.red),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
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
