// Loads the bundled MapLibre style for the 3D map and resolves the PMTiles
// URL against the deployed static host (or a local offline file when present).
import 'dart:convert';
import 'dart:ui' show Brightness;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show rootBundle;
import 'package:maplibre/maplibre.dart' show MapStyle, MapStyleJson;
import 'package:pontual/features/map/offline_map.dart';

/// Deployed static host for the city PMTiles file. No third-party host.
const String map3dDeployedBase = 'https://pontual.spotnik.space';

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
  final String substituted = substitutePmtilesUrl(raw, url);
  final Map<String, dynamic> decoded =
      jsonDecode(substituted) as Map<String, dynamic>;
  decoded['glyphs'] = resolveMap3dGlyphs(isWeb: isWeb ?? kIsWeb);
  return MapStyle.json(jsonEncode(decoded));
}
