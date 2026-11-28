#!/usr/bin/env -S deno run --allow-read
// Parses `adb shell dumpsys batterystats --charged` captures and reports
// estimated battery drain for a target package. Synthetic fixtures only in
// tests; real device dumps must never be committed (may contain app/uids).

export interface WakelockEntry {
  name: string;
  durationMs: number;
  count: number | null;
}

export interface ServiceEntry {
  name: string;
  createdMs: number | null;
  starts: number | null;
}

export interface BatteryReport {
  package: string;
  estimatedMah: number | null;
  dischargePercent: number | null;
  durationMs: number | null;
  mahPerHour: number | null;
  topWakelocks: WakelockEntry[];
  topServices: ServiceEntry[];
  warnings: string[];
}

export interface ParseOptions {
  packageName: string;
}

const DEFAULT_PACKAGE = "com.spotnik.pontual";

export function parseArgs(args: string[]): {
  file: string | null;
  packageName: string;
  json: boolean;
  help: boolean;
} {
  let file: string | null = null;
  let packageName = DEFAULT_PACKAGE;
  let json = false;
  let help = false;
  for (let i = 0; i < args.length; i++) {
    const arg = args[i];
    if (arg === "--file") {
      const value = args[++i];
      if (value === undefined) throw new Error("--file requires a path");
      file = value;
    } else if (arg.startsWith("--file=")) {
      file = arg.slice("--file=".length);
    } else if (arg === "--package") {
      const value = args[++i];
      if (value === undefined) throw new Error("--package requires a name");
      packageName = value;
    } else if (arg.startsWith("--package=")) {
      packageName = arg.slice("--package=".length);
    } else if (arg === "--json") {
      json = true;
    } else if (arg === "--help" || arg === "-h") {
      help = true;
    } else {
      throw new Error(`unknown argument: ${arg}`);
    }
  }
  return { file, packageName, json, help };
}

export function parseDurationMs(text: string): number | null {
  // Accepts "1h 30m 0s 000ms", "2m 10s 300ms", "45s 100ms", "500ms".
  let total = 0;
  let matched = false;
  const re = /(\d+)\s*(h|ms|m|s)/g;
  for (const m of text.matchAll(re)) {
    matched = true;
    const value = Number(m[1]);
    const unit = m[2];
    if (unit === "h") total += value * 3_600_000;
    else if (unit === "ms") total += value;
    else if (unit === "m") total += value * 60_000;
    else if (unit === "s") total += value * 1_000;
  }
  return matched ? total : null;
}

function parsePercent(text: string): number | null {
  const m = text.match(/Discharge:\s*([0-9]+(?:\.[0-9]+)?)\s*percent/i);
  return m ? Number(m[1]) : null;
}

function parseDuration(text: string): number | null {
  const m = text.match(
    /Time on battery:\s*([0-9hms ,]+?)\s*(?:\([0-9.]+%.*?\))?\s*(?:realtime|$)/im,
  );
  if (!m) return null;
  return parseDurationMs(m[1]);
}

interface UidBlock {
  uid: string;
  body: string;
}

function uidBlocks(text: string): UidBlock[] {
  const lines = text.split("\n");
  const headers: { uid: string; lineIdx: number }[] = [];
  for (let i = 0; i < lines.length; i++) {
    const m = lines[i].match(/^\s{0,4}(u0a\d+|\d+):\s*$/);
    if (m) headers.push({ uid: m[1], lineIdx: i });
  }
  const blocks: UidBlock[] = [];
  for (let h = 0; h < headers.length; h++) {
    const start = headers[h].lineIdx;
    const end = h + 1 < headers.length ? headers[h + 1].lineIdx : lines.length;
    blocks.push({
      uid: headers[h].uid,
      body: lines.slice(start, end).join("\n"),
    });
  }
  return blocks;
}

function resolveUidForPackage(
  text: string,
  packageName: string,
): { uid: string | null; ambiguous: boolean } {
  const blocks = uidBlocks(text);
  const escaped = escapeRegExp(packageName);
  // Require the package to be the whole Proc/Apk value, not a prefix of a
  // sibling such as "com.spotnik.pontual.debug".
  const ownerRegex = new RegExp(
    `(?:Proc|Apk)\\s+${escaped}(?![\\w.])`,
    "i",
  );
  // Exclude aggregate UID 0: it only references apps in wake-lock lines.
  const ownerBlocks = blocks.filter(
    (b) => b.uid !== "0" && ownerRegex.test(b.body),
  );
  const appOwners = ownerBlocks.filter((b) => b.uid.startsWith("u0a"));
  const pool = appOwners.length > 0 ? appOwners : ownerBlocks;
  const uniqueUids = [...new Set(pool.map((b) => b.uid))];
  if (uniqueUids.length === 0) return { uid: null, ambiguous: false };
  if (uniqueUids.length > 1) return { uid: null, ambiguous: true };
  return { uid: uniqueUids[0], ambiguous: false };
}

