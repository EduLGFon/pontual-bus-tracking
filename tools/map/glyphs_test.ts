import { assert, assertEquals, assertFalse } from "@std/assert";

const GLYPH_TEMPLATE = "fonts/{fontstack}/{range}.pbf";
const FONT_STACK = "Noto Sans Regular";
const RANGE = "0-255";
const EXPECTED_BYTES = 76044;
const EXPECTED_SHA256 =
  "62c6d49b15fa836eb6aa45e259c7ca6762f44b011b09e47776efbe4a6db1b397";

const glyphFile = new URL(
  "../../app/web/maps/fonts/Noto Sans Regular/0-255.pbf",
  import.meta.url,
);
const styleFiles = [
  new URL("../../app/assets/map/protomaps-light.json", import.meta.url),
  new URL("../../app/assets/map/protomaps-dark.json", import.meta.url),
];

type JsonObject = Record<string, unknown>;

function asObject(value: unknown, label: string): JsonObject {
  assert(
    typeof value === "object" && value !== null,
    `${label} must be an object`,
  );
  return value as JsonObject;
}

function textFonts(style: JsonObject): string[][] {
  assert(Array.isArray(style.layers), "style layers must be an array");
  const fonts: string[][] = [];
  for (const rawLayer of style.layers) {
    const layer = asObject(rawLayer, "layer");
    if (layer.layout === undefined) continue;
    const layout = asObject(layer.layout, "layer layout");
    if (layout["text-font"] === undefined) continue;
    const expression = layout["text-font"];
    assert(Array.isArray(expression), "text-font must be an array expression");
    assertEquals(
      expression[0],
      "literal",
      "text-font must be a literal expression",
    );
    assert(
      Array.isArray(expression[1]),
      "text-font literal must contain font names",
    );
    fonts.push(expression[1].map((name) => {
      assert(typeof name === "string", "font name must be a string");
      return name;
    }));
  }
  return fonts;
}

Deno.test("vendored Noto Sans glyph range matches the 3D style contract", async () => {
  const glyphBytes = await Deno.readFile(glyphFile);
  assertEquals(glyphBytes.length, EXPECTED_BYTES, "glyph range size");

  const digest = await crypto.subtle.digest("SHA-256", glyphBytes);
  const sha256 = Array.from(
    new Uint8Array(digest),
    (byte) => byte.toString(16).padStart(2, "0"),
  ).join("");
  assertEquals(sha256, EXPECTED_SHA256, "glyph range sha256");

  const expectedRelativePath = GLYPH_TEMPLATE
    .replace("{fontstack}", FONT_STACK)
    .replace("{range}", RANGE);
  const publishedPath = `maps/${expectedRelativePath}`;
  assert(
    decodeURIComponent(glyphFile.pathname).endsWith(`/${publishedPath}`),
    `vendored path must publish as ${publishedPath}`,
  );

  for (const styleFile of styleFiles) {
    const raw = new TextDecoder().decode(await Deno.readFile(styleFile));
    assertFalse(
      /https?:\/\//i.test(raw),
      `${styleFile.pathname} has an http(s) URL`,
    );

    const style = asObject(JSON.parse(raw), `${styleFile.pathname} style`);
    assertEquals(
      style.glyphs,
      GLYPH_TEMPLATE,
      `${styleFile.pathname} glyph template`,
    );

    const fonts = textFonts(style);
    assert(fonts.length > 0, `${styleFile.pathname} has no text-font layers`);
    for (const fontList of fonts) {
      assertEquals(fontList, [FONT_STACK], `${styleFile.pathname} text-font`);
    }
  }
});
