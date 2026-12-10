import Anthropic from "@anthropic-ai/sdk";
import { LookupError, cleanName, lookUp } from "./lookup.js";

const json = (body, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" },
  });

async function sha256(text) {
  return new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text)));
}

/** Constant-time comparison of the presented token with the configured one. */
async function tokenMatches(presented, expected) {
  const [a, b] = await Promise.all([sha256(presented), sha256(expected)]);
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a[i] ^ b[i];
  return diff === 0;
}

export async function handleLookup(request, env, makeClient = (key) => new Anthropic({ apiKey: key })) {
  if (request.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  if (!env.LOOKUP_TOKEN || !env.ANTHROPIC_API_KEY) return json({ error: "not_configured" }, 503);

  const auth = request.headers.get("authorization") ?? "";
  const presented = auth.startsWith("Bearer ") ? auth.slice(7) : "";
  if (!presented || !(await tokenMatches(presented, env.LOOKUP_TOKEN))) return json({ error: "unauthorized" }, 401);

  let body;
  try {
    body = await request.json();
  } catch {
    return json({ error: "bad_request" }, 400);
  }
  const name = cleanName(body?.name);
  if (!name) return json({ error: "bad_request" }, 400);

  try {
    return json(await lookUp(makeClient(env.ANTHROPIC_API_KEY), name));
  } catch (error) {
    if (error instanceof LookupError) return json({ error: error.code }, error.status);
    console.error("lookup failed", error?.status ?? "", error?.message ?? error);
    return json({ error: "lookup_failed" }, 502);
  }
}

export default {
  async fetch(request, env) {
    const { pathname } = new URL(request.url);
    if (pathname === "/api/lookup") return handleLookup(request, env);
    if (pathname.startsWith("/api/")) return json({ error: "not_found" }, 404);
    return env.ASSETS.fetch(request);
  },
};