function parseEstimatedMah(
  text: string,
  packageName: string,
  warnings: string[],
): number | null {
  // Look inside "Estimated power use (mAh):" for a line mentioning package or uid.
  const section = extractSection(
    text,
    /^ {2}Estimated power use \(mAh\):/m,
    /^ {2}[A-Z]|\nStatistics since last charge:|\nPer-/m,
  );
  if (!section) {
    warnings.push("could not find Estimated power use (mAh) section");
    return null;
  }
  const escaped = escapeRegExp(packageName);
  // Direct: package name appears on the estimated-power line itself.
  const direct = section.match(
    new RegExp(
      `^\\s*(?:Uid\\s+\\S+:\\s*)?([0-9.]+)\\s*\\([^)]*${escaped}(?![\\w.])`,
      "m",
    ),
  );
  if (direct) return Number(direct[1]);
  const byName = section.match(
    new RegExp(
      `^\\s*Uid\\s+\\S+:\\s*([0-9.]+).*${escaped}(?![\\w.])`,
      "mi",
    ),
  );
  if (byName) return Number(byName[1]);
  // Map package -> uid via its own uid block, then read that uid's mAh.
  const resolved = resolveUidForPackage(text, packageName);
  if (resolved.ambiguous) {
    warnings.push(
      `package ${packageName} appears in multiple uid blocks; attribution ambiguous`,
    );
    return null;
  }
  const uid = resolved.uid;
  if (!uid) {
    warnings.push(
      `could not bind package ${packageName} to a unique uid block (unbound attribution)`,
    );
    return null;
  }
  const byUid = section.match(
    new RegExp(`^\\s*Uid\\s+${escapeRegExp(uid)}:\\s*([0-9.]+)`, "m"),
  );
  if (byUid) return Number(byUid[1]);
  warnings.push(
    `could not find estimated mAh for uid ${uid} of package ${packageName}`,
  );
  return null;
}

function extractSection(
  text: string,
  start: RegExp,
  end: RegExp,
): string | null {
  const s = text.match(start);
  if (!s || s.index === undefined) return null;
  const rest = text.slice(s.index);
  const e = rest.slice(1).match(end);
  if (!e || e.index === undefined) return rest;
  return rest.slice(0, e.index + 1);
}

function parseWakelocks(text: string, packageName: string): WakelockEntry[] {
  const escaped = escapeRegExp(packageName);
  const entries: WakelockEntry[] = [];
  const seen = new Set<string>();
  // Name may contain colons, so split at the last ": <duration> (N times)" tail.
  const re =
    /^\s*Wake lock\s+(?:\S+\s+)?(.+):\s*((?:\d+\s*(?:h|ms|m|s)\s*)+)\((\d+) times\)/gm;
  for (const m of text.matchAll(re)) {
    const name = m[1].trim();
    if (
      !new RegExp(escaped, "i").test(name) &&
      !new RegExp(escaped, "i").test(m[0])
    ) {
      continue;
    }
    const key = name.toLowerCase();
    if (seen.has(key)) continue;
    const durationMs = parseDurationMs(m[2]);
    if (durationMs === null) continue;
    seen.add(key);
    entries.push({ name, durationMs, count: Number(m[3]) });
  }
  entries.sort((a, b) => b.durationMs - a.durationMs);
  return entries;
}

function parseServices(text: string, packageName: string): ServiceEntry[] {
  const escaped = escapeRegExp(packageName);
  const entries: ServiceEntry[] = [];
  const seen = new Set<string>();
  // Match "Service com.spotnik.pontual.Foo:" blocks with Created/Starts.
  const re = new RegExp(
    `^\\s*Service\\s+(${escaped}(?:\\.[A-Z][\\w$]*)?):\\s*$`,
    "gm",
  );
  for (const m of text.matchAll(re)) {
    const name = m[1].trim();
    const key = name.toLowerCase();
    if (seen.has(key)) continue;
    seen.add(key);
    const startIdx = m.index ?? 0;
    const block = text.slice(startIdx, startIdx + 500);
    const created = block.match(/Created for:\s*([0-9hms ]+)/);
    const starts = block.match(/Starts:\s*(\d+)/);
    entries.push({
      name,
      createdMs: created ? parseDurationMs(created[1]) : null,
      starts: starts ? Number(starts[1]) : null,
    });
  }
  entries.sort((a, b) => (b.createdMs ?? 0) - (a.createdMs ?? 0));
  return entries;
}

function escapeRegExp(value: string): string {
  return value.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
}

