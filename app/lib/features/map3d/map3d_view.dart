// ignore_for_file: public_member_api_docs

// Opt-in 3D map (Phase B1): real overlays and camera parity with the 2D map.
// Tilt remains disabled until B2.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:latlong2/latlong.dart' as latlong2;
import 'package:maplibre/maplibre.dart';
import 'package:pontual/core/geo/geo.dart' as geo;
import 'package:pontual/domain/learning/global_stop.dart';
import 'package:pontual/features/map/tile_source.dart';
import 'package:pontual/features/map3d/map3d_attribution.dart';
import 'package:pontual/features/map3d/map_camera_controls.dart';
import 'package:pontual/features/map3d/map3d_math.dart';
import 'package:pontual/features/map3d/map3d_style.dart';
import 'package:pontual/features/map3d/offline_archive.dart';
import 'package:pontual/ui/design/components/live_pulse.dart'
    show LivePulseScope;
import 'package:pontual/ui/design/components/route_direction_layer.dart'
    show RouteArrow, routeArrowPlacements;
import 'package:pontual/ui/design/components/vehicle_marker.dart';
import 'package:pontual/ui/design/tokens/line_colors.dart';
import 'package:pontual/ui/features/line/line_map_controls.dart';
import 'package:pontual/ui/features/map3d/map3d_tilt_button.dart';
import 'package:pontual/ui/features/line/line_map.dart'
    show cityFocusCenter, cityZoom, neighbourhoodZoom, vehicleFocusZoom;
import 'package:pontual/ui/models/vehicle_vm.dart';
import 'package:pontual/ui/strings/ui_strings.dart';

/// Opt-in 3D map view. Mounts only when the mode is 3D.
class Map3dView extends StatefulWidget {
  const Map3dView({
    required this.lineKey,
    this.vehicles = const <VehicleVM>[],
    this.tileStyleBrightness,
    this.routePoints = const <latlong2.LatLng>[],
    this.returnRoutePoints = const <latlong2.LatLng>[],
    this.dashedRoute = false,
    this.stops = const <GlobalStop>[],
    this.personalStop,
    this.personalStopGlobal,
    this.selectedKey,
    this.viewerPosition,
    this.onVehicleTap,
    this.onStopTap,
    this.onPan,
    this.panned = false,
    this.dataSaver = false,
    this.controlsBottomPadding = 12,
    this.initialCenter,
    this.initialZoom,
    this.modeSwitch,
    this.onLocateViewer,
    this.onLocateBus,
    this.onUnavailable,
    super.key,
  });

  final String lineKey;
  final List<VehicleVM> vehicles;
  final Brightness? tileStyleBrightness;
  final List<latlong2.LatLng> routePoints;
  final List<latlong2.LatLng> returnRoutePoints;
  final bool dashedRoute;
  final List<GlobalStop> stops;
  final latlong2.LatLng? personalStop;
  final GlobalStop? personalStopGlobal;
  final int? selectedKey;
  final latlong2.LatLng? viewerPosition;
  final ValueChanged<VehicleVM>? onVehicleTap;
  final ValueChanged<GlobalStop>? onStopTap;
  final VoidCallback? onPan;
  final bool panned;
  final bool dataSaver;
  final double controlsBottomPadding;
  final latlong2.LatLng? initialCenter;
  final double? initialZoom;

  /// 2D/3D switch drawn at the top of the shared overlay rail.
  final Widget? modeSwitch;

  final VoidCallback? onLocateViewer;
  final VoidCallback? onLocateBus;
  final VoidCallback? onUnavailable;

  @override
  State<Map3dView> createState() => Map3dViewState();
}

class Map3dViewState extends State<Map3dView> implements MapCameraControls {
  MapController? _controller;
  Future<MapStyle>? _styleFuture;
  Future<String?>? _localFileUrlFuture;
  Brightness _brightness = Brightness.light;
  bool _notifiedUnavailable = false;
  bool _tilted = false;
  double _zoom = 0;
  bool _mapDark = false;

  @override
  void initState() {
    super.initState();
    _brightness = widget.tileStyleBrightness ?? Brightness.light;
    _mapDark = _brightness == Brightness.dark;
  }

