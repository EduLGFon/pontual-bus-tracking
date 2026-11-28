// Widget tests for the line map camera and tile reload reliability.
import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:pontual/features/map/tile_source.dart';
import 'package:pontual/ui/features/line/line_map.dart';
import 'package:pontual/ui/design/theme/theme.dart';
import 'package:pontual/ui/models/vehicle_vm.dart';
import 'package:pontual/data/api/dto.dart';
import 'package:pontual/ui/models/reliability.dart';
import 'package:pontual/ui/design/components/reliability_card.dart';
import 'package:pontual/ui/strings/ui_strings.dart';

Widget _app({
  List<VehicleVM> vehicles = const <VehicleVM>[],
  List<LatLng> routePoints = const <LatLng>[],
  LatLng? viewerPosition,
}) {
  return MaterialApp(
    theme: pontualLightTheme(),
    home: Scaffold(
      body: LineMap(
        lineKey: 'seven',
        vehicles: vehicles,
        tileUrlTemplate: 'https://tile.example/{z}/{x}/{y}.png',
        httpClient: MockClient((_) async => http.Response.bytes(<int>[], 404)),
        routePoints: routePoints,
        viewerPosition: viewerPosition,
        onPan: () {},
        onLocateViewer: () {},
        onLocateBus: () {},
      ),
    ),
  );
}

