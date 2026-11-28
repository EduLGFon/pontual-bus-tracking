// ignore_for_file: public_member_api_docs

// Shared camera-control interface for 2D and 3D map states.
import 'package:material_ui/material_ui.dart' show EdgeInsets;

abstract class MapCameraControls {
  void centerOnViewer();
  void centerOnClosestBus();
  void centerOnMyStop();
  void fitToContent({EdgeInsets padding = EdgeInsets.zero});
}