  // Probed once per view: vehicle ticks and theme toggles reuse this result.
  Future<String?> _localArchiveUrl() =>
      _localFileUrlFuture ??= offlineArchiveFileUrl();

  Future<MapStyle> _loadStyle(Brightness b) async {
    final String? localFileUrl = await _localArchiveUrl();
    return loadMap3dStyle(b, localFileUrl: localFileUrl);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final Brightness b =
        widget.tileStyleBrightness ?? Theme.of(context).brightness;
    if (_styleFuture == null || b != _brightness) {
      _brightness = b;
      _mapDark = b == Brightness.dark;
      _styleFuture = _loadStyle(b);
    }
  }

  @override
  void didUpdateWidget(covariant Map3dView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final Brightness b =
        widget.tileStyleBrightness ?? Theme.of(context).brightness;
    if (b != _brightness) {
      _brightness = b;
      _styleFuture = _loadStyle(b);
    }
    if (widget.dataSaver && _tilted) {
      _tilted = false;
      _controller?.moveCamera(const CameraUpdate.position(pitch: 0));
    }
  }

  void _handleMapCreated(MapController controller) {
    _controller = controller;
  }

  void _handleCameraMoveStart(MapEventCameraMoveStart event) {
    if (event.reason == CameraChangeReason.gesture && widget.onPan != null) {
      widget.onPan!();
    }
  }

  void _handleCameraMove(MapEventCameraMove event) {
    final double z = event.camera.zoom;
    final bool visible = z >= 15;
    final int rounded = z.round();
    if (visible != (_zoom >= 15) || rounded != _zoom.round()) {
      _zoom = z;
      setState(() {});
    } else {
      _zoom = z;
    }
  }

  void _handleTap(MapEventClick event) {
    final ValueChanged<GlobalStop>? onStopTap = widget.onStopTap;
    if (onStopTap == null) {
      return;
    }
    final MapController? controller = _controller;
    final double zoom = controller?.camera?.zoom ?? 0;
    if (!map3dStopTapEnabled(zoom)) {
      return;
    }
    final Geographic p = event.point;
    final double clamped = map3dStopHitRadiusM(p.lat, zoom);
    GlobalStop? nearest;
    double nearestM = double.infinity;
    for (final GlobalStop stop in widget.stops) {
      final double d = geo.distM(p.lat, p.lon, stop.lat, stop.lng);
      if (d <= clamped && d < nearestM) {
        nearest = stop;
        nearestM = d;
      }
    }
    final latlong2.LatLng? personalPoint = widget.personalStop;
    final GlobalStop? personal = widget.personalStopGlobal;
    if (personal != null && personalPoint != null) {
      final double personalM = geo.distM(
        p.lat,
        p.lon,
        personalPoint.latitude,
        personalPoint.longitude,
      );
      if (personalM <= clamped && personalM <= nearestM) {
        onStopTap(personal);
        return;
      }
    }
    if (nearest != null) {
      onStopTap(nearest);
    }
  }

  List<Feature<LineString>> _lineFeatures(List<latlong2.LatLng> pts) {
    if (pts.length < 2) {
      return const <Feature<LineString>>[];
    }
    return <Feature<LineString>>[
      Feature<LineString>(
        geometry: LineString.from(
          pts.map(
            (latlong2.LatLng p) =>
                Geographic(lon: p.longitude, lat: p.latitude),
          ),
        ),
      ),
    ];
  }

  List<Feature<Point>> _stopFeatures() {
    return widget.stops
        .map(
          (GlobalStop s) => Feature<Point>(
            geometry: Point(Geographic(lon: s.lng, lat: s.lat)),
            properties: <String, dynamic>{'stop_id': s.id},
          ),
        )
        .toList(growable: false);
  }

  List<Feature<Point>> _personalFeatures() {
    final latlong2.LatLng? p = widget.personalStop;
    if (p == null) {
      return const <Feature<Point>>[];
    }
    return <Feature<Point>>[
      Feature<Point>(
        geometry: Point(Geographic(lon: p.longitude, lat: p.latitude)),
      ),
    ];
  }

