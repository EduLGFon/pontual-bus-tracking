// Leader election. Pure. Prefers charging, then highest battery at or
// above the minimum unless alone, tie goes to least time led.
// See ARCHITECTURE.md RF07 and 6.6 tick step 2.
import type { EngineConfig, Trip } from "./types.ts";

/** Rank members; first element wins. */
export function bestMember(members: Trip[], cfg: EngineConfig): Trip | null {
  if (members.length === 0) return null;
  if (members.length === 1) return members[0];
  // Never elect from an opposite-direction mix: keep the dominant direction.
  const compatible = sameDirectionAsMajority(
    members,
    cfg.attachHeadingMaxDiffDeg,
  );
  const pool = compatible.length > 0 ? compatible : members;
  const eligible = pool.filter((m) => m.batteryPct >= cfg.leaderMinBattery);
  const rankedPool = eligible.length > 0 ? eligible : pool;
  const ranked = [...rankedPool].sort((a, b) => {
    if (a.charging !== b.charging) return a.charging ? -1 : 1;
    if (a.batteryPct !== b.batteryPct) return b.batteryPct - a.batteryPct;
    if (a.ledS !== b.ledS) return a.ledS - b.ledS;
    return a.startedAtMs - b.startedAtMs;
  });
  return ranked[0];
}

function headingDiffDeg(a: number, b: number): number {
  const diff = Math.abs(a - b) % 360;
  return diff > 180 ? 360 - diff : diff;
}

/** Keep members whose heading is compatible with the dominant moving heading. */
function sameDirectionAsMajority(
  members: Trip[],
  maxDiffDeg: number,
): Trip[] {
  let ref: number | null = null;
  let refSpeed = -1;
  for (const m of members) {
    if (m.heading !== null && m.speedMps > refSpeed) {
      ref = m.heading;
      refSpeed = m.speedMps;
    }
  }
  if (ref === null) return members;
  return members.filter((m) =>
    m.heading === null || headingDiffDeg(m.heading, ref) <= maxDiffDeg
  );
}
