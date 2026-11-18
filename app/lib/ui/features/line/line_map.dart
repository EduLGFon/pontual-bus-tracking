// Line map layer for the line screen: full-bleed flutter_map with the
// vehicle markers, the viewer dot, the optional route polyline, the OSM
// attribution chip and the camera controls. The viewer dot comes from an
// on-device one-shot lookup and is drawn only, never sent anywhere.
// See docs/ui/UI_SPEC.md 7.5.
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:pontual/core/geo/geo.dart' as geo;
import 'package:pontual/domain/learning/global_stop.dart';
import 'package:pontual/features/map/tile_source.dart';
import 'package:pontual/ui/design/components/live_pulse.dart';
import 'package:pontual/ui/design/components/route_direction_layer.dart';
import 'package:pontual/ui/design/components/vehicle_marker.dart';
import 'package:pontual/ui/design/theme/context.dart';
import 'package:pontual/ui/design/tokens/line_colors.dart';
import 'package:pontual/ui/design/tokens/spacing.dart';
import 'package:pontual/ui/features/line/line_map_controls.dart';
import 'package:pontual/ui/models/vehicle_vm.dart';
import 'package:pontual/ui/strings/ui_strings.dart';

/// Maximum number of vehicle markers drawn at once. The sheet summarises
/// anything beyond this, so no vehicle is dropped silently.
const int maxMarkers = 20;

/// Zoom of the city-centre fallback: wide enough to show the served area.
const double cityZoom = 13;

/// Zoom of the viewer recenter: close enough to read streets, wide enough
/// to see the whole neighbourhood around the viewer dot.
const double neighbourhoodZoom = 14;

/// Zoom used when focusing one bus: street detail around the marker.
const double vehicleFocusZoom = 15;

/// Minimum zoom for tappable stop markers. Only at the maximum street zoom
/// does a 48 dp box span about 54 m at São Mateus latitude, so tapping the
/// center of one stop in a 50 m pair cannot land inside its neighbor. Below
/// max zoom stops stay visible but inert.
const double stopTapMinZoom = mapMaxZoom;

/// Route polyline casing width in dp, drawn under the coloured stroke.
const double routeCasingDp = 8;

/// Route polyline stroke width in dp.
const double routeStrokeDp = 5;

/// Dash segments of the dashed route line, in pixels.
const List<double> routeDashSegments = <double>[8, 8];

/// The map under the bottom sheet: tiles, scrim, markers and controls.
class LineMap extends StatefulWidget {
  /// Creates the line map.
  const LineMap({
    required this.lineKey,
    required this.vehicles,
    required this.tileUrlTemplate,
    required this.onPan,
    required this.onLocateViewer,
    required this.onLocateBus,
    this.httpClient,
    this.routePoints = const <LatLng>[],
    this.returnRoutePoints = const <LatLng>[],
    this.returnPoints,
    this.goPoints,
    this.goRoutePoints,
    this.backPoints,
    this.stops = const <GlobalStop>[],
    this.onStopTap,
    this.dashedRoute = false,
    this.selectedKey,
    this.onVehicleTap,
    this.viewerPosition,
    this.personalStop,
    this.personalStopLabel,
    this.panned = false,
    this.controlsBottomPadding = Space.x3,
    super.key,
  });

  /// Stable line key, used for the deterministic marker colour.
  final String lineKey;

  /// Vehicles to draw, already capped by the caller.
  final List<VehicleVM> vehicles;

  /// Tile URL template from the remote flags.
  final String tileUrlTemplate;

  /// Test-only HTTP client for tiles. Null uses the real network.
  final http.Client? httpClient;

  /// Route polyline points, empty until route data exists.
  final List<LatLng> routePoints;
  /// Return-direction polyline points.
  final List<LatLng> returnRoutePoints;

  /// Alias for [returnRoutePoints].
  final List<LatLng>? returnPoints;