  CameraUpdate _initialCamera() {
    if (widget.initialCenter != null) {
      return CameraUpdate.position(
        center: Geographic(
          lon: widget.initialCenter!.longitude,
          lat: widget.initialCenter!.latitude,
        ),
        zoom: widget.initialZoom ?? cityZoom,
      );
    }
    final Map3dCameraTarget target = selectMap3dCameraTarget(
      vehicleCount: widget.vehicles.length,
      routePointCount: widget.routePoints.length,
      hasViewer: widget.viewerPosition != null,
    );
    switch (target) {
      case Map3dCameraTarget.vehicles:
        final VehicleVM first = widget.vehicles.first;
        return CameraUpdate.position(
          center: Geographic(lon: first.lng, lat: first.lat),
          zoom: vehicleFocusZoom,
        );
      case Map3dCameraTarget.route:
        final List<Geographic> pts = widget.routePoints
            .map(
              (latlong2.LatLng p) =>
                  Geographic(lon: p.longitude, lat: p.latitude),
            )
            .toList(growable: false);
        return CameraUpdate.points(pts, maxZoom: 15);
      case Map3dCameraTarget.viewer:
        return CameraUpdate.position(
          center: Geographic(
            lon: widget.viewerPosition!.longitude,
            lat: widget.viewerPosition!.latitude,
          ),
          zoom: neighbourhoodZoom,
        );
      case Map3dCameraTarget.city:
        return CameraUpdate.position(
          center: Geographic(
            lon: cityFocusCenter.longitude,
            lat: cityFocusCenter.latitude,
          ),
          zoom: cityZoom,
        );
    }
  }

  @override
  void focusOnUserOrCity({EdgeInsets padding = EdgeInsets.zero}) {
    final MapController? c = _controller;
    if (c == null) {
      return;
    }
    final latlong2.LatLng? viewer = widget.viewerPosition;
    if (viewer != null) {
      c.moveCamera(
        CameraUpdate.position(
          center: Geographic(lon: viewer.longitude, lat: viewer.latitude),
          zoom: neighbourhoodZoom,
        ),
      );
      return;
    }
    c.moveCamera(
      CameraUpdate.position(
        center: Geographic(
          lon: cityFocusCenter.longitude,
          lat: cityFocusCenter.latitude,
        ),
        zoom: cityZoom,
      ),
    );
  }

  @override
  CameraSnapshot get cameraSnapshot {
    final MapController? c = _controller;
    final CameraPosition? cam = c?.camera;
    if (cam == null) {
      final latlong2.LatLng center = widget.initialCenter ?? cityFocusCenter;
      return CameraSnapshot(
        latitude: center.latitude,
        longitude: center.longitude,
        zoom: widget.initialZoom ?? cityZoom,
      );
    }
    return CameraSnapshot(
      latitude: cam.center.lat,
      longitude: cam.center.lon,
      zoom: cam.zoom,
    );
  }

  @override
  CameraSnapshot? get camera => cameraSnapshot;

  @override
  CameraSnapshot? get snapshot => cameraSnapshot;

  @override
  CameraSnapshot? captureCamera() => cameraSnapshot;

  @override
  CameraSnapshot? getCameraSnapshot() => cameraSnapshot;

  void _toggleTheme() {
    setState(() {
      _mapDark = !_mapDark;
      _brightness = _mapDark ? Brightness.dark : Brightness.light;
      _styleFuture = _loadStyle(_brightness);
    });
  }

  void _toggleTilt() {
    final MapController? c = _controller;
    if (c == null || widget.dataSaver) {
      return;
    }
    final bool reduce = map3dUsesJump(MediaQuery.of(context).disableAnimations);
    final double target = map3dTiltTarget(_tilted, widget.dataSaver);
    if (reduce) {
      c.moveCamera(CameraUpdate.position(pitch: target));
    } else {
      c.animateCamera(
        CameraUpdate.position(pitch: target),
        animation: const CameraAnimation.ease(
          duration: Duration(milliseconds: 200),
        ),
      );
    }
    setState(() => _tilted = !_tilted);
  }

