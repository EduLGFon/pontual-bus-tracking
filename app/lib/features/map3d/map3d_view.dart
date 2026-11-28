// Minimal opt-in 3D map (Phase A): MapLibre vector base with the city
// PMTiles style, no stops/routes yet. Only the selected vehicle and the
// viewer dot are drawn as Flutter overlays.
import 'package:material_ui/material_ui.dart';
import 'package:latlong2/latlong.dart' as latlong2;
import 'package:maplibre/maplibre.dart';
import 'package:pontual/features/map/tile_source.dart';
import 'package:pontual/features/map3d/map3d_style.dart';
import 'package:pontual/ui/features/line/line_map.dart'
    show cityZoom, neighbourhoodZoom, vehicleFocusZoom;
import 'package:pontual/ui/models/vehicle_vm.dart';

/// Opt-in 3D map view. Does not mount until the mode is 3D.
class Map3dView extends StatelessWidget {
  /// Creates the view.
  const Map3dView({
    required this.lineKey,
    this.vehicles = const <VehicleVM>[],
    this.selectedKey,
    this.viewerPosition,
    this.paused = false,
    this.onUnavailable,
    super.key,
  });

  /// Stable line key.
  final String lineKey;

  /// Vehicles of the line.
  final List<VehicleVM> vehicles;

  /// Internal id of the selected vehicle.
  final int? selectedKey;

  /// Viewer position, drawn only.
  final latlong2.LatLng? viewerPosition;

  /// Whether rendering is paused (hidden screen).
  final bool paused;

  /// Called when the 3D map cannot be created.
  final VoidCallback? onUnavailable;

  @override
  Widget build(BuildContext context) {
    final Brightness brightness = Theme.of(context).brightness;
    return FutureBuilder<MapStyle>(
      future: loadMap3dStyle(brightness),
      builder: (BuildContext context, AsyncSnapshot<MapStyle> snapshot) {
        if (snapshot.hasError) {
          _notifyUnavailable();
          return const Center(
            child: Text('Não foi possível carregar o mapa 3D.'),
          );
        }
        if (!snapshot.hasData) {
          return const SizedBox.shrink();
        }
        final List<Marker> markers = <Marker>[];
        VehicleVM? selected;
        if (selectedKey != null) {
          for (final VehicleVM v in vehicles) {
            if (v.key == selectedKey) {
              selected = v;
              break;
            }
          }
        }
        if (selected != null) {
          markers.add(
            Marker(
              point: Geographic(lon: selected.lng, lat: selected.lat),
              size: const Size(36, 36),
              child: const _VehicleDot(),
            ),
          );
        }
        if (viewerPosition != null) {
          markers.add(
            Marker(
              point: Geographic(
                lon: viewerPosition!.longitude,
                lat: viewerPosition!.latitude,
              ),
              size: const Size(22, 22),
              child: const _ViewerDot(),
            ),
          );
        }
        return MapLibreMap(
          options: MapOptions(
            style: snapshot.data!,
            minZoom: mapMinZoom,
            maxZoom: mapMaxZoom,
            minPitch: 0,
            maxPitch: 0,
            maxBounds: const GeoBox(
              west: -40.25,
              south: -19.05,
              east: -39.55,
              north: -18.40,
            ),
            movements: const MapMovements(rotate: false, pitch: false),
            initCamera: _initialCamera(),
          ),
          paused: paused,
          children: <Widget>[WidgetLayer(markers: markers)],
        );
      },
    );
  }

  CameraUpdate _initialCamera() {
    if (viewerPosition != null) {
      return CameraUpdate.position(
        center: Geographic(
          lon: viewerPosition!.longitude,
          lat: viewerPosition!.latitude,
        ),
        zoom: neighbourhoodZoom,
      );
    }
    if (vehicles.isNotEmpty) {
      final VehicleVM first = vehicles.first;
      return CameraUpdate.position(
        center: Geographic(lon: first.lng, lat: first.lat),
        zoom: vehicleFocusZoom,
      );
    }
    return CameraUpdate.position(
      center: Geographic(
        lon: mapBounds.center.longitude,
        lat: mapBounds.center.latitude,
      ),
      zoom: cityZoom,
    );
  }

  void _notifyUnavailable() {
    if (onUnavailable == null) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      onUnavailable?.call();
    });
  }
}

class _VehicleDot extends StatelessWidget {
  const _VehicleDot();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 36,
      height: 36,
      decoration: const BoxDecoration(
        color: Color(0xFFE53935),
        shape: BoxShape.circle,
      ),
    );
  }
}

class _ViewerDot extends StatelessWidget {
  const _ViewerDot();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 22,
      height: 22,
      decoration: const BoxDecoration(
        color: Color(0xFF1A73E8),
        shape: BoxShape.circle,
      ),
    );
  }
}