  /// Alias for [routePoints].
  final List<LatLng>? goPoints;

  /// Alias for [routePoints].
  final List<LatLng>? goRoutePoints;

  /// Alias for [returnRoutePoints].
  final List<LatLng>? backPoints;

  List<LatLng> get _effectiveRoutePoints =>
      goRoutePoints ?? goPoints ?? routePoints;
  List<LatLng> get _effectiveReturnRoutePoints =>
      returnPoints ?? backPoints ?? returnRoutePoints;

  /// Every known global stop, drawn as small dots under the vehicles.
  /// Tappable only at [stopTapMinZoom]; below it they stay visible but
  /// inert so hundreds of hit boxes never overlap.
  final List<GlobalStop> stops;

  /// Called when a street-zoom stop dot is tapped. When null the dots are
  /// always decorative.
  final ValueChanged<GlobalStop>? onStopTap;

  /// Draws the route dashed instead of solid.
  final bool dashedRoute;

  /// Internal id of the selected vehicle, never shown to users.
  final int? selectedKey;

  /// Viewer position from the on-device one-shot lookup, null when
  /// unknown. Drawn only, never sent anywhere.
  final LatLng? viewerPosition;

  /// The rider's chosen personal stop, null until they opt in. Drawn only,
  /// never sent anywhere; the ETA request carries only line and stop ids.
  final LatLng? personalStop;

  /// Semantics label for the personal stop marker, e.g. the distance
  /// sentence. Falls back to the default title when null.
  final String? personalStopLabel;

  /// Called when a marker is tapped.
  final ValueChanged<VehicleVM>? onVehicleTap;

  /// True once the user has panned away from the automatic camera.
  final bool panned;

  /// Distance of the recenter control from the bottom of the map, so the
  /// sheet or the dock never hides it.
  final double controlsBottomPadding;

  /// Called when the user drags the map.
  final VoidCallback onPan;

  /// Called by the viewer locate button. The screen centres the camera on
  /// the viewer (city centre fallback) through [LineMapState.centerOnViewer].
  final VoidCallback onLocateViewer;

  /// Called by the nearest-bus button. The screen centres the closest bus
  /// through [LineMapState.centerOnClosestBus].
  final VoidCallback onLocateBus;

  @override
  State<LineMap> createState() => LineMapState();
}

/// State of the line map. Exposes the camera commands the screen needs.
class LineMapState extends State<LineMap> {
  final MapController _map = MapController();

  /// Exposed for tests: the camera controller backing this map.
  @visibleForTesting
  MapController get mapController => _map;

  /// Exposed for tests: stream of tile reset requests.
  @visibleForTesting
  Stream<void> get tileResets => _tileReset.stream;

