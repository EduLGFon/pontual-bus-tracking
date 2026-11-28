// Resolves the rider's personal stop to the global stop that carries it,
// so the map can open the same stop sheet as any other dot. Pure Dart: no
// widgets, no network, no logging. Coordinates stay on the device and
// only the opaque stop id is ever sent to the API.
import 'package:pontual/core/geo/geo.dart';
import 'package:pontual/domain/learning/global_stop.dart';

/// Largest distance, in meters, between a learned stop and a global stop
/// that still counts as the same point. A global stop merges the member
/// stops of every line within 30 m, so 80 m covers the whole cluster.
const double personalStopMatchRadiusM = 80;

/// The global stop that carries the personal learned stop, or null.
///
/// The learned stop id is a member id: the global stop that serves the
/// same line names it in its line members, so the id match is exact and
/// wins over the distance. The distance fallback covers the static stop
/// list, which carries no line members.
GlobalStop? matchPersonalStop({
  required List<GlobalStop> stops,
  String? stopId,
  double? lat,
  double? lng,
  double maxM = personalStopMatchRadiusM,
}) {
  if (stops.isEmpty) {
    return null;
  }
  final String id = stopId ?? '';
  if (id.isNotEmpty) {
    for (final GlobalStop stop in stops) {
      for (final StopLineRef member in stop.lines) {
        if (member.stopId == id) {
          return stop;
        }
      }
    }
  }
  if (lat == null || lng == null) {
    return null;
  }
  GlobalStop? nearest;
  double nearestM = double.infinity;
  for (final GlobalStop stop in stops) {
    if (!stop.isValid) {
      continue;
    }
    final double d = distM(lat, lng, stop.lat, stop.lng);
    if (d <= maxM && d < nearestM) {
      nearest = stop;
      nearestM = d;
    }
  }
  return nearest;
}
