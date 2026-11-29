// ignore_for_file: public_member_api_docs

// Shared camera-control interface for 2D and 3D map states.
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart' show EdgeInsets;

/// Immutable snapshot of a map camera, used to carry the view across a
/// 2D/3D mode switch.
class CameraSnapshot {
  const CameraSnapshot({
    required this.latitude,
    required this.longitude,
    required this.zoom,
  });

  final double latitude;
  final double longitude;
  final double zoom;

  double get lat => latitude;
  double get lng => longitude;

  LatLng get center => LatLng(latitude, longitude);
}

typedef MapCameraSnapshot = CameraSnapshot;

abstract class MapCameraControls {
  void centerOnViewer();
  void centerOnClosestBus();
  void centerOnMyStop();
  void fitToContent({EdgeInsets padding = EdgeInsets.zero});
  void focusOnUserOrCity({EdgeInsets padding = EdgeInsets.zero});

  CameraSnapshot? get cameraSnapshot;
  CameraSnapshot? get camera;
  CameraSnapshot? get snapshot;

  CameraSnapshot? captureCamera();
  CameraSnapshot? getCameraSnapshot();
}
