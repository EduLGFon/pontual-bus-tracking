// De-identified learned route polyline. Pure Dart, no Flutter imports.

/// A learned route polyline produced by the data-learning subsystem.
class LearnedRoute {
  /// Creates a learned route.
  const LearnedRoute({
    required this.version,
    required this.direction,
    required this.polyline,
    this.returnPolyline,
    required this.trips,
    required this.computedAt,
    required this.fallback,
  });

  /// Learned route version.
  final int version;

  /// Travel direction (0 or 1) of the primary polyline.
  final int direction;

  /// Encoded polyline, or null when unavailable.
  final String? polyline;

  /// Encoded polyline for the opposite direction, when published.
  final String? returnPolyline;

  /// Number of trips contributing to this route.
  final int trips;

  /// ISO timestamp when the route was computed.
  final String? computedAt;

  /// Whether the payload falls back to static data.
  final bool fallback;

  /// True when this route carries usable learned geometry (not a fallback
  /// and with a non-empty polyline).
  bool get isValid =>
      !fallback && polyline != null && polyline!.trim().isNotEmpty;

  /// Alias for [isValid].
  bool get isUsable => isValid;

  /// Alias for [isValid].
  bool get hasGeometry => isValid;

  /// Whether the learned geometry should be preferred over static data.
  bool get useLearned => isValid && !isStale();

  /// Best-effort parse of [computedAt] into a [DateTime].
  DateTime? get computedAtDate {
    final String? v = computedAt;
    if (v == null || v.isEmpty) return null;
    try {
      return DateTime.parse(v);
    } on FormatException {
      return null;
    }
  }

  /// Whether this learned route is stale relative to [now].
  bool isStale({DateTime? now, Duration maxAge = const Duration(minutes: 15)}) {
    if (!isValid) return true;
    final DateTime? dt = computedAtDate;
    if (dt == null) return false;
    final DateTime ref = now ?? DateTime.now();
    return ref.difference(dt).abs() > maxAge;
  }

  /// Whether this route is fresh (not stale).
  bool isFresh({
    DateTime? now,
    Duration maxAge = const Duration(minutes: 15),
  }) => !isStale(now: now, maxAge: maxAge);

  /// Whether this route is strictly newer than [other].
  bool isNewerThan(LearnedRoute other) {
    if (version != other.version) return version > other.version;
    final DateTime? a = computedAtDate;
    final DateTime? b = other.computedAtDate;
    if (a != null && b != null && a != b) return a.isAfter(b);
    if (trips != other.trips) return trips > other.trips;
    return false;
  }

  /// Returns the newer of [a] and [b], preferring valid geometry.
  static LearnedRoute? prefer(LearnedRoute? a, LearnedRoute? b) {
    if (a == null) return b;
    if (b == null) return a;
    if (a.isValid != b.isValid) return a.isValid ? a : b;
    if (a.isNewerThan(b)) return a;
    if (b.isNewerThan(a)) return b;
    return a;
  }

  /// Whether callers should fall back to static data for this route.
  bool get shouldFallbackToStatic => !isValid || isStale();

  /// Parses a learned route from JSON. Supports the pinned server shape
  /// ({v, dir, polyline, routes:[{dir,polyline,version,trips}], ...})
  /// and the legacy single-direction payload (no routes key).
  factory LearnedRoute.fromJson(Map<String, dynamic> json) {
    final int primaryDir = (json['dir'] as num?)?.toInt() ?? 0;
    String? primaryPoly = json['polyline'] as String?;
    final int version = (json['v'] as num?)?.toInt() ?? 0;
    final int trips = (json['trips'] as num?)?.toInt() ?? 0;
    final String? computedAt = json['computed_at'] as String?;
    final bool fallback = json['fallback'] as bool? ?? false;

    // routes[] entries.
    final List<Map<String, dynamic>> routes = <Map<String, dynamic>>[];
    final Object? rawRoutes = json['routes'];
    if (rawRoutes is List) {
      for (final dynamic e in rawRoutes) {
        if (e is Map) {
          routes.add(e.cast<String, dynamic>());
        }
      }
    }

    String? returnPoly;
    // Promote routes[0] to primary when top-level polyline is missing.
    bool promoted = false;
    if (primaryPoly == null && routes.isNotEmpty) {
      final Map<String, dynamic> first = routes.first;
      primaryPoly = first['polyline'] as String?;
      promoted = true;
    }
    final int resolvedDir = promoted
        ? ((routes.first['dir'] as num?)?.toInt() ?? primaryDir)
        : primaryDir;

    // Secondary: first routes entry whose dir != resolved primary dir.
    for (final Map<String, dynamic> r in routes) {
      final int? d = (r['dir'] as num?)?.toInt();
      final String? p = r['polyline'] as String?;
      if (p != null && d != null && d != resolvedDir) {
        returnPoly = p;
        break;
      }
    }

    // Avoid double-exposing promoted primary as return.
    if (promoted) {
      returnPoly = null;
    }

    return LearnedRoute(
      version: version,
      direction: resolvedDir,
      polyline: primaryPoly,
      returnPolyline: returnPoly,
      trips: trips,
      computedAt: computedAt,
      fallback: fallback,
    );
  }
}
