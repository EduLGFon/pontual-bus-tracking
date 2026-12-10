// Pure geographic helpers for place search. No Flutter imports.
import 'dart:math' as math;

import 'package:pontual/core/geo/geo.dart';
import 'package:pontual/domain/learning/learned_route.dart';
import 'package:pontual/domain/learning/learned_route_index.dart';
import 'package:pontual/domain/learning/learned_stop.dart';

/// Minimum distance in meters from [point] to any segment of [polyline].
/// Returns [double.infinity] when the polyline has fewer than two points.
/// The longitude scale is hoisted from [point] latitude once: city-scale
/// error versus per-segment mid-latitude is negligible for the 500 m gate.
double minDistanceToPolylineM(LatLng point, List<LatLng> polyline) {
  if (polyline.length < 2) {
    if (polyline.length == 1) {
      return distM(point.lat, point.lng, polyline[0].lat, polyline[0].lng);
    }
    return double.infinity;
  }
  const double mPerDegLat = 111320.0;
  final double mPerDegLng = 111320.0 * math.cos(point.lat * math.pi / 180.0);
  double best = double.infinity;
  for (int i = 0; i < polyline.length - 1; i++) {
    final double d = _pointToSegmentM(
      point,
      polyline[i],
      polyline[i + 1],
      mPerDegLat,
      mPerDegLng,
    );
    if (d < best) best = d;
  }
  return best;
}

double _pointToSegmentM(
  LatLng p,
  LatLng a,
  LatLng b,
  double mPerDegLat,
  double mPerDegLng,
) {
  final double ax = a.lng * mPerDegLng;
  final double ay = a.lat * mPerDegLat;
  final double bx = b.lng * mPerDegLng;
  final double by = b.lat * mPerDegLat;
  final double px = p.lng * mPerDegLng;
  final double py = p.lat * mPerDegLat;
  final double vx = bx - ax;
  final double vy = by - ay;
  final double wx = px - ax;
  final double wy = py - ay;
  final double len2 = vx * vx + vy * vy;
  double t = len2 == 0 ? 0 : (wx * vx + wy * vy) / len2;
  if (t < 0) t = 0;
  if (t > 1) t = 1;
  final double cx = ax + t * vx;
  final double cy = ay + t * vy;
  final double dx = px - cx;
  final double dy = py - cy;
  return math.sqrt(dx * dx + dy * dy);
}

/// Whether a line entry passes near a place point. No allocation on
/// the route hit path; the stop scan reads learned stops directly.
bool linePassesNear({
  required LatLng place,
  required LearnedRouteEntry entry,
  double routeRadiusM = 500,
  double stopRadiusM = 300,
}) {
  final double routeD = minDistanceToPolylineM(place, entry.points);
  if (routeD <= routeRadiusM) return true;
  return minDistanceToEntryStopsM(place, entry) <= stopRadiusM;
}

/// Minimum distance in meters from [point] to the learned stops of
/// [entry]. Reads stops directly, no intermediate point list.
double minDistanceToEntryStopsM(LatLng point, LearnedRouteEntry entry) {
  if (entry.stops.isEmpty) return double.infinity;
  double best = double.infinity;
  for (final LearnedStop s in entry.stops) {
    final double d = distM(point.lat, point.lng, s.lat, s.lng);
    if (d < best) best = d;
  }
  return best;
}

/// Whether a learned route should be used instead of static geometry.
bool shouldUseLearnedRoute(LearnedRoute? route) =>
    route != null && route.isValid && !route.isStale();

/// Whether callers should fall back to static geometry for [route].
bool fallbackToStaticRoute(LearnedRoute? route) =>
    !shouldUseLearnedRoute(route);

/// Alias.
bool useLearnedRoute(LearnedRoute? route) => shouldUseLearnedRoute(route);
