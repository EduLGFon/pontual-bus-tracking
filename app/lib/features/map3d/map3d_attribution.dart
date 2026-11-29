// Visible credit for the Microsoft buildings overlay. Kept in its own
// widget so the shared OSM attribution chip used by the 2D map is untouched.
import 'package:material_ui/material_ui.dart';
import 'package:pontual/ui/design/theme/context.dart';
import 'package:pontual/ui/design/tokens/spacing.dart';
import 'package:pontual/ui/design/tokens/text.dart';

/// Credit for the separate buildings source shown on the 3D map.
const String map3dBuildingsAttribution =
    'Edificios: (c) Microsoft e contribuidores (CDLA-Permissive-2.0)';

/// Small pill under the OSM chip. The semantics label is the same string
/// as the visible text, so screen readers announce the full license.
class Map3dBuildingsAttribution extends StatelessWidget {
  /// Creates the overlay credit.
  const Map3dBuildingsAttribution({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      label: map3dBuildingsAttribution,
      container: true,
      excludeSemantics: true,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width - Space.x6,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: Space.x2,
          vertical: Space.x1,
        ),
        decoration: BoxDecoration(
          color: colors.surface.withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(Radii.pill),
          border: Border.all(color: colors.line),
        ),
        child: Text(
          map3dBuildingsAttribution,
          maxLines: 2,
          style: PontualText.caption.copyWith(
            fontSize: 10,
            color: colors.inkMuted,
          ),
        ),
      ),
    );
  }
}