export function parseBatterystats(
  text: string,
  opts: ParseOptions,
): BatteryReport {
  if (!text || text.trim().length === 0) {
    throw new Error("batterystats input is empty");
  }
  const hasMarker =
    /batterystats|Statistics since last charge|Estimated power use/i
      .test(text);
  if (!hasMarker) {
    throw new Error(
      "input does not look like dumpsys batterystats output (missing expected markers)",
    );
  }
  const warnings: string[] = [];
  const durationMs = parseDuration(text);
  if (durationMs === null) {
    warnings.push("could not parse Time on battery duration");
  }
  const dischargePercent = parsePercent(text);
  if (dischargePercent === null) {
    warnings.push("could not parse discharge percent");
  }
  const estimatedMah = parseEstimatedMah(text, opts.packageName, warnings);
  if (estimatedMah === null) {
    warnings.push(
      `could not find estimated mAh for package ${opts.packageName}`,
    );
  }
  const topWakelocks = parseWakelocks(text, opts.packageName);
  const topServices = parseServices(text, opts.packageName);

  const mahPerHour = estimatedMah !== null && durationMs !== null &&
      durationMs > 0
    ? (estimatedMah / durationMs) * 3_600_000
    : null;

  return {
    package: opts.packageName,
    estimatedMah,
    dischargePercent,
    durationMs,
    mahPerHour,
    topWakelocks,
    topServices,
    warnings,
  };
}

function formatDuration(ms: number | null): string {
  if (ms === null) return "unknown";
  const totalS = Math.round(ms / 1000);
  const h = Math.floor(totalS / 3600);
  const m = Math.floor((totalS % 3600) / 60);
  const s = totalS % 60;
  if (h > 0) return `${h}h ${m}m ${s}s`;
  if (m > 0) return `${m}m ${s}s`;
  return `${s}s`;
}

function formatNumber(value: number | null, digits = 2): string {
  if (value === null) return "unknown";
  return value.toFixed(digits);
}

export function formatReport(report: BatteryReport): string {
  const lines: string[] = [];
  lines.push(`Battery report: ${report.package}`);
  lines.push(`  Estimated drain: ${formatNumber(report.estimatedMah)} mAh`);
  lines.push(
    `  Discharge: ${formatNumber(report.dischargePercent)} %`,
  );
  lines.push(`  Duration: ${formatDuration(report.durationMs)}`);
  lines.push(`  Rate: ${formatNumber(report.mahPerHour)} mAh/h`);
  lines.push("  Top wakelocks:");
  if (report.topWakelocks.length === 0) {
    lines.push("    (none found)");
  } else {
    for (const w of report.topWakelocks.slice(0, 5)) {
      const count = w.count === null ? "?" : String(w.count);
      lines.push(
        `    - ${w.name}: ${formatDuration(w.durationMs)} (${count}x)`,
      );
    }
  }
  lines.push("  Top services:");
  if (report.topServices.length === 0) {
    lines.push("    (none found)");
  } else {
    for (const s of report.topServices.slice(0, 5)) {
      const created = formatDuration(s.createdMs);
      const starts = s.starts === null ? "?" : String(s.starts);
      lines.push(`    - ${s.name}: created ${created}, starts ${starts}`);
    }
  }
  if (report.warnings.length > 0) {
    lines.push("  Warnings:");
    for (const w of report.warnings) lines.push(`    - ${w}`);
  }
  return lines.join("\n");
}

function printHelp(): void {
  console.log(
    `Usage: deno run --allow-read battery/measure.ts --file <path> [options]

Parses a captured dumpsys batterystats --charged output.

Options:
  --file PATH        Path to batterystats text file (required)
  --package NAME     Package to report (default: ${DEFAULT_PACKAGE})
  --json             Output JSON
  --help             Show this help
`,
  );
}

export async function main(args: string[]): Promise<number> {
  let parsed;
  try {
    parsed = parseArgs(args);
  } catch (err) {
    console.error(`error: ${(err as Error).message}`);
    printHelp();
    return 2;
  }
  if (parsed.help) {
    printHelp();
    return 0;
  }
  if (!parsed.file) {
    console.error("error: --file is required");
    printHelp();
    return 2;
  }
  let text: string;
  try {
    text = await Deno.readTextFile(parsed.file);
  } catch (err) {
    console.error(
      `error: cannot read ${parsed.file}: ${(err as Error).message}`,
    );
    return 1;
  }
  let report: BatteryReport;
  try {
    report = parseBatterystats(text, { packageName: parsed.packageName });
  } catch (err) {
    console.error(`error: ${(err as Error).message}`);
    return 1;
  }
  if (parsed.json) {
    console.log(JSON.stringify(report, null, 2));
  } else {
    console.log(formatReport(report));
  }
  // Missing critical fields is a clear failure - we got garbled/incomplete input.
  if (report.estimatedMah === null) {
    return 1;
  }
  if (
    report.durationMs === null && report.dischargePercent === null
  ) {
    console.error("error: no usable battery metrics found in input");
    return 1;
  }
  return 0;
}

if (import.meta.main) {
  Deno.exit(await main(Deno.args));
}
