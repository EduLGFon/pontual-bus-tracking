// Resume window policy tests. Pure decisions, no Flutter or network.
import 'package:flutter_test/flutter_test.dart';
import 'package:pontual/domain/trip/auto_end.dart';
import 'package:pontual/domain/trip/trip_intent.dart';
import 'package:pontual/domain/trip/trip_resume.dart';

const int _startMs = 1000000;
const int _aliveMs = _startMs + 60000;

TripIntent intent({
  int lineId = 7,
  int startedAtMs = _startMs,
  int lastAliveAtMs = _aliveMs,
}) {
  return TripIntent(
    lineId: lineId,
    lineLabel: 'Linha 7',
    startedAtMs: startedAtMs,
    lastAliveAtMs: lastAliveAtMs,
  );
}

void main() {
  test('fresh intent is resumable', () {
    expect(canResumeTrip(intent(), _aliveMs + 1000), isTrue);
    expect(canResumeTrip(intent(), _aliveMs), isTrue);
  });

  test('exactly ten minutes since last alive is resumable', () {
    expect(canResumeTrip(intent(), _aliveMs + tripResumeWindowMs), isTrue);
  });

  test('one millisecond past the window is not resumable', () {
    expect(canResumeTrip(intent(), _aliveMs + tripResumeWindowMs + 1), isFalse);
  });

  test('future last alive is not resumable', () {
    expect(canResumeTrip(intent(), _aliveMs - 1), isFalse);
  });

  test('last alive before start is not resumable', () {
    expect(
      canResumeTrip(
        intent(startedAtMs: _startMs + 1000, lastAliveAtMs: _startMs),
        _startMs + 1000,
      ),
      isFalse,
    );
  });

  test('four hours of trip is not resumable', () {
    const int nowMs = _startMs + tripMaxMs;
    expect(
      canResumeTrip(
        intent(startedAtMs: _startMs, lastAliveAtMs: nowMs - 1000),
        nowMs,
      ),
      isFalse,
    );
  });

  test('trip just below four hours is resumable', () {
    const int nowMs = _startMs + tripMaxMs - 1;
    expect(
      canResumeTrip(intent(startedAtMs: _startMs, lastAliveAtMs: nowMs), nowMs),
      isTrue,
    );
  });

  test('invalid line id is not resumable', () {
    expect(canResumeTrip(intent(lineId: 0), _aliveMs), isFalse);
    expect(canResumeTrip(intent(lineId: -1), _aliveMs), isFalse);
  });

  test('negative times are not resumable', () {
    expect(
      canResumeTrip(intent(startedAtMs: -1, lastAliveAtMs: _aliveMs), _aliveMs),
      isFalse,
    );
    expect(
      canResumeTrip(intent(startedAtMs: _startMs, lastAliveAtMs: -1), _aliveMs),
      isFalse,
    );
  });
}
