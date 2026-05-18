import 'dart:async';
import 'package:flutter/material.dart';
import '../services/places_service.dart';
import '../services/recents_service.dart';
import '../services/saved_places_service.dart';
import '../services/favorites_service.dart';
import 'save_address_page.dart';
import '../widgets/app_text_field.dart';
import '../ui/para_colors.dart';

class AddressResult {
  final String name;
  final double lat;
  final double lon;

  AddressResult({required this.name, required this.lat, required this.lon});
}

class AddressSearchResult {
  final AddressResult? origin;
  final AddressResult? destination;

  AddressSearchResult({this.origin, this.destination});
}

class AddressSearchPage extends StatefulWidget {
  final AddressResult? initialOrigin;
  final AddressResult? initialDestination;

  const AddressSearchPage({
    super.key,
    this.initialOrigin,
    this.initialDestination,
  });

  @override
  State<AddressSearchPage> createState() => _AddressSearchPageState();
}

class _AddressSearchPageState extends State<AddressSearchPage> {
  final TextEditingController _originController = TextEditingController();
  final TextEditingController _destinationController = TextEditingController();
  final FocusNode _originFocus = FocusNode();
  final FocusNode _destinationFocus = FocusNode();

  List<PlacesPrediction> _suggestions = [];
  List<RecentAddress> _recents = [];
  List<FavoriteAddress> _favorites = [];
  bool _loading = false;
  Timer? _debounce;

  AddressResult? _origin;
  AddressResult? _destination;
  bool _editingOrigin = true;
  Map<String, SavedPlace> _savedPlaces = {};

  @override
  void initState() {
    super.initState();
    _origin = widget.initialOrigin;
    _destination = widget.initialDestination;
    _originController.text = _origin?.name ?? '';
    _destinationController.text = _destination?.name ?? '';

    _originFocus.addListener(() {
      if (_originFocus.hasFocus) {
        setState(() {
          _editingOrigin = true;
          _suggestions = [];
        });
      }
    });

    _destinationFocus.addListener(() {
      if (_destinationFocus.hasFocus) {
        setState(() {
          _editingOrigin = false;
          _suggestions = [];
        });
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_origin == null) {
        _originFocus.requestFocus();
      } else {
        _destinationFocus.requestFocus();
      }
    });

    RecentsService.load().then((list) {
      if (mounted) setState(() => _recents = list);
    });

    FavoritesService.load().then((list) {
      if (mounted) setState(() => _favorites = list);
    });

    SavedPlacesService.load().then((map) {
      if (mounted) setState(() => _savedPlaces = map);
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _originController.dispose();
    _destinationController.dispose();
    _originFocus.dispose();
    _destinationFocus.dispose();
    super.dispose();
  }

  void _onQueryChanged(String query) {
    _debounce?.cancel();
    if (query.trim().length < 3) {
      setState(() => _suggestions = []);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 400), () {
      _fetchSuggestions(query.trim());
    });
  }

  Future<void> _fetchSuggestions(String query) async {
    setState(() => _loading = true);
    final results = await PlacesService.autocomplete(query);
    if (mounted) {
      setState(() {
        _suggestions = results;
        _loading = false;
      });
    }
  }

  Future<void> _selectPrediction(PlacesPrediction prediction) async {
    setState(() => _loading = true);
    final result = await PlacesService.geocode(prediction);
    if (mounted) setState(() => _loading = false);
    if (result != null) _applyResult(result);
  }

  Future<void> _useCurrentLocation() async {
    setState(() => _loading = true);
    final result = await PlacesService.currentLocation();
    if (mounted) setState(() => _loading = false);
    if (result != null) _applyResult(result);
  }

  void _applyResult(AddressResult result) {
    setState(() {
      if (_editingOrigin) {
        _origin = result;
        _originController.text = result.name;
      } else {
        _destination = result;
        _destinationController.text = result.name;
      }
      _suggestions = [];
    });

    if (_origin != null && _destination != null) {
      Navigator.pop(
        context,
        AddressSearchResult(origin: _origin, destination: _destination),
      );
      return;
    }

    if (_editingOrigin) {
      _destinationFocus.requestFocus();
    } else {
      _originFocus.requestFocus();
    }
  }

  Future<void> _saveActiveAsPlace(SavedPlaceType type) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await Navigator.push<SavedPlaceAction>(
      context,
      MaterialPageRoute(
        builder: (_) => SaveAddressPage(
          type: type,
          existing: _savedPlaces[type.key],
        ),
      ),
    );

    if (result == null || result.place == null || !mounted) return;

    await SavedPlacesService.save(type, result.place!);
    setState(() => _savedPlaces[type.key] = result.place!);
    messenger.showSnackBar(
      SnackBar(content: Text('"${result.place!.label}" saved.')),
    );
  }

