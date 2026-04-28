import 'package:flutter/material.dart';
import '../models/models.dart';

/// A single route list tile used in both search results and the favourites
/// list on RoutesPage.
class RouteTile extends StatelessWidget {
  final PuvRoute route;
  final bool isFavorited;
  final VoidCallback onTap;
  final VoidCallback onFavoriteTap;

  const RouteTile({
    super.key,
    required this.route,
    required this.isFavorited,
    required this.onTap,
    required this.onFavoriteTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: route.transitType == TransitType.tricycle
          ? Image.asset(
              route.transitType.assetPath,
              width: 24,
              height: 24,
              fit: BoxFit.contain,
            )
          : Icon(route.transitType.icon),
      title: Text(
        route.longName ?? route.shortName ?? route.id,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(route.transitType.label),
      trailing: IconButton(
        icon: Icon(
          isFavorited ? Icons.favorite : Icons.favorite_border,
          color: isFavorited ? Colors.red : Colors.grey,
        ),
        onPressed: onFavoriteTap,
      ),
      onTap: onTap,
    );
  }
}
