import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' as latlong2;
import 'package:pontual/core/geo/geo.dart';
import 'package:pontual/domain/learning/learned_route.dart';
import 'package:pontual/domain/learning/learned_route_index.dart';
import 'package:pontual/ui/features/line/route_polyline_selection.dart';

/// Builds a simple out-and-back polyline (merged way-back artifact).
List<latlong2.LatLng> _outAndBack() {
  // Go north ~1.5km then return to start.
  return <latlong2.LatLng>[
    const latlong2.LatLng(-18.72, -39.85),
    const latlong2.LatLng(-18.715, -39.85),
    const latlong2.LatLng(-18.710, -39.85),
    const latlong2.LatLng(-18.705, -39.85),
    const latlong2.LatLng(-18.710, -39.85),
    const latlong2.LatLng(-18.715, -39.85),
    const latlong2.LatLng(-18.7201, -39.8501),
  ];
}

/// Builds a one-way polyline that does not return to origin.
List<latlong2.LatLng> _oneWay() {
  return <latlong2.LatLng>[
    const latlong2.LatLng(-18.72, -39.85),
    const latlong2.LatLng(-18.718, -39.848),
    const latlong2.LatLng(-18.716, -39.846),
    const latlong2.LatLng(-18.714, -39.844),
    const latlong2.LatLng(-18.712, -39.842),
  ];
}

String _enc(List<latlong2.LatLng> pts) => _encodePolyline(pts);

String _encodePolyline(List<latlong2.LatLng> points) {
  final StringBuffer out = StringBuffer();
  int prevLat = 0;
  int prevLng = 0;
  for (final latlong2.LatLng p in points) {
    final int lat = (p.latitude * 1e5).round();
    final int lng = (p.longitude * 1e5).round();
    _writeVarint(out, lat - prevLat);
    _writeVarint(out, lng - prevLng);
    prevLat = lat;
    prevLng = lng;
  }
  return out.toString();
}

void _writeVarint(StringBuffer out, int value) {
  int v = value < 0 ? ~(value << 1) : (value << 1);
  while (v >= 0x20) {
    out.writeCharCode((0x20 | (v & 0x1f)) + 63);
    v >>= 5;
  }
  out.writeCharCode(v + 63);
}

LearnedRoute _route({
  String? polyline,
  String? returnPolyline,
  int version = 1,
  int trips = 5,
  String? computedAt,
  bool fallback = false,
  int dir = 0,
}) {
  return LearnedRoute(
    version: version,
    direction: dir,
    polyline: polyline,
    returnPolyline: returnPolyline,
    trips: trips,
    computedAt: computedAt,
    fallback: fallback,
  );
}

LearnedRouteEntry _entry({
  required int lineId,
  int direction = 0,
  String? polyline,
  int version = 1,
  int trips = 5,
  String? computedAt,
  bool fallback = false,
}) {
  final String poly = polyline ?? _enc(_oneWay());
  final List<LatLng> pts = poly.isEmpty
      ? const <LatLng>[]
      : decodePolyline(poly);
  return LearnedRouteEntry(
    lineId: lineId,
    code: 'L$lineId',
    direction: direction,
    polyline: poly,
    points: pts,
    stops: const [],
    trips: trips,
    version: version,
    computedAt: computedAt,
    fallback: fallback,
  );
}

