import 'package:flutter/material.dart';
import '../services/saved_routes_service.dart';
import '../ui/para_colors.dart';
import '../main.dart' show currentTabNotifier, searchRequestNotifier;

class SavedRoutesPage extends StatefulWidget {
  const SavedRoutesPage({super.key});

  @override
  State<SavedRoutesPage> createState() => _SavedRoutesPageState();
}

class _SavedRoutesPageState extends State<SavedRoutesPage> {
  List<SavedRoute> _routes = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final routes = await SavedRoutesService.load();
    if (mounted) setState(() { _routes = routes; _loading = false; });
  }

  Future<void> _delete(String id) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete Saved Route?'),
        content: const Text('This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete', style: TextStyle(color: ParaColors.red)),
          ),
        ],
      ),
    );
    if (confirm == true) {
      await SavedRoutesService.delete(id);
      _load();
    }
  }

  void _reSearch(SavedRoute route) {
    searchRequestNotifier.value = route;
    currentTabNotifier.value = 0;
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: const BackButton(color: Colors.white),
        title: const Text('Saved Routes', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        backgroundColor: ParaColors.primary,
        elevation: 0,
      ),
      backgroundColor: ParaColors.surface,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _routes.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Text(
                      'No saved routes yet.\nSearch and tap the bookmark to save.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: ParaColors.textTertiary, fontSize: 14),
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: _routes.length,
                  itemBuilder: (context, index) => _buildRouteCard(_routes[index]),
                ),
    );
  }

  Widget _buildRouteCard(SavedRoute route) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: ParaColors.border),
        borderRadius: BorderRadius.circular(12),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.03), blurRadius: 6, offset: const Offset(0, 2))],
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _reSearch(route),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                const Icon(Icons.trip_origin, size: 14, color: ParaColors.green),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    route.originName.split(',').first,
                    style: const TextStyle(fontSize: 13, color: ParaColors.textSecondary),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ]),
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: Container(height: 14, width: 2, color: ParaColors.border),
              ),
              Row(children: [
                const Icon(Icons.location_on, size: 14, color: ParaColors.red),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    route.destinationName.split(',').first,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: ParaColors.textPrimary),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                GestureDetector(
                  onTap: () => _delete(route.id),
                  child: const Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(Icons.delete_outline, size: 18, color: ParaColors.red),
                  ),
                ),
              ]),
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: route.legs.asMap().entries.map((entry) {
                    final i = entry.key;
                    final leg = entry.value;
                    Color bg; Color fg; String label;
                    if (leg.isWalking) {
                      bg = ParaColors.walkBg; fg = ParaColors.walkText; label = 'Walk';
                    } else {
                      final rid = (leg.routeId ?? '').toUpperCase();
                      if (rid.startsWith('ROUTE')) {
                        bg = ParaColors.trainBg; fg = ParaColors.trainText; label = leg.routeDisplayName ?? 'Train';
                      } else if (rid.contains('PUB')) {
                        bg = ParaColors.busBg; fg = ParaColors.busText; label = 'Bus';
                      } else if (rid.contains('TRIC')) {
                        bg = ParaColors.tricycleBg; fg = ParaColors.tricycleText; label = 'Tricycle';
                      } else {
                        bg = ParaColors.jeepneyBg; fg = ParaColors.jeepneyText; label = 'Jeep';
                      }
                    }
                    return Row(children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
                        child: Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: fg)),
                      ),
                      if (i < route.legs.length - 1)
                        const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 3),
                          child: Text('→', style: TextStyle(fontSize: 11, color: ParaColors.textTertiary)),
                        ),
                    ]);
                  }).toList(),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Saved ${route.savedAt.toString().substring(0, 10)}',
                style: const TextStyle(fontSize: 11, color: ParaColors.textTertiary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
