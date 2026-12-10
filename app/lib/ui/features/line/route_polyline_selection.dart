// Polyline selection/validation for learned routes. Pure Dart, no state.
// Rejects merged way-back artifacts and stale/invalid geometry so the map
// falls back to static data instead of rendering a wrong route.
import 'package:latlong2/latlong.dart' as latlong2;
import 'package:pontual/domain/learning/learned_route.dart';

/// Minimum points for a route polyline to be renderable.
const int minRoutePoints = 4;

/// Minimum total length (m) before a fold-back check is meaningful.
const double _minFoldCheckLengthM = 1200;

/// End-near-start ratio that indicates a merged out-and-back artifact.
const double _roundTripRatio = 0.18;

/// End-to-apex ratio that indicates a folded way-back artifact.
const double _foldBackRatio = 0.30;

/// Maximum age (days) for a learned route to be preferred over static.
const int maxLearnedRouteAgeDays = 30;

/// Returns true when [points] look like a merged go+back (way-back) artifact.
///
/// Signals: the path returns near its origin after traveling far away, which
/// is the shape produced when opposite directions are merged into one
/// polyline. Short or degenerate inputs are not flagged.
bool isMergedWayBackPolyline(List<latlong2.LatLng> points) {
  if (points.length < minRoutePoints) return false;
  const _Dist dist = _Dist();
  double totalM = 0;
  for (int i = 1; i < points.length; i++) {
    totalM += dist.m(points[i - 1], points[i]);
  }
  if (totalM < _minFoldCheckLengthM) return false;

  final latlong2.LatLng start = points.first;
  final latlong2.LatLng end = points.last;
  final double endToStartM = dist.m(start, end);
  if (endToStartM / totalM < _roundTripRatio) {
    return true;
  }

  double apexDistM = 0;
  for (final latlong2.LatLng p in points) {
    final double d = dist.m(start, p);
    if (d > apexDistM) apexDistM = d;
  }
  if (apexDistM > _minFoldCheckLengthM &&
      endToStartM / apexDistM < _foldBackRatio) {
    return true;
  }

  return false;
}

/// Returns true when [points] are a valid, non-merged route polyline.
bool isValidRoutePolyline(List<latlong2.LatLng> points) {
  if (points.length < minRoutePoints) return false;
  if (isMergedWayBackPolyline(points)) return false;
  return true;
}

/// Parses [computedAt] to UTC milliseconds, or null when missing/invalid.
///
/// Zone-less timestamps are interpreted as UTC (server contract) so boundary
/// ages are not shifted by the device local timezone.
int? learnedRouteComputedAtMs(LearnedRoute route) {
  final String? raw = route.computedAt;
  if (raw == null || raw.isEmpty) return null;
  final DateTime? dt = DateTime.tryParse(raw);
  if (dt == null) return null;
  if (dt.isUtc) return dt.millisecondsSinceEpoch;
  return DateTime.utc(
    dt.year,
    dt.month,
    dt.day,
    dt.hour,
    dt.minute,
    dt.second,
    dt.millisecond,
    dt.microsecond,
  ).millisecondsSinceEpoch;
}

/// Returns true when [route] is too stale to prefer over static data.
///
/// A route with no timestamp is treated as stale only when it also carries no
/// version signal (legacy/unknown). Versioned routes without a timestamp are
/// accepted so we do not hide valid learned geometry.
bool isStaleLearnedRoute(LearnedRoute route, {DateTime? now}) {
  final int? ms = learnedRouteComputedAtMs(route);
  if (ms == null) {
    return route.version <= 0 && route.trips <= 0;
  }
  final DateTime nowDt = now ?? DateTime.now().toUtc();
  final DateTime at = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
  final Duration age = nowDt.difference(at);
  if (age.isNegative) return false;
  return age.inDays > maxLearnedRouteAgeDays;
}

/// Picks the preferred learned route between [a] and [b].
///
/// Prefers the one that is valid and newest by version, then computedAt.
/// Returns null when neither is acceptable.
LearnedRoute? preferNewerValidLearnedRoute(
  LearnedRoute? a,
  LearnedRoute? b, {
  DateTime? now,
}) {
  final bool aOk = isAcceptableLearnedRoute(a, now: now);
  final bool bOk = isAcceptableLearnedRoute(b, now: now);
  if (!aOk && !bOk) return null;
  if (aOk && !bOk) return a;
  if (!aOk && bOk) return b;
  final LearnedRoute aa = a!;
  final LearnedRoute bb = b!;
  if (aa.version != bb.version) {
    return aa.version > bb.version ? aa : bb;
  }
  final int aMs = learnedRouteComputedAtMs(aa) ?? -1;
  final int bMs = learnedRouteComputedAtMs(bb) ?? -1;
  if (aMs != bMs) {
    return aMs > bMs ? aa : bb;
  }
  return aa.trips >= bb.trips ? aa : bb;
}

