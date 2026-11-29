// Linha screen: the hero screen of the new UI. Compact is a full-bleed map
// with a draggable bottom sheet; from 600 dp a side panel replaces the
// sheet. The dock is contextual: "Estou neste ônibus" on a shareable line
// and hidden otherwise. See docs/ui/UI_SPEC.md 7.5.
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart' as latlong2;
import 'package:pontual/app/providers.dart';
import 'package:pontual/data/realtime/vehicle_repository.dart';
import 'package:pontual/data/static_data/static_data.dart';
import 'package:pontual/domain/learning/global_stop.dart';
import 'package:pontual/features/trip/location_service.dart';
import 'package:pontual/ui/adapters/lines_adapter.dart';
import 'package:pontual/ui/adapters/reports_adapter.dart';
import 'package:pontual/ui/adapters/local_stores.dart';
import 'package:pontual/ui/adapters/personal_arrival.dart';
import 'package:pontual/ui/adapters/vehicles_adapter.dart';
import 'package:pontual/ui/design/components/live_pulse.dart';
import 'package:pontual/ui/design/theme/context.dart';
import 'package:pontual/ui/design/tokens/motion.dart';
import 'package:pontual/ui/design/tokens/spacing.dart';
import 'package:pontual/ui/features/line/line_dock.dart';
import 'package:pontual/ui/features/line/line_expanded.dart';
import 'package:pontual/ui/features/line/line_map.dart';
import 'package:pontual/features/map3d/map_camera_controls.dart';
import 'package:pontual/features/map3d/map_mode.dart';
import 'package:pontual/features/map3d/map3d_loader.dart';
import 'package:pontual/features/map3d/map3d_math.dart';
import 'package:pontual/ui/features/map3d/map_mode_switch.dart';
// Deferred so the MapLibre engine loads only when 3D is selected.
import 'package:pontual/features/map3d/map3d_view.dart' deferred as map3d;
import 'package:pontual/ui/features/line/stop_sheet.dart';
import 'package:pontual/ui/features/line/line_not_found.dart';
import 'package:pontual/ui/features/line/line_sheet.dart';
import 'package:pontual/ui/features/line/line_sheet_geometry.dart';
import 'package:pontual/ui/features/line/my_stop_location.dart';
import 'package:pontual/ui/features/line/personal_arrival_providers.dart';
import 'package:pontual/ui/features/line/personal_stop_match.dart';
import 'package:pontual/ui/features/line/viewer_location.dart';
import 'package:pontual/ui/models/report_vm.dart';
import 'package:pontual/ui/models/vehicle_vm.dart';
import 'package:pontual/ui/router/route_observer.dart';
import 'package:pontual/ui/strings/ui_strings.dart';

/// Fallback tile URL template, the same one the data layer uses.
const String _tileUrlFallback =
    'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

/// Line screen for the line key in the route parameters.
class LineScreen extends ConsumerStatefulWidget {
  /// Creates the screen.
  const LineScreen({required this.lineKey, this.tab, super.key});

  /// Stable line key from /line/:key.
  final String lineKey;

  /// Tab from the route query, `agora` or `horarios`.
  final String? tab;

  @override
  ConsumerState<LineScreen> createState() => _LineScreenState();
}

