// Self-hosted map spike: validate a Protomaps PMTiles file (local fixture
// or remote URL via a single range request) and print a size/zoom budget.
// This is a spike helper, not a production renderer. It adds no dependency,
// product code or binary asset. See tools/map/OWN_MAP.md.

export const PMTILES_MAGIC = "PMTiles";
export const PMTILES_VERSION = 3;
export const PMTILES_HEADER_SIZE = 127;
export const MIN_STORED_ZOOM = 12;
export const MAX_STORED_ZOOM = 15;
export const MAX_SHIPPED_BYTES = 50 * 1024 * 1024;

export interface PmtilesHeader {
  magic: string;
  version: number;
  rootDirOffset: bigint;
  rootDirLength: bigint;
  metadataOffset: bigint;
  metadataLength: bigint;
  leafDirsOffset: bigint;
  leafDirsLength: bigint;
  tileDataOffset: bigint;
  tileDataLength: bigint;
  addressedTilesCount: bigint;
  tileEntriesCount: bigint;
  tileContentsCount: bigint;
  clustered: number;
  internalCompression: number;
  tileCompression: number;
}

export interface HeaderValidation {
  ok: boolean;
  header?: PmtilesHeader;
  error?: string;
  bytesRead: number;
}

export interface SizeBudgetInput {
  fileSizeBytes: number;
  maxZoom: number;
}

export interface SizeBudgetResult {
  ok: boolean;
  issues: string[];
  warnings: string[];
  fileSizeBytes: number;
  maxZoom: number;
  maxAllowedBytes: number;
  minStoredZoom: number;
  maxStoredZoom: number;
}

export function parsePmtilesHeader(bytes: Uint8Array): PmtilesHeader {
  if (bytes.length < PMTILES_HEADER_SIZE) {
    throw new Error(
      `PMTiles header too short: ${bytes.length} bytes (need ${PMTILES_HEADER_SIZE})`,
    );
  }
  const magic = new TextDecoder().decode(bytes.subarray(0, 7));
  if (magic !== PMTILES_MAGIC) {
    throw new Error(`bad PMTiles magic: ${JSON.stringify(magic)}`);
  }
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  const version = view.getUint8(7);
  if (version !== PMTILES_VERSION) {
    throw new Error(
      `unsupported PMTiles version: ${version} (expected ${PMTILES_VERSION})`,
    );
  }
  let o = 8;
  const u64 = (): bigint => {
    const v = view.getBigUint64(o, true);
    o += 8;
    return v;
  };
  const header: PmtilesHeader = {
    magic,
    version,
    rootDirOffset: u64(),
    rootDirLength: u64(),
    metadataOffset: u64(),
    metadataLength: u64(),
    leafDirsOffset: u64(),
    leafDirsLength: u64(),
    tileDataOffset: u64(),
    tileDataLength: u64(),
    addressedTilesCount: u64(),
    tileEntriesCount: u64(),
    tileContentsCount: u64(),
    clustered: view.getUint8(o++),
    internalCompression: view.getUint8(o++),
    tileCompression: view.getUint8(o++),
  };
  return header;
}

export function validateHeader(bytes: Uint8Array): HeaderValidation {
  try {
    const header = parsePmtilesHeader(bytes);
    return { ok: true, header, bytesRead: bytes.length };
  } catch (e) {
    return { ok: false, error: String(e), bytesRead: bytes.length };
  }
}

export function isHttpUrl(value: string): boolean {
  return /^https?:\/\//i.test(value.trim());
}

export function looksLikePmtilesUrl(value: string): boolean {
  return isHttpUrl(value) && /\.pmtiles(\?.*)?$/i.test(value.trim());
}

export function evaluateSizeBudget(input: SizeBudgetInput): SizeBudgetResult {
  const issues: string[] = [];
  const warnings: string[] = [];
  if (!Number.isFinite(input.fileSizeBytes) || input.fileSizeBytes <= 0) {
    issues.push("file size must be a positive number of bytes");
  }
  if (!Number.isInteger(input.maxZoom)) {
    issues.push("max zoom must be an integer");
  } else {
    if (input.maxZoom < MIN_STORED_ZOOM) {
      issues.push(`max zoom ${input.maxZoom} below minimum ${MIN_STORED_ZOOM}`);
    }
    if (input.maxZoom > MAX_STORED_ZOOM) {
      issues.push(
        `max zoom ${input.maxZoom} above stored cap ${MAX_STORED_ZOOM}`,
      );
    }
  }
  if (input.fileSizeBytes > MAX_SHIPPED_BYTES) {
    issues.push(
      `file size ${formatBytes(input.fileSizeBytes)} exceeds shipped cap ${
        formatBytes(MAX_SHIPPED_BYTES)
      }`,
    );
  } else if (input.fileSizeBytes > 45 * 1024 * 1024) {
    warnings.push(
      "file size is close to the shipped cap; re-measure after extract",
    );
  }
  return {
    ok: issues.length === 0,
    issues,
    warnings,
    fileSizeBytes: input.fileSizeBytes,
    maxZoom: input.maxZoom,
    maxAllowedBytes: MAX_SHIPPED_BYTES,
    minStoredZoom: MIN_STORED_ZOOM,
    maxStoredZoom: MAX_STORED_ZOOM,
  };
}