void main() {
  testWidgets('no vehicles and no route opens at city zoom on map center', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.pump();
    final LineMapState state = tester.state(find.byType(LineMap));
    state.fitToContent();
    await tester.pump();
    expect(state.mapController.camera.center, mapBounds.center);
    expect(state.mapController.camera.zoom, cityZoom);
  });

  testWidgets('no vehicles with route fits the route, not the whole map', (
    tester,
  ) async {
    const List<LatLng> route = <LatLng>[
      LatLng(-18.70, -39.85),
      LatLng(-18.75, -39.90),
    ];
    await tester.pumpWidget(_app(routePoints: route));
    await tester.pump();
    final LineMapState state = tester.state(find.byType(LineMap));
    state.fitToContent();
    await tester.pump();
    // Not the whole service area.
    expect(state.mapController.camera.center, isNot(mapBounds.center));
    expect(state.mapController.camera.zoom, greaterThan(cityZoom));
    expect(state.mapController.camera.zoom, lessThanOrEqualTo(15));
    final LatLng routeCenter = LatLngBounds.fromPoints(route).center;
    expect(
      state.mapController.camera.center.latitude,
      closeTo(routeCenter.latitude, 1e-3),
    );
    expect(
      state.mapController.camera.center.longitude,
      closeTo(routeCenter.longitude, 1e-3),
    );
  });

  testWidgets('a late viewer does not override a route fit', (tester) async {
    const List<LatLng> route = <LatLng>[
      LatLng(-18.70, -39.85),
      LatLng(-18.75, -39.90),
    ];
    await tester.pumpWidget(_app());
    await tester.pump();
    final LineMapState state = tester.state(find.byType(LineMap));
    await tester.pumpWidget(_app(routePoints: route));
    await tester.pump();
    await tester.pump();
    final LatLng routeCenter = state.mapController.camera.center;
    final double routeZoom = state.mapController.camera.zoom;
    expect(routeZoom, greaterThan(cityZoom));

    const LatLng viewer = LatLng(-18.55, -39.70);
    await tester.pumpWidget(_app(routePoints: route, viewerPosition: viewer));
    await tester.pump();
    await tester.pump();
    expect(
      state.mapController.camera.center.latitude,
      closeTo(routeCenter.latitude, 1e-6),
    );
    expect(
      state.mapController.camera.center.longitude,
      closeTo(routeCenter.longitude, 1e-6),
    );
    expect(state.mapController.camera.zoom, routeZoom);
    expect(state.mapController.camera.zoom, isNot(neighbourhoodZoom));
  });

  testWidgets('theme toggle requests exactly one tile reload', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pump();
    final LineMapState state = tester.state(find.byType(LineMap));
    int count = 0;
    state.tileResets.listen((_) => count++);
    // Find the theme toggle by its tooltip.
    await tester.tap(find.byTooltip('Mapa escuro'));
    await tester.pump();
    await tester.pump();
    expect(count, 1);
  });

  testWidgets('route points arriving later refit the camera', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pump();
    const List<LatLng> route = <LatLng>[
      LatLng(-18.70, -39.85),
      LatLng(-18.75, -39.90),
    ];
    await tester.pumpWidget(_app(routePoints: route));
    await tester.pump();
    await tester.pump();
    final LineMapState state = tester.state(find.byType(LineMap));
    expect(state.mapController.camera.center, isNot(mapBounds.center));
    expect(state.mapController.camera.zoom, greaterThan(cityZoom));
    expect(state.mapController.camera.zoom, lessThanOrEqualTo(15));
    final LatLng routeCenter = LatLngBounds.fromPoints(route).center;
    expect(
      state.mapController.camera.center.latitude,
      closeTo(routeCenter.latitude, 1e-3),
    );
    expect(
      state.mapController.camera.center.longitude,
      closeTo(routeCenter.longitude, 1e-3),
    );
  });

  testWidgets('panned map does not refit when route points arrive', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.pump();
    // A panned map must not refit when route points arrive.
    const List<LatLng> route = <LatLng>[
      LatLng(-18.70, -39.85),
      LatLng(-18.75, -39.90),
    ];
    await tester.pumpWidget(
      MaterialApp(
        theme: pontualLightTheme(),
        home: Scaffold(
          body: LineMap(
            lineKey: 'seven',
            vehicles: const <VehicleVM>[],
            tileUrlTemplate: 'https://tile.example/{z}/{x}/{y}.png',
            httpClient: MockClient(
              (_) async => http.Response.bytes(<int>[], 404),
            ),
            routePoints: const <LatLng>[],
            panned: true,
            onPan: () {},
            onLocateViewer: () {},
            onLocateBus: () {},
          ),
        ),
      ),
    );
    await tester.pump();
    final LineMapState before = tester.state(find.byType(LineMap));
    final double zoomBefore = before.mapController.camera.zoom;
    final LatLng centerBefore = before.mapController.camera.center;
    await tester.pumpWidget(
      MaterialApp(
        theme: pontualLightTheme(),
        home: Scaffold(
          body: LineMap(
            lineKey: 'seven',
            vehicles: const <VehicleVM>[],
            tileUrlTemplate: 'https://tile.example/{z}/{x}/{y}.png',
            httpClient: MockClient(
              (_) async => http.Response.bytes(<int>[], 404),
            ),
            routePoints: route,
            panned: true,
            onPan: () {},
            onLocateViewer: () {},
            onLocateBus: () {},
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    final LineMapState after = tester.state(find.byType(LineMap));
    expect(after.mapController.camera.center, centerBefore);
    expect(after.mapController.camera.zoom, zoomBefore);
  });

  test('ArrivalsPayload parses headwayP90Min', () {
    final ArrivalsPayload p = ArrivalsPayload.fromJson(<String, dynamic>{
      't': 10,
      'line': 60,
      'passages': <int>[0, 900, 2100],
      'headwayMin': 15.0,
      'headwayP90Min': 22.5,
      'sampleSize': 3,
    });
    expect(p.headwayP90Min, 22.5);
  });

  test('reliability hides below two passages or missing scheduled headway', () {
    expect(
      reliabilityOf(
        passages: const <int>[0],
        headwayMin: 10.0,
        scheduledHeadwayMin: 10.0,
        headwayP90Min: 12.0,
      ),
      isNull,
    );
    expect(
      reliabilityOf(
        passages: const <int>[0, 600],
        headwayMin: 10.0,
        scheduledHeadwayMin: null,
        headwayP90Min: 12.0,
      ),
      isNull,
    );
  });

  testWidgets('reliability card shows median and p90 copy', (
    WidgetTester tester,
  ) async {
    const ReliabilityVM r = ReliabilityVM(
      typicalDelayMin: 2,
      sampleSize: 3,
      bars: <double>[0.5, 1.0],
      headwayMin: 12.0,
      headwayP90Min: 18.0,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: pontualLightTheme(),
        home: const Scaffold(body: ReliabilityCard(reliability: r)),
      ),
    );
    expect(find.text(UiStrings.reliabilityRecentWindow), findsOneWidget);
    expect(find.text(UiStrings.reliabilityMedian(12)), findsOneWidget);
    expect(find.text(UiStrings.reliabilityP90(18)), findsOneWidget);
  });

  testWidgets('reliability card hides when sample size is zero', (
    WidgetTester tester,
  ) async {
    const ReliabilityVM r = ReliabilityVM(
      typicalDelayMin: 2,
      sampleSize: 0,
      bars: <double>[],
      headwayMin: 12.0,
      headwayP90Min: 18.0,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: pontualLightTheme(),
        home: const Scaffold(body: ReliabilityCard(reliability: r)),
      ),
    );
    expect(find.byType(ReliabilityCard), findsOneWidget);
    expect(find.text(UiStrings.reliabilityMedian(12)), findsNothing);
  });

  testWidgets('reliability card omits p90 when missing', (
    WidgetTester tester,
  ) async {
    const ReliabilityVM r = ReliabilityVM(
      typicalDelayMin: 2,
      sampleSize: 3,
      bars: <double>[0.5],
      headwayMin: 12.0,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: pontualLightTheme(),
        home: const Scaffold(body: ReliabilityCard(reliability: r)),
      ),
    );
    expect(find.text(UiStrings.reliabilityMedian(12)), findsOneWidget);
    expect(find.text(UiStrings.reliabilityP90(18)), findsNothing);
  });
}
