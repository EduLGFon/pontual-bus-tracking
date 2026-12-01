// Tests of the personal stop match: the learned member id of the personal
// stop resolves to the global stop that carries it, with a distance
// fallback for the static stop list that carries no line members.
import 'package:flutter_test/flutter_test.dart';
import 'package:pontual/domain/learning/global_stop.dart';
import 'package:pontual/ui/features/line/personal_stop_match.dart';

/// Global stop that carries the member stop of line 7.
const GlobalStop merged = GlobalStop(
  id: 'global-1',
  lat: -18.725,
  lng: -39.9,
  name: 'Ponto A',
  lines: <StopLineRef>[
    StopLineRef(lineId: 7, direction: 0, stopId: 'member-7'),
  ],
);

/// Global stop of another line, close by but without the member id.
const GlobalStop other = GlobalStop(id: 'global-2', lat: -18.7249, lng: -39.9);

void main() {
  test('matches the global stop that carries the learned stop id', () {
    expect(
      matchPersonalStop(
        stops: const <GlobalStop>[merged],
        stopId: 'member-7',
      )?.id,
      'global-1',
    );
  });

  test('the member id match wins over a closer stop', () {
    expect(
      matchPersonalStop(
        stops: const <GlobalStop>[other, merged],
        stopId: 'member-7',
        lat: -18.725,
        lng: -39.9,
      )?.id,
      'global-1',
    );
  });

  test('falls back to the nearest stop when the id is unknown', () {
    expect(
      matchPersonalStop(
        stops: const <GlobalStop>[merged],
        stopId: 'other-member',
        lat: -18.725,
        lng: -39.9,
      )?.id,
      'global-1',
    );
  });

  test('no match beyond the radius', () {
    expect(
      matchPersonalStop(
        stops: const <GlobalStop>[merged],
        lat: -18.8,
        lng: -39.9,
      ),
      isNull,
    );
  });

  test('an empty list and missing coordinates never match', () {
    expect(matchPersonalStop(stops: const <GlobalStop>[]), isNull);
    expect(matchPersonalStop(stops: const <GlobalStop>[merged]), isNull);
  });

  test('a stop outside the service area is ignored', () {
    const GlobalStop outside = GlobalStop(id: 'outside', lat: 0, lng: 0);
    expect(
      matchPersonalStop(stops: const <GlobalStop>[outside], lat: 0, lng: 0),
      isNull,
    );
  });
}