  Future<void> _onSavedPlaceLongPress(
    SavedPlaceType type,
    SavedPlace place,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await Navigator.push<SavedPlaceAction>(
      context,
      MaterialPageRoute(
        builder: (_) => SaveAddressPage(
          type: type,
          existing: place,
          allowDelete: true,
        ),
      ),
    );

    if (result == null || !mounted) return;

    if (result.deleted) {
      await SavedPlacesService.remove(type);
      setState(() => _savedPlaces.remove(type.key));
      messenger.showSnackBar(
        SnackBar(content: Text('"${place.label}" removed.')),
      );
    } else if (result.place != null) {
      await SavedPlacesService.save(type, result.place!);
      setState(() => _savedPlaces[type.key] = result.place!);
      messenger.showSnackBar(
        SnackBar(content: Text('"${result.place!.label}" updated.')),
      );
    }
  }

  void _swapAddresses() {
    setState(() {
      final tempResult = _origin;
      _origin = _destination;
      _destination = tempResult;

      final tempText = _originController.text;
      _originController.text = _destinationController.text;
      _destinationController.text = tempText;
    });
  }

  bool _isFavorite(String name) => _favorites.any((f) => f.name == name);

  Future<void> _toggleFavorite(String name, double lat, double lon) async {
    if (_isFavorite(name)) {
      // Removing a favourite is always allowed
      await FavoritesService.remove(name);
      setState(() => _favorites.removeWhere((f) => f.name == name));
    } else {
      final addr = FavoriteAddress(name: name, lat: lat, lon: lon);
      await FavoritesService.add(addr);
      setState(() {
        _favorites.insert(0, addr);
        if (_favorites.length > 10) _favorites.removeLast();
      });
    }
  }

