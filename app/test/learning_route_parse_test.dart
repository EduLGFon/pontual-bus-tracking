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
}
