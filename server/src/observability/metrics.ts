// Aggregate counters only. No PII, no coordinates. See ARCHITECTURE.md RNF18.

export interface HistogramSnapshot {
  p50: number;
  p95: number;
  count: number;
}

export type LatencyHistogramSnapshot = HistogramSnapshot;

export interface MetricsSnapshot {
  startedAt: string;
  uptimeS: number;
  requestsTotal: number;
  healthChecksTotal: number;
  /** Successful WebSocket upgrades. */
  wsConnectsTotal: number;
  /** Upgrades refused for full caps (answered 503). */
  wsCapacityRefusedTotal: number;
  /** Total 429 answers across read and trip routes. */
  http429Total: number;
  /** Total 403 answers across read and trip routes. */
  http403Total: number;
  /** Pings dropped by the 4 s min-interval defense. Aggregate only. */
  pingsRateLimitedTotal: number;
  /** Passenger reports created and retracted. Aggregate only, no ids. */
  reportsCreatedTotal: number;
  reportsRetractedTotal: number;
  /** Learning subsystem aggregate counters (F5). No coordinates, no ids. */
  learningFlushesTotal: number;
  learningRoutesPublishedTotal: number;
  learningRoutesRetiredTotal: number;
  learningTripsContributedTotal: number;
  /** Drop-reason counters for the learning subsystem (aggregate only). */
  learningTripsIneligibleTotal: number;
  learningTripsTooFewSamplesTotal: number;
  learningTripsGapDroppedTotal: number;
  learningTripsNoCellTransitionTotal: number;
  learningTripsDirectionAssignedTotal: number;
  learningRoutesChainTooSmallTotal: number;
  learningRoutesOversizedTotal: number;
  learningRoutesNoFlapSuppressedTotal: number;
  learningFlushesFailedTotal: number;
  /** Bounded p50/p95 latency for requests. */
  requestDurationMs: HistogramSnapshot;
  /** Bounded p50/p95 latency for WebSocket snapshot publication. */
  wsBroadcastDurationMs: HistogramSnapshot;
  /** Bounded p50/p95 latency for ticks. */
  tickDurationMs: HistogramSnapshot;
  /** Age of the newest accepted fix when a line snapshot is sent. */
  publishLagMs: HistogramSnapshot;
}

const HISTOGRAM_CAPACITY = 2048;

/** Fixed-size ring buffer of numeric samples. No per-sample objects. */
export class Histogram {
  private readonly buf: Float64Array;
  private readonly cap: number;
  private head = 0;
  private n = 0;

  constructor(capacity: number = HISTOGRAM_CAPACITY) {
    this.cap = capacity > 0 ? Math.floor(capacity) : HISTOGRAM_CAPACITY;
    this.buf = new Float64Array(this.cap);
  }

  record(value: number): void {
    if (!Number.isFinite(value)) return;
    this.buf[this.head] = value;
    this.head = (this.head + 1) % this.cap;
    if (this.n < this.cap) this.n += 1;
  }

  observe(value: number): void {
    this.record(value);
  }

  add(value: number): void {
    this.record(value);
  }

  push(value: number): void {
    this.record(value);
  }

  put(value: number): void {
    this.record(value);
  }

  update(value: number): void {
    this.record(value);
  }

  get count(): number {
    return this.n;
  }

  snapshot(): HistogramSnapshot {
    if (this.n === 0) return { p50: 0, p95: 0, count: 0 };
    const sorted = new Array<number>(this.n);
    // Read in insertion order is not required for percentiles.
    for (let i = 0; i < this.n; i++) {
      // Ring starts at head-n; reconstruct without allocating objects.
      const idx = (this.head - this.n + i + this.cap) % this.cap;
      sorted[i] = this.buf[idx];
    }
    sorted.sort((a, b) => a - b);
    const p50 = nearestRank(sorted, 0.5);
    const p95 = nearestRank(sorted, 0.95);
    return { p50, p95, count: this.n };
  }

  summary(): HistogramSnapshot {
    return this.snapshot();
  }

  stats(): HistogramSnapshot {
    return this.snapshot();
  }

