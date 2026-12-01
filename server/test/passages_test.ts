// Pure typical-passage clustering tests for the historical stop arrivals
// read model. No DB, no clock: bins and nowMinute are explicit inputs.
import { assertEquals } from "@std/assert";
import {
  clusterPassages,
  nextTypicalPassage,
  PASSAGE_CLUSTER_WINDOW_MIN,
  passageConfidence,
  saoPauloDayOfWeek,
  saoPauloMinuteOfDay,
} from "../src/domain/passages.ts";

Deno.test("Sao Paulo day and minute cross midnight at UTC-3", () => {
  // 2026-01-01T02:59:50Z is 2025-12-31 23:59:50 in Sao Paulo.
  const lateNight = Date.UTC(2026, 0, 1, 2, 59, 50);
  assertEquals(saoPauloDayOfWeek(lateNight), 3);
  assertEquals(saoPauloMinuteOfDay(lateNight), 1439);
  const afterMidnight = lateNight + 10_000;
  assertEquals(saoPauloDayOfWeek(afterMidnight), 4);
  assertEquals(saoPauloMinuteOfDay(afterMidnight), 0);
});

Deno.test("clusterPassages merges nearby bins by sample-weighted mean", () => {
  assertEquals(
    clusterPassages([
      { minute: 486, samples: 2 },
      { minute: 480, samples: 1 },
    ]),
    [{ minute: 484, samples: 3 }],
  );
});

Deno.test("clusterPassages window is inclusive at 8 minutes", () => {
  assertEquals(PASSAGE_CLUSTER_WINDOW_MIN, 8);
  assertEquals(
    clusterPassages([
      { minute: 0, samples: 2 },
      { minute: 8, samples: 2 },
    ]),
    [{ minute: 4, samples: 4 }],
  );
  assertEquals(
    clusterPassages([
      { minute: 0, samples: 2 },
      { minute: 9, samples: 2 },
    ]),
    [{ minute: 0, samples: 2 }, { minute: 9, samples: 2 }],
  );
});

Deno.test("clusterPassages merges duplicate minute bins", () => {
  assertEquals(
    clusterPassages([
      { minute: 480, samples: 1 },
      { minute: 480, samples: 2 },
    ]),
    [{ minute: 480, samples: 3 }],
  );
});

Deno.test("nextTypicalPassage needs at least two samples", () => {
  assertEquals(
    nextTypicalPassage([{ minute: 480, samples: 1 }], [], 0),
    null,
  );
  assertEquals(
    nextTypicalPassage(
      [
        { minute: 480, samples: 1 },
        { minute: 486, samples: 1 },
      ],
      [],
      0,
    ),
    { minute: 483, dayOffset: 0, samples: 2, confidence: "low" },
  );
});

Deno.test("nextTypicalPassage picks the next passage today", () => {
  const bins = [{ minute: 480, samples: 3 }, { minute: 600, samples: 4 }];
  assertEquals(nextTypicalPassage(bins, [], 481), {
    minute: 600,
    dayOffset: 0,
    samples: 4,
    confidence: "medium",
  });
});

Deno.test("nextTypicalPassage uses tomorrow's own histogram", () => {
  const today = [{ minute: 480, samples: 3 }];
  const tomorrow = [{ minute: 60, samples: 5 }, { minute: 300, samples: 2 }];
  assertEquals(nextTypicalPassage(today, tomorrow, 700), {
    minute: 60,
    dayOffset: 1,
    samples: 5,
    confidence: "high",
  });
});

Deno.test("nextTypicalPassage returns null when tomorrow has no history", () => {
  assertEquals(
    nextTypicalPassage([{ minute: 480, samples: 3 }], [], 600),
    null,
  );
  assertEquals(
    nextTypicalPassage([{ minute: 480, samples: 3 }], [
      { minute: 60, samples: 1 },
    ], 600),
    null,
  );
});

Deno.test("today's next passage wins over tomorrow's first", () => {
  assertEquals(
    nextTypicalPassage(
      [{ minute: 600, samples: 4 }],
      [{ minute: 60, samples: 5 }],
      100,
    ),
    { minute: 600, dayOffset: 0, samples: 4, confidence: "medium" },
  );
});

Deno.test("nextTypicalPassage is strict about the current minute", () => {
  const bins = [{ minute: 480, samples: 3 }, { minute: 600, samples: 4 }];
  assertEquals(nextTypicalPassage(bins, bins, 480)?.minute, 600);
  assertEquals(nextTypicalPassage(bins, bins, 600), {
    minute: 480,
    dayOffset: 1,
    samples: 3,
    confidence: "medium",
  });
});

Deno.test("passageConfidence tiers follow observed sample counts", () => {
  assertEquals(passageConfidence(2), "low");
  assertEquals(passageConfidence(3), "medium");
  assertEquals(passageConfidence(4), "medium");
  assertEquals(passageConfidence(5), "high");
  const bins = [
    { minute: 60, samples: 2 },
    { minute: 120, samples: 3 },
    { minute: 180, samples: 5 },
  ];
  assertEquals(nextTypicalPassage(bins, [], 0)?.confidence, "low");
  assertEquals(nextTypicalPassage(bins, [], 60)?.confidence, "medium");
  assertEquals(nextTypicalPassage(bins, [], 120)?.confidence, "high");
});

Deno.test("nextTypicalPassage ignores invalid bins and input", () => {
  assertEquals(nextTypicalPassage([], [], 0), null);
  assertEquals(
    nextTypicalPassage([{ minute: 480, samples: 2 }], [], NaN),
    null,
  );
  assertEquals(
    nextTypicalPassage(
      [
        { minute: Number.NaN, samples: 9 },
        { minute: -1, samples: 9 },
        { minute: 1440, samples: 9 },
        { minute: 480, samples: 2 },
      ],
      [],
      0,
    )?.minute,
    480,
  );
});
