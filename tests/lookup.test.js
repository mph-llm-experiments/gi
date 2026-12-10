import { test } from "node:test";
import assert from "node:assert/strict";
import { buildRequest, cleanName, interpret, lookUp, searchedURLs, shorten, MODEL } from "../src/lookup.js";
import { handleLookup } from "../src/worker.js";

const searchBlock = (...urls) => ({
  type: "web_search_tool_result",
  content: urls.map((url) => ({ type: "web_search_result", url, title: "t" })),
});
const answer = (obj) => ({ type: "text", text: JSON.stringify(obj) });

const good = {
  name: "Farro",
  gi: 45,
  gi_source_title: "GI Database",
  gi_source_url: "https://glycemicindex.com/farro",
  portions: [
    { label: "1 cup cooked", net_carbs_grams: 37.4 },
    { label: "1/2 cup cooked", net_carbs_grams: 18.6 },
  ],
  carb_source_title: "USDA FDC",
  carb_source_url: "https://fdc.nal.usda.gov/food/123",
  note: null,
};
const searched = searchBlock("https://glycemicindex.com/farro", "https://fdc.nal.usda.gov/food/123/");

test("cleanName trims, collapses spaces and bounds length", () => {
  assert.equal(cleanName("  farro   salad "), "farro salad");
  assert.equal(cleanName(""), null);
  assert.equal(cleanName("   "), null);
  assert.equal(cleanName("x".repeat(81)), null);
  assert.equal(cleanName(42), null);
});

test("buildRequest uses web search, a JSON schema and fallbacks", () => {
  const req = buildRequest("farro");
  assert.equal(req.model, MODEL);
  assert.equal(req.tools[0].type, "web_search_20260209");
  assert.equal(req.output_config.format.type, "json_schema");
  assert.equal(req.fallbacks, "default");
  assert.match(req.messages[0].content, /farro/);
});

test("searchedURLs ignores search errors and normalizes", () => {
  const urls = searchedURLs([searched, { type: "web_search_tool_result", content: { error_code: "max_uses_exceeded" } }]);
  assert.ok(urls.has("https://fdc.nal.usda.gov/food/123"));
  assert.equal(urls.size, 2);
});

test("interpret keeps numbers whose sources were searched, rounding carbs", () => {
  const out = interpret([searched, answer(good)], "farro");
  assert.equal(out.name, "Farro");
  assert.equal(out.gi, 45);
  assert.deepEqual(out.giSource, { title: "GI Database", url: "https://glycemicindex.com/farro" });
  assert.deepEqual(out.portions, [{ label: "1 cup cooked", carbs: 37 }, { label: "1/2 cup cooked", carbs: 19 }]);
  assert.equal(out.carbSource.url, "https://fdc.nal.usda.gov/food/123");
  assert.equal(out.note, null);
});

test("interpret drops a GI whose source the search never returned", () => {
  const out = interpret([searchBlock("https://fdc.nal.usda.gov/food/123"), answer(good)], "farro");
  assert.equal(out.gi, null);
  assert.equal(out.giSource, null);
  assert.equal(out.portions.length, 2);
});

test("interpret drops portions whose source the search never returned", () => {
  const out = interpret([searchBlock("https://glycemicindex.com/farro"), answer(good)], "farro");
  assert.deepEqual(out.portions, []);
  assert.equal(out.carbSource, null);
  assert.equal(out.gi, 45);
});

test("interpret rejects implausible values", () => {
  const out = interpret(
    [searched, answer({ ...good, gi: 400, portions: [{ label: "1 cup", net_carbs_grams: -3 }, { label: " ", net_carbs_grams: 5 }] })],
    "farro",
  );
  assert.equal(out.gi, null);
  assert.deepEqual(out.portions, []);
  assert.equal(out.carbSource, null);
});

test("interpret rejects non-http source URLs", () => {
  const out = interpret([searchBlock("javascript:alert(1)"), answer({ ...good, gi_source_url: "javascript:alert(1)" })], "farro");
  assert.equal(out.gi, null);
});

test("interpret falls back to the asked name and caps portions", () => {
  const portions = Array.from({ length: 6 }, (_, i) => ({ label: `size ${i}`, net_carbs_grams: i }));
  const out = interpret([searched, answer({ ...good, name: "", portions })], "farro");
  assert.equal(out.name, "farro");
  assert.equal(out.portions.length, 4);
});

test("shorten cuts a long note at a word and marks it", () => {
  assert.equal(shorten("short", 200), "short");
  const out = shorten("the carb figures are approximate (about 45 g total carbs and under 1 g fiber)", 50);
  assert.ok(out.length <= 50);
  assert.ok(out.endsWith("…"));
  assert.doesNotMatch(out, /\s…$/);
  assert.equal(out, "the carb figures are approximate (about 45 g…");
});

test("interpret throws on output that isn't JSON", () => {
  assert.throws(() => interpret([{ type: "text", text: "Sorry" }], "farro"), { code: "lookup_failed" });
});

function fakeClient(responses) {
  const calls = [];
  return {
    calls,
    beta: { messages: { create: async (req) => (calls.push(req), responses.shift()) } },
  };
}

test("lookUp resumes a paused turn and reads the whole content", async () => {
  const client = fakeClient([
    { stop_reason: "pause_turn", content: [searched] },
    { stop_reason: "end_turn", content: [answer(good)] },
  ]);
  const out = await lookUp(client, "farro");
  assert.equal(out.gi, 45);
  assert.equal(client.calls.length, 2);
  assert.equal(client.calls[1].messages.at(-1).role, "assistant");
});

test("lookUp treats a refusal as a failed lookup", async () => {
  const client = fakeClient([{ stop_reason: "refusal", content: [] }]);
  await assert.rejects(lookUp(client, "farro"), { code: "lookup_failed" });
});

const env = { LOOKUP_TOKEN: "secret-token", ANTHROPIC_API_KEY: "k" };
const post = (body, token = "secret-token") =>
  new Request("https://gi.puddingtime.net/api/lookup", {
    method: "POST",
    headers: { authorization: `Bearer ${token}`, "content-type": "application/json" },
    body: typeof body === "string" ? body : JSON.stringify(body),
  });

test("handleLookup: not configured, unauthorized, bad requests", async () => {
  assert.equal((await handleLookup(post({ name: "farro" }), {})).status, 503);
  assert.equal((await handleLookup(post({ name: "farro" }, "wrong"), env)).status, 401);
  assert.equal((await handleLookup(post({ name: "farro" }, ""), env)).status, 401);
  assert.equal((await handleLookup(post("{not json"), env)).status, 400);
  assert.equal((await handleLookup(post({ name: "" }), env)).status, 400);
  assert.equal((await handleLookup(new Request("https://x/api/lookup"), env)).status, 405);
});

test("handleLookup returns the checked result", async () => {
  const client = fakeClient([{ stop_reason: "end_turn", content: [searched, answer(good)] }]);
  const res = await handleLookup(post({ name: "farro" }), env, () => client);
  assert.equal(res.status, 200);
  const body = await res.json();
  assert.equal(body.gi, 45);
  assert.equal(body.portions.length, 2);
});

test("handleLookup maps API errors to 502", async () => {
  const client = { beta: { messages: { create: async () => { throw new Error("boom"); } } } };
  const original = console.error;
  console.error = () => {};
  try {
    const res = await handleLookup(post({ name: "farro" }), env, () => client);
    assert.equal(res.status, 502);
  } finally {
    console.error = original;
  }
});
