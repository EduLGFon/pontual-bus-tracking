// Line categories. Mirrors app/lib/domain/line_category.dart.
import { normalizeForSearch } from "../core/text/normalize";

export type LineCategory = "ufes" | "guriri" | "aroeira" | "other";

export const lineCategoryByShort: Record<string, LineCategory> = {
  "66": "ufes",
  "62": "ufes",
  "60": "ufes",
  "64": "ufes",
  "701": "guriri",
  "70": "guriri",
  "23": "guriri",
  "13": "aroeira",
  "10": "aroeira",
};

export function lineCategoryLabel(c: LineCategory): string {
  switch (c) {
    case "ufes":
      return "UFES / IFES";
    case "guriri":
      return "Guriri";
    case "aroeira":
      return "Aroeira";
    case "other":
      return "Outras";
  }
}

export function lineCategoryOrder(c: LineCategory): number {
  switch (c) {
    case "ufes":
      return 0;
    case "guriri":
      return 1;
    case "aroeira":
      return 2;
    case "other":
      return 3;
  }
}

export function categoryFor(opts: {
  short: string;
  name: string;
  terminals: string[];
  areaTags?: string[];
}): LineCategory {
  const mapped = lineCategoryByShort[opts.short.trim()];
  if (mapped) return mapped;
  const haystack = normalizeForSearch(
    [opts.name, ...opts.terminals, ...(opts.areaTags ?? [])].join(" "),
  );
  if (haystack.includes("ufes") || haystack.includes("ifes")) return "ufes";
  if (haystack.includes("guriri")) return "guriri";
  if (haystack.includes("aroeira")) return "aroeira";
  return "other";
}