/// Returns true when [route] is acceptable for rendering (not fallback, not
/// stale, has usable geometry signal).
bool isAcceptableLearnedRoute(LearnedRoute? route, {DateTime? now}) {
  if (route == null) return false;
  if (route.fallback) return false;
  if (route.polyline == null && route.returnPolyline == null) return false;
  if (isStaleLearnedRoute(route, now: now)) return false;
  return true;
}

/// Selects decoded route points for the line, preferring newest valid learned
/// geometry and falling back to static when the learned route is invalid or a
/// merged way-back artifact.
({List<latlong2.LatLng> go, List<latlong2.LatLng> back}) selectRoutePolylines({
  required LearnedRoute? learned,
  required List<latlong2.LatLng> staticGo,
  DateTime? now,
}) {
  final LearnedRoute? chosen = preferNewerValidLearnedRoute(
    learned,
    null,
    now: now,
  );
  if (chosen == null) {
    return (go: staticGo, back: const <latlong2.LatLng>[]);
  }

  List<latlong2.LatLng> go = const <latlong2.LatLng>[];
  List<latlong2.LatLng> back = const <latlong2.LatLng>[];

  if (chosen.polyline != null) {
    final List<latlong2.LatLng> decoded = _safeDecode(chosen.polyline!);
    if (isValidRoutePolyline(decoded)) {
      go = decoded;
    }
  }
  if (chosen.returnPolyline != null) {
    final List<latlong2.LatLng> decoded = _safeDecode(chosen.returnPolyline!);
    if (isValidRoutePolyline(decoded) && !_sameAs(decoded, go)) {
      back = decoded;
    }
  }

  if (go.isEmpty) {
    go = staticGo;
  }
  // Never show a back polyline without a valid go polyline from the same
  // accepted learned route; static fallback is go-only.
  if (go == staticGo) {
    back = const <latlong2.LatLng>[];
  }
  return (go: go, back: back);
}

List<latlong2.LatLng> _safeDecode(String encoded) {
  try {
    // Local lightweight decode to avoid importing app geo types here.
    return _decodePolyline(encoded);
  } on Object {
    return const <latlong2.LatLng>[];
  }
}

bool _sameAs(List<latlong2.LatLng> a, List<latlong2.LatLng> b) {
  if (identical(a, b)) return true;
  if (a.isEmpty || b.isEmpty || a.length != b.length) return false;
  const _Dist dist = _Dist();
  final int mid = a.length ~/ 2;
  return dist.m(a.first, b.first) < 30 &&
      dist.m(a.last, b.last) < 30 &&
      dist.m(a[mid], b[mid]) < 30;
}

/// Minimal polyline decoder (Google encoded polyline). Keeps this helper free
/// of core/geo LatLng type coupling.
List<latlong2.LatLng> _decodePolyline(String encoded) {
  final List<latlong2.LatLng> points = <latlong2.LatLng>[];
  int index = 0;
  int lat = 0;
  int lng = 0;
  while (index < encoded.length) {
    int shift = 0;
    int result = 0;
    int byte;
    do {
      if (index >= encoded.length) return points;
      byte = encoded.codeUnitAt(index++) - 63;
      result |= (byte & 0x1f) << shift;
      shift += 5;
    } while (byte >= 0x20);
    final int dlat = (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
    lat += dlat;

    shift = 0;
    result = 0;
    do {
      if (index >= encoded.length) return points;
      byte = encoded.codeUnitAt(index++) - 63;
      result |= (byte & 0x1f) << shift;
      shift += 5;
    } while (byte >= 0x20);
    final int dlng = (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
    lng += dlng;

    points.add(latlong2.LatLng(lat / 1e5, lng / 1e5));
  }
  return points;
}

class _Dist {
  const _Dist();

  double m(latlong2.LatLng a, latlong2.LatLng b) {
    const latlong2.Distance d = latlong2.Distance();
    return d.as(latlong2.LengthUnit.Meter, a, b);
  }
}
