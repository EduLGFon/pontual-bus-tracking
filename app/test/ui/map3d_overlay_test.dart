@TestOn('vm')
library;

// Pure math and style-wiring tests for the 3D overlay parity. No platform
// view is mounted.
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pontual/features/map/offline_map.dart';
import 'package:pontual/features/map3d/map3d_attribution.dart';
import 'package:pontual/features/map3d/map3d_loader.dart';
import 'package:pontual/features/map3d/map3d_math.dart';
import 'package:pontual/features/map3d/map3d_style.dart';
import 'package:pontual/features/map3d/offline_archive.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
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

  test('web glyphs are relative to the app origin', () {
    expect(
      resolveMap3dGlyphs(isWeb: true, host: map3dDeployedBase),
      'maps/fonts/{fontstack}/{range}.pbf',
    );
  });

  test('native glyphs use the own host', () {
    expect(
      resolveMap3dGlyphs(isWeb: false),
      'https://pontual.spotnik.space/maps/fonts/{fontstack}/{range}.pbf',
    );
    expect(
      resolveMap3dGlyphs(isWeb: false, host: 'https://mirror.test/'),
      'https://mirror.test/maps/fonts/{fontstack}/{range}.pbf',
    );
  });

  test('PMTiles magic check', () {
    expect(hasPmtilesMagic('PMTiles'.codeUnits), isTrue);
    expect(hasPmtilesMagic(<int>[...'PMTiles'.codeUnits, 0, 1, 2]), isTrue);
    expect(hasPmtilesMagic('PMtileS'.codeUnits), isFalse);
    expect(hasPmtilesMagic('PMTile'.codeUnits), isFalse);
    expect(hasPmtilesMagic(<int>[]), isFalse);
  });

  test('offline file URL needs an existing, non-empty valid archive', () async {
    final Directory dir = await Directory.systemTemp.createTemp(
      'map3d-offline-',
    );
    addTearDown(() => dir.delete(recursive: true));
    final File file = File('${dir.path}/$offlineArchiveFileName');

    expect(await offlineArchiveFileUrl(directory: dir), isNull);
    await file.writeAsBytes(<int>[]);
    expect(await offlineArchiveFileUrl(directory: dir), isNull);
    await file.writeAsBytes(<int>[1, 2, 3, 4]);
    expect(await offlineArchiveFileUrl(directory: dir), isNull);

    await file.writeAsBytes(<int>[...'PMTiles'.codeUnits, 0, 0, 0]);
    final String? url = await offlineArchiveFileUrl(directory: dir);
    expect(url, Uri.file(file.absolute.path).toString());
    expect(resolvePmtilesUrl(url!), url);
  });

  test('buildings URL defaults to own host and honors the define', () {
    expect(
      map3dDefaultBuildingsUrl,
      'https://pontual.spotnik.space/maps/buildings.pmtiles',
    );
    expect(
      resolveMap3dBuildingsUrl(),
      map3dBuildingsUrlOverride.isEmpty
          ? map3dDefaultBuildingsUrl
          : map3dBuildingsUrlOverride,
    );
  });

  test('bridges URL defaults to own host and honors the define', () {
    expect(
      map3dDefaultBridgesUrl,
      'https://pontual.spotnik.space/maps/bridges.pmtiles',
    );
    expect(
      resolveMap3dBridgesUrl(),
      map3dBridgesUrlOverride.isEmpty
          ? map3dDefaultBridgesUrl
          : map3dBridgesUrlOverride,
    );
  });

  test('overlay substitution keeps all sources when archives 404', () async {
    const String bridgesUrl =
        'https://pontual.spotnik.space/maps/missing-bridges.pmtiles';
    final String raw = File('assets/map/protomaps-light.json')
        .readAsStringSync();
    final String substituted = substitutePmtilesUrl(
      raw,
      'file:///data/sao_mateus.pmtiles',
      buildingsUrl: 'https://pontual.spotnik.space/maps/missing.pmtiles',
    ).replaceAll('{BRIDGES_URL}', bridgesUrl);
    final Map<String, dynamic> style =
        jsonDecode(substituted) as Map<String, dynamic>;
    final Map<String, dynamic> sources =
        style['sources'] as Map<String, dynamic>;
    expect(sources.keys.toList(), <String>[
      'protomaps',
      'buildings',
      'bridges',
    ]);
    expect(styleHasNoThirdPartyHosts(style), isTrue);
    final Map<String, String> byId = <String, String>{};
    for (final dynamic layer in style['layers'] as List<dynamic>) {
      final Map<String, dynamic> entry = layer as Map<String, dynamic>;
      final Object? source = entry['source'];
      if (source is String) {
        byId[entry['id'] as String] = source;
      }
    }
    expect(byId['buildings'], 'protomaps');
    expect(byId['buildings-3d'], 'protomaps');
    expect(byId['buildings-dense'], 'buildings');
    expect(byId['buildings-dense-3d'], 'buildings');
    expect(byId['bridges-casing'], 'bridges');
    expect(byId['bridges-3d'], 'bridges');

    final dynamic loaded = await loadMap3dStyle(
      Brightness.light,
      localFileUrl: 'file:///data/sao_mateus.pmtiles',
      isWeb: true,
    );
    // ignore: avoid_dynamic_calls - MapStyleJson.json is not on MapStyle base.
    final String loadedJson = loaded.json as String;
    expect(loadedJson, isNot(contains('{BRIDGES_URL}')));
    expect(loadedJson, contains(resolveMap3dBridgesUrl()));
    final Map<String, dynamic> loadedStyle =
        jsonDecode(loadedJson) as Map<String, dynamic>;
    final Map<String, dynamic> loadedSources =
        loadedStyle['sources'] as Map<String, dynamic>;
    expect(loadedSources.keys.toList(), <String>[
      'protomaps',
      'buildings',
      'bridges',
    ]);
    expect(
      (loadedSources['bridges'] as Map<String, dynamic>)['url'],
      'pmtiles://${resolveMap3dBridgesUrl()}',
    );
  });

  testWidgets('overlay credit is visible and announced', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: Center(child: Map3dBuildingsAttribution())),
      ),
    );
    expect(find.text(map3dBuildingsAttribution), findsOneWidget);
    final SemanticsHandle handle = tester.ensureSemantics();
    await tester.pump();
    expect(find.bySemanticsLabel(map3dBuildingsAttribution), findsOneWidget);
    handle.dispose();
  });

  test('line screen loads the deferred 3D library through the cache', () {
    final String source = File('lib/ui/features/line/line_screen.dart')
        .readAsStringSync();
    expect(source, contains('_map3dLoader.load(map3d.loadLibrary)'));
    expect(source, isNot(contains('future: map3d.loadLibrary()')));
  });
}
