// Search index. Port of app/lib/ui/util/search_index.dart.
import type { LineVM } from "../models/line_vm";
import { normalizeForSearch } from "../../core/text/normalize";

export function normalizeText(input: string): string {
  return normalizeForSearch(input);
}

export interface LineIndex {
  line: LineVM;
  haystack: string[];
  code: string;
}

export function buildLineIndex(lines: LineVM[]): LineIndex[] {
  return lines.map((line) => ({
    line,
    haystack: [
      normalizeText(line.name),
      normalizeText(line.short ?? ""),
      ...(line.terminals ?? []).map(normalizeText),
      ...(line.areaTags ?? []).map(normalizeText),
    ],
    code: normalizeText(line.short ?? ""),
  }));
}

export type MatchRank = "exactCode" | "namePrefix" | "terminalPrefix" | "contains";

export interface LineMatch {
  line: LineVM;
  rank: MatchRank;
}

export function searchLines(index: LineIndex[], rawQuery: string): LineMatch[] {
  const query = normalizeText(rawQuery);
  if (!query) return [];
  const hits: LineMatch[] = [];
  for (const entry of index) {
    let rank: MatchRank | null = null;
    if (entry.code === query) rank = "exactCode";
    else if (normalizeText(entry.line.name).startsWith(query)) rank = "namePrefix";
    else if (entry.haystack.some((h) => h.startsWith(query))) rank = "terminalPrefix";
    else if (entry.haystack.some((h) => h.includes(query))) rank = "contains";
    if (rank) hits.push({ line: entry.line, rank });
  }
  return hits;
}