  void _notifyUnavailable() {
    if (!map3dShouldReportFailure(_notifiedUnavailable) ||
        widget.onUnavailable == null) {
      return;
    }
    _notifiedUnavailable = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.onUnavailable?.call();
    });
  }

  @override
  Widget build(BuildContext context) {
    final Animation<double>? pulseAnim = LivePulseScope.maybeOf(context);
    return FutureBuilder<MapStyle>(
      future: _styleFuture!,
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
        final List<Layer> styleLayers = <Layer>[];
        if (widget.routePoints.isNotEmpty) {
          final List<Feature<LineString>> go = _lineFeatures(
            widget.routePoints,
          );
          styleLayers.add(
            PolylineLayer(
              id: 'route-go-casing',
              polylines: go,
              color: Literal(Theme.of(context).colorScheme.surface),
              width: const Literal(8),
            ),
          );
          styleLayers.add(
            PolylineLayer(
              id: 'route-go-stroke',
              polylines: go,
              color: Literal(
                lineColorOf(
                  widget.lineKey,
                  brightness: Theme.of(context).brightness,
                ),
              ),
              width: const Literal(5),
              dashArray: widget.dashedRoute ? const Literal(<num>[8, 8]) : null,
            ),
          );
        }
        if (widget.returnRoutePoints.isNotEmpty) {
          final List<Feature<LineString>> back = _lineFeatures(
            widget.returnRoutePoints,
          );
          styleLayers.add(
            PolylineLayer(
              id: 'route-back',
              polylines: back,
              color: Literal(
                lineColorOf(
                  widget.lineKey,
                  brightness: Theme.of(context).brightness,
                ).withValues(alpha: 0.55),
              ),
              width: const Literal(5),
              dashArray: const Literal(<num>[8, 8]),
            ),
          );
        }
        if (widget.stops.isNotEmpty) {
          styleLayers.add(
            CircleLayer(
              id: 'stops',
              points: _stopFeatures(),
              radius: const Literal(7),
              color: Literal(
                Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6),
              ),
              strokeWidth: const Literal(2),
              strokeColor: Literal(Theme.of(context).colorScheme.surface),
            ),
          );
        }
        if (widget.personalStop != null) {
          styleLayers.add(
            CircleLayer(
              id: 'personal-stop',
              points: _personalFeatures(),
              radius: const Literal(13),
              color: Literal(Theme.of(context).colorScheme.primary),
              strokeWidth: const Literal(3),
              strokeColor: Literal(Theme.of(context).colorScheme.surface),
            ),
          );
        }
        final List<Marker> vehicleMarkers = <Marker>[];
        final List<VehicleVM> shown = widget.vehicles
            .take(map3dMaxMarkers)
            .toList(growable: false);
        for (final VehicleVM v in shown) {
          vehicleMarkers.add(
            Marker(
              point: Geographic(lon: v.lng, lat: v.lat),
              size: const Size(60, 60),
              child: GestureDetector(
                onTap: widget.onVehicleTap == null
                    ? null
                    : () => widget.onVehicleTap!(v),
                child: Semantics(
                  button: true,
                  child: VehicleMarker(
                    vehicle: v,
                    lineKey: widget.lineKey,
                    selected: v.key == widget.selectedKey,
                    pulse: pulseAnim,
                    ringColor: Theme.of(context).colorScheme.surface,
                  ),
                ),
              ),
            ),
          );
        }
        final List<Marker> chevrons = <Marker>[];
        if (widget.routePoints.isNotEmpty) {
          final List<RouteArrow> arrows = routeArrowPlacements(
            widget.routePoints
                .map(
                  (latlong2.LatLng p) =>
                      latlong2.LatLng(p.latitude, p.longitude),
                )
                .toList(),
            maxArrows: map3dMaxRouteArrows,
          );
          for (int i = 0; i < arrows.length; i++) {
            chevrons.add(
              Marker(
                point: Geographic(lon: arrows[i].lng, lat: arrows[i].lat),
                size: const Size(18, 18),
                child: IgnorePointer(
                  child: ExcludeSemantics(
                    child: Transform.rotate(
                      angle: arrows[i].bearingDeg * math.pi / 180,
                      child: const SizedBox(
                        width: 18,
                        height: 18,
                        child: CustomPaint(painter: _ArrowPainter()),
                      ),
                    ),
                  ),
                ),
              ),
            );
          }
        }
        final List<Marker> viewerMarkers = <Marker>[];
        if (widget.viewerPosition != null) {
          viewerMarkers.add(
            Marker(
              point: Geographic(
                lon: widget.viewerPosition!.longitude,
                lat: widget.viewerPosition!.latitude,
              ),
              size: const Size(22, 22),
              child: Semantics(label: 'Sua posição', child: const _ViewerDot()),
            ),
          );
        }
        return MapLibreMap(
          options: MapOptions(
            style: snapshot.data!,
            minZoom: mapMinZoom,
            maxZoom: widget.dataSaver ? 16 : mapMaxZoom,
            minPitch: 0,
            maxPitch: widget.dataSaver ? 0 : 45,
            maxBounds: const GeoBox(
              west: -40.25,
              south: -19.05,
              east: -39.55,
              north: -18.40,
            ),
            movements: const MapMovements(rotate: false, pitch: false),
            initCamera: _initialCamera(),
          ),
          onMapCreated: _handleMapCreated,
          onClick: _handleTap,
          onCameraMoveStart: _handleCameraMoveStart,
          onCameraMove: _handleCameraMove,
          paused: !TickerMode.of(context), // ignore: deprecated_member_use
          layers: styleLayers,
          children: <Widget>[
            WidgetLayer(markers: vehicleMarkers),
            WidgetLayer(markers: chevrons),
            WidgetLayer(markers: viewerMarkers),
            if (MediaQuery.of(context).accessibleNavigation)
              WidgetLayer(
                markers: <Marker>[
                  ...widget.stops.map(
                    (GlobalStop s) => Marker(
                      point: Geographic(lon: s.lng, lat: s.lat),
                      size: const Size(48, 48),
                      child: Semantics(
                        button: true,
                        label: s.name,
                        onTap: widget.onStopTap == null
                            ? null
                            : () => widget.onStopTap!(s),
                        child: const SizedBox(width: 48, height: 48),
                      ),
                    ),
                  ),
                  if (widget.personalStop != null &&
                      widget.personalStopGlobal != null)
                    Marker(
                      point: Geographic(
                        lon: widget.personalStop!.longitude,
                        lat: widget.personalStop!.latitude,
                      ),
                      size: const Size(48, 48),
                      child: Semantics(
                        button: true,
                        label: UiStrings.myStopTitle,
                        onTap: widget.onStopTap == null
                            ? null
                            : () =>
                                  widget.onStopTap!(widget.personalStopGlobal!),
                        child: const SizedBox(width: 48, height: 48),
                      ),
                    ),
                ],
              ),
            const MapBackButton(),
            // Under the back button on the left; the right edge belongs to
            // the single overlay rail.
            MapDarkModeToggle(dark: _mapDark, onTap: _toggleTheme),
            MapTopRightRail(
              modeSwitch: widget.modeSwitch,
              buildingsCredit: const Map3dBuildingsAttribution(),
              tilt: map3dTiltVisible(widget.dataSaver)
                  ? Map3dTiltButton(tilted: _tilted, onTap: _toggleTilt)
                  : null,
            ),
            if (widget.panned)
              MapLocateControls(
                bottomPadding: widget.controlsBottomPadding,
                onLocateViewer: widget.onLocateViewer ?? () {},
                onLocateBus: widget.onLocateBus ?? () {},
              ),
          ],
        );
      },
    );
  }

  MapController get mapController => _controller!;

  @override
  void centerOnViewer() {
    final MapController? c = _controller;
    if (c == null) {
      return;
    }
    final latlong2.LatLng? viewer = widget.viewerPosition;
    if (viewer != null) {
      c.moveCamera(
        CameraUpdate.position(
          center: Geographic(lon: viewer.longitude, lat: viewer.latitude),
          zoom: neighbourhoodZoom,
        ),
      );
      return;
    }
    c.moveCamera(
      CameraUpdate.position(
        center: Geographic(
          lon: cityFocusCenter.longitude,
          lat: cityFocusCenter.latitude,
        ),
        zoom: cityZoom,
      ),
    );
  }

  @override
  void centerOnClosestBus() {
    final MapController? c = _controller;
    if (c == null || widget.vehicles.isEmpty) {
      if (c != null) {
        c.moveCamera(
          CameraUpdate.position(
            center: Geographic(
              lon: mapBounds.center.longitude,
              lat: mapBounds.center.latitude,
            ),
            zoom: cityZoom,
          ),
        );
      }
      return;
    }
    final CameraPosition? cam = c.camera;
    final latlong2.LatLng reference =
        widget.viewerPosition ??
        latlong2.LatLng(
          cam?.center.lat ?? mapBounds.center.latitude,
          cam?.center.lon ?? mapBounds.center.longitude,
        );
    VehicleVM closest = widget.vehicles.first;
    double closestM = geo.distM(
      reference.latitude,
      reference.longitude,
      closest.lat,
      closest.lng,
    );
    for (final VehicleVM v in widget.vehicles.skip(1)) {
      final double d = geo.distM(
        reference.latitude,
        reference.longitude,
        v.lat,
        v.lng,
      );
      if (d < closestM) {
        closestM = d;
        closest = v;
      }
    }
    c.moveCamera(
      CameraUpdate.position(
        center: Geographic(lon: closest.lng, lat: closest.lat),
        zoom: vehicleFocusZoom,
      ),
    );
  }

  @override
  void centerOnMyStop() {
    final MapController? c = _controller;
    final latlong2.LatLng? stop = widget.personalStop;
    if (c == null || stop == null) {
      return;
    }
    c.moveCamera(
      CameraUpdate.position(
        center: Geographic(lon: stop.longitude, lat: stop.latitude),
        zoom: vehicleFocusZoom,
      ),
    );
  }

  @override
  void fitToContent({EdgeInsets padding = EdgeInsets.zero}) {
    final MapController? c = _controller;
    if (c == null) {
      return;
    }
    final List<latlong2.LatLng> points = widget.vehicles
        .map((VehicleVM v) => latlong2.LatLng(v.lat, v.lng))
        .toList(growable: false);
    if (points.length >= 2) {
      c.moveCamera(
        CameraUpdate.points(
          points
              .map(
                (latlong2.LatLng p) =>
                    Geographic(lon: p.longitude, lat: p.latitude),
              )
              .toList(),
          padding: padding,
          maxZoom: 16,
        ),
      );
      return;
    }
    if (points.length == 1) {
      c.moveCamera(
        CameraUpdate.position(
          center: Geographic(
            lon: points.first.longitude,
            lat: points.first.latitude,
          ),
          zoom: vehicleFocusZoom,
          padding: padding,
        ),
      );
      return;
    }
    if (widget.routePoints.length >= 2) {
      c.moveCamera(
        CameraUpdate.points(
          widget.routePoints
              .map(
                (latlong2.LatLng p) =>
                    Geographic(lon: p.longitude, lat: p.latitude),
              )
              .toList(),
          padding: padding,
          maxZoom: 15,
        ),
      );
      return;
    }
    final latlong2.LatLng? viewer = widget.viewerPosition;
    if (viewer != null) {
      c.moveCamera(
        CameraUpdate.position(
          center: Geographic(lon: viewer.longitude, lat: viewer.latitude),
          zoom: neighbourhoodZoom,
          padding: padding,
        ),
      );
      return;
    }
    c.moveCamera(
      CameraUpdate.position(
        center: Geographic(
          lon: mapBounds.center.longitude,
          lat: mapBounds.center.latitude,
        ),
        zoom: cityZoom,
        padding: padding,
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

class _ArrowPainter extends CustomPainter {
  const _ArrowPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final Offset c = size.center(Offset.zero);
    final Path p = Path()
      ..moveTo(c.dx, c.dy - size.height * 0.45)
      ..lineTo(c.dx - size.width * 0.35, c.dy + size.height * 0.3)
      ..lineTo(c.dx + size.width * 0.35, c.dy + size.height * 0.3)
      ..close();
    canvas.drawPath(p, Paint()..color = const Color(0xFFFFFFFF));
    canvas.drawPath(
      p,
      Paint()
        ..color = const Color(0xFF000000)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
