// Resume policy for an interrupted trip. Pure decision: the controller owns
// the prompt and the network calls. A stored trip is resumable only while
// the server still holds its record.
// See ARCHITECTURE.md RF04 and 13.4.

import 'package:pontual/domain/trip/auto_end.dart';
import 'package:pontual/domain/trip/trip_intent.dart';

/// A stored trip is resumable only while the server still holds its record.
const int tripResumeWindowMs = 10 * 60 * 1000;

/// True when [intent] can be resumed at [nowMs].
bool canResumeTrip(TripIntent intent, int nowMs) {
  if (intent.lineId <= 0) {
    return false;
  }
  if (intent.startedAtMs < 0 || intent.lastAliveAtMs < 0) {
    return false;
  }
  if (nowMs < intent.lastAliveAtMs) {
    return false;
  }
  if (intent.lastAliveAtMs < intent.startedAtMs) {
    return false;
  }
  if (nowMs - intent.lastAliveAtMs > tripResumeWindowMs) {
    return false;
  }
  if (nowMs - intent.startedAtMs >= tripMaxMs) {
    return false;
  }
  return true;
}
