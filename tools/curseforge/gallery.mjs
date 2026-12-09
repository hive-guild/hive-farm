// The gallery of HIVE Farm' CurseForge page from docs/curseforge/art and docs/curseforge/gallery.json, after the
// tool of HIVE Guild Tools (tools/curseforge/gallery.mjs there), which this is a copy of with the project's own values.
// CurseForge's API cannot reach the project page, so this drives the author site in a Chromium window of its own
// (profile ~/.config/hive/curseforge-browser, DevTools on 127.0.0.1:9333), where whoever runs it logs in once; the
// login stays in the profile. Run from the project root:
//
//   node tools/curseforge/gallery.mjs           replace the gallery: upload every picture of gallery.json, set its
//                                               title, description (or the title) and star, then delete what was there
//   node tools/curseforge/gallery.mjs --check   compare the public gallery with gallery.json
//   node tools/curseforge/gallery.mjs --no-wait leave once titles are set: the project has no public page yet
//   node tools/curseforge/gallery.mjs --resume  after a run that stopped once the pictures were up: the newest picture of
//                                               each file name is the new one, everything else goes
//   node tools/curseforge/gallery.mjs --clear-first  a full gallery (20): delete what is there first, then upload; the
//                                               public gallery is empty for the minutes in between (23.11.2026)
//   node tools/curseforge/gallery.mjs --only <file>  replace only one image of gallery.json in place (keeps all other
//                                               attachments and hero image URLs intact; puts the new picture back to its
//                                               place in gallery.json; waits until the new image is live)
//   node tools/curseforge/gallery.mjs --place <file>  only move that picture to its place in gallery.json (nothing uploaded)
//
// Clicks go through the page, not the mouse: a hand on the mouse in that window does not get in the way. The author
// site reads from copies that lag behind for some minutes (26.10.2026: a deleted picture showed up again, a title
// went back); the public gallery is the measure, and the run ends once it shows the new pictures (the page is cached
// for some minutes: asked once a minute, up to 20 times).
// A gallery holds at most 20 pictures (21.11.2026: "Add media" is gone at 20, and of 24 in one upload the first 20
// came up): gallery.json stays at 20, and a full replacement uses --clear-first so the new pictures have room.
// Playwright comes from the website's checkout, nothing is installed here.
import { chromium } from "../../../Website/node_modules/@playwright/test/index.mjs";
import { spawn } from "node:child_process";
import { readFileSync } from "node:fs";
import { homedir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
const PROJECT = 1863739;
const PORT = 9333;
const MEDIA = `https://authors.curseforge.com/#/projects/${PROJECT}/media`;
const PUBLIC = "https://www.curseforge.com/wow/addons/hive-farm/gallery";
const gallery = JSON.parse(readFileSync(join(root, "docs", "curseforge", "gallery.json"), "utf8"));
const tooLong = gallery.filter((entry) => entry.title.length > 128);
if (tooLong.length) throw new Error(`Titel über 128 Zeichen: ${tooLong.map((entry) => entry.file).join(", ")}`);
// A picture's text over 255 characters is refused (23.11.2026: 296 answered HTTP 500, 255 passed).
const longText = gallery.filter((entry) => (entry.description ?? "").length > 255);
if (longText.length) throw new Error(`Bildtext über 255 Zeichen: ${longText.map((entry) => entry.file).join(", ")}`);
if (gallery.length > 20) throw new Error(`${gallery.length} Bilder in gallery.json, CurseForge nimmt höchstens 20`);
const sleep = (ms) => new Promise((done) => setTimeout(done, ms));

async function browser() {
  const up = () => fetch(`http://127.0.0.1:${PORT}/json/version`).then(() => true, () => false);
  if (!(await up())) {
    spawn("chromium", [`--user-data-dir=${join(homedir(), ".config", "hive", "curseforge-browser")}`, `--remote-debugging-port=${PORT}`,
      "--remote-debugging-address=127.0.0.1", "--no-first-run", "--no-default-browser-check", MEDIA], { detached: true, stdio: "ignore", env: { ...process.env, TMPDIR: "/tmp" } }).unref();
    for (let i = 0; i < 30 && !(await up()); i++) await sleep(1000);
  }
  return chromium.connectOverCDP(`http://127.0.0.1:${PORT}`);
}

// The media page, once whoever runs this is logged in: the author site's API answers (not the "Add media" button,
// which a full gallery hides).
async function mediaPage(context) {
  const page = context.pages().find((p) => p.url().includes("authors.curseforge.com")) ?? await context.newPage();
  await page.setViewportSize({ width: 1280, height: 900 }).catch(() => {});
  await page.goto(MEDIA, { waitUntil: "domcontentloaded" });
  const loggedIn = () => page.evaluate(async (id) => (await fetch(`/_api/image-attachments/${id}?filter=%7B%7D&range=%5B0%2C0%5D`,
    { credentials: "include", cache: "no-store" })).status === 200, PROJECT).catch(() => false);
  if (!(await loggedIn())) {
    console.log("Bitte im Chromium-Fenster bei CurseForge einloggen (und das Cloudflare-Häkchen setzen), ich warte …");
    await page.bringToFront();
    for (let i = 0; i < 120 && !(await loggedIn()); i++) {
      await sleep(5000);
      if (i % 6 === 5 && !page.url().startsWith("https://authors.curseforge.com")) await page.goto(MEDIA, { waitUntil: "domcontentloaded" }).catch(() => {});
    }
    if (!(await loggedIn())) throw new Error("nicht eingeloggt");
  }
  await page.goto(MEDIA, { waitUntil: "domcontentloaded" });
  await page.getByRole("button", { name: /Add media/i }).or(page.getByText("Reorder gallery")).first().waitFor({ timeout: 15000 }).catch(() => {});
  return page;
}

// The gallery as the author site's own API has it (one of its copies).
const attachments = (page) => page.evaluate(async (id) => {
  const response = await fetch(`/_api/image-attachments/${id}?filter=%7B%7D&range=%5B0%2C99%5D&sort=%5B%22id%22%2C%22DESC%22%5D&_=${Date.now()}`,
    { credentials: "include", cache: "no-store" });
  return response.json();
}, PROJECT);

// forgecdn's path of an attachment: 2109169 -> attachments/2109/169/.
const path = (id) => `${Math.floor(id / 1000)}/${id % 1000}`;

// The card's edit or delete button appears on hover: the page is told of a hover, then the button is clicked.
async function cardButton(page, id, which) {
  await page.reload({ waitUntil: "domcontentloaded" });
  await page.getByText("Reorder gallery").waitFor({ timeout: 10000 }).catch(() => {});
  await sleep(3000);
  return page.evaluate(async ([p, kind]) => {
    const img = [...document.querySelectorAll("img")].find((e) => e.src.includes(`/attachments/${p}/`));
    if (!img) return "missing";
    for (const el of [img, img.parentElement, img.parentElement?.parentElement]) el?.dispatchEvent(new MouseEvent("mouseover", { bubbles: true }));
    await new Promise((done) => setTimeout(done, 400));
    let card = img.parentElement, button = null;
    for (let i = 0; i < 4 && card && !button; i++, card = card.parentElement) button = card.querySelector(`button.${kind}-button`);
    if (!button) return "no button";
    button.click();
    return "ok";
  }, [path(id), which]);
}

const clickText = (page, scope, text) => page.evaluate(([s, t]) => {
  const button = [...document.querySelectorAll(`${s} button, button`)].find((b) => b.innerText.trim() === t && !b.disabled);
  if (button) button.click();
  return !!button;
}, [scope, text]);

// Title (at most 128 characters, the edit dialog refuses more), description (shown as the picture's text on the public
// gallery; the title when there is none) and star, through the author site's own API, as its edit dialog sends them
// (21.11.2026: the dialog's star read as lit on every picture, and with a title over 128 the run cancelled unnoticed).
// The order is the order of upload: the API takes no displayIndex.
async function describe(page, id, { title, description, featured }) {
  let item = null;
  for (let i = 0; i < 6 && !item; i++) {
    item = (await attachments(page)).find((a) => a.id === id);
    if (!item) await sleep(2000);
  }
  if (!item) return false;
  const body = { ...item, title, description: description ?? title, isFeatured: !!featured };
  for (let i = 0; i < 3; i++) {
    const ok = await page.evaluate(async ([project, data]) => {
      const response = await fetch(`/_api/image-attachments/${project}`, { method: "PUT", credentials: "include",
        headers: { "content-type": "application/json" }, body: JSON.stringify(data) });
      return response.ok;
    }, [PROJECT, body]);
    if (ok) return true;
    await sleep(2000);
  }
  return false;
}

// The card's delete button by a real hover on the visible picture (23.11.2026: each picture stands twice in the page,
// once hidden; the synthetic hover of cardButton hit the hidden one for the starred and the first cards).
async function removeByHover(page, id) {
  await page.reload({ waitUntil: "domcontentloaded" });
  await page.getByText("Reorder gallery").waitFor().catch(() => {});
  await sleep(3000);
  const img = page.locator(`img[src*="/attachments/${path(id)}/"]:visible`).first();
  if (!(await img.count())) return "missing";
  await img.scrollIntoViewIfNeeded();
  await img.hover();
  await sleep(800);
  const button = page.locator("button.delete-button:visible").first();
  if (!(await button.count())) return "no button";
  await button.click();
  return "ok";
}

async function remove(page, id) {
  for (let attempt = 1; attempt <= 3; attempt++) {
    const result = attempt === 1 ? await cardButton(page, id, "delete") : await removeByHover(page, id);
    if (result === "missing") return true;
    if (result !== "ok") continue;
    await page.getByText("Are you sure you want to delete this media?").waitFor({ timeout: 10000 }).catch(() => {});
    if (await clickText(page, "[role=dialog]", "OK")) { await sleep(3000); return true; }
  }
  return false;
}

// A picture to its place in gallery.json (0-based), in the author site's "Reorder Media": the cards sort by keyboard
// (space picks one up, the arrows move it through the grid of three, space drops it). The view's own order is read
// before "Done" is pressed; anything else is cancelled and nothing saved. A picture just uploaded shows up there only
// after a while (08.12.2026: 19 cards a minute after the upload), so the view is asked again for some minutes.
// Returns "ok", "there" (it stood there already) or why not.
async function moveTo(page, id, index) {
  const frag = `/attachments/${path(id)}/`;
  const order = () => page.evaluate(() => [...document.querySelectorAll('[aria-roledescription="draggable"]')].map((e) => e.querySelector("img")?.src ?? ""));
  for (let attempt = 0; attempt < 10; attempt++) {
    await page.goto(MEDIA, { waitUntil: "domcontentloaded" });
    await page.reload({ waitUntil: "domcontentloaded" });
    if (!(await page.getByText("Reorder gallery").waitFor({ timeout: 20000 }).then(() => true, () => false))) return "no reorder button";
    await sleep(3000);
    await page.getByText("Reorder gallery").first().click();
    if (!(await page.getByText("Reorder Media").waitFor({ timeout: 10000 }).then(() => true, () => false))) return "no reorder view";
    await sleep(1500);
    let at = (await order()).findIndex((src) => src.includes(frag));
    if (at < 0) {
      await page.getByRole("button", { name: "Cancel" }).click().catch(() => {});
      await sleep(45000);
      continue;
    }
    if (at === index) {
      await page.getByRole("button", { name: "Cancel" }).click().catch(() => {});
      return "there";
    }
    const card = page.locator('[aria-roledescription="draggable"]').nth(at);
    await card.scrollIntoViewIfNeeded();
    await card.focus();
    await sleep(300);
    await page.keyboard.press("Space");
    await sleep(500);
    const columns = 3;
    const up = Math.floor(at / columns) - Math.floor(index / columns);
    const side = (at % columns) - (index % columns);
    for (let i = 0; i < Math.abs(up); i++) { await page.keyboard.press(up > 0 ? "ArrowUp" : "ArrowDown"); await sleep(350); }
    for (let i = 0; i < Math.abs(side); i++) { await page.keyboard.press(side > 0 ? "ArrowLeft" : "ArrowRight"); await sleep(350); }
    await page.keyboard.press("Space");
    await sleep(1200);
    at = (await order()).findIndex((src) => src.includes(frag));
    if (at !== index) {
      await page.getByRole("button", { name: "Cancel" }).click().catch(() => {});
      return `stood at ${at + 1} after the move, cancelled`;
    }
    await page.getByRole("button", { name: "Done" }).click();
    await sleep(4000);
    return "ok";
  }
  return "the picture never showed in the reorder view";
}

// The public gallery against gallery.json: the titles in its order and, after an upload, the new pictures (`ids`). The
// titles alone stay the same from one update to the next (27.10.2026: the cached old pictures passed for the new ones).
async function check(context, ids) {
  const page = await context.newPage();
  await page.goto(PUBLIC, { waitUntil: "domcontentloaded" });
  await sleep(8000);
  const shown = await page.$$eval("img", (els) => els.filter((e) => /attachments/.test(e.src)).map((e) => ({ title: e.alt.replace(/^Thumbnail /, ""), src: e.src })));
  await page.close();
  const want = gallery.map((entry) => entry.description ?? entry.title);
  const titles = shown.length === want.length && shown.every((picture, i) => picture.title === want[i]);
  const pictures = !ids || (shown.length === ids.length && shown.every((picture, i) => picture.src.includes(`/attachments/${path(ids[i])}/`)));
  if (titles && pictures) console.log(`Öffentliche Galerie stimmt: ${shown.length} Bilder in der Reihenfolge von gallery.json${ids ? ", die neuen" : ""}`);
  else if (titles) console.log("Öffentliche Galerie zeigt noch die alten Bilder");
  else console.log(`Öffentliche Galerie weicht ab (gleich nach einer Änderung kann das die Verzögerung sein):\n  ist:  ${shown.map((picture) => picture.title).join(" | ")}\n  soll: ${want.join(" | ")}`);
  return titles && pictures;
}

const connection = await browser();
const context = connection.contexts()[0];
if (process.argv.includes("--check")) process.exit((await check(context)) ? 0 : 1);

if (process.argv.includes("--sync-meta")) {
  const page = await mediaPage(context);
  const seen = new Map();
  for (let i = 0; i < 5; i++) {
    for (const a of await attachments(page)) seen.set(a.id, a);
    await sleep(1000);
  }
  const bySlug = new Map();
  for (const a of seen.values()) {
    const slug = (a.url || "").split("/").pop();
    const prev = bySlug.get(slug);
    if (!prev || a.id > prev.id) bySlug.set(slug, a);
  }
  const filterIdx = process.argv.indexOf("--sync-meta");
  const target = process.argv[filterIdx + 1] && !process.argv[filterIdx + 1].startsWith("-") ? process.argv[filterIdx + 1] : null;
  for (const entry of gallery) {
    if (target && entry.file !== target) continue;
    const slug = entry.file.replace(/\./g, "-") + ".png";
    const hit = bySlug.get(slug);
    if (!hit) { console.log("FEHLT", entry.file); continue; }
    const ok = await describe(page, hit.id, entry);
    console.log(ok ? "Titel" : "NICHT gesetzt", entry.file, "→", entry.title, entry.featured ? "★" : "", `(${path(hit.id)})`);
  }
  process.exit(0);
}

const placeIdx = process.argv.indexOf("--place");
if (placeIdx !== -1) {
  const entry = gallery.find((e) => e.file === process.argv[placeIdx + 1]);
  if (!entry) throw new Error(`nicht in gallery.json: ${process.argv[placeIdx + 1]}`);
  const page = await mediaPage(context);
  const slug = entry.file.replace(/\./g, "-") + ".png";
  const seen = new Map();
  for (let i = 0; i < 4; i++) for (const a of await attachments(page)) seen.set(a.id, a);
  // The newest attachment of that file name is the picture that stands.
  const id = [...seen.values()].filter((a) => (a.url || "").split("/").pop() === slug).map((a) => a.id).sort((a, b) => b - a)[0];
  if (!id) throw new Error(`kein Bild ${entry.file} in der Galerie`);
  const place = gallery.indexOf(entry);
  const moved = await moveTo(page, id, place);
  console.log(moved === "ok" ? `${entry.file} (${path(id)}) an Platz ${place + 1} gesetzt` : moved === "there"
    ? `${entry.file} (${path(id)}) steht schon an Platz ${place + 1}` : `NICHT an Platz ${place + 1}: ${moved}`);
  process.exit(moved === "ok" || moved === "there" ? 0 : 1);
}

const onlyIdx = process.argv.indexOf("--only");
if (onlyIdx !== -1) {
  const onlyFile = process.argv[onlyIdx + 1];
  const entry = gallery.find((e) => e.file === onlyFile);
  if (!entry) throw new Error(`nicht in gallery.json: ${onlyFile}`);
  const page = await mediaPage(context);
  const existing = [];
  const seen = new Map();
  for (let i = 0; i < 4; i++) for (const a of await attachments(page)) seen.set(a.id, a);
  const slug = entry.file.replace(/\./g, "-") + ".png";
  for (const a of seen.values()) {
    const filePart = (a.url || "").split("/").pop();
    if (filePart === slug || a.title === entry.title) existing.push(a.id);
  }
  console.log(`${seen.size} Bilder vorher, ersetze nur ${entry.file} (${existing.length} Treffer: ${existing.join(", ")})`);
  for (const id of existing) console.log((await remove(page, id)) ? "entfernt" : "NICHT entfernt", id);
  const beforeIds = new Set(seen.keys());
  for (let i = 0; i < 8; i++) {
    await page.goto(MEDIA, { waitUntil: "domcontentloaded" });
    const addBtn = page.getByRole("button", { name: /Add media/i });
    if (await addBtn.waitFor({ timeout: 8000 }).then(() => true, () => false)) break;
    await sleep(4000);
  }
  await page.getByRole("button", { name: /Add media/i }).click();
  const [chooser] = await Promise.all([page.waitForEvent("filechooser"), page.getByText("Upload or Drag Image").click()]);
  await chooser.setFiles([join(root, "docs", "curseforge", "art", entry.file)]);
  await page.getByText(/uploaded successfully/i).waitFor({ timeout: 120000 }).catch(() => {});
  let newId = null;
  for (let i = 0; i < 60 && !newId; i++) {
    const fresh = (await attachments(page)).filter((a) => !beforeIds.has(a.id));
    newId = fresh.find((a) => a.title === entry.file || (a.url || "").split("/").pop() === slug)?.id ?? null;
    if (!newId) await sleep(3000);
  }
  if (!newId) throw new Error(`neues Bild ${entry.file} taucht nicht auf`);
  console.log((await describe(page, newId, entry)) ? "Titel" : "NICHT gesetzt", entry.file, "→", entry.title, `(${path(newId)})`);
  // A new upload stands last: back to its place in gallery.json (08.12.2026: the setup tour's picture went from 4 to 20).
  const place = gallery.indexOf(entry);
  const moved = await moveTo(page, newId, place);
  console.log(moved === "ok" || moved === "there" ? `Platz ${place + 1} von ${gallery.length}` : `NICHT an Platz ${place + 1}: ${moved}`);
  if (process.argv.includes("--no-wait")) process.exit(0);
  console.log(`Warte, bis die öffentliche Galerie ${path(newId)} zeigt …`);
  for (let i = 0; i < 20; i++) {
    await sleep(60000);
    const p = await context.newPage();
    await p.goto(PUBLIC, { waitUntil: "domcontentloaded" });
    await sleep(8000);
    const hit = await p.$$eval("img", (els, frag) => els.some((e) => e.src.includes(frag)), `/attachments/${path(newId)}/`);
    await p.close();
    if (hit) { console.log(`Öffentliche Galerie zeigt das neue Bild (${path(newId)})`); process.exit(0); }
    console.log("Öffentliche Galerie zeigt noch die alte Version …");
  }
  process.exit(1);
}

const page = await mediaPage(context);
// What is there now, over a few reads (the copies differ): all of it goes once the new pictures stand.
const before = new Set();
for (let i = 0; i < 4; i++) for (const a of await attachments(page)) before.add(a.id);
console.log(`${before.size} Bilder vorher`);

let ids = null;
if (process.argv.includes("--clear-first") && !process.argv.includes("--resume")) {
  for (const id of before) console.log((await remove(page, id)) ? "vorab gelöscht" : "NICHT gelöscht", id);
  before.clear();
  for (let i = 0; i < 4; i++) for (const a of await attachments(page)) before.add(a.id);
  if (before.size) throw new Error(`${before.size} Bilder noch da; Upload abgebrochen`);
  await page.goto(MEDIA, { waitUntil: "domcontentloaded" });
  await page.getByRole("button", { name: /Add media/i }).waitFor({ timeout: 15000 }).catch(() => {});
}
if (process.argv.includes("--resume")) {
  // The pictures are up already: the newest of each file name is the new one, all the others go.
  const all = [...before];
  const titles = new Map();
  // By the stored file's name (forgecdn turns x.png into x-png.png), which a title set since does not change.
  for (let i = 0; i < 4; i++) for (const a of await attachments(page)) titles.set(a.id, a.url.split("/").pop());
  const found = gallery.map((entry) => all.filter((id) => titles.get(id) === entry.file.replace(/\./g, "-") + ".png").sort((a, b) => b - a)[0]);
  if (!found.every(Boolean)) throw new Error("nicht jedes Bild von gallery.json ist schon da; nichts gelöscht");
  ids = found;
  for (const id of ids) before.delete(id);
} else {
  await page.getByRole("button", { name: /Add media/i }).click();
  const [chooser] = await Promise.all([page.waitForEvent("filechooser"), page.getByText("Upload or Drag Image").click()]);
  await chooser.setFiles(gallery.map((entry) => join(root, "docs", "curseforge", "art", entry.file)));
  // The toast may come and go unseen (27.10.2026, 0.4.5: all fifteen were up, the run stopped at the toast): the list of
  // the author site's API below is what counts.
  if (await page.getByText(/uploaded successfully/i).waitFor({ timeout: 180000 }).then(() => true, () => false)) {
    console.log(`${gallery.length} Bilder hochgeladen`);
  } else {
    console.log("keine Erfolgsmeldung gesehen: die neuen Bilder werden in der Liste gesucht");
  }
  // The new ones by their file name, as soon as one read has them all.
  for (let i = 0; i < 120 && !ids; i++) {
    const fresh = (await attachments(page)).filter((a) => !before.has(a.id));
    const found = gallery.map((entry) => fresh.find((a) => a.title === entry.file)?.id);
    if (found.every(Boolean)) ids = found;
    else await sleep(3000);
  }
}
if (!ids) throw new Error("die neuen Bilder tauchen nicht auf; nichts gelöscht");

for (const [i, entry] of gallery.entries()) console.log((await describe(page, ids[i], entry)) ? "Titel" : "NICHT gesetzt", entry.file, "→", entry.title, entry.featured ? "★" : "");
for (const id of before) console.log((await remove(page, id)) ? "gelöscht" : "NICHT gelöscht", id);

// A project that is still under review has no public page to wait for.
if (process.argv.includes("--no-wait")) process.exit(0);
console.log("Warte, bis die öffentliche Seite die neuen Bilder zeigt …");
for (let i = 0; i < 20; i++) {
  await sleep(60000);
  if (await check(context, ids)) process.exit(0);
}
process.exit(1);
