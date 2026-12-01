import { assertEquals } from "@std/assert";
import {
  Histogram,
  recordLearningFlushFailed,
  recordLearningTripIneligible,
  recordPingRateLimited,
  recordPublishLag,
  recordRequestDuration,
  recordTickDuration,
  recordWsBroadcastDuration,
  snapshot,
} from "../src/observability/metrics.ts";

Deno.test("metrics: new learning drop counters exist and increment", () => {
  const before = snapshot().learningTripsIneligibleTotal;
  recordLearningTripIneligible();
  assertEquals(snapshot().learningTripsIneligibleTotal, before + 1);
});

Deno.test("metrics: flush failed counter increments", () => {
  const before = snapshot().learningFlushesFailedTotal;
  recordLearningFlushFailed();
  assertEquals(snapshot().learningFlushesFailedTotal, before + 1);
});

Deno.test("ping rate-limited counter increments", () => {
  const before = snapshot().pingsRateLimitedTotal;
  recordPingRateLimited();
  const after = snapshot().pingsRateLimitedTotal;
  assertEquals(after, before + 1);
});

Deno.test("histogram: empty", () => {
  const h = new Histogram();
  assertEquals(h.snapshot(), { p50: 0, p95: 0, count: 0 });
});

Deno.test("histogram: single", () => {
  const h = new Histogram();
  h.record(42);
  assertEquals(h.snapshot(), { p50: 42, p95: 42, count: 1 });
});

Deno.test("histogram: known distribution", () => {
  const h = new Histogram();
  for (let i = 1; i <= 100; i++) h.record(i);
  const s = h.snapshot();
  assertEquals(s.count, 100);
  assertEquals(s.p50, 50);
  assertEquals(s.p95, 95);
});

Deno.test("histogram: ring cap", () => {
  const h = new Histogram(4);
  for (let i = 1; i <= 10; i++) h.record(i);
  assertEquals(h.snapshot().count, 4);
});

Deno.test("metrics: latency fields update", () => {
  const before = snapshot().requestDurationMs.count;
  recordRequestDuration(10);
  recordWsBroadcastDuration(20);
  recordTickDuration(30);
  recordPublishLag(40);
  const after = snapshot();
  assertEquals(after.requestDurationMs.count, before + 1);
  assertEquals(after.wsBroadcastDurationMs.count >= 1, true);
  assertEquals(after.tickDurationMs.count >= 1, true);
  assertEquals(after.publishLagMs.count >= 1, true);
});
