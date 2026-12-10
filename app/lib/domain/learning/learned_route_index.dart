// In-memory index of published learned routes, used by place search.
// Pure Dart, no Flutter imports. Coordinates come only from published
// aggregates (polylines and stop centroids).
import 'package:pontual/core/geo/geo.dart';
import 'package:pontual/domain/learning/learned_stop.dart';

/// One published learned route entry (one direction of one line).
class LearnedRouteEntry {
  /// Creates an entry.
  const LearnedRouteEntry({
    required this.lineId,
    required this.code,
    required this.direction,
    required this.polyline,
    required this.points,
    required this.stops,
    required this.trips,
    this.version = 0,
    this.computedAt,
    this.fallback = false,
  });

  /// Line id.
  final int lineId;

  /// Line code.
  final String code;

  /// Travel direction (0 or 1).
  final int direction;

  /// Encoded polyline.
  final String polyline;

  /// Decoded polyline points.
  final List<LatLng> points;

  /// Learned stops along this direction.
  final List<LearnedStop> stops;

  /// Contributing trip count.
  final int trips;

  /// Learned route version, when published by the server.
  final int version;

  /// ISO timestamp when the route was computed.
  final String? computedAt;

  /// Whether the payload falls back to static data.
  final bool fallback;

  /// True when this entry carries usable learned geometry.
  bool get isValid => !fallback && polyline.isNotEmpty && points.length >= 2;

  /// Alias for [isValid].
  bool get isUsable => isValid;

  /// Best-effort parse of [computedAt].
  DateTime? get computedAtDate {
    if (computedAt == null || computedAt!.isEmpty) return null;
    try {
      return DateTime.parse(computedAt!);
    } on FormatException {
      return null;
    }
  }

  /// Whether this entry is stale relative to [now].
  bool isStale({DateTime? now, Duration maxAge = const Duration(minutes: 15)}) {
    if (!isValid) return true;
    final DateTime? dt = computedAtDate;
    if (dt == null) return false;
    final DateTime ref = now ?? DateTime.now();
    return ref.difference(dt).abs() > maxAge;
  }

  /// Whether this entry is strictly newer than [other].
  bool isNewerThan(LearnedRouteEntry other) {
    if (version != other.version) return version > other.version;
    final DateTime? a = computedAtDate;
    final DateTime? b = other.computedAtDate;
    if (a != null && b != null && a != b) return a.isAfter(b);
    if (trips != other.trips) return trips > other.trips;
    return false;
  }

  /// Parses an entry from the bulk endpoint JSON.
  factory LearnedRouteEntry.fromJson(Map<String, dynamic> json) {
    final String polyline = json['polyline'] as String? ?? '';
    final List<LatLng> points = polyline.isEmpty
        ? const <LatLng>[]
        : decodePolyline(polyline);
    final List<dynamic> rawStops =
        (json['stops'] as List<dynamic>?) ?? const <dynamic>[];
    final int version =
        (json['version'] as num?)?.toInt() ?? (json['v'] as num?)?.toInt() ?? 0;
    final String? computedAt = json['computed_at'] as String?;
    final bool fallback = json['fallback'] as bool? ?? false;
    return LearnedRouteEntry(
      lineId: (json['line'] as num).toInt(),
      code: json['code'] as String,
      direction: (json['dir'] as num?)?.toInt() ?? 0,
      polyline: polyline,
      points: points,
      trips: (json['trips'] as num?)?.toInt() ?? 0,
      version: version,
      computedAt: computedAt,
      fallback: fallback,
      stops: rawStops
          .map(
            (dynamic e) => LearnedStop.fromJson(
              (e as Map<dynamic, dynamic>).cast<String, dynamic>(),
            ),
          )
          .toList(growable: false),
    );
  }
}

/// Index of all published learned routes, keyed for quick lookup.
class LearnedRoutesIndex {
  /// Creates an index from a list of entries.
  const LearnedRoutesIndex(this.entries);

  /// All published entries.
  final List<LearnedRouteEntry> entries;

  /// Best entry for [lineId] and optional [direction]. Prefers valid,
  /// non-stale geometry with the newest version.
  LearnedRouteEntry? bestFor(int lineId, {int? direction}) {
    LearnedRouteEntry? best;
    for (final LearnedRouteEntry e in entries) {
      if (e.lineId != lineId) continue;
      if (direction != null && e.direction != direction) continue;
      if (best == null) {
        best = e;
      } else if (_betterEntry(e, best)) {
        best = e;
      }
    }
    return best;
  }

  /// Returns a new index with at most one entry per (line, direction),
  /// keeping the newest valid geometry.
  LearnedRoutesIndex deduplicated() {
    final Map<String, LearnedRouteEntry> byKey = <String, LearnedRouteEntry>{};
    for (final LearnedRouteEntry e in entries) {
      final String key = '${e.lineId}:${e.direction}';
      final LearnedRouteEntry? cur = byKey[key];
      if (cur == null || _betterEntry(e, cur)) byKey[key] = e;
    }
    return LearnedRoutesIndex(byKey.values.toList(growable: false));
  }

  /// Parses the bulk endpoint response.
  factory LearnedRoutesIndex.fromJson(Map<String, dynamic> json) {
    final List<dynamic> raw =
        (json['routes'] as List<dynamic>?) ?? const <dynamic>[];
    return LearnedRoutesIndex(
      raw
          .map(
            (dynamic e) => LearnedRouteEntry.fromJson(
              (e as Map<dynamic, dynamic>).cast<String, dynamic>(),
            ),
          )
          .toList(growable: false),
    );
  }

  /// Empty index.
  static const LearnedRoutesIndex empty = LearnedRoutesIndex(
    <LearnedRouteEntry>[],
  );
}

/// Whether [candidate] should replace [current] when selecting the newest
/// valid geometry. Valid, non-stale entries always win over stale/fallback
/// ones; ties break by version, computed time, then trip count.
bool _betterEntry(LearnedRouteEntry candidate, LearnedRouteEntry current) {
  if (candidate.isValid != current.isValid) return candidate.isValid;
  if (candidate.isStale() != current.isStale()) {
    return !candidate.isStale();
  }
  return candidate.isNewerThan(current);
}
