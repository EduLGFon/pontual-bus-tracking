// Minimal on-device record of an unfinished sharing session. It lets the
// app offer resume after the process dies without keeping any location.
// PRIVACY: no coordinates, no server trip id, no ping history.
// See ARCHITECTURE.md 13.2 and 13.4.

/// Minimal on-device record of an unfinished sharing session.
/// PRIVACY: no coordinates, no server trip id, no ping history.
class TripIntent {
  /// Creates a trip intent.
  const TripIntent({
    required this.lineId,
    required this.lineLabel,
    required this.startedAtMs,
    required this.lastAliveAtMs,
  });

  /// Stable line id the rider was sharing.
  final int lineId;

  /// Human-readable line label shown in the resume prompt.
  final String lineLabel;

  /// When the trip started, in epoch milliseconds.
  final int startedAtMs;

  /// When the app last saw the trip alive, in epoch milliseconds.
  final int lastAliveAtMs;
}
