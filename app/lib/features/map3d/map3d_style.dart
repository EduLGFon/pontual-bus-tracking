// Loads the bundled MapLibre style for the 3D map and resolves the PMTiles
// URLs against the deployed static host (or a local offline file when
// present). The buildings and bridges overlays are separate sources: a 404
// leaves the basemap intact, so this loader never probes them.
import 'dart:convert';
import 'dart:ui' show Brightness;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show rootBundle;
import 'package:maplibre/maplibre.dart' show MapStyle, MapStyleJson;
import 'package:pontual/features/map/offline_map.dart';

/// Deployed static host for the city PMTiles file. No third-party host.
const String map3dDeployedBase = ownMapHost;

/// Microsoft buildings overlay on our own host. Kept as a separate source
/// so a failed request cannot hide the Protomaps basemap.
const String map3dDefaultBuildingsUrl =
    'https://pontual.spotnik.space/maps/buildings.pmtiles';

/// Compile-time override for QA and local builds. Empty means use the
/// deployed default; any value is used verbatim by the renderer.
const String map3dBuildingsUrlOverride = String.fromEnvironment(
  'MAP3D_BUILDINGS_URL',
);

/// Resolves the buildings overlay URL: the compile-time define wins when
/// set, otherwise the deployed own-host archive is used.
String resolveMap3dBuildingsUrl() {
  const String override = map3dBuildingsUrlOverride;
  return override.isNotEmpty ? override : map3dDefaultBuildingsUrl;
}

/// Bridge-deck overlay on our own host. Separate source so a 404 leaves
/// the basemap and roads intact.
const String map3dDefaultBridgesUrl =
    'https://pontual.spotnik.space/maps/bridges.pmtiles';

/// Compile-time override for QA and local builds. Empty means use the
/// deployed default; any value is used verbatim by the renderer.
const String map3dBridgesUrlOverride = String.fromEnvironment(
  'MAP3D_BRIDGES_URL',
);

/// Resolves the bridges overlay URL: the compile-time define wins when
/// set, otherwise the deployed own-host archive is used.
String resolveMap3dBridgesUrl() {
  const String override = map3dBridgesUrlOverride;
  return override.isNotEmpty ? override : map3dDefaultBridgesUrl;
}

/// Glyph path served by the app on every platform. On web the vendored PBFs
/// live next to the app bundle, so a relative URL avoids the undeployed host.
const String map3dGlyphPath = 'maps/fonts/{fontstack}/{range}.pbf';

/// Resolves the glyph URL template. Web keeps it relative to the app origin;
/// native reads from the given [host] or our deployed static host.
String resolveMap3dGlyphs({required bool isWeb, String? host}) {
  if (isWeb) {
    return map3dGlyphPath;
  }
  final String base = host ?? map3dDeployedBase;
  final String origin = base.endsWith('/')
      ? base.substring(0, base.length - 1)
      : base;
  return '$origin/$map3dGlyphPath';
}

/// Resolves the PMTiles base for the 3D style: a local file URL when one is
/// available, otherwise the deployed static host.
String resolveMap3dPmtilesBase({String? localFileUrl}) {
  if (localFileUrl != null && localFileUrl.isNotEmpty) {
    return localFileUrl;
  }
  return map3dDeployedBase;
}

/// Loads the style asset matching [brightness], substitutes the PMTiles URL
/// and returns a [MapStyleJson]. Throws if the asset cannot be loaded so the
/// caller can fall back to 2D.
Future<MapStyle> loadMap3dStyle(
  Brightness brightness, {
  String? localFileUrl,
  bool? isWeb,
}) async {
  final String asset = brightness == Brightness.dark
      ? offlineDarkStyleAsset
      : offlineLightStyleAsset;
  final String raw = await rootBundle.loadString(asset);
  final String base = resolveMap3dPmtilesBase(localFileUrl: localFileUrl);
  final String url = resolvePmtilesUrl(base);
  final String substituted = substitutePmtilesUrl(
    raw,
    url,
    buildingsUrl: resolveMap3dBuildingsUrl(),
  ).replaceAll('{BRIDGES_URL}', resolveMap3dBridgesUrl());
  final Map<String, dynamic> decoded =
      jsonDecode(substituted) as Map<String, dynamic>;
  decoded['glyphs'] = resolveMap3dGlyphs(isWeb: isWeb ?? kIsWeb);
  return MapStyle.json(jsonEncode(decoded));
}
