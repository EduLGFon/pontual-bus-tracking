import 'package:flutter_test/flutter_test.dart';
import 'package:pontual/domain/learning/learned_route.dart';

void main() {
  test('legacy single-direction payload parses one direction', () {
    final LearnedRoute r = LearnedRoute.fromJson(<String, dynamic>{
      'v': 1,
      'dir': 0,
      'polyline': 'abc',
      'trips': 3,
      'computed_at': 't',
      'fallback': false,
    });
    expect(r.polyline, 'abc');
    expect(r.returnPolyline, isNull);
  });

  test('two-direction payload parses primary and return via routes[]', () {
    final LearnedRoute r = LearnedRoute.fromJson(<String, dynamic>{
      'v': 2,
      'dir': 0,
      'polyline': 'go',
      'trips': 5,
      'computed_at': 't',
      'fallback': false,
      'routes': <Map<String, dynamic>>[
        {'dir': 0, 'polyline': 'go', 'version': 2, 'trips': 5},
        {'dir': 1, 'polyline': 'back', 'version': 2, 'trips': 4},
      ],
    });
    expect(r.polyline, 'go');
    expect(r.returnPolyline, 'back');
  });

  test('fallback payload with routes:[] yields single direction', () {
    final LearnedRoute r = LearnedRoute.fromJson(<String, dynamic>{
      'v': 0,
      'dir': 0,
      'polyline': 'static',
      'trips': 0,
      'computed_at': null,
      'fallback': true,
      'routes': <Map<String, dynamic>>[],
    });
    expect(r.polyline, 'static');
    expect(r.returnPolyline, isNull);
    expect(r.fallback, isTrue);
  });

  test('opposite-direction-only promotes routes[0] without double draw', () {
    final LearnedRoute r = LearnedRoute.fromJson(<String, dynamic>{
      'v': 1,
      'dir': 0,
      'polyline': null,
      'trips': 2,
      'computed_at': 't',
      'fallback': false,
      'routes': <Map<String, dynamic>>[
        {'dir': 1, 'polyline': 'back', 'version': 1, 'trips': 2},
      ],
    });
    expect(r.polyline, 'back');
    expect(r.returnPolyline, isNull);
  });

  test('isStale/isFresh respect maxAge and validity', () {
    final DateTime now = DateTime.utc(2026, 6, 1, 12, 0, 0);
    final LearnedRoute fresh = LearnedRoute(
      version: 1,
      direction: 0,
      polyline: 'abc',
      trips: 2,
      computedAt: now.subtract(const Duration(minutes: 5)).toIso8601String(),
      fallback: false,
    );
    final LearnedRoute stale = LearnedRoute(
      version: 1,
      direction: 0,
      polyline: 'abc',
      trips: 2,
      computedAt: now.subtract(const Duration(minutes: 30)).toIso8601String(),
      fallback: false,
    );
    final LearnedRoute fallbackRoute = LearnedRoute(
      version: 0,
      direction: 0,
      polyline: 'abc',
      trips: 0,
      computedAt: now.toIso8601String(),
      fallback: true,
    );
    expect(
      fresh.isFresh(now: now, maxAge: const Duration(minutes: 15)),
      isTrue,
    );
    expect(
      fresh.isStale(now: now, maxAge: const Duration(minutes: 15)),
      isFalse,
    );
    expect(
      stale.isStale(now: now, maxAge: const Duration(minutes: 15)),
      isTrue,
    );
    expect(
      stale.isFresh(now: now, maxAge: const Duration(minutes: 15)),
      isFalse,
    );
    expect(fallbackRoute.isStale(now: now), isTrue);
  });

  test('isNewerThan compares version then computedAt then trips', () {
    final DateTime now = DateTime.utc(2026, 6, 1, 12, 0, 0);
    LearnedRoute r({int v = 1, int trips = 1, String? at}) => LearnedRoute(
      version: v,
      direction: 0,
      polyline: 'abc',
      trips: trips,
      computedAt: at,
      fallback: false,
    );
    expect(r(v: 2).isNewerThan(r(v: 1)), isTrue);
    expect(
      r(at: now.subtract(const Duration(hours: 1)).toIso8601String())
          .isNewerThan(
            r(at: now.subtract(const Duration(hours: 2)).toIso8601String()),
          ),
      isTrue,
    );
    expect(r(trips: 5).isNewerThan(r(trips: 2)), isTrue);
    expect(r(v: 1, trips: 2).isNewerThan(r(v: 1, trips: 2)), isFalse);
  });

  test(
    'prefer() picks valid over invalid and fresh over stale (relative now)',
    () {
      final DateTime now = DateTime.now().toUtc();
      final LearnedRoute fresh = LearnedRoute(
        version: 1,
        direction: 0,
        polyline: 'fresh',
        trips: 1,
        computedAt: now.subtract(const Duration(minutes: 2)).toIso8601String(),
        fallback: false,
      );
      final LearnedRoute stale = LearnedRoute(
        version: 10,
        direction: 0,
        polyline: 'stale',
        trips: 99,
        computedAt: now.subtract(const Duration(days: 40)).toIso8601String(),
        fallback: false,
      );
      final LearnedRoute invalid = LearnedRoute(
        version: 100,
        direction: 0,
        polyline: null,
        trips: 999,
        computedAt: now.toIso8601String(),
        fallback: true,
      );
      // fresh beats stale even if stale has higher version/trips.
      expect(LearnedRoute.prefer(stale, fresh), same(fresh));
      // valid beats invalid.
      expect(LearnedRoute.prefer(invalid, fresh), same(fresh));
      // tie breaks by isNewerThan (version).
      final LearnedRoute v2 = LearnedRoute(
        version: 2,
        direction: 0,
        polyline: 'v2',
        trips: 1,
        computedAt: now.subtract(const Duration(minutes: 2)).toIso8601String(),
        fallback: false,
      );
      expect(LearnedRoute.prefer(fresh, v2), same(v2));
    },
  );
}
