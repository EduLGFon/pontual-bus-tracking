// Loads the bundled MapLibre style for the 3D map and resolves the PMTiles
// URL against the deployed static host (or a local offline file when present).
import 'dart:convert';
import 'dart:ui' show Brightness;

import 'package:flutter/services.dart' show rootBundle;
import 'package:maplibre/maplibre.dart' show MapStyle, MapStyleJson;
import 'package:pontual/features/map/offline_map.dart';

/// Deployed static host for the city PMTiles file. No third-party host.
const String map3dDeployedBase = 'https://pontual.spotnik.space';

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
}) async {
  final String asset = brightness == Brightness.dark
      ? offlineDarkStyleAsset
      : offlineLightStyleAsset;
  final String raw = await rootBundle.loadString(asset);
  final String base = resolveMap3dPmtilesBase(localFileUrl: localFileUrl);
  final String url = resolvePmtilesUrl(base);
  final String substituted = substitutePmtilesUrl(raw, url);
  final Map<String, dynamic> decoded =
      jsonDecode(substituted) as Map<String, dynamic>;
  final String glyphBase = base.startsWith('http') ? base : map3dDeployedBase;
  decoded['glyphs'] = '$glyphBase/maps/fonts/{fontstack}/{range}.pbf';
  return MapStyle.json(jsonEncode(decoded));
}