export function formatBytes(bytes: number): string {
  if (!Number.isFinite(bytes)) return "NaN";
  if (bytes < 1024) return `${bytes} B`;
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
  return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
}

export function buildSyntheticHeader(
  overrides: Partial<PmtilesHeader> = {},
): Uint8Array {
  const buf = new Uint8Array(PMTILES_HEADER_SIZE);
  const enc = new TextEncoder();
  buf.set(enc.encode(PMTILES_MAGIC), 0);
  buf[7] = overrides.version ?? PMTILES_VERSION;
  const view = new DataView(buf.buffer);
  let o = 8;
  const vals: bigint[] = [
    overrides.rootDirOffset ?? 127n,
    overrides.rootDirLength ?? 0n,
    overrides.metadataOffset ?? 0n,
    overrides.metadataLength ?? 0n,
    overrides.leafDirsOffset ?? 0n,
    overrides.leafDirsLength ?? 0n,
    overrides.tileDataOffset ?? 0n,
    overrides.tileDataLength ?? 0n,
    overrides.addressedTilesCount ?? 0n,
    overrides.tileEntriesCount ?? 0n,
    overrides.tileContentsCount ?? 0n,
  ];
  for (const v of vals) {
    view.setBigUint64(o, v, true);
    o += 8;
  }
  buf[o++] = overrides.clustered ?? 0;
  buf[o++] = overrides.internalCompression ?? 0;
  buf[o++] = overrides.tileCompression ?? 0;
  return buf;
}

function usage(): void {
  console.log(
    "usage: own_map_spike.ts [validate <path-or-url> | budget [--size N] [--maxzoom N] [--file path]]",
  );
}

async function readTarget(target: string): Promise<Uint8Array> {
  if (isHttpUrl(target)) {
    const res = await fetch(target, { headers: { Range: "bytes=0-126" } });
    if (!res.ok && res.status !== 206) {
      throw new Error(`fetch failed: ${res.status} ${res.statusText}`);
    }
    return new Uint8Array(await res.arrayBuffer());
  }
  return await Deno.readFile(target);
}

function parseArgs(args: string[]): Record<string, string> {
  const out: Record<string, string> = {};
  for (let i = 0; i < args.length; i++) {
    const a = args[i];
    if (a.startsWith("--")) {
      const key = a.slice(2);
      const val = args[i + 1];
      if (val !== undefined && !val.startsWith("--")) {
        out[key] = val;
        i++;
      } else {
        out[key] = "true";
      }
    }
  }
  return out;
}

async function main(): Promise<void> {
  const [cmd, ...rest] = Deno.args;
  if (cmd === undefined || cmd === "help" || cmd === "--help") {
    usage();
    return;
  }
  if (cmd === "validate") {
    const target = rest[0];
    if (!target) {
      usage();
      Deno.exit(2);
    }
    let bytes: Uint8Array;
    try {
      bytes = await readTarget(target);
    } catch (e) {
      console.error(JSON.stringify({ ok: false, error: String(e) }, null, 2));
      Deno.exit(1);
    }
    const result = validateHeader(bytes);
    console.log(
      JSON.stringify(
        result,
        (_k, v) => typeof v === "bigint" ? v.toString() : v,
        2,
      ),
    );
    if (!result.ok) Deno.exit(1);
    return;
  }
  if (cmd === "budget") {
    const opts = parseArgs(rest);
    let size = opts.size !== undefined ? Number(opts.size) : NaN;
    const maxZoom = opts.maxzoom !== undefined
      ? Number(opts.maxzoom)
      : MAX_STORED_ZOOM;
    if (opts.file) {
      const st = await Deno.stat(opts.file);
      size = st.size;
    }
    if (!Number.isFinite(size)) {
      console.error("budget requires --size N or --file path");
      Deno.exit(2);
    }
    const result = evaluateSizeBudget({ fileSizeBytes: size, maxZoom });
    console.log(JSON.stringify(result, null, 2));
    if (!result.ok) Deno.exit(1);
    return;
  }
  // Treat a bare path/URL as validate.
  try {
    const bytes = await readTarget(cmd);
    const result = validateHeader(bytes);
    console.log(
      JSON.stringify(
        result,
        (_k, v) => typeof v === "bigint" ? v.toString() : v,
        2,
      ),
    );
    if (!result.ok) Deno.exit(1);
  } catch (e) {
    console.error(String(e));
    usage();
    Deno.exit(2);
  }
}

if (import.meta.main) await main();
