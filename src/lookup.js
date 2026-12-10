// Looks a food up with Claude and web search, then checks the answer before anyone sees it.
// The checks live here, not in the prompt: a number is kept only when the page it came from
// is one the search actually returned.

export const MODEL = "claude-sonnet-5-5";
export const MAX_NAME = 80;
const MAX_PORTIONS = 4;
const MAX_LABEL = 40;
const MAX_CONTINUATIONS = 3;
const MAX_NOTE = 200;

const nullable = (schema) => ({ anyOf: [schema, { type: "null" }] });

export const OUTPUT_SCHEMA = {
  type: "object",
  additionalProperties: false,
  required: ["name", "gi", "gi_source_title", "gi_source_url", "portions", "carb_source_title", "carb_source_url", "note"],
  properties: {
    name: { type: "string", description: "The food's usual name, singular, plain words" },
    gi: nullable({ type: "integer", description: "Published, measured glycemic index (glucose = 100)" }),
    gi_source_title: nullable({ type: "string" }),
    gi_source_url: nullable({ type: "string" }),
    portions: {
      type: "array",
      items: {
        type: "object",
        additionalProperties: false,
        required: ["label", "net_carbs_grams"],
        properties: {
          label: { type: "string", description: "A household portion, like 1 cup or 1 medium" },
          net_carbs_grams: { type: "number", description: "Total carbohydrate minus fiber for that portion" },
        },
      },
    },
    carb_source_title: nullable({ type: "string" }),
    carb_source_url: nullable({ type: "string" }),
    note: nullable({ type: "string", description: "One short sentence for the person, or null" }),
  },
};

export const SYSTEM = `You look up one food for a person who checks portions against a carb number.

Search the web, then answer in the required JSON.

Glycemic index: report a GI only if you find a published, measured value for this food (a study, the University of Sydney GI database, a university or hospital GI table). Never estimate one from similar foods. If you find none, gi is null. Give the page you took it from as gi_source_url, exactly as the search returned it.

Carbs: give two or three everyday household portions (1 cup, 1 medium, 1 slice, 1 tbsp) with net carbs in grams (total carbohydrate minus fiber), from a nutrition database (USDA FoodData Central first) or the product's label. Give that page as carb_source_url, exactly as the search returned it. If you can't find carbs, portions is empty.

When the search results include the original source (glycemicindex.com, a published study, fdc.nal.usda.gov), cite it rather than a blog or shop page that quotes it. Don't spend searches hunting for it: a page that quotes a measured value is fine, and an answer beats a blank.

name is the food's ordinary name. note is one short plain sentence, under 140 characters, only when something matters (for example "GI is for the cooked pasta"), otherwise null. No health advice.`;

export class LookupError extends Error {
  constructor(code, status) {
    super(code);
    this.code = code;
    this.status = status;
  }
}

export function cleanName(raw) {
  if (typeof raw !== "string") return null;
  const name = raw.trim().replace(/\s+/g, " ");
  return name.length >= 1 && name.length <= MAX_NAME ? name : null;
}

export function buildRequest(name) {
  return {
    model: MODEL,
    max_tokens: 16000,
    betas: ["server-side-fallback-2026-07-01"],
    fallbacks: "default",
    output_config: { effort: "low", format: { type: "json_schema", schema: OUTPUT_SCHEMA } },
    tools: [{ type: "web_search_20260209", name: "web_search", max_uses: 6 }],
    system: SYSTEM,
    messages: [{ role: "user", content: `Look up: ${name}` }],
  };
}

function normalizeURL(raw) {
  try {
    const url = new URL(raw);
    if (url.protocol !== "https:" && url.protocol !== "http:") return null;
    url.hash = "";
    return url.href.replace(/\/$/, "");
  } catch {
    return null;
  }
}

/** Every URL the web search returned in this response. */
export function searchedURLs(content) {
  const urls = new Set();
  for (const block of content ?? []) {
    if (block.type === "web_search_tool_result" && Array.isArray(block.content)) {
      for (const result of block.content) {
        const url = result?.url && normalizeURL(result.url);
        if (url) urls.add(url);
      }
    }
  }
  return urls;
}

function finalJSON(content) {
  const texts = (content ?? []).filter((b) => b.type === "text").map((b) => b.text);
  for (const candidate of [texts.at(-1), texts.join("")]) {
    if (!candidate) continue;
    try {
      return JSON.parse(candidate);
    } catch {
      // try the next candidate
    }
  }
  return null;
}

function source(title, url, seen) {
  const normalized = typeof url === "string" ? normalizeURL(url) : null;
  if (!normalized || !seen.has(normalized)) return null;
  const cleanTitle = typeof title === "string" && title.trim() ? title.trim().slice(0, 120) : new URL(normalized).hostname;
  return { title: cleanTitle, url };
}

/** Cuts at a word boundary and marks the cut. */
export function shorten(text, max) {
  if (text.length <= max) return text;
  const cut = text.slice(0, max - 1);
  const space = cut.lastIndexOf(" ");
  return `${(space > max / 2 ? cut.slice(0, space) : cut).replace(/[\s,;:.(]+$/, "")}…`;
}

/** Turns the model's answer into what the app gets, dropping anything it can't back up. */
export function interpret(content, requestedName) {
  const raw = finalJSON(content);
  if (!raw || typeof raw !== "object") throw new LookupError("lookup_failed", 502);
  const seen = searchedURLs(content);

  const giSource = source(raw.gi_source_title, raw.gi_source_url, seen);
  const gi = giSource && Number.isInteger(raw.gi) && raw.gi >= 1 && raw.gi <= 150 ? raw.gi : null;

  const carbSource = source(raw.carb_source_title, raw.carb_source_url, seen);
  const portions = carbSource && Array.isArray(raw.portions)
    ? raw.portions
        .filter((p) => typeof p?.label === "string" && p.label.trim() && Number.isFinite(p.net_carbs_grams))
        .filter((p) => p.net_carbs_grams >= 0 && p.net_carbs_grams <= 300)
        .slice(0, MAX_PORTIONS)
        .map((p) => ({ label: p.label.trim().slice(0, MAX_LABEL), carbs: Math.round(p.net_carbs_grams) }))
    : [];

  const name = cleanName(typeof raw.name === "string" ? raw.name : "") ?? requestedName;
  const note = typeof raw.note === "string" && raw.note.trim() ? shorten(raw.note.trim(), MAX_NOTE) : null;

  return {
    name,
    gi,
    giSource: gi === null ? null : giSource,
    portions,
    carbSource: portions.length ? carbSource : null,
    note,
  };
}

/** Runs the lookup. `client` is an Anthropic client (or a stand-in with `beta.messages.create`). */
export async function lookUp(client, name) {
  const request = buildRequest(name);
  let response = await client.beta.messages.create(request);
  const content = [...response.content];
  for (let i = 0; i < MAX_CONTINUATIONS && response.stop_reason === "pause_turn"; i++) {
    response = await client.beta.messages.create({
      ...request,
      messages: [...request.messages, { role: "assistant", content }],
    });
    content.push(...response.content);
  }
  if (response.stop_reason !== "end_turn") throw new LookupError("lookup_failed", 502);
  return interpret(content, name);
}