class _LineScreenState extends ConsumerState<LineScreen>
    with RouteAware, WidgetsBindingObserver {
  final DraggableScrollableController _sheet = DraggableScrollableController();
  final GlobalKey<LineMapState> _mapKey = GlobalKey<LineMapState>();
  final GlobalKey _map3dKey = GlobalKey();
  final Map3dLoader _map3dLoader = Map3dLoader();

  StaticLine? _staticLine;
  bool _streamStarted = false;
  VehicleRepository? _repo;

  /// Invalidates post-frame starts scheduled before a cover closed the
  /// stream, so returning quickly cannot open two sockets.
  int _streamGeneration = 0;

  /// The last stop future. A start waits for it, so a fast cover-then-back
  /// cannot overlap a close with a reconnect on the same repository.
  Future<void> _streamStopped = Future<void>.value();

  /// False while a full page covers this screen. The viewer socket is
  /// closed then (ARCHITECTURE.md 8.8.4 and 10.4.6) and reopened on return.
  bool _routeVisible = true;

  /// True once the route observer subscription is in place.
  bool _subscribed = false;

  bool _panned = false;
  bool _mapOpened = false;
  int? _selectedKey;

  /// True once the enter-time camera fit has run. The lines load async, so
  /// the map often does not exist on the first frame; the fit is issued
  /// from the first build that actually has a map instead of once from
  /// initState, where it silently no-ops.
  bool _didInitialFit = false;

  /// Whether that fit already framed live vehicles. When the first fit ran
  /// on an empty vehicle list and buses arrive later, one more fit frames
  /// them, unless the rider already took the camera.
  bool _initialFitHadVehicles = false;

  /// True once the one automatic viewer-fix attempt was scheduled.
  bool _autoFixScheduled = false;

  /// Camera captured before a 2D/3D switch, restored on the new map.
  latlong2.LatLng? _pendingInitialCenter;
  double? _pendingInitialZoom;
  bool _skipInitialFit = false;

  /// False while the app is not resumed. Refreshes wait for resume.
  bool _resumed = true;

  /// Last refresh attempt, including the map focus tap. Null means the
  /// loaded fix's own timestamp is the baseline.
  DateTime? _viewerRefreshAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // The camera never moves when the sheet is dragged: expanding the line
    // details must not change the map focus. See _ensureInitialFit.
  }

  /// Backgrounding the app hides this screen without a route change, so
  /// close the socket and stop the 5 s ticker. Resuming reopens only when
  /// no full page covers the screen. ARCHITECTURE.md 8.8.4 and 10.4.6.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _resumed = true;
      final StaticLine? line = _staticLine;
      if (_routeVisible && line != null && line.pilot) {
        _startStream(line.id);
      }
      return;
    }
    _resumed = false;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _stopStream();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_subscribed) {
      return;
    }
    final ModalRoute<dynamic>? route = ModalRoute.of(context);
    if (route is PageRoute<dynamic>) {
      appPageRouteObserver.subscribe(this, route);
      _subscribed = true;
    }
  }

  /// A full page (the trip screen, a policy page) now covers this screen.
  /// Close the viewer socket: no stream while it is not visible.
  @override
  void didPushNext() {
    _routeVisible = false;
    _stopStream();
  }

  /// The covering page popped: reopen the stream and keep the screen state.
  @override
  void didPopNext() {
    _routeVisible = true;
    final StaticLine? line = _staticLine;
    if (line != null && line.pilot) {
      _startStream(line.id);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    appPageRouteObserver.unsubscribe(this);
    _sheet.dispose();
    // The repository is kept in a field: reading a provider in dispose of a
    // disposed element is unsafe in Riverpod.
    unawaited(_repo?.stop());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<List<StaticLine>> lines = ref.watch(linesProvider);
    final List<StaticLine> all = lines.value ?? const <StaticLine>[];
    final StaticLine? staticLine = _lineOf(all, widget.lineKey);
    if (staticLine == null) {
      return const LineNotFound();
    }
    _staticLine = staticLine;
    if (staticLine.pilot) {
      // Reuses the existing 5 s vehicle tick; no new timer or position
      // stream. The handler throttles itself to one refresh per minute.
      ref.listen<AsyncValue<int>>(vehicleTickProvider, (_, _) {
        _onVehicleTick();
      });
      ref.listen<MapMode>(mapModeProvider, (MapMode? previous, MapMode next) {
        if (previous != null && previous != next) {
          final MapCameraControls? active = _activeMapState;
          final CameraSnapshot? snap = active?.cameraSnapshot;
          _pendingInitialCenter = snap?.center;
          _pendingInitialZoom = snap?.zoom;
          _skipInitialFit = true;
        }
        if (previous == MapMode.threeD && next == MapMode.flat) {
          _map3dLoader.reset();
        }
      });
      _scheduleAutoViewerFix();
      _startStream(staticLine.id);
    }
    final bool dataSaver = ref.watch(settingsProvider).dataSaver;
    final bool showMap = _mapOpened || !dataSaver;
    final List<VehicleVM> vehicles = _vehiclesOf(staticLine);
    final PersonalArrivalVM? personal = staticLine.pilot
        ? ref.watch(personalArrivalProvider(staticLine.id))
        : null;
    final List<ReportVM> reports = staticLine.pilot
        ? ref.watch(reportsVmProvider(staticLine.id))
        : const <ReportVM>[];
    final bool compact = MediaQuery.sizeOf(context).width < 600;
    if (showMap) {
      _ensureInitialFit(
        vehicles,
        padding: compact
            ? EdgeInsets.only(bottom: sheetPixels(_screenHeight, _peek))
            : EdgeInsets.zero,
      );
    }
    return LivePulse(
      reduceMotionMode: ref.watch(settingsProvider).reduceMotionMode,
      child: Stack(
        children: <Widget>[
          Scaffold(
            backgroundColor: context.colors.bg,
            body: SafeArea(
              top: !compact,
              child: compact
                  ? _compact(
                      staticLine: staticLine,
                      vehicles: vehicles,
                      reports: reports,
                      map: showMap,
                      personal: personal,
                    )
                  : _wide(
                      staticLine: staticLine,
                      vehicles: vehicles,
                      reports: reports,
                      map: showMap,
                      personal: personal,
                    ),
            ),
          ),
          if (personal?.stopId != null)
            PersonalArrivalRefresher(
              key: ValueKey<String>(personal!.stopId!),
              lineId: staticLine.id,
              stopId: personal.stopId!,
            ),
        ],
      ),
    );
  }

  /// Full-bleed map with the draggable sheet on top.
  Widget _compact({
    required StaticLine staticLine,
    required List<VehicleVM> vehicles,
    required List<ReportVM> reports,
    required bool map,
    PersonalArrivalVM? personal,
  }) {
    final bool shareable = staticLine.pilot;
    // A modal sheet (chooser, consent, permission, progress) sits above
    // this route while it is current: the contextual pill hides with it,
    // so the sheet owns every action button. Same rule as the shell dock.
    final bool modalOpen = !(ModalRoute.of(context)?.isCurrent ?? true);

    return Stack(
      children: <Widget>[
        Positioned.fill(
          // The map sits outside the sheet rebuild path.
          child: RepaintBoundary(
            child: map
                ? Semantics(
                    container: true,
                    explicitChildNodes: true,
                    label: _mapLabel(staticLine, vehicles),
                    child: _mapLayer(
                      vehicles,
                      controlsBottomPadding:
                          sheetPixels(_screenHeight, _peek) + Space.x3,
                      personal: personal,
                    ),
                  )
                : const SizedBox(),
          ),
        ),
        DraggableScrollableSheet(
          controller: _sheet,
          initialChildSize: _peek,
          minChildSize: _peek,
          maxChildSize: sheetFull,
          snap: true,
          snapSizes: _snaps,
          builder: (BuildContext context, ScrollController controller) {
            return LineSheet(
              line: lineVmOf(staticLine),
              staticLine: staticLine,
              vehicles: vehicles,
              reports: reports,
              scrollController: controller,
              viewer: ref.watch(viewerFixProvider).position,
              initialTab: widget.tab,
              onTabChanged: _onTabChanged,
              onShowMap: _openMap,
              showMapAction: !map,
              onVehicleTap: (VehicleVM v) => _focus(v, map),
              onFollow: (VehicleVM v) => _follow(v, map),
              personal: personal,
              onEnableLocation: () => showMyStopLocationSheet(context, ref),
              onRefresh: () => _refreshPersonal(staticLine.id, personal),
              onTapLead: (VehicleVM v) => _focus(v, map),
            );
          },
        ),
        if (shareable && !modalOpen)
          Positioned(
            right: 0,
            left: 0,
            bottom: sheetPixels(_screenHeight, _peek) + Space.x3,
            // The pill floats above the peek sheet only. Once the sheet
            // drags past peek it would cover the Agora and Horarios rows,
            // so it fades out and stops hitting tests.
            child: ListenableBuilder(
              listenable: _sheet,
              builder: (BuildContext context, Widget? child) {
                final bool expanded =
                    _sheet.isAttached && _sheet.size > _peek + 0.05;
                return AnimatedOpacity(
                  opacity: expanded ? 0 : 1,
                  duration: const Duration(milliseconds: 160),
                  child: IgnorePointer(ignoring: expanded, child: child),
                );
              },
              child: LineDock(line: staticLine),
            ),
          ),
      ],
    );
  }

  /// Side panel plus map, above 600 dp.
  Widget _wide({
    required StaticLine staticLine,
    required List<VehicleVM> vehicles,
    required List<ReportVM> reports,
    required bool map,
    PersonalArrivalVM? personal,
  }) {
    final bool modalOpen = !(ModalRoute.of(context)?.isCurrent ?? true);
    return LineExpanded(
      map: map ? _mapLayer(vehicles, personal: personal) : const SizedBox(),
      dock: staticLine.pilot && !modalOpen ? LineDock(line: staticLine) : null,
      panel: LineSheet(
        line: lineVmOf(staticLine),
        staticLine: staticLine,
        vehicles: vehicles,
        reports: reports,
        scrollController: ScrollController(),
        viewer: ref.watch(viewerFixProvider).position,
        initialTab: widget.tab,
        showMapAction: false,
        onVehicleTap: (VehicleVM v) => _focus(v, map),
        onFollow: (VehicleVM v) => _follow(v, map),
        personal: personal,
        onEnableLocation: () => showMyStopLocationSheet(context, ref),
        onRefresh: () => _refreshPersonal(staticLine.id, personal),
        onTapLead: (VehicleVM v) => _focus(v, map),
      ),
    );
  }

  /// The map layer, shared by both layouts. [controlsBottomPadding] keeps
  /// the recenter control above the sheet or the dock.
  MapCameraControls? get _activeMapState {
    if (ref.read(mapModeProvider) == MapMode.threeD) {
      return _map3dKey.currentState as MapCameraControls?;
    }
    return _mapKey.currentState;
  }

  Widget _mapLayer(
    List<VehicleVM> vehicles, {
    double controlsBottomPadding = Space.x3,
    PersonalArrivalVM? personal,
  }) {
    final List<GlobalStop> stops =
        ref.watch(allStopsProvider).value ?? const <GlobalStop>[];
    final String code = _staticLine?.code ?? '';
    final int? lineId = _staticLine?.id;
    final ({List<latlong2.LatLng> go, List<latlong2.LatLng> back}) decoded =
        (code.isEmpty || lineId == null)
        ? (go: const <latlong2.LatLng>[], back: const <latlong2.LatLng>[])
        : ref.watch(decodedRouteProvider((lineId: lineId, code: code)));
    final List<latlong2.LatLng> routePoints = decoded.go;
    final List<latlong2.LatLng> returnRoutePoints = decoded.back;
    final GlobalStop? personalGlobal = matchPersonalStop(
      stops: stops,
      stopId: personal?.stopId,
      lat: personal?.stopLat,
      lng: personal?.stopLng,
    );
    final latlong2.LatLng? personalStop =
        personal?.stopLat != null && personal?.stopLng != null
        ? latlong2.LatLng(personal!.stopLat!, personal.stopLng!)
        : null;
    final MapMode mode = ref.watch(mapModeProvider);
    final Widget map = mode == MapMode.threeD
        ? FutureBuilder<void>(
            future: _map3dLoader.load(map3d.loadLibrary),
            builder: (BuildContext context, AsyncSnapshot<void> snapshot) {
              if (snapshot.hasError) {
                _map3dLoader.reset();
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) {
                    ref.read(mapModeProvider.notifier).set(MapMode.flat);
                  }
                });
                return const Center(
                  child: Text('Não foi possível carregar o mapa 3D.'),
                );
              }
              if (snapshot.connectionState != ConnectionState.done) {
                return const SizedBox.shrink();
              }
              return map3d.Map3dView(
                key: _map3dKey,
                lineKey: code,
                initialCenter: _pendingInitialCenter,
                initialZoom: _pendingInitialZoom,
                modeSwitch: const MapModeSwitch(),
                vehicles: vehicles,
                routePoints: routePoints,
                returnRoutePoints: returnRoutePoints,
                dashedRoute: !(_staticLine?.pilot ?? false),
                stops: stops,
                personalStop: personalStop,
                personalStopGlobal: personalGlobal,
                selectedKey: _selectedKey,
                dataSaver: ref.watch(settingsProvider).dataSaver,
                viewerPosition: ref.watch(viewerFixProvider).position,
                onVehicleTap: (VehicleVM v) => _focus(v, true),
                onStopTap: (GlobalStop s) => showStopSheet(context, s),
                onPan: () => setState(() => _panned = true),
                panned: _panned,
                onUnavailable: () {
                  _map3dLoader.reset();
                  if (mounted) {
                    ref.read(mapModeProvider.notifier).set(MapMode.flat);
                  }
                },
              );
            },
          )
        : _buildLineMap(
            vehicles,
            personal,
            controlsBottomPadding,
            initialCenter: _pendingInitialCenter,
            initialZoom: _pendingInitialZoom,
          );
    // The map widget owns the overlay rail, so the switch is a parameter
    // instead of a second Positioned that could drift over the chips.
    return map;
  }

  Widget _buildLineMap(
    List<VehicleVM> vehicles,
    PersonalArrivalVM? personal,
    double controlsBottomPadding, {
    latlong2.LatLng? initialCenter,
    double? initialZoom,
  }) {
    final String tileUrl = ref.watch(tileUrlProvider).value ?? _tileUrlFallback;
    final List<GlobalStop> stops =
        ref.watch(allStopsProvider).value ?? const <GlobalStop>[];
    final String code = _staticLine?.code ?? '';
    final int? lineId = _staticLine?.id;
    final ({List<latlong2.LatLng> go, List<latlong2.LatLng> back}) decoded =
        (code.isEmpty || lineId == null)
        ? (go: const <latlong2.LatLng>[], back: const <latlong2.LatLng>[])
        : ref.watch(decodedRouteProvider((lineId: lineId, code: code)));
    final List<latlong2.LatLng> routePoints = decoded.go;
    final List<latlong2.LatLng> returnRoutePoints = decoded.back;
    // The personal stop is a learned stop of this line: the global stop
    // that carries it opens the same sheet as any other dot. Only the
    // opaque ids travel; the coordinates stay on the device.
    final GlobalStop? personalGlobal = matchPersonalStop(
      stops: stops,
      stopId: personal?.stopId,
      lat: personal?.stopLat,
      lng: personal?.stopLng,
    );
    return LineMap(
      // Global key so the parent can command the camera without rebuilding
      // the map when the sheet moves.
      key: _mapKey,
      lineKey: code,
      modeSwitch: const MapModeSwitch(),
      vehicles: vehicles,
      tileUrlTemplate: tileUrl,
      stops: stops,
      routePoints: routePoints,
      returnRoutePoints: returnRoutePoints,
      dashedRoute: !(_staticLine?.pilot ?? false),
      panned: _panned,
      selectedKey: _selectedKey,
      viewerPosition: ref.watch(viewerFixProvider).position,
      personalStop: personal?.stopLat != null && personal?.stopLng != null
          ? latlong2.LatLng(personal!.stopLat!, personal.stopLng!)
          : null,
      personalStopLabel: personal?.stopDistanceM == null
          ? null
          : UiStrings.myStopMapLabel(personal!.stopDistanceM!),
      personalStopGlobal: personalGlobal,
      controlsBottomPadding: controlsBottomPadding,
      initialCenter: initialCenter,
      initialZoom: initialZoom,
      onPan: () => setState(() => _panned = true),
      onLocateViewer: _locateViewer,
      onLocateBus: () {
        setState(() => _panned = false);
        // ignore: avoid_dynamic_calls
        _activeMapState?.centerOnClosestBus();
      },
      onVehicleTap: (VehicleVM v) => _focus(v, true),
      onStopTap: (GlobalStop s) => showStopSheet(context, s),
    );
  }

  /// Issues the enter-time camera fit from the first build that actually
  /// has a map, then at most one more fit when live vehicles arrive after
  /// an empty first fit. Never called from sheet movement: expanding the
  /// line details must not change the map focus. Deferred past the frame:
  /// moving the camera rebuilds the map, which is illegal mid-build.
  void _ensureInitialFit(
    List<VehicleVM> vehicles, {
    required EdgeInsets padding,
  }) {
    if (_skipInitialFit) {
      _skipInitialFit = false;
      _pendingInitialCenter = null;
      _pendingInitialZoom = null;
      _didInitialFit = true;
      _initialFitHadVehicles = true;
      return;
    }
    final bool hasActiveMap = _activeMapState != null;
    if (_didInitialFit) {
      if (shouldLateVehicleRefit(
        didInitialFit: true,
        initialFitHadVehicles: _initialFitHadVehicles,
        panned: _panned,
        hasActiveMap: hasActiveMap,
        hasVehicles: vehicles.isNotEmpty,
      )) {
        _initialFitHadVehicles = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_panned) {
            _activeMapState?.fitToContent(padding: padding);
          }
        });
      }
      return;
    }
    if (!canInitialFit(hasActiveMap: hasActiveMap)) {
      return;
    }
    _didInitialFit = true;
    _initialFitHadVehicles = vehicles.isNotEmpty;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _activeMapState?.fitToContent(padding: padding);
      }
    });
  }

  /// Vehicles of the line, capped at the marker cap.
  List<VehicleVM> _vehiclesOf(StaticLine line) {
    if (!line.pilot) {
      return const <VehicleVM>[];
    }
    return ref.watch(vehiclesVmProvider(line.id)).take(maxMarkers).toList();
  }

  /// Starts the live stream for a shareable line, once per visible period.
  void _startStream(int lineId) {
    if (_streamStarted || !_routeVisible) {
      return;
    }
    _streamStarted = true;
    final int generation = ++_streamGeneration;
    final VehicleRepository repo = ref.read(vehicleRepoProvider(lineId));
    _repo = repo;
    final Future<void> stopped = _streamStopped;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // A cover pushed between this build and the callback must not be
      // reconnected by a stale post-frame start, and a fast cover-then-back
      // must not overlap the close with the reconnect.
      await stopped;
      if (!mounted || !_routeVisible || generation != _streamGeneration) {
        return;
      }
      unawaited(repo.start(lineId));
    });
  }

  /// Closes the viewer socket while another page covers this screen.
  /// ARCHITECTURE.md 8.8.4 and 10.4.6: no stream when the screen is not visible.
  void _stopStream() {
    final VehicleRepository? repo = _repo;
    _repo = null;
    _streamStarted = false;
    _streamGeneration += 1;
    if (repo != null) {
      final Future<void> stopped = repo.stop();
      _streamStopped = stopped;
      unawaited(stopped);
    }
  }

  /// Opens the map behind the list in the data saver mode.
  void _openMap() {
    setState(() => _mapOpened = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        // ignore: avoid_dynamic_calls
        _activeMapState?.fitToContent();
      }
    });
  }

  /// Schedules the one automatic viewer-fix attempt after the first frame.
  /// The controller owns the per-install flag and never opens the in-app
  /// privacy sheet; the OS/browser prompt is the only first-use UI.
  void _scheduleAutoViewerFix() {
    if (_autoFixScheduled) {
      return;
    }
    _autoFixScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      if (!_tryAdoptLiveTripFix()) {
        unawaited(ref.read(viewerFixProvider.notifier).requestAutomatic());
      }
    });
  }

  /// Refreshes the viewer fix on the existing 5 s tick, at most once per
  /// minute while the screen is visible, the app resumed and data saver
  /// off. A tick with no held fix does nothing: only an explicit tap may
  /// ask for permission again.
  void _onVehicleTick() {
    if (!mounted || !_routeVisible || !_resumed) {
      return;
    }
    if (ref.read(settingsProvider).dataSaver) {
      return;
    }
    if (_tryAdoptLiveTripFix()) {
      return;
    }
    final ViewerFixState fix = ref.read(viewerFixProvider);
    final DateTime now = ref.read(viewerNowProvider)();
    if (!viewerFixRefreshDue(
      fix: fix,
      now: now,
      lastAttempt: _viewerRefreshAt,
    )) {
      return;
    }
    unawaited(_refreshViewerOnTick(now));
  }

  /// Tries to reuse the active trip's latest in-memory fix for the viewer
  /// dot. Returns true when a fresh fix was adopted. Coordinates stay in
  /// memory only and are not sent by this path.
  bool _tryAdoptLiveTripFix() {
    final TripFix? Function() reader = ref.read(liveTripFixReaderProvider);
    final TripFix? fix = reader();
    if (fix == null) {
      return false;
    }
    final DateTime now = ref.read(viewerNowProvider)();
    final DateTime fixAt = DateTime.fromMillisecondsSinceEpoch(
      fix.acceptedAtMs,
    );
    if (now.difference(fixAt) > viewerTripFixMaxAge) {
      return false;
    }
    final ViewerFixState current = ref.read(viewerFixProvider);
    if (current.at != null &&
        fix.acceptedAtMs <= current.at!.millisecondsSinceEpoch) {
      return false;
    }
    ref.read(viewerFixProvider.notifier).adoptTripFix(fix);
    return true;
  }

  Future<void> _refreshViewerOnTick(DateTime now) async {
    final bool started = await ref
        .read(viewerFixProvider.notifier)
        .request(force: true, silent: true, auto: true);
    if (started) {
      _viewerRefreshAt = now;
    }
  }

  /// Invalidates the personal arrival data after a refresh request.
  void _refreshPersonal(int lineId, PersonalArrivalVM? personal) {
    final bool adopted = _tryAdoptLiveTripFix();
    if (!adopted) {
      if (ref.read(viewerFixProvider).position != null) {
        unawaited(ref.read(viewerFixProvider.notifier).request(force: true));
      } else {
        unawaited(showMyStopLocationSheet(context, ref));
      }
    }
    ref.invalidate(learnedStopsProvider(lineId));
    if (personal?.stopId != null) {
      ref.invalidate(etaProvider((lineId: lineId, stopId: personal!.stopId!)));
    }
  }

  /// Map "focus on viewer": recentre now, force a fresh fix, then recentre
  /// again when it lands. The tap also restarts the 60 s refresh window so
  /// the tick does not immediately duplicate this request.
  void _locateViewer() {
    setState(() => _panned = false);
    // ignore: avoid_dynamic_calls
    _activeMapState?.centerOnViewer();
    final DateTime now = ref.read(viewerNowProvider)();
    if (_tryAdoptLiveTripFix()) {
      _viewerRefreshAt = now;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          // ignore: avoid_dynamic_calls
          _activeMapState?.centerOnViewer();
        }
      });
      return;
    }
    _viewerRefreshAt = now;
    unawaited(_refreshViewerFromLocate());
  }

  Future<void> _refreshViewerFromLocate() async {
    await ref
        .read(viewerFixProvider.notifier)
        .request(force: true, silent: true);
    if (!mounted) {
      return;
    }
    // The refresh updates the fix state, but the map widget still holds
    // the old viewerPosition until the next build. Defer the second
    // recenter to a post-frame callback so it reads the rebuilt value.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        // ignore: avoid_dynamic_calls
        _activeMapState?.centerOnViewer();
      }
    });
  }

  /// Selects a vehicle and drags the sheet back to peek.
  void _focus(VehicleVM vehicle, bool mapVisible) {
    setState(() => _selectedKey = vehicle.key);
    if (mapVisible && _sheet.isAttached) {
      unawaited(
        _sheet.animateTo(
          _peek,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
        ),
      );
    }
  }

  /// Snaps the sheet for the selected tab: Horários needs room, so half;
  /// Agora reads fine at peek. Instant with reduce-motion.
  void _onTabChanged(String tab) {
    if (!_sheet.isAttached) {
      return;
    }
    final double target = tab == SheetTab.timetable ? sheetHalf : _peek;
    final ReduceMotionMode motion = ref.read(settingsProvider).reduceMotionMode;
    if (AppMotion.reduced(context, motion)) {
      _sheet.jumpTo(target);
      return;
    }
    unawaited(
      _sheet.animateTo(
        target,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  /// Accessible summary of the map; the Agora list is the alternative.
  String _mapLabel(StaticLine line, List<VehicleVM> vehicles) {
    final String live = vehicles.isEmpty
        ? UiStrings.homeLiveNone
        : '${vehicles.length} ${UiStrings.liveCount}';
    return '${UiStrings.mapOfLine} ${line.short}, $live';
  }

  /// Follows a vehicle: selects the marker and recentres on it.
  void _follow(VehicleVM vehicle, bool mapVisible) {
    setState(() => _selectedKey = vehicle.key);
    if (mapVisible) {
      _focus(vehicle, mapVisible);
    }
  }

  /// Peek fraction, never below 220 dp.
  double get _peek => sheetPeekFraction(_screenHeight);

  /// Snap sizes of the sheet.
  List<double> get _snaps => sheetSnapSizes(_screenHeight);

  /// Screen height in logical pixels.
  double get _screenHeight => MediaQuery.sizeOf(context).height;

  /// Line by key, null for an unknown key.
  StaticLine? _lineOf(List<StaticLine> lines, String key) {
    for (final StaticLine l in lines) {
      if (l.code == key) {
        return l;
      }
    }
    return null;
  }
}
