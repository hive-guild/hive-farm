// The description of HIVE Farm's CurseForge page from docs/curseforge/description-draft.md (HTML, descriptionType 1),
// through the author site's own API in the logged-in Chromium profile (~/.config/hive/curseforge-browser by default,
// DevTools on 127.0.0.1:9333; see _browser.mjs for env overrides). Nothing of the login is read here; the page's own
// session does the request. Run from the project root:
//
//   node tools/curseforge/description.mjs           set the description, then read it back and compare
//   node tools/curseforge/description.mjs --force   push even when visible text matches (e.g. style/markup changes)
//   node tools/curseforge/description.mjs --check   only compare the live description with the draft
//
// The author site's API (as the 22.11.2026 update used it): GET/PUT /_api/projects/description/<id>. The PUT body holds
// only the description and its type; descriptionType 1 is HTML.
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { connectBrowser, readProjectId, ROOT, sleep } from "./_browser.mjs";

const PROJECT = readProjectId();
const HOME = `https://authors.curseforge.com/#/projects/${PROJECT}/description`;
const draft = readFileSync(join(ROOT, "docs", "curseforge", "description-draft.md"), "utf8");
if (draft.includes('\\"')) throw new Error("description-draft.md enthält Backslash-escapte Anführungszeichen (\\\") — CurseForge-Sanitizer zerstört dadurch style-Attribute!");
// The local gallery uses relative paths until the approved art has a public attachment URL.
if (!process.argv.includes("--check") && /<img\b[^>]*\bsrc\s*=\s*["'](?:\.\/)?art\//i.test(draft)) {
  throw new Error("Lokales Vorschaubild im Entwurf. Vor dem Veröffentlichen die öffentliche Galerie-URL einsetzen.");
}
// CurseForge's sanitizer rewrites the markup (attributes, self-closing tags), never the content: the comparison is the
// visible text plus the number of pictures, and no escaped tag (23.11.2026: 31982 stored for 32215 sent, text equal).
const norm = (s) => {
  const html = String(s ?? "");
  // Characters written as entities or as themselves are the same text (27.11.2026: the draft writes them as characters to
  // stay under the author site's size limit, HTTP 413 at 99613 bytes).
  const ENT = { nbsp: "\u00a0", ndash: "\u2013", mdash: "\u2014", hellip: "\u2026", rarr: "\u2192", times: "\u00d7", middot: "\u00b7" };
  const text = html.replace(/<[^>]+>/g, " ").replace(/&(nbsp|ndash|mdash|hellip|rarr|times|middot);/g, (_, e) => ENT[e])
    .replace(/\s+/g, " ").trim();
  // The gallery's attachment paths too: a fresh gallery gives the hero pictures new URLs with the same text (27.11.2026).
  const media = (html.match(/attachments\/\d+\/\d+\//g) || []).join(",");
  return `${text}|img=${(html.match(/<img/g) || []).length}|escaped=${(html.match(/&lt;/g) || []).length}|media=${media}`;
};

const get = (page) => page.evaluate(async (id) => {
  const r = await fetch(`/_api/projects/description/${id}?_=${Date.now()}`, { credentials: "include", cache: "no-store" });
  return { status: r.status, body: r.status === 200 ? await r.json() : null };
}, PROJECT);

async function run(context) {
  const page = context.pages().find((p) => p.url().includes("authors.curseforge.com")) ?? await context.newPage();
  await page.goto(HOME, { waitUntil: "domcontentloaded" });
  let current = await get(page);
  for (let i = 0; i < 120 && current.status !== 200; i++) {
    if (i === 0) { console.log("Bitte im Chromium-Fenster bei CurseForge einloggen, ich warte …"); await page.bringToFront(); }
    await sleep(5000);
    current = await get(page);
  }
  if (current.status !== 200) throw new Error(`Beschreibung nicht lesbar (HTTP ${current.status})`);
  const field = "description" in current.body ? "description" : Object.keys(current.body).find((k) => /description/i.test(k) && typeof current.body[k] === "string");
  if (!field) throw new Error(`Feld der Beschreibung unbekannt: ${Object.keys(current.body).join(", ")}`);
  const same = norm(current.body[field]) === norm(draft);
  console.log(`live: ${norm(current.body[field]).length} Zeichen, Entwurf: ${norm(draft).length}, gleich: ${same}`);
  if (process.argv.includes("--check") || (same && !process.argv.includes("--force"))) return same ? 0 : 1;

  // The GET answers { Description, DescriptionType, id }; the PUT takes { description, descriptionType } (23.11.2026:
  // the GET's own shape back was refused with HTTP 400).
  const body = { description: draft, descriptionType: 1 };
  const put = await page.evaluate(async ({ id, body }) => {
    const r = await fetch(`/_api/projects/description/${id}`, { method: "PUT", credentials: "include",
      headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) });
    return r.status;
  }, { id: PROJECT, body });
  console.log(`PUT: HTTP ${put}`);
  if (put < 200 || put >= 300) return 1;
  await sleep(3000);
  const after = await get(page);
  const ok = after.status === 200 && norm(after.body[field]) === norm(draft);
  console.log(`zurückgelesen: HTTP ${after.status}, ${norm(after.body?.[field]).length} Zeichen, gleich: ${ok}`);
  return ok ? 0 : 1;
}

const b = await connectBrowser(HOME);
try {
  process.exitCode = await run(b.contexts()[0]);
} finally {
  await b.close();
}