  Future<void> _toggleFavoritePrediction(PlacesPrediction prediction) async {
    final name = prediction.description;
    if (_isFavorite(name)) {
      await FavoritesService.remove(name);
      setState(() => _favorites.removeWhere((f) => f.name == name));
    } else {
      setState(() => _loading = true);
      final result = await PlacesService.geocode(prediction);
      setState(() => _loading = false);
      if (result != null) {
        final addr = FavoriteAddress(
          name: result.name,
          lat: result.lat,
          lon: result.lon,
        );
        await FavoritesService.add(addr);
        setState(() {
          _favorites.insert(0, addr);
          if (_favorites.length > 10) _favorites.removeLast();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: ParaColors.textPrimary,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(
            context,
            AddressSearchResult(origin: _origin, destination: _destination),
          ),
        ),
        title: const Text(
          'Plan your commute',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w500),
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.all(8.0),
        child: Column(
          children: [
            // Address fields + swap
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // Left icons
                  Column(
                    children: [
                      Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: ParaColors.textPrimary,
                            width: 2,
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      ...List.generate(
                        3,
                        (_) => Container(
                          width: 2,
                          height: 5,
                          margin: const EdgeInsets.symmetric(vertical: 1),
                          color: ParaColors.textTertiary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      const Icon(
                        Icons.location_on,
                        size: 16,
                        color: ParaColors.red,
                      ),
                    ],
                  ),
                  const SizedBox(width: 12),
                  // Address TextFields
                  Expanded(
                    child: Column(
                      children: [
                        _buildTextField(
                          controller: _originController,
                          focusNode: _originFocus,
                          hint: 'Choose starting point',
                          isOrigin: true,
                        ),
                        const SizedBox(height: 8),
                        _buildTextField(
                          controller: _destinationController,
                          focusNode: _destinationFocus,
                          hint: 'Choose destination',
                          isOrigin: false,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Material(
                    color: ParaColors.primary,
                    borderRadius: BorderRadius.circular(10),
                    elevation: 2,
                    shadowColor: Colors.black26,
                    child: InkWell(
                      onTap: _swapAddresses,
                      borderRadius: BorderRadius.circular(10),
                      child: const Padding(
                        padding: EdgeInsets.all(10),
                        child: Icon(
                          Icons.swap_vert,
                          color: Colors.white,
                          size: 22,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            // Current Location Button
            ListTile(
              leading: const Icon(Icons.my_location, color: ParaColors.primary),
              title: const Text(
                'Use current location',
                style: TextStyle(color: ParaColors.primary, fontSize: 14),
              ),
              onTap: _useCurrentLocation,
            ),
            const Divider(height: 1),
            // Save as Home / Work / School
            _buildSaveRow(),
            const Divider(height: 1),
            // Suggestions or Recents
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _suggestions.isNotEmpty
                  ? ListView.separated(
                      itemCount: _suggestions.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final item = _suggestions[index];
                        final isFav = _isFavorite(item.description);
                        return ListTile(
                          leading: const Icon(
                            Icons.location_on_outlined,
                            color: ParaColors.textSecondary,
                          ),
                          title: Text(
                            item.description,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () => _selectPrediction(item),
                          trailing: IconButton(
                            icon: Icon(
                              isFav ? Icons.star : Icons.star_outline,
                              color: isFav
                                  ? ParaColors.gold
                                  : ParaColors.textTertiary,
                            ),
                            onPressed: () => _toggleFavoritePrediction(item),
                          ),
                        );
                      },
                    )
                  : _buildStaticList(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStaticList() {
    final savedList = SavedPlaceType.values
        .where((t) => _savedPlaces.containsKey(t.key))
        .toList();
    final hasSaved = savedList.isNotEmpty;
    final hasRecents = _recents.isNotEmpty;
    final hasFavorites = _favorites.isNotEmpty;

    if (!hasSaved && !hasRecents && !hasFavorites) {
      return const SizedBox.shrink();
    }

    final items = <Widget>[];

    if (hasSaved) {
      items.add(
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(
            'SAVED PLACES',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: ParaColors.textSecondary,
              letterSpacing: 0.8,
            ),
          ),
        ),
      );
      for (final type in savedList) {
        final place = _savedPlaces[type.key]!;
        final icon = switch (type) {
          SavedPlaceType.home => Icons.home_outlined,
          SavedPlaceType.work => Icons.work_outline,
          SavedPlaceType.school => Icons.school_outlined,
        };
        items.add(
          ListTile(
            leading: Icon(icon, color: ParaColors.primary),
            title: Text(
              place.label,
              style: const TextStyle(fontWeight: FontWeight.bold),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              place.address.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            onTap: () => _applyResult(place.address),
            onLongPress: () => _onSavedPlaceLongPress(type, place),
          ),
        );
        items.add(const Divider(height: 1));
      }
    }

    if (hasFavorites) {
      items.add(
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(
            'FAVORITES',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: ParaColors.textSecondary,
              letterSpacing: 0.8,
            ),
          ),
        ),
      );
      for (int i = 0; i < _favorites.length; i++) {
        final f = _favorites[i];
        items.add(
          ListTile(
            leading: const Icon(Icons.star, color: ParaColors.gold),
            title: Text(
              f.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              softWrap: false,
            ),
            onTap: () => _applyResult(
              AddressResult(name: f.name, lat: f.lat, lon: f.lon),
            ),
            trailing: IconButton(
              icon: const Icon(Icons.star, color: ParaColors.gold),
              onPressed: () => _toggleFavorite(f.name, f.lat, f.lon),
            ),
          ),
        );
        if (i < _favorites.length - 1) items.add(const Divider(height: 1));
      }
      items.add(const Divider(height: 1));
    }

    if (hasRecents) {
      items.add(
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(
            'RECENT',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: ParaColors.textSecondary,
              letterSpacing: 0.8,
            ),
          ),
        ),
      );
      for (int i = 0; i < _recents.length; i++) {
        final r = _recents[i];
        final isFav = _isFavorite(r.name);
        items.add(
          ListTile(
            leading: const Icon(Icons.history, color: ParaColors.textSecondary),
            title: Text(
              r.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              softWrap: false,
            ),
            onTap: () => _applyResult(
              AddressResult(name: r.name, lat: r.lat, lon: r.lon),
            ),
            trailing: IconButton(
              icon: Icon(
                isFav ? Icons.star : Icons.star_outline,
                color: isFav ? ParaColors.gold : ParaColors.textTertiary,
              ),
              onPressed: () => _toggleFavorite(r.name, r.lat, r.lon),
            ),
          ),
        );
        if (i < _recents.length - 1) items.add(const Divider(height: 1));
      }
    }

    return ListView(shrinkWrap: false, children: items);
  }

  Widget _buildSaveRow() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          _buildSaveChip(type: SavedPlaceType.home, icon: Icons.home_outlined),
          const SizedBox(width: 8),
          _buildSaveChip(type: SavedPlaceType.work, icon: Icons.work_outline),
          const SizedBox(width: 8),
          _buildSaveChip(
            type: SavedPlaceType.school,
            icon: Icons.school_outlined,
          ),
        ],
      ),
    );
  }

  Widget _buildSaveChip({
    required SavedPlaceType type,
    required IconData icon,
  }) {
    final saved = _savedPlaces[type.key];
    return Expanded(
      child: FilledButton.tonalIcon(
        onPressed: () => _saveActiveAsPlace(type),
        icon: Icon(saved != null ? Icons.check : icon, size: 16),
        label: Text(
          saved != null ? saved.label : 'Save ${type.label}',
          overflow: TextOverflow.ellipsis,
        ),
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(vertical: 10),
          textStyle: const TextStyle(fontSize: 12),
        ),
      ),
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required FocusNode focusNode,
    required String hint,
    required bool isOrigin,
  }) {
    final isActive = _editingOrigin == isOrigin;
    return AppTextField(
      controller: controller,
      focusNode: focusNode,
      hint: hint,
      onChanged: _onQueryChanged,
      suffixIcon: controller.text.isNotEmpty && isActive
          ? IconButton(
              icon: const Icon(Icons.clear, size: 20),
              onPressed: () {
                controller.clear();
                setState(() {
                  if (isOrigin) {
                    _origin = null;
                  } else {
                    _destination = null;
                  }
                  _suggestions = [];
                });
              },
            )
          : null,
    );
  }
}
