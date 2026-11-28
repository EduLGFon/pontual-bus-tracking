// Anonymous recent passages per line. In-memory only: a ring of
// vehicle-sighting epoch millis per line, no positions, no ids.
// Powers headway, history/delay and reliability cards. TTL 4 h, cap 32.
// Dropped on restart. See DECISIONS.md#D30.
import type { Store } from "./store.ts";

/** How long a sighting stays in the ring (4 h). */
export const PASSAGE_TTL_MS = 4 * 3600 * 1000;

/** Max sightings kept per line. */
export const PASSAGE_MAX = 32;

/** Record one vehicle sighting for [lineId] at [nowMs]. */
export function recordPassage(
  store: Store,
  lineId: number,
  nowMs: number,
): void {
  let arr = store.passages.get(lineId);
  if (!arr) {
    arr = [];
    store.passages.set(lineId, arr);
  }
  arr.push(nowMs);
  if (arr.length > PASSAGE_MAX) arr.splice(0, arr.length - PASSAGE_MAX);
  // Prune only this line: the 5 s tick and the arrivals read still run
  // the full sweep, so a per-record full scan would be pure redundancy.
  const cutoff = nowMs - PASSAGE_TTL_MS;
  while (arr.length > 0 && arr[0] < cutoff) arr.shift();
}

/** Drop sightings older than the TTL. Cheap: rings are tiny. */
export function prunePassages(store: Store, nowMs: number): void {
  const cutoff = nowMs - PASSAGE_TTL_MS;
  for (const [lineId, arr] of store.passages) {
    while (arr.length > 0 && arr[0] < cutoff) arr.shift();
    if (arr.length === 0) store.passages.delete(lineId);
  }
}

export interface ArrivalsPayload {
  t: number;
  line: number;
  passages: number[];
  headwayMin: number | null;
  headwayP90Min: number | null;
  sampleSize: number;
}

/** Public payload for one line. Passages are epoch seconds, newest last. */
export function arrivalsPayload(
  store: Store,
  lineId: number,
  nowMs: number,
): ArrivalsPayload {
  prunePassages(store, nowMs);
  const arr = store.passages.get(lineId) ?? [];
  const passages = arr.map((ms) => Math.floor(ms / 1000));
  return {
    t: Math.floor(nowMs / 1000),
    line: lineId,
    passages,
    headwayMin: medianHeadwayMin(arr),
    headwayP90Min: p90HeadwayMin(arr),
    sampleSize: arr.length,
  };
}

/** Gaps between consecutive sightings, in minutes. */
function consecutiveGapsMin(sortedMs: readonly number[]): number[] {
  const gaps: number[] = [];
  for (let i = 1; i < sortedMs.length; i++) {
    gaps.push((sortedMs[i] - sortedMs[i - 1]) / 60000);
  }
  return gaps;
}

function medianHeadwayMin(sortedMs: readonly number[]): number | null {
  if (sortedMs.length < 2) return null;
  const gaps = consecutiveGapsMin(sortedMs).sort((a, b) => a - b);
  const mid = Math.floor(gaps.length / 2);
  const median = gaps.length % 2 === 1
    ? gaps[mid]
    : (gaps[mid - 1] + gaps[mid]) / 2;
  return Math.round(median * 10) / 10;
}

/** Nearest-rank p90 of consecutive gaps; needs at least 3 sightings. */
function p90HeadwayMin(sortedMs: readonly number[]): number | null {
  if (sortedMs.length < 3) return null;
  const gaps = consecutiveGapsMin(sortedMs).sort((a, b) => a - b);
  const rank = Math.ceil(0.9 * gaps.length);
  return Math.round(gaps[Math.max(0, rank - 1)] * 10) / 10;
}