  /// Reloads the visible tiles when the throttled-burst retry fires.
  final StreamController<void> _tileReset = StreamController<void>.broadcast();
  Timer? _tileRetryTimer;
  int _tileReloadAttempts = 0;
  DateTime? _lastTileErrorAt;
  bool _viewerFitted = false;
  bool _routeFitted = false;
  EdgeInsets _lastFitPadding = EdgeInsets.zero;
  bool _mapDarkInitialized = false;
  bool _mapDark = false;
  bool _stopTapsEnabled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_mapDarkInitialized) {
      _mapDark = Theme.of(context).brightness == Brightness.dark;
      _mapDarkInitialized = true;
    }
  }

  @override
  void dispose() {
    _tileRetryTimer?.cancel();
    _tileReset.close();
    _map.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant LineMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The viewer lookup resolves after the first frame. Frame it once when
    // it lands, unless the rider already took the camera or live vehicles
    // own the view. Deferred past the frame: moving the camera rebuilds
    // the map, which is illegal mid-build.
    final LatLng? viewer = widget.viewerPosition;
    if (!_viewerFitted &&
        viewer != null &&
        oldWidget.viewerPosition == null &&
        !widget.panned &&
        widget.vehicles.isEmpty &&
        widget._effectiveRoutePoints.isEmpty) {
      _viewerFitted = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !widget.panned) {
          _map.move(viewer, neighbourhoodZoom);
        }
      });
    }
    if (!_routeFitted &&
        oldWidget.routePoints.isEmpty &&
        widget._effectiveRoutePoints.isNotEmpty &&
        widget.vehicles.isEmpty &&
        !widget.panned) {
      _routeFitted = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !widget.panned) {
          fitToContent(padding: _lastFitPadding);
        }
      });
    }
  }

  /// Enables the 48 dp stop targets only at street zoom. During a build
  /// the rebuild is deferred; a direct camera move updates it immediately
  /// so the next frame already has the right hit boxes.
  void _updateStopTaps(bool enabled) {
    if (enabled == _stopTapsEnabled) {
      return;
    }
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && enabled != _stopTapsEnabled) {
          setState(() => _stopTapsEnabled = enabled);
        }
      });
      return;
    }
    setState(() => _stopTapsEnabled = enabled);
  }

  /// Counts a failed tile and schedules one bounded reload of the visible
  /// tiles. The public raster host throttles the burst fired when the map
  /// opens or a fast zoom settles; without this the failed tiles stay blank
  /// until the next user gesture. No tile coordinates are read or logged.
  void _onTileError() {
    if (!mounted || _tileReset.isClosed) {
      return;
    }
    final DateTime now = DateTime.now();
    final DateTime? last = _lastTileErrorAt;
    if (last == null || now.difference(last) > tileErrorBurstWindow) {
      _tileReloadAttempts = 0;
    }
    _lastTileErrorAt = now;
    if (_tileReloadAttempts >= maxTileReloadAttempts) {
      return;
    }
    if (_tileRetryTimer?.isActive == true) {
      return;
    }
    _tileRetryTimer = Timer(tileReloadDelay(_tileReloadAttempts), () {
      _tileReloadAttempts += 1;
      if (mounted && !_tileReset.isClosed) {
        _tileReset.add(null);
      }
    });
  }

  /// Centres the camera on the viewer at neighbourhood zoom. Falls back to
  /// the city centre at city zoom when the viewer position is unknown.
  /// Called by the recenter control only, never automatically.
  void centerOnViewer() {
    final LatLng? viewer = widget.viewerPosition;
    if (viewer != null) {
      _map.move(viewer, neighbourhoodZoom);
      return;
    }
    _map.move(mapBounds.center, cityZoom);
  }

  /// Centres the bus closest to the viewer at street zoom. Without a
  /// viewer position the camera centre is the reference instead. With no
  /// live vehicles it falls back to the city centre, like every other
  /// focus without a better position. Called by the bus button only.
  void centerOnClosestBus() {
    if (widget.vehicles.isEmpty) {
      _map.move(mapBounds.center, cityZoom);
      return;
    }
    final LatLng reference = widget.viewerPosition ?? _map.camera.center;
    VehicleVM closest = widget.vehicles.first;
    double closestM = geo.distM(
      reference.latitude,
      reference.longitude,
      closest.lat,
      closest.lng,
    );
    for (final VehicleVM vehicle in widget.vehicles.skip(1)) {
      final double distanceM = geo.distM(
        reference.latitude,
        reference.longitude,
        vehicle.lat,
        vehicle.lng,
      );
      if (distanceM < closestM) {
        closestM = distanceM;
        closest = vehicle;
      }
    }
    _map.move(LatLng(closest.lat, closest.lng), vehicleFocusZoom);
  }

  /// Centres the camera on the rider's personal stop at street zoom. No-op
  /// when no stop is chosen yet. Called by the personal card only, never
  /// automatically.
  void centerOnMyStop() {
    final LatLng? stop = widget.personalStop;
    if (stop != null) {
      _map.move(stop, vehicleFocusZoom);
    }
  }

  /// Fits the camera to the live vehicles, else to the service-area bounds
  /// (city centre). Called on enter and when the map is first revealed,
  /// never when the sheet moves: expanding the line details must not move
  /// the camera. [padding] reserves the space covered by the sheet or the
  /// side panel.
  void fitToContent({EdgeInsets padding = EdgeInsets.zero}) {
    _lastFitPadding = padding;
    final List<LatLng> points = widget.vehicles
        .map((VehicleVM v) => LatLng(v.lat, v.lng))
        .toList();
    if (points.length >= 2) {
      _map.fitCamera(
        CameraFit.bounds(
          bounds: LatLngBounds.fromPoints(points),
          padding: padding,
          maxZoom: 16,
        ),
      );
      return;
    }
    if (points.length == 1) {
      _map.move(points.first, vehicleFocusZoom);
      return;
    }
    final List<LatLng> route = widget._effectiveRoutePoints.isNotEmpty
        ? widget._effectiveRoutePoints
        : widget._effectiveReturnRoutePoints;
    if (route.length >= 2) {
      _map.fitCamera(
        CameraFit.bounds(
          bounds: LatLngBounds.fromPoints(route),
          padding: padding,
          maxZoom: 15,
        ),
      );
      return;
    }
    final LatLng? viewer = widget.viewerPosition;
    if (viewer != null) {
      _map.move(viewer, neighbourhoodZoom);
      return;
    }
    _map.move(mapBounds.center, cityZoom);
  }

  @override
  Widget build(BuildContext context) {
    final Animation<double>? pulse = LivePulseScope.maybeOf(context);
    final colors = context.colors;
    final Widget tileLayer = osmTileLayer(
      widget.tileUrlTemplate,
      httpClient: widget.httpClient,
      reset: _tileReset.stream,
      onTileError: _onTileError,
    );
    return Stack(
      children: <Widget>[
        Positioned.fill(
          // One RepaintBoundary for the whole map, never one per marker.
          child: RepaintBoundary(
            child: FlutterMap(
              mapController: _map,
              options: MapOptions(
                initialCenter: _initialCenter(),
                initialZoom: cityZoom,
                minZoom: mapMinZoom,
                maxZoom: mapMaxZoom,
                cameraConstraint: CameraConstraint.contain(bounds: mapBounds),
                backgroundColor: colors.surface,
                onPositionChanged: (MapCamera camera, bool hasGesture) {
                  _updateStopTaps(camera.zoom >= stopTapMinZoom);
                  if (hasGesture) {
                    widget.onPan();
                  }
                },
              ),
              children: <Widget>[
                // Darken the OSM raster tiles when the map theme toggle is on.
                // The built-in helper applies the inversion + hue rotation
                // matrix once on the tile container (cheaper than per-tile
                // filtering).
                if (_mapDark)
                  darkModeTilesContainerBuilder(context, tileLayer)
                else
                  tileLayer,
                // Premium muting without a GPU cost: one tinted box above
                // the tiles. No ColorFiltered, no blend mode, no blur.
                ColoredBox(color: colors.mapScrim),
                if (widget._effectiveRoutePoints.isNotEmpty) ...<Widget>[
                  _routeLayer(
                    points: widget._effectiveRoutePoints,
                    color: colors.bg,
                    width: routeCasingDp,
                    dashed: false,
                  ),
                  _routeLayer(
                    points: widget._effectiveRoutePoints,
                    color: _lineColor(context),
                    width: routeStrokeDp,
                    dashed: widget.dashedRoute,
                  ),
                  RouteDirectionLayer(
                    points: widget._effectiveRoutePoints,
                    fill: colors.surface,
                    outline: _lineColor(context),
                    maxArrows: maxRouteArrows,
                  ),
                ],
                if (widget._effectiveReturnRoutePoints.isNotEmpty) ...<Widget>[
                  _routeLayer(
                    points: widget._effectiveReturnRoutePoints,
                    color: colors.bg,
                    width: routeCasingDp,
                    dashed: false,
                  ),
                  _routeLayer(
                    points: widget._effectiveReturnRoutePoints,
                    color: _lineColor(context).withValues(alpha: 0.55),
                    width: routeStrokeDp,
                    dashed: true,
                  ),
                  RouteDirectionLayer(
                    points: widget._effectiveReturnRoutePoints.reversed
                        .toList(),
                    fill: colors.surface,
                    outline: _lineColor(context).withValues(alpha: 0.75),
                    maxArrows: maxRouteArrows,
                  ),
                ],
                if (widget.stops.isNotEmpty)
                  MarkerLayer(
                    rotate: false,
                    alignment: Alignment.center,
                    markers: <Marker>[
                      for (final GlobalStop stop in widget.stops)
                        Marker(
                          key: ValueKey<String>('stop-${stop.id}'),
                          point: LatLng(stop.lat, stop.lng),
                          width: widget.onStopTap != null && _stopTapsEnabled
                              ? 48
                              : 16,
                          height: widget.onStopTap != null && _stopTapsEnabled
                              ? 48
                              : 16,
                          child: _StopDot(
                            name: stop.name,
                            onTap: widget.onStopTap != null && _stopTapsEnabled
                                ? () => widget.onStopTap!(stop)
                                : null,
                          ),
                        ),
                    ],
                  ),
                MarkerLayer(
                  rotate: false,
                  alignment: Alignment.center,
                  markers: <Marker>[
                    if (widget.personalStop != null)
                      Marker(
                        key: const ValueKey<String>('my-stop-marker'),
                        point: widget.personalStop!,
                        width: markerHitDp,
                        height: markerHitDp,
                        child: _MyStopMarker(label: widget.personalStopLabel),
                      ),
                    for (final VehicleVM v in widget.vehicles.take(maxMarkers))
                      Marker(
                        // Stable keys: the age sort reorders every tick, so
                        // reconciliation by index would attach marker state
                        // (and repaints) to the wrong bus.
                        key: ValueKey<int>(v.key),
                        point: LatLng(v.lat, v.lng),
                        width: markerHitDp,
                        height: markerHitDp,
                        child: VehicleMarker(
                          key: ValueKey<String>('marker-${v.key}'),
                          vehicle: v,
                          lineKey: widget.lineKey,
                          selected: v.key == widget.selectedKey,
                          pulse: pulse,
                          ringColor: colors.surface,
                          onTap: widget.onVehicleTap == null
                              ? null
                              : () => widget.onVehicleTap!(v),
                        ),
                      ),
                    if (widget.viewerPosition != null)
                      Marker(
                        point: widget.viewerPosition!,
                        width: markerHitDp,
                        height: markerHitDp,
                        child: _ViewerDot(),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const MapBackButton(),
        const MapAttributionChip(),
        Positioned(
          top: Space.x12,
          right: Space.x2,
          child: Material(
            color: colors.surface.withValues(alpha: 0.9),
            shape: const CircleBorder(),
            child: IconButton(
              tooltip: _mapDark ? 'Mapa claro' : 'Mapa escuro',
              icon: Icon(_mapDark ? Icons.light_mode : Icons.dark_mode),
              onPressed: () {
                setState(() => _mapDark = !_mapDark);
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted && !_tileReset.isClosed) {
                    _tileReset.add(null);
                  }
                });
              },
            ),
          ),
        ),
        if (widget.panned)
          MapLocateControls(
            bottomPadding: widget.controlsBottomPadding,
            onLocateViewer: widget.onLocateViewer,
            onLocateBus: widget.onLocateBus,
          ),
      ],
    );
  }

  /// Centre used before the first camera fit: the viewer first, then the
  /// live vehicles, else the city centre (service-area centre). The city
  /// centre is the fallback for every case with no better position: no
  /// location found, permission missing, lookup still loading, map just
  /// opened.
  LatLng _initialCenter() {
    final LatLng? viewer = widget.viewerPosition;
    if (viewer != null) {
      return viewer;
    }
    if (widget.vehicles.isNotEmpty) {
      final VehicleVM first = widget.vehicles.first;
      return LatLng(first.lat, first.lng);
    }
    return mapBounds.center;
  }

  /// Colour of the route line, taken from the deterministic line palette.
  Color _lineColor(BuildContext context) {
    return lineColorOf(
      widget.lineKey,
      brightness: Theme.of(context).brightness,
    );
  }

  /// One route polyline: the casing under the coloured stroke.
  Widget _routeLayer({
    required List<LatLng> points,
    required Color color,
    required double width,
    bool dashed = false,
  }) {
    return PolylineLayer<Object>(
      polylines: <Polyline<Object>>[
        Polyline<Object>(
          points: points,
          strokeWidth: width,
          color: color,
          pattern: dashed
              ? StrokePattern.dashed(segments: routeDashSegments)
              : const StrokePattern.solid(),
        ),
      ],
    );
  }
}

/// Viewer dot: blue core with a white ring and a blue halo, like Google
/// Maps, so it is easy to tell apart from vehicle markers. Blue is a
/// fixed accent (not a theme token) because the dot must stay
/// recognisable in both light and dark themes.
class _ViewerDot extends StatelessWidget {
  static const Color _blue = Color(0xFF1A73E8);

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      label: 'Sua posição',
      child: Center(
        child: Container(
          width: 22,
          height: 22,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: _blue.withValues(alpha: 0.20),
            shape: BoxShape.circle,
          ),
          child: Container(
            width: 14,
            height: 14,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _blue,
              shape: BoxShape.circle,
              border: Border.all(color: colors.surface, width: 2.5),
            ),
          ),
        ),
      ),
    );
  }
}

