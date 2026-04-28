import 'package:flutter/material.dart';
import '../models/models.dart';

/// Vertical column with a blue origin pin, three grey dot separators,
/// and a red destination pin. Used beside address input pairs.
class OriginDestinationIndicator extends StatelessWidget {
  const OriginDestinationIndicator({super.key});

  @override
  Widget build(BuildContext context) {
    return const Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.location_on, color: Color(0xFF2196F3), size: 25),
        SizedBox(height: 4),
        Icon(Icons.circle, color: Colors.grey, size: 4),
        SizedBox(height: 4),
        Icon(Icons.circle, color: Colors.grey, size: 4),
        SizedBox(height: 4),
        Icon(Icons.circle, color: Colors.grey, size: 4),
        SizedBox(height: 4),
        Icon(Icons.circle, color: Colors.grey, size: 4),
        SizedBox(height: 4),
        Icon(Icons.location_on, color: Color(0xFFF44336), size: 25),
      ],
    );
  }
}

/// Returns the appropriate transit icon widget for a given [TransitType].
/// Falls back to a generic transit icon when [type] is null.
Widget transitIcon(TransitType? type, double size) {
  if (type != null) {
    return Image.asset(
      type.assetPath,
      width: size,
      height: size,
      fit: BoxFit.contain,
    );
  }
  return Icon(Icons.directions_transit, size: size, color: const Color(0xFF1D6FD8));
}