  percentiles(): HistogramSnapshot {
    return this.snapshot();
  }

  value(): HistogramSnapshot {
    return this.snapshot();
  }

  toJSON(): HistogramSnapshot {
    return this.snapshot();
  }

  compute(): HistogramSnapshot {
    return this.snapshot();
  }
}

function nearestRank(sorted: number[], p: number): number {
  const n = sorted.length;
  if (n === 0) return 0;
  const rank = Math.ceil(p * n);
  const idx = Math.min(n, Math.max(1, rank)) - 1;
  return sorted[idx];
}

// Aliases for the helper class.
export const LatencyHistogram = Histogram;
export const BoundedHistogram = Histogram;
export const RingHistogram = Histogram;
export const HistogramRing = Histogram;
export const MetricsHistogram = Histogram;

// Standalone percentile helper for an array of samples.
export function percentileStats(values: readonly number[]): HistogramSnapshot {
  const h = new Histogram(values.length || 1);
  for (const v of values) h.record(v);
  // Preserve exact count semantics for empty input.
  if (values.length === 0) return { p50: 0, p95: 0, count: 0 };
  return h.snapshot();
}

export function percentilesOf(values: readonly number[]): HistogramSnapshot {
  return percentileStats(values);
}

const startedAtMs = Date.now();
let requestsTotal = 0;
let healthChecksTotal = 0;
let wsConnectsTotal = 0;
let wsCapacityRefusedTotal = 0;
let http429Total = 0;
let http403Total = 0;
let pingsRateLimitedTotal = 0;
let reportsCreatedTotal = 0;
let reportsRetractedTotal = 0;
let learningFlushesTotal = 0;
let learningRoutesPublishedTotal = 0;
let learningRoutesRetiredTotal = 0;
let learningTripsContributedTotal = 0;
let learningTripsIneligibleTotal = 0;
let learningTripsTooFewSamplesTotal = 0;
let learningTripsGapDroppedTotal = 0;
let learningTripsNoCellTransitionTotal = 0;
let learningTripsDirectionAssignedTotal = 0;
let learningRoutesChainTooSmallTotal = 0;
let learningRoutesOversizedTotal = 0;
let learningRoutesNoFlapSuppressedTotal = 0;
let learningFlushesFailedTotal = 0;

const requestDurationHistogram = new Histogram();
const wsBroadcastDurationHistogram = new Histogram();
const tickDurationHistogram = new Histogram();
const publishLagHistogram = new Histogram();

export function recordRequest(): void {
  requestsTotal += 1;
}

export function recordHealthCheck(): void {
  healthChecksTotal += 1;
  requestsTotal += 1;
}

export function recordWsConnect(): void {
  wsConnectsTotal += 1;
}

export function recordWsCapacityRefused(): void {
  wsCapacityRefusedTotal += 1;
}

export function recordHttp429(): void {
  http429Total += 1;
}

export function recordHttp403(): void {
  http403Total += 1;
}

export function recordPingRateLimited(): void {
  pingsRateLimitedTotal += 1;
}

export function recordReportCreated(): void {
  reportsCreatedTotal += 1;
}

export function recordReportRetracted(): void {
  reportsRetractedTotal += 1;
}

export function recordLearningFlush(): void {
  learningFlushesTotal += 1;
}

export function recordLearningRoutePublished(): void {
  learningRoutesPublishedTotal += 1;
}

export function recordLearningRouteRetired(n = 1): void {
  learningRoutesRetiredTotal += n;
}

export function recordLearningTripsContributed(n: number): void {
  learningTripsContributedTotal += n;
}

export function recordLearningTripIneligible(): void {
  learningTripsIneligibleTotal += 1;
}

export function recordLearningTripTooFewSamples(): void {
  learningTripsTooFewSamplesTotal += 1;
}

export function recordLearningTripGapDropped(): void {
  learningTripsGapDroppedTotal += 1;
}

export function recordLearningTripNoCellTransition(): void {
  learningTripsNoCellTransitionTotal += 1;
}

export function recordLearningDirectionAssigned(): void {
  learningTripsDirectionAssignedTotal += 1;
}

