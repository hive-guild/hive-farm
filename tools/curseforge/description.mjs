// The description of HIVE Farm's CurseForge page from docs/curseforge/description-draft.md (HTML, descriptionType 1),
// through the author site's own API in the logged-in Chromium profile of gallery.mjs (~/.config/hive/curseforge-browser,
// DevTools on 127.0.0.1:9333). Nothing of the login is read here; the page's own session does the request.
// Run from the project root:
//
//   node tools/curseforge/description.mjs           set the description, then read it back and compare
//   node tools/curseforge/description.mjs --force   push even when visible text matches (e.g. style/markup changes)
//   node tools/curseforge/description.mjs --check   only compare the live description with the draft
//
// The author site's API (as the 22.11.2026 update used it): GET/PUT /_api/projects/description/<id>. The PUT body holds
// only the description and its type; descriptionType 1 is HTML.
import { chromium } from "../../../Website/node_modules/@playwright/test/index.mjs";
import { spawn } from "node:child_process";
import { readFileSync } from "node:fs";
import { homedir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
const PROJECT = 1863739;
const PORT = 9333;
const HOME = `https://authors.curseforge.com/#/projects/${PROJECT}/description`;
const draft = readFileSync(join(root, "docs", "curseforge", "description-draft.md"), "utf8");
if (draft.includes('\\"')) throw new Error("description-draft.md enthält Backslash-escapte Anführungszeichen (\\\") — CurseForge-Sanitizer zerstört dadurch style-Attribute!");
const sleep = (ms) => new Promise((done) => setTimeout(done, ms));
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

async function browser() {
  const up = () => fetch(`http://127.0.0.1:${PORT}/json/version`).then(() => true, () => false);
  if (!(await up())) {
    spawn("chromium", [`--user-data-dir=${join(homedir(), ".config", "hive", "curseforge-browser")}`, `--remote-debugging-port=${PORT}`,
      "--remote-debugging-address=127.0.0.1", "--no-first-run", "--no-default-browser-check", HOME], { detached: true, stdio: "ignore", env: { ...process.env, TMPDIR: "/tmp" } }).unref();
    for (let i = 0; i < 30 && !(await up()); i++) await sleep(1000);
  }
  return chromium.connectOverCDP(`http://127.0.0.1:${PORT}`);
}

const get = (page) => page.evaluate(async (id) => {
  const r = await fetch(`/_api/projects/description/${id}?_=${Date.now()}`, { credentials: "include", cache: "no-store" });
  return { status: r.status, body: r.status === 200 ? await r.json() : null };
}, PROJECT);

const b = await browser();
const context = b.contexts()[0];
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
if (process.argv.includes("--check") || (same && !process.argv.includes("--force"))) { await b.close(); process.exit(same ? 0 : 1); }

// The GET answers { Description, DescriptionType, id }; the PUT takes { description, descriptionType } (23.11.2026:
// the GET's own shape back was refused with HTTP 400).
const body = { description: draft, descriptionType: 1 };
const put = await page.evaluate(async ({ id, body }) => {
  const r = await fetch(`/_api/projects/description/${id}`, { method: "PUT", credentials: "include",
    headers: { "Content-Type": "application/json" }, body: JSON.stringify(body) });
  return r.status;
}, { id: PROJECT, body });
console.log(`PUT: HTTP ${put}`);
if (put < 200 || put >= 300) { await b.close(); process.exit(1); }
await sleep(3000);
const after = await get(page);
const ok = after.status === 200 && norm(after.body[field]) === norm(draft);
console.log(`zurückgelesen: HTTP ${after.status}, ${norm(after.body?.[field]).length} Zeichen, gleich: ${ok}`);
await b.close();
process.exit(ok ? 0 : 1);
