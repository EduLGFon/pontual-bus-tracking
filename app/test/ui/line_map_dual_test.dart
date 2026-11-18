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
}
