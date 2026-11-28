@TestOn('vm')
library;

// Pure math tests for the 3D overlay parity. No platform view is mounted.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pontual/features/map3d/map3d_loader.dart';
import 'package:pontual/features/map3d/map3d_math.dart';

void main() {
  test('marker cap is 20', () {
    expect(map3dMaxMarkers, 20);
    expect(map3dMarkerCap, 20);
  });

  test('chevron cap is 40', () {
    expect(map3dMaxRouteArrows, 40);
    expect(map3dChevronCap, 40);
  });

  test('camera target selects route when no vehicles', () {
    expect(
      selectMap3dCameraTarget(
        vehicleCount: 0,
        routePointCount: 3,
        hasViewer: true,
      ),
      Map3dCameraTarget.route,
    );
  });

  test('camera target selects viewer when no vehicles or route', () {
    expect(
      selectMap3dCameraTarget(
        vehicleCount: 0,
        routePointCount: 0,
        hasViewer: true,
      ),
      Map3dCameraTarget.viewer,
    );
  });

  test('camera target selects city when nothing else', () {
    expect(
      selectMap3dCameraTarget(
        vehicleCount: 0,
        routePointCount: 0,
        hasViewer: false,
      ),
      Map3dCameraTarget.city,
    );
  });

  test('stop hit radius clamps to 150 m', () {
    expect(map3dStopHitRadiusM(-18.7, 12), 150.0);
  });

  test('stop taps enable at zoom 15', () {
    expect(map3dStopTapEnabled(14.9), isFalse);
    expect(map3dStopTapEnabled(15.0), isTrue);
  });

  test('late vehicle refit decision', () {
    expect(
      shouldLateVehicleRefit(
        didInitialFit: true,
        initialFitHadVehicles: false,
        panned: false,
        hasActiveMap: true,
        hasVehicles: true,
      ),
      isTrue,
    );
    expect(
      shouldLateVehicleRefit(
        didInitialFit: true,
        initialFitHadVehicles: true,
        panned: false,
        hasActiveMap: true,
        hasVehicles: true,
      ),
      isFalse,
    );
  });

  test('initial fit requires active map', () {
    expect(canInitialFit(hasActiveMap: false), isFalse);
    expect(canInitialFit(hasActiveMap: true), isTrue);
  });

  test('initState contains no inherited lookups', () {
    final String source = File('lib/features/map3d/map3d_view.dart')
        .readAsStringSync();
    final int start = source.indexOf('void initState()');
    final int superCall = source.indexOf('super.initState();', start);
    final int end = source.indexOf('}', superCall);
    final String block = source.substring(start, end);
    expect(block.contains('Theme.of'), isFalse);
    expect(block.contains('MediaQuery.of'), isFalse);
  });

  test('Map3dLoader caches and resets', () async {
    final Map3dLoader loader = Map3dLoader();
    int calls = 0;
    Future<void> makeLoad() => loader.load(() async {
      calls++;
    });
    await makeLoad();
    await makeLoad();
    expect(calls, 1);
    loader.reset();
    await makeLoad();
    expect(calls, 2);
  });
}