/// Bus stop dot: small muted circle with a surface ring. Never a bus
/// glyph and never pulsing, so it cannot read as a vehicle. Names come
/// from survey or OSM data, never invented. Tappable at the maximum street
/// zoom to open the stop sheet; below it stays a decorative, non-semantic
/// dot. Reports still use the user's coarse area, not a manually chosen
/// stop (D83).
class _StopDot extends StatelessWidget {
  /// Creates a stop dot with the posted [name], if mapped.
  const _StopDot({this.name, this.onTap});

  /// Posted stop name, null when unmapped.
  final String? name;

  /// Tap handler when the dot is tappable. Null keeps it decorative.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final String label = name == null || name!.isEmpty
        ? UiStrings.stopTitle
        : UiStrings.stopLabel(name!);
    final Widget dot = Center(
      child: Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(
          color: colors.inkMuted,
          shape: BoxShape.circle,
          border: Border.all(color: colors.surface, width: 2),
        ),
      ),
    );
    if (onTap == null) {
      return ExcludeSemantics(child: dot);
    }
    return Semantics(
      container: true,
      button: true,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox.expand(child: dot),
      ),
    );
  }
}

/// Personal stop marker: a 26 dp primary circle with a surface ring and a
/// white inner dot. Deliberately unlike a vehicle marker (no glyph, no
/// pulse) so it never reads as a bus. Drawn only when the rider picks a
/// stop; never animated.
class _MyStopMarker extends StatelessWidget {
  /// Creates the personal stop marker.
  const _MyStopMarker({this.label});

  /// Semantics label, e.g. the distance sentence.
  final String? label;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      label: label ?? UiStrings.myStopTitle,
      excludeSemantics: true,
      child: Center(
        child: Container(
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: colors.primary,
            shape: BoxShape.circle,
            border: Border.all(color: colors.surface, width: 3),
          ),
          child: SizedBox(
            width: 8,
            height: 8,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.onPrimary,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