void main() {
  group('route_polyline_selection', () {
    test('isMergedWayBackPolyline detects out-and-back merged path', () {
      expect(isMergedWayBackPolyline(_outAndBack()), isTrue);
    });

    test('isMergedWayBackPolyline rejects normal one-way path', () {
      expect(isMergedWayBackPolyline(_oneWay()), isFalse);
    });

    test('isValidRoutePolyline rejects merged and accepts normal', () {
      expect(isValidRoutePolyline(_outAndBack()), isFalse);
      expect(isValidRoutePolyline(_oneWay()), isTrue);
      expect(isValidRoutePolyline(const <latlong2.LatLng>[]), isFalse);
    });

    test('selectRoutePolylines falls back to static when learned is null', () {
      final List<latlong2.LatLng> staticGo = _oneWay();
      final result = selectRoutePolylines(learned: null, staticGo: staticGo);
      expect(result.go, same(staticGo));
      expect(result.back, isEmpty);
    });

    test(
      'selectRoutePolylines rejects merged learned polyline and falls back',
      () {
        final DateTime now = DateTime.utc(2026, 6, 1, 12, 0, 0);
        final String merged = _enc(_outAndBack());
        final LearnedRoute learned = _route(
          polyline: merged,
          version: 2,
          trips: 10,
          computedAt: now.subtract(const Duration(hours: 1)).toIso8601String(),
        );
        final List<latlong2.LatLng> staticGo = _oneWay();
        final result = selectRoutePolylines(
          learned: learned,
          staticGo: staticGo,
          now: now,
        );
        expect(result.go, same(staticGo));
        expect(result.back, isEmpty);
      },
    );

    test('selectRoutePolylines uses valid learned route', () {
      final DateTime now = DateTime.utc(2026, 6, 1, 12, 0, 0);
      final String good = _enc(_oneWay());
      final LearnedRoute learned = _route(
        polyline: good,
        version: 2,
        trips: 10,
        computedAt: now.subtract(const Duration(hours: 1)).toIso8601String(),
      );
      final result = selectRoutePolylines(
        learned: learned,
        staticGo: _outAndBack(),
        now: now,
      );
      expect(result.go.length, _oneWay().length);
      expect(result.back, isEmpty);
    });

    test('selectRoutePolylines rejects stale learned route (UTC boundary)', () {
      final String good = _enc(_oneWay());
      final DateTime now = DateTime.utc(2026, 6, 1, 12, 0, 0);
      final LearnedRoute stale = _route(
        polyline: good,
        version: 2,
        trips: 10,
        // 31 days old, zone-less (interpreted as UTC by selector).
        computedAt: now
            .subtract(const Duration(days: 31))
            .toIso8601String()
            .replaceAll('Z', ''),
      );
      final List<latlong2.LatLng> staticGo = _oneWay();
      final result = selectRoutePolylines(
        learned: stale,
        staticGo: staticGo,
        now: now,
      );
      expect(result.go, same(staticGo));
    });

    test('learnedRouteComputedAtMs treats zone-less timestamp as UTC', () {
      final LearnedRoute r = _route(
        polyline: 'abc',
        computedAt: '2026-06-01T12:00:00',
      );
      expect(
        learnedRouteComputedAtMs(r),
        DateTime.utc(2026, 6, 1, 12, 0, 0).millisecondsSinceEpoch,
      );
    });

    test(
      'preferNewerValidLearnedRoute picks higher version then newer time',
      () {
        final DateTime now = DateTime.utc(2026, 6, 1, 12, 0, 0);
        final LearnedRoute older = _route(
          polyline: _enc(_oneWay()),
          version: 1,
          trips: 10,
          computedAt: now.subtract(const Duration(days: 2)).toIso8601String(),
        );
        final LearnedRoute newer = _route(
          polyline: _enc(_oneWay()),
          version: 2,
          trips: 1,
          computedAt: now.subtract(const Duration(days: 1)).toIso8601String(),
        );
        final LearnedRoute? picked = preferNewerValidLearnedRoute(
          older,
          newer,
          now: now,
        );
        expect(picked, same(newer));
      },
    );
  });

  group('LearnedRoutesIndex selection', () {
    test('bestFor prefers valid over invalid and fresh over stale', () {
      final DateTime now = DateTime.now().toUtc();
      final LearnedRouteEntry invalid = _entry(
        lineId: 7,
        direction: 0,
        version: 99,
        trips: 999,
        computedAt: now.subtract(const Duration(minutes: 1)).toIso8601String(),
        fallback: true,
      );
      final LearnedRouteEntry staleValid = _entry(
        lineId: 7,
        direction: 0,
        version: 5,
        trips: 99,
        computedAt: now.subtract(const Duration(days: 40)).toIso8601String(),
      );
      final LearnedRouteEntry freshValid = _entry(
        lineId: 7,
        direction: 0,
        version: 1,
        trips: 1,
        computedAt: now.subtract(const Duration(minutes: 2)).toIso8601String(),
      );
      final LearnedRoutesIndex idx = LearnedRoutesIndex(<LearnedRouteEntry>[
        invalid,
        staleValid,
        freshValid,
      ]);
      final LearnedRouteEntry? best = idx.bestFor(7, direction: 0);
      expect(best, same(freshValid));
    });

    test('bestFor tie-breaks by version then computedAt then trips', () {
      final DateTime now = DateTime.now().toUtc();
      final LearnedRouteEntry v1 = _entry(
        lineId: 7,
        direction: 0,
        version: 1,
        trips: 50,
        computedAt: now.subtract(const Duration(hours: 1)).toIso8601String(),
      );
      final LearnedRouteEntry v2 = _entry(
        lineId: 7,
        direction: 0,
        version: 2,
        trips: 1,
        computedAt: now.subtract(const Duration(hours: 2)).toIso8601String(),
      );
      final LearnedRoutesIndex idx = LearnedRoutesIndex(<LearnedRouteEntry>[
        v1,
        v2,
      ]);
      expect(idx.bestFor(7, direction: 0), same(v2));
    });

    test('deduplicated keeps newest valid per line+direction', () {
      final DateTime now = DateTime.now().toUtc();
      final LearnedRouteEntry old = _entry(
        lineId: 7,
        direction: 0,
        version: 1,
        trips: 1,
        computedAt: now.subtract(const Duration(hours: 2)).toIso8601String(),
      );
      final LearnedRouteEntry newer = _entry(
        lineId: 7,
        direction: 0,
        version: 2,
        trips: 1,
        computedAt: now.subtract(const Duration(hours: 1)).toIso8601String(),
      );
      final LearnedRouteEntry otherDir = _entry(
        lineId: 7,
        direction: 1,
        version: 1,
        trips: 1,
        computedAt: now.subtract(const Duration(hours: 1)).toIso8601String(),
      );
      final LearnedRoutesIndex idx = LearnedRoutesIndex(<LearnedRouteEntry>[
        old,
        newer,
        otherDir,
      ]);
      final LearnedRoutesIndex dedup = idx.deduplicated();
      expect(dedup.entries.length, 2);
      expect(dedup.bestFor(7, direction: 0), same(newer));
      expect(dedup.bestFor(7, direction: 1), same(otherDir));
    });
  });
}
