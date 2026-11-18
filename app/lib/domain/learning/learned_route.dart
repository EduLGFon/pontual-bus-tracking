// De-identified learned route polyline. Pure Dart, no Flutter imports.

/// A learned route polyline produced by the data-learning subsystem.
class LearnedRoute {
  /// Creates a learned route.
  const LearnedRoute({
    required this.version,
    required this.direction,
    required this.polyline,
    this.returnPolyline,
    this.returnDirection,
    this.polylines = const <int, String>{},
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

  /// Direction number of [returnPolyline], when known.
  final int? returnDirection;

  /// All direction -> polyline pairs parsed from the payload.
  final Map<int, String> polylines;

  /// Number of trips contributing to this route.
  final int trips;

  /// ISO timestamp when the route was computed.
  final String? computedAt;

  /// Whether the payload falls back to static data.
  final bool fallback;

  static const List<String> _secondaryKeys = <String>[
    'return_polyline',
    'polyline_return',
    'returnPolyline',
    'polylineReturn',
    'secondary_polyline',
    'polyline_secondary',
    'polyline2',
    'polyline_back',
    'back_polyline',
  ];

  /// Parses a learned route from JSON. Tolerant of old single-direction
  /// payloads and of several both-directions shapes.
  factory LearnedRoute.fromJson(Map<String, dynamic> json) {
    final int primaryDir = (json['dir'] as num?)?.toInt() ?? 0;
    final String? primaryPoly = json['polyline'] as String?;

    final Map<int, String> map = <int, String>{};
    if (primaryPoly != null) {
      map[primaryDir] = primaryPoly;
    }

    // Both-directions payload as a list of route objects.
    final Object? routesRaw =
        json['routes'] ?? json['directions'] ?? json['polylines'];
    if (routesRaw is List) {
      for (final dynamic e in routesRaw) {
        if (e is Map) {
          final Map<String, dynamic> m = e.cast<String, dynamic>();
          final num? d =
              m['dir'] as num? ?? m['direction'] as num? ?? m['d'] as num?;
          final Object? p = m['polyline'] ?? m['poly'] ?? m['route'];
          if (p is String && d != null) {
            map[d.toInt()] = p;
          } else if (p is String && map.isEmpty) {
            map[primaryDir] = p;
          }
        } else if (e is String) {
          // Bare polyline list: assign sequential directions.
          final int dir = map.length;
          map[dir == 0 ? primaryDir : (primaryDir == 0 ? 1 : 0)] = e;
        }
      }
    } else if (routesRaw is Map) {
      routesRaw.forEach((dynamic k, dynamic v) {
        final int? d = int.tryParse(k.toString());
        if (v is String && d != null) {
          map[d] = v;
        } else if (v is Map) {
          final Map<String, dynamic> m = v.cast<String, dynamic>();
          final num? dd = m['dir'] as num? ?? m['direction'] as num? ?? d;
          final Object? p = m['polyline'] ?? m['poly'] ?? m['route'];
          if (p is String && dd != null) {
            map[dd.toInt()] = p;
          }
        }
      });
    }

    // Secondary polyline fields.
    for (final String key in _secondaryKeys) {
      final Object? p = json[key];
      if (p is String) {
        final int d = primaryDir == 0 ? 1 : 0;
        map[d] = p;
      }
    }

    String? returnPoly;
    int? returnDir;
    for (final MapEntry<int, String> e in map.entries) {
      if (e.key != primaryDir) {
        returnPoly = e.value;
        returnDir = e.key;
        break;
      }
    }

    final String? resolvedPrimary =
        primaryPoly ??
        (map.isNotEmpty ? map[primaryDir] ?? map.values.first : null);

    return LearnedRoute(
      version: (json['v'] as num?)?.toInt() ?? 0,
      direction: primaryDir,
      polyline: resolvedPrimary,
      returnPolyline: returnPoly,
      returnDirection: returnDir,
      polylines: Map<int, String>.unmodifiable(map),
      trips: (json['trips'] as num?)?.toInt() ?? 0,
      computedAt: json['computed_at'] as String?,
      fallback: json['fallback'] as bool? ?? false,
    );
  }
}
