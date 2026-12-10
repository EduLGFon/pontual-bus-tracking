// Attach-at-ping online clustering with dead reckoning. Pure.
// See ARCHITECTURE.md D04 and 6.6 step 9. Stable vehicle ids, no marker flicker.
import { attachTolM, distM, predict } from "./geo.ts";
import type { EngineConfig, Trip, Vehicle } from "./types.ts";

/** Predicted vehicle position, age capped at 60 s. */
export function predictedVehicle(
  v: Vehicle,
  nowMs: number,
): { lat: number; lng: number; ageS: number } {
  const ageS = Math.min(60, Math.max(0, (nowMs - v.fixAtMs) / 1000));
  const headingRad = v.heading === null ? null : (v.heading * Math.PI) / 180;
  const p = predict(v.lat, v.lng, v.speedMps, headingRad, ageS);
  return { ...p, ageS };
}

/** Smallest angular difference between two headings in degrees [0, 180]. */
export function headingDiffDeg(a: number, b: number): number {
  const diff = Math.abs(a - b) % 360;
  return diff > 180 ? 360 - diff : diff;
}

/**
 * True when two headings are compatible for same-direction attach.
 * Opposite directions (~180 deg) must never merge. When one heading is
 * missing we cannot prove compatibility, so callers must tighten tolerance.
 */
export function headingsCompatible(
  a: number | null,
  b: number | null,
  maxDiffDeg: number,
): boolean | null {
  if (a === null || b === null) return null;
  return headingDiffDeg(a, b) <= maxDiffDeg;
}

/** Find the nearest attachable vehicle of the same line. */
export function nearestVehicle(
  vehicles: Vehicle[],
  lineId: number,
  lat: number,
  lng: number,
  speedMps: number,
  heading: number | null,
  nowMs: number,
  cfg: EngineConfig,
): Vehicle | null {
  let best: Vehicle | null = null;
  let bestD = Infinity;
  for (const v of vehicles) {
    if (v.lineId !== lineId) continue;
    const compat = headingsCompatible(
      heading,
      v.heading,
      cfg.attachHeadingMaxDiffDeg,
    );
    // Hard reject: known opposite direction must not merge.
    if (compat === false) continue;
    const p = predictedVehicle(v, nowMs);
    const tol = attachTolM(
      cfg.attachBaseTolM,
      cfg.attachSpeedFactor,
      cfg.attachTolMaxM,
      speedMps,
      p.ageS,
    );
    // Direction unknown: tighten to base tolerance and no unknown-heading
    // slack. This prevents close opposite-route merges when heading is missing.
    const unknownDir = compat === null;
    const effectiveTol = unknownDir ? Math.min(tol, cfg.attachBaseTolM) : tol;
    const extra = (!unknownDir && v.heading === null) ? speedMps * p.ageS : 0;
    const d = distM(lat, lng, p.lat, p.lng);
    if (d <= effectiveTol + extra && d < bestD) {
      best = v;
      bestD = d;
    }
  }
  return best;
}

/** Coherence check of an attached trip against its vehicle prediction. */
export function isCoherent(
  trip: Trip,
  vehicle: Vehicle,
  nowMs: number,
  cfg: EngineConfig,
): boolean {
  const compat = headingsCompatible(
    trip.heading,
    vehicle.heading,
    cfg.attachHeadingMaxDiffDeg,
  );
  if (compat === false) return false;
  const p = predictedVehicle(vehicle, nowMs);
  const tol = attachTolM(
    cfg.attachBaseTolM,
    cfg.attachSpeedFactor,
    cfg.attachTolMaxM,
    trip.speedMps,
    p.ageS,
  );
  // Unknown direction: require tighter coherence than normal attach.
  const effectiveTol = compat === null
    ? Math.min(tol, cfg.attachBaseTolM)
    : tol;
  return distM(trip.lat, trip.lng, p.lat, p.lng) <= effectiveTol;
}
