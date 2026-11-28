import { assert, assertEquals } from "@std/assert";
import {
  buildSyntheticHeader,
  evaluateSizeBudget,
  formatBytes,
  isHttpUrl,
  looksLikePmtilesUrl,
  MAX_SHIPPED_BYTES,
  parsePmtilesHeader,
  PMTILES_HEADER_SIZE,
  validateHeader,
} from "./own_map_spike.ts";

Deno.test("synthetic PMTiles header validates", () => {
  const bytes = buildSyntheticHeader();
  const v = validateHeader(bytes);
  assert(v.ok, v.error);
  assertEquals(v.bytesRead, PMTILES_HEADER_SIZE);
  assertEquals(v.header?.magic, "PMTiles");
  assertEquals(v.header?.version, 3);
});

Deno.test("parsePmtilesHeader reads offsets", () => {
  const bytes = buildSyntheticHeader({
    tileDataOffset: 1234n,
    tileDataLength: 5678n,
  });
  const h = parsePmtilesHeader(bytes);
  assertEquals(h.tileDataOffset, 1234n);
  assertEquals(h.tileDataLength, 5678n);
});

Deno.test("short buffer is rejected", () => {
  const v = validateHeader(new Uint8Array(10));
  assertEquals(v.ok, false);
  assert(v.error?.includes("too short"));
});

Deno.test("bad magic is rejected", () => {
  const bytes = buildSyntheticHeader();
  bytes[0] = 0x00;
  const v = validateHeader(bytes);
  assertEquals(v.ok, false);
  assert(v.error?.includes("magic"));
});

Deno.test("bad version is rejected", () => {
  const bytes = buildSyntheticHeader({ version: 2 });
  const v = validateHeader(bytes);
  assertEquals(v.ok, false);
  assert(v.error?.includes("version"));
});

Deno.test("size budget accepts shipped extract", () => {
  const r = evaluateSizeBudget({
    fileSizeBytes: 41.6 * 1024 * 1024,
    maxZoom: 15,
  });
  assert(r.ok, r.issues.join("; "));
  assertEquals(r.warnings.length, 0);
});

Deno.test("size budget rejects oversize and bad zoom", () => {
  const r = evaluateSizeBudget({
    fileSizeBytes: MAX_SHIPPED_BYTES + 1,
    maxZoom: 16,
  });
  assertEquals(r.ok, false);
  assert(r.issues.some((i) => i.includes("exceeds shipped cap")));
  assert(r.issues.some((i) => i.includes("above stored cap")));
});

Deno.test("size budget rejects tiny zoom and zero size", () => {
  const r = evaluateSizeBudget({ fileSizeBytes: 0, maxZoom: 10 });
  assertEquals(r.ok, false);
  assert(r.issues.some((i) => i.includes("positive number")));
  assert(r.issues.some((i) => i.includes("below minimum")));
});

Deno.test("formatBytes renders units", () => {
  assertEquals(formatBytes(512), "512 B");
  assertEquals(formatBytes(2048), "2.0 KB");
  assert(formatBytes(41 * 1024 * 1024).endsWith("MB"));
});

Deno.test("url helpers", () => {
  assert(isHttpUrl("https://example.com/x.pmtiles"));
  assertEquals(isHttpUrl("foo.pmtiles"), false);
  assert(looksLikePmtilesUrl("https://example.com/maps/x.pmtiles"));
  assertEquals(looksLikePmtilesUrl("https://example.com/maps/x.png"), false);
});

Deno.test("header parser rejects non-integer version field via bytes", () => {
  // A zero-filled buffer has wrong magic; ensure no throw beyond validation.
  const v = validateHeader(new Uint8Array(PMTILES_HEADER_SIZE));
  assertEquals(v.ok, false);
});
