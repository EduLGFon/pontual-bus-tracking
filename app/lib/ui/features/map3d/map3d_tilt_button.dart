// ignore_for_file: public_member_api_docs

// Circular 3D tilt control with pt-BR semantics.
import 'package:material_ui/material_ui.dart';

/// Tilt control for the 3D map. Visible only when the caller shows it.
class Map3dTiltButton extends StatelessWidget {
  const Map3dTiltButton({required this.tilted, required this.onTap, super.key});

  final bool tilted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: tilted ? 'Voltar ao topo' : 'Inclinar mapa',
      child: SizedBox(
        width: 48,
        height: 48,
        child: IconButton.filledTonal(
          onPressed: onTap,
          icon: Icon(tilted ? Icons.view_in_ar : Icons.threed_rotation),
        ),
      ),
    );
  }
}
