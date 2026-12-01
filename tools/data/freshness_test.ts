// Timetable freshness tests. Fixtures are in-memory and the clock is fixed,
// so the suite needs no write, env, or wall-clock configuration.
import { assert, assertEquals, assertThrows } from "@std/assert";
import {
  assertFresh,
  checkFreshness,
  formatFreshness,
  type LineFile,
  parseValidateArgs,
} from "./main.ts";

const NOW = new Date("2026-11-27T12:00:00Z");

function fixture(
  verifiedAt: unknown,
  isActive = true,
  path = "t1.json",
): LineFile {
  return {
    path,
    bytes: 10,
    data: { id: 1, code: "t1", is_active: isActive, verified_at: verifiedAt },
  };
}

Deno.test("validate flags default to 180 days with strict off", () => {
  assertEquals(parseValidateArgs([]), {
    maxAgeDays: 180,
    strictFreshness: false,
  });
  assertEquals(
    parseValidateArgs(["--max-age-days", "400", "--strict-freshness"]),
    { maxAgeDays: 400, strictFreshness: true },
  );
  assertThrows(
    () => parseValidateArgs(["--max-age-days"]),
    Error,
    "expects a non-negative integer",
  );
  assertThrows(
    () => parseValidateArgs(["--max-age-days", "-1"]),
    Error,
    "expects a non-negative integer",
  );
  assertThrows(
    () => parseValidateArgs(["--bogus"]),
    Error,
    "unknown argument",
  );
});

Deno.test("fresh and stale fixtures respect the configured threshold", () => {
  assertEquals(checkFreshness([fixture("2026-10-26")], { now: NOW }), {
    maxAgeDays: 180,
    checked: 1,
    fresh: 1,
    stale: 0,
    missing: 0,
    issues: [],
  });
  const stale = checkFreshness([fixture("2026-01-01")], { now: NOW });
  assertEquals(stale.stale, 1);
  assertEquals(stale.issues[0].kind, "stale");
  assertEquals(stale.issues[0].ageDays, 330);
  assertEquals(
    checkFreshness([fixture("2026-01-01")], {
      now: NOW,
      maxAgeDays: 400,
    }).fresh,
    1,
  );
  // 180 whole days is still fresh; 181 days is stale.
  assertEquals(checkFreshness([fixture("2026-05-31")], { now: NOW }).fresh, 1);
  assertEquals(checkFreshness([fixture("2026-05-30")], { now: NOW }).stale, 1);
});

Deno.test("missing dates warn by default and fail in strict mode", () => {
  const result = checkFreshness([
    fixture(null),
    fixture("2026-10-26"),
  ], { now: NOW });
  assertEquals(result.missing, 1);
  assertEquals(result.fresh, 1);
  assertEquals(result.issues[0].kind, "missing");
  assertThrows(() => assertFresh(result), Error, "--strict-freshness");
  assertFresh(checkFreshness([fixture("2026-10-26")], { now: NOW }));
});

Deno.test("inactive lines are ignored for freshness", () => {
  const result = checkFreshness([
    fixture(null, false),
    fixture("2026-01-01", false),
  ], { now: NOW });
  assertEquals(result.checked, 0);
  assertEquals(result.fresh, 0);
  assertEquals(result.issues.length, 0);
  assertFresh(result);
});

Deno.test("malformed dates are validation errors even when inactive", () => {
  for (const bad of ["2026-13-45", "2026-02-30", "26-01-01", 12345]) {
    assertThrows(
      () => checkFreshness([fixture(bad)], { now: NOW }),
      Error,
      "invalid verified_at",
    );
    assertThrows(
      () => checkFreshness([fixture(bad, false)], { now: NOW }),
      Error,
      "invalid verified_at",
    );
  }
});

Deno.test("freshness output is compact and parseable", () => {
  const result = checkFreshness([
    fixture(null, true, "22.json"),
    fixture("2026-01-01", true, "63.json"),
    fixture("2026-10-26", true, "10.json"),
    fixture("2026-01-01", false, "old.json"),
  ], { now: NOW });
  assertEquals(formatFreshness(result), [
    "freshness: checked=3 fresh=1 stale=1 missing=1 max_age_days=180",
    "freshness-warn: 22.json missing verified_at",
    "freshness-warn: 63.json stale verified_at=2026-01-01 age_days=330",
  ]);
  assert(result.issues.every((issue) => issue.path !== "old.json"));
});
