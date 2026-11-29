import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:pontual/ui/design/theme/theme.dart';
import 'package:pontual/ui/features/line/line_map.dart';
import 'package:pontual/ui/models/vehicle_vm.dart';
import 'package:pontual/ui/design/components/route_direction_layer.dart';

void main() {
  testWidgets('two point lists render two polyline layers', (tester) async {
    const List<LatLng> go = <LatLng>[
      LatLng(-18.70, -39.85),
      LatLng(-18.75, -39.90),
    ];
    const List<LatLng> back = <LatLng>[
      LatLng(-18.75, -39.90),
      LatLng(-18.70, -39.85),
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
            routePoints: go,
            returnRoutePoints: back,
            onPan: () {},
            onLocateViewer: () {},
            onLocateBus: () {},
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(PolylineLayer<Object>), findsNWidgets(4));
    expect(find.byType(RouteDirectionLayer), findsNWidgets(2));
  });

  testWidgets('single direction renders no return layer', (tester) async {
    const List<LatLng> go = <LatLng>[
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
            routePoints: go,
            onPan: () {},
            onLocateViewer: () {},
            onLocateBus: () {},
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(PolylineLayer<Object>), findsNWidgets(2));
  });

  testWidgets('no viewer opens at the city focus centre', (tester) async {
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
            onPan: () {},
            onLocateViewer: () {},
            onLocateBus: () {},
          ),
        ),
      ),
    );
    await tester.pump();
    final LineMapState state = tester.state(find.byType(LineMap));
    expect(state.mapController.camera.center.latitude, closeTo(-18.7190, 1e-6));
    expect(
      state.mapController.camera.center.longitude,
      closeTo(-39.8565, 1e-6),
    );
    expect(state.mapController.camera.zoom, cityZoom);
    final snap = state.cameraSnapshot;
    expect(snap.latitude, closeTo(-18.7190, 1e-6));
  });

  testWidgets('provided initial camera is restored', (tester) async {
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
            initialCenter: const LatLng(-18.7123, -39.8543),
            initialZoom: 15.5,
            onPan: () {},
            onLocateViewer: () {},
            onLocateBus: () {},
          ),
        ),
      ),
    );
    await tester.pump();
    final LineMapState state = tester.state(find.byType(LineMap));
    expect(state.mapController.camera.center.latitude, closeTo(-18.7123, 1e-6));
    expect(
      state.mapController.camera.center.longitude,
      closeTo(-39.8543, 1e-6),
    );
    expect(state.mapController.camera.zoom, closeTo(15.5, 1e-6));
  });
}
