// --plan runs locally. --check reads the author page. Only --apply can publish.
import { execFileSync } from "node:child_process";
import { fileURLToPath, pathToFileURL } from "node:url";
import { connectBrowser, sleep } from "./_browser.mjs";
import { PROJECT, publicDescription, readDraft, readGallery, verifyGallery } from "./listing.mjs";

const HOME = `https://authors.curseforge.com/#/projects/${PROJECT}/description`;
// Use the same HTML parser as the offline preview. It understands entities,
// comments and quoted attributes, so alt or data-href cannot fake a target.
export function fingerprint(html) {
  const script = fileURLToPath(new URL("./sync_vorschau.py", import.meta.url));
  const parts = JSON.parse(execFileSync("python3", ["-I", script, "--fingerprint"], {
    input: String(html ?? ""), encoding: "utf8",
  }));
  for (const part of parts) {
    if (part[0] !== "a" && part[0] !== "img") continue;
    try { part[1] = new URL(part[1]).href; }
    catch { part[1] = null; }
  }
  return JSON.stringify(parts);
}

const get = (page) => page.evaluate(async (id) => {
  if (location.origin !== "https://authors.curseforge.com") throw Error("Unexpected author origin");
  const r = await fetch(`/_api/projects/description/${id}?_=${Date.now()}`, { credentials: "include", cache: "no-store" });
  return { status: r.status, body: r.status === 200 ? await r.json() : null };
}, PROJECT);

export async function syncDescription(page, draft, apply = false, force = false) {
  await page.goto(HOME, { waitUntil: "domcontentloaded" });
  let current = await get(page);
  for (let i = 0; i < 120 && [401, 403].includes(current.status); i++) {
    if (!i) console.log("Bitte im Autorenfenster bei CurseForge anmelden.");
    await sleep(5000);
    current = await get(page);
  }
  if (current.status !== 200) throw Error("Beschreibung nicht lesbar.");
  const field = Object.keys(current.body).find(k => k.toLowerCase() === "description");
  if (typeof current.body[field] !== "string") throw Error("Unbekanntes Beschreibungsformat.");
  const verified = await verifyGallery(draft.entries, await readGallery(page, draft.entries));
  const html = publicDescription(draft.body, verified, draft.banner);
  const expected = fingerprint(html);
  let same = fingerprint(current.body[field]) === expected;
  for (let i = 0; !apply && !same && i < 3; i++) {
    await sleep(1500);
    const snapshot = await get(page);
    if (snapshot.status !== 200 || typeof snapshot.body[field] !== "string") throw Error("Beschreibung nicht lesbar.");
    same = fingerprint(snapshot.body[field]) === expected;
  }
  if (!apply || (same && !force)) {
    console.log(same ? "Beschreibung, Links und Bildadressen stimmen." : "Die Beschreibung weicht ab.");
    return same;
  }
  const fresh = await get(page);
  if (fresh.status !== 200 || fresh.body[field] !== current.body[field]) throw Error("Beschreibung wurde zwischenzeitlich geändert.");
  const ok = await page.evaluate(async ({ id, html }) => {
    if (location.origin !== "https://authors.curseforge.com") throw Error("Unexpected author origin");
    const r = await fetch("/_api/projects/description/" + id, { method: "PUT", credentials: "include",
      headers: { "Content-Type": "application/json" }, body: JSON.stringify({ description: html, descriptionType: 1 }) });
    return r.ok;
  }, { id: PROJECT, html });
  if (!ok) throw Error("Beschreibung nicht bestätigt. Bitte im Autorenportal prüfen.");
  for (let i = 0; i < 5; i++) {
    if (i) await sleep(3000);
    const after = await get(page);
    if (after.status === 200 && fingerprint(after.body[field]) === expected) return true;
  }
  throw Error("Die neue Beschreibung ist noch nicht bestätigt.");
}

export function mode(args) {
  if (!args.length || (args.length === 1 && args[0] === "--plan")) return "plan";
  if (args.length === 1 && args[0] === "--check") return "check";
  if (args[0] === "--apply" && (args.length === 1 || (args.length === 2 && args[1] === "--force"))) return "apply";
  throw Error("Bitte --plan, --check oder --apply [--force] verwenden.");
}

async function main(args) {
  const action = mode(args);
  const draft = readDraft();
  if (action === "plan") {
    console.log("Lokaler Entwurf. Die Bildadressen werden erst aus geprüften Galerieanhängen eingesetzt.");
    return;
  }
  const browser = await connectBrowser(HOME);
  let page;
  try {
    page = await browser.contexts()[0].newPage();
    if (!await syncDescription(page, draft, action === "apply", args.includes("--force"))) process.exitCode = 1;
  } finally {
    await page?.close();
    await browser.close();
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) await main(process.argv.slice(2));