export function recordLearningRouteChainTooSmall(): void {
  learningRoutesChainTooSmallTotal += 1;
}

export function recordLearningRouteOversized(): void {
  learningRoutesOversizedTotal += 1;
}

export function recordLearningRouteNoFlapSuppressed(): void {
  learningRoutesNoFlapSuppressedTotal += 1;
}

export function recordLearningFlushFailed(): void {
  learningFlushesFailedTotal += 1;
}

// Latency recording.
export function recordRequestDuration(ms: number): void {
  requestDurationHistogram.record(ms);
}
export const recordRequestDurationMs = recordRequestDuration;

export function recordWsBroadcastDuration(ms: number): void {
  wsBroadcastDurationHistogram.record(ms);
}
export const recordWsBroadcastDurationMs = recordWsBroadcastDuration;

export function recordTickDuration(ms: number): void {
  tickDurationHistogram.record(ms);
}
export const recordTickDurationMs = recordTickDuration;

export function recordPublishLag(ms: number): void {
  publishLagHistogram.record(ms);
}
export const recordPublishLagMs = recordPublishLag;

// Generic helpers.
export type HistogramMetric =
  | "requestDurationMs"
  | "wsBroadcastDurationMs"
  | "tickDurationMs"
  | "publishLagMs";

export function recordHistogram(
  metric: HistogramMetric | string,
  value: number,
): void {
  switch (metric) {
    case "requestDurationMs":
    case "request":
    case "requests":
      requestDurationHistogram.record(value);
      return;
    case "wsBroadcastDurationMs":
    case "wsBroadcast":
    case "broadcast":
      wsBroadcastDurationHistogram.record(value);
      return;
    case "tickDurationMs":
    case "tick":
    case "ticks":
      tickDurationHistogram.record(value);
      return;
    case "publishLagMs":
    case "publishLag":
    case "publish_lag":
      publishLagHistogram.record(value);
      return;
    default:
      return;
  }
}

export function histogram(metric: HistogramMetric | string): HistogramSnapshot {
  switch (metric) {
    case "requestDurationMs":
    case "request":
    case "requests":
      return requestDurationHistogram.snapshot();
    case "wsBroadcastDurationMs":
    case "wsBroadcast":
    case "broadcast":
      return wsBroadcastDurationHistogram.snapshot();
    case "tickDurationMs":
    case "tick":
    case "ticks":
      return tickDurationHistogram.snapshot();
    case "publishLagMs":
    case "publishLag":
    case "publish_lag":
      return publishLagHistogram.snapshot();
    default:
      return { p50: 0, p95: 0, count: 0 };
  }
}

export function getHistogram(
  metric: HistogramMetric | string,
): HistogramSnapshot {
  return histogram(metric);
}

export function snapshot(): MetricsSnapshot {
  return {
    startedAt: new Date(startedAtMs).toISOString(),
    uptimeS: Math.floor((Date.now() - startedAtMs) / 1000),
    requestsTotal,
    healthChecksTotal,
    wsConnectsTotal,
    wsCapacityRefusedTotal,
    http429Total,
    http403Total,
    pingsRateLimitedTotal,
    reportsCreatedTotal,
    reportsRetractedTotal,
    learningFlushesTotal,
    learningRoutesPublishedTotal,
    learningRoutesRetiredTotal,
    learningTripsContributedTotal,
    learningTripsIneligibleTotal,
    learningTripsTooFewSamplesTotal,
    learningTripsGapDroppedTotal,
    learningTripsNoCellTransitionTotal,
    learningTripsDirectionAssignedTotal,
    learningRoutesChainTooSmallTotal,
    learningRoutesOversizedTotal,
    learningRoutesNoFlapSuppressedTotal,
    learningFlushesFailedTotal,
    requestDurationMs: requestDurationHistogram.snapshot(),
    wsBroadcastDurationMs: wsBroadcastDurationHistogram.snapshot(),
    tickDurationMs: tickDurationHistogram.snapshot(),
    publishLagMs: publishLagHistogram.snapshot(),
  };
}
