// Pure typical-passage clustering for the historical stop arrivals read model.
// Inputs are aggregate minute-of-day histograms in America/Sao_Paulo: no
// device, trip, vehicle or coordinate data. See ARCHITECTURE.md 6.5 and D143.

/** America/Sao_Paulo is UTC-3 with no DST since 2019. */
const SAO_PAULO_OFFSET_MS = -3 * 60 * 60 * 1000;

export const MINUTES_PER_DAY = 24 * 60;

/** Bins up to this many minutes from a cluster's first bin belong together. */
export const PASSAGE_CLUSTER_WINDOW_MIN = 8;
/** A typical passage needs at least this many observed passes. */
export const PASSAGE_MIN_SAMPLES = 2;
/** Sample counts that separate low, medium and high confidence. */
export const PASSAGE_MEDIUM_SAMPLES = 3;
export const PASSAGE_HIGH_SAMPLES = 5;

export interface PassageBin {
  /** Wall-clock minute since midnight in Sao Paulo, 0..1439. */
  minute: number;
  /** Observed passes in this minute bin. */
  samples: number;
  /** Optional direction tag; when set, callers must not mix directions. */
  direction?: number;
}

export interface PassageCluster {
  /** Weighted typical minute of the cluster, rounded to the nearest minute. */
  minute: number;
  samples: number;
}

export interface TypicalPassage {
  minute: number;
  /** 0 = later today, 1 = first typical passage tomorrow. */
  dayOffset: 0 | 1;
  samples: number;
  confidence: "high" | "medium" | "low";
  /** Direction the bins belong to, when provided by caller. */
  direction?: number;
}

/** Sao Paulo weekday with 0 = Sunday, matching `day_of_week` in the DB. */
export function saoPauloDayOfWeek(ms: number): number {
  return new Date(ms + SAO_PAULO_OFFSET_MS).getUTCDay();
}

/** Sao Paulo wall-clock minutes since midnight, 0..1439. */
export function saoPauloMinuteOfDay(ms: number): number {
  const d = new Date(ms + SAO_PAULO_OFFSET_MS);
  return d.getUTCHours() * 60 + d.getUTCMinutes();
}

/** Confidence tier for a typical passage with [samples] observed passes. */
export function passageConfidence(
  samples: number,
): "high" | "medium" | "low" {
  if (samples >= PASSAGE_HIGH_SAMPLES) return "high";
  if (samples >= PASSAGE_MEDIUM_SAMPLES) return "medium";
  return "low";
}

/**
 * Merge minute bins into typical passages. Bins are sorted by minute and a
 * cluster accepts every following bin within `windowMin` of its first bin, so
 * a cluster never spans more than about eight minutes even when bins drift.
 * The representative minute is the sample-weighted mean, rounded. Bins that
 * are invalid or outside a day are ignored so a bad row cannot shift the
 * result.
 */
export function clusterPassages(
  bins: readonly PassageBin[],
  windowMin = PASSAGE_CLUSTER_WINDOW_MIN,
  direction?: number,
): PassageCluster[] {
  const byMinute = new Map<number, number>();
  for (const b of bins ?? []) {
    if (!b || !Number.isFinite(b.minute) || !Number.isFinite(b.samples)) {
      continue;
    }
    // Direction-aware guard: never merge bins from a different direction.
    if (
      direction !== undefined && b.direction !== undefined &&
      b.direction !== direction
    ) continue;
    const minute = Math.trunc(b.minute);
    if (minute < 0 || minute >= MINUTES_PER_DAY || b.samples <= 0) continue;
    byMinute.set(minute, (byMinute.get(minute) ?? 0) + b.samples);
  }
  const ordered = [...byMinute].map(([minute, samples]) => ({
    minute,
    samples,
  })).sort((a, b) => a.minute - b.minute);
  const window = Number.isFinite(windowMin) && windowMin >= 0
    ? windowMin
    : PASSAGE_CLUSTER_WINDOW_MIN;

  const out: PassageCluster[] = [];
  let anchor = 0;
  let samples = 0;
  let weightedMinute = 0;
  const flush = () => {
    if (samples <= 0) return;
    out.push({
      minute: Math.round(weightedMinute / samples),
      samples,
    });
  };
  for (const b of ordered) {
    if (samples > 0 && b.minute - anchor <= window) {
      samples += b.samples;
      weightedMinute += b.minute * b.samples;
      continue;
    }
    flush();
    anchor = b.minute;
    samples = b.samples;
    weightedMinute = b.minute * b.samples;
  }
  flush();
  return out;
}

/**
 * Next typical passage strictly after `nowMinute` today, else the earliest
 * typical passage in tomorrow's histogram. Both histograms are weekday
 * specific, so the caller must pass the matching `day_of_week` bins. Clusters
 * with fewer than two observed passes are not evidence and never returned.
 * Returns null when neither day has a qualifying cluster.
 */
export function nextTypicalPassage(
  todayBins: readonly PassageBin[],
  tomorrowBins: readonly PassageBin[],
  nowMinute: number,
  windowMin = PASSAGE_CLUSTER_WINDOW_MIN,
  direction?: number,
): TypicalPassage | null {
  if (!Number.isFinite(nowMinute)) return null;
  const now = Math.min(
    MINUTES_PER_DAY - 1,
    Math.max(0, Math.floor(nowMinute)),
  );
  const today = typicalClusters(todayBins, windowMin, direction);
  const later = today.find((c) => c.minute > now);
  if (later) {
    return {
      minute: later.minute,
      dayOffset: 0,
      samples: later.samples,
      confidence: passageConfidence(later.samples),
      ...(direction !== undefined ? { direction } : {}),
    };
  }
  // Nothing remains today: the first typical passage tomorrow comes from
  // tomorrow's weekday histogram, never from today's leftover clusters.
  const tomorrow = typicalClusters(tomorrowBins, windowMin, direction);
  if (tomorrow.length === 0) return null;
  const first = tomorrow[0];
  return {
    minute: first.minute,
    dayOffset: 1,
    samples: first.samples,
    confidence: passageConfidence(first.samples),
    ...(direction !== undefined ? { direction } : {}),
  };
}

function typicalClusters(
  bins: readonly PassageBin[],
  windowMin: number,
  direction?: number,
): PassageCluster[] {
  return clusterPassages(bins, windowMin, direction)
    .filter((c) => c.samples >= PASSAGE_MIN_SAMPLES);
}
