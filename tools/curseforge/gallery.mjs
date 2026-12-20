// No arguments or --plan: offline. --check: read the author gallery.
// --apply: add missing files, update their labels and put them first, keeping all older attachments.
// --apply --with-description: then bind the verified CDN address in the project description.
import { mkdirSync, writeFileSync, existsSync, unlinkSync } from "node:fs";
import { join } from "node:path";
import { pathToFileURL } from "node:url";
import { connectBrowser, ROOT, sleep } from "./_browser.mjs";
import { PROJECT, attachments, fileInput, matchGallery, path, readDraft, verifyGallery } from "./listing.mjs";
import { syncDescription } from "./description.mjs";

const MEDIA = `https://authors.curseforge.com/#/projects/${PROJECT}/media`;
const OUT = join(ROOT, "dist", "curseforge", String(PROJECT));

async function mediaPage(context) {
  const page = await context.newPage();
  await page.setViewportSize({ width: 1280, height: 900 }).catch(() => {});
  await page.goto(MEDIA, { waitUntil: "domcontentloaded" });
  const loggedIn = () => page.evaluate(async (id) => (await fetch(`/_api/image-attachments/${id}?filter=%7B%7D&range=%5B0%2C0%5D`,
    { credentials: "include", cache: "no-store" })).status === 200, PROJECT).catch(() => false);
  if (!(await loggedIn())) {
    console.log("Bitte im Autorenfenster bei CurseForge anmelden.");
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

// Title (at most 128 characters, the edit dialog refuses more), description (shown as the picture's text on the public
// gallery; the title when there is none) and star, through the author site's own API, as its edit dialog sends them
// (21.11.2026: the dialog's star read as lit on every picture, and with a title over 128 the run cancelled unnoticed).
// A change to an older cover must preserve its title and description.
async function describe(page, { id, url, title, description, featured }) {
  let item = null;
  for (let i = 0; i < 6 && !item; i++) {
    item = (await attachments(page)).find((a) => a.id === id);
    if (!item) await sleep(2000);
  }
  if (!item || item.url !== url) return false;
  const body = { ...item, isFeatured: !!featured };
  if (title !== undefined) Object.assign(body, { title, description: description ?? title });
  for (let i = 0; i < 3; i++) {
    const ok = await page.evaluate(async ([project, data]) => {
      if (location.origin !== "https://authors.curseforge.com") throw Error("Unexpected author origin");
      const response = await fetch(`/_api/image-attachments/${project}`, { method: "PUT", credentials: "include",
        headers: { "content-type": "application/json" }, body: JSON.stringify(data) });
      return response.ok;
    }, [PROJECT, body]);
    if (ok) return true;
    await sleep(2000);
  }
  return false;
}

const order = page => page.evaluate(() => [...document.querySelectorAll('[aria-roledescription="draggable"]')]
  .map(e => {
    const img = e.querySelector("img");
    return img?.getAttribute("src")?.trim() ? img.src : "";
  }));

async function cancelOrder(page) {
  try {
    await page.getByRole("button", { name: "Cancel" }).click({ timeout: 3000 });
    return true;
  } catch (error) {
    // The next open reloads the editor. A slow dismissal invalidates this
    // observation, never the entire check or an already submitted order.
    if (error.name === "TimeoutError" && page.url() === MEDIA) return false;
    throw error;
  }
}

// Only retry opening the editor, before any moves. An incomplete view may
// lack cards or image URLs. An unexpected or repeated URL isn't a slow load.
async function openOrder(page, current) {
  try {
    if (page.url() === MEDIA) await page.reload({ waitUntil: "domcontentloaded" });
    else await page.goto(MEDIA, { waitUntil: "domcontentloaded" });
    await page.getByText("Reorder gallery").first().click({ timeout: 20000 });
    await page.getByText("Reorder Media").first().waitFor({ timeout: 10000 });
    await page.locator('[aria-roledescription="draggable"] img').first().waitFor({ timeout: 10000 });
    await sleep(1500);
    for (let n = 0; n < 3; n++) {
      if (n) await sleep(500);
      const cards = await order(page);
      if (completeCards(cards, current)) return cards;
    }
  } catch (error) {
    await cancelOrder(page).catch(() => {});
    if (error.name !== "TimeoutError" || page.url() !== MEDIA) throw error;
    return null;
  }
  await cancelOrder(page);
  return null;
}

function completeCards(cards, current) {
  const sources = new Set(current.map(a => a.url));
  if (sources.size !== current.length || cards.length > current.length ||
      cards.some(src => src && !sources.delete(src))) throw Error("Galerie unvollständig oder zwischenzeitlich geändert.");
  return sources.size === 0;
}

// The attachment API can return stale or duplicate display indices. Inspect the editor.
export function checkOrder(images, cards) {
  if (!images.every((image, i) => cards[i]?.includes(`/attachments/${path(image.id)}/`))) {
    throw Error("Die gespeicherte Galerie beginnt nicht mit den geplanten Bildern.");
  }
}

// The same editor can briefly return an older order on one replica.
// Require two consecutive reads of the intended order. Never resubmit to check.
export async function verifyOrder(page, images, current) {
  let matches = 0;
  for (let attempt = 0; attempt < 5; attempt++) {
    if (attempt) await sleep(2000);
    const cards = await openOrder(page, current);
    if (!cards || !await cancelOrder(page)) { matches = 0; continue; }
    matches = planMoves(images, cards, current).length ? 0 : matches + 1;
    if (matches === 2) return;
  }
  throw Error("Die gespeicherte Bildfolge ist noch nicht bestätigt. Bitte später mit --check prüfen.");
}

// Keep a single editor open. Reopening after each move can restore a stale
// snapshot and undo the previous move. Only save a complete, verified order.
export function planMoves(images, cards, current) {
  if (!completeCards(cards, current)) throw Error("Galerie unvollständig.");
  const sorted = cards.slice(), moves = [];
  for (const [index, image] of images.entries()) {
    const at = sorted.indexOf(image.url);
    if (at < index) throw Error("Galeriebild fehlt oder ist doppelt.");
    if (at === index) continue;
    sorted.splice(index, 0, sorted.splice(at, 1)[0]);
    moves.push({ at, index, expected: sorted.slice() });
  }
  checkOrder(images, sorted);
  return moves;
}

async function moveTo(page, { at, index, expected }) {
  // Space picks up or drops a card. The author page uses a grid of three.
  const card = page.locator('[aria-roledescription="draggable"]').nth(at);
  await card.scrollIntoViewIfNeeded();
  await card.focus();
  await sleep(300);
  await page.keyboard.press("Space");
  await sleep(500);
  const up = Math.floor(at / 3) - Math.floor(index / 3);
  const side = (at % 3) - (index % 3);
  for (let i = 0; i < up; i++) { await page.keyboard.press("ArrowUp"); await sleep(350); }
  for (let i = 0; i < Math.abs(side); i++) { await page.keyboard.press(side > 0 ? "ArrowLeft" : "ArrowRight"); await sleep(350); }
  await page.keyboard.press("Space");
  await sleep(1200);
  const cards = await order(page);
  if (cards.length !== expected.length || cards.some((src, i) => src !== expected[i])) {
    throw Error("Das Bild steht an der falschen Stelle. Reihenfolge nicht gespeichert.");
  }
}

export async function arrange(page, images, current) {
  let dismissTimedOut = false;
  for (let attempt = 0; attempt < 10; attempt++) {
    // Fresh uploads can take minutes to appear. A slow Cancel only needs a short retry.
    if (attempt) await sleep(dismissTimedOut || attempt <= 2 ? 2000 : 30000);
    const cards = await openOrder(page, current);
    dismissTimedOut = false;
    if (!cards) continue;
    try {
      const moves = planMoves(images, cards, current);
      if (!moves.length) {
        if (await cancelOrder(page)) return;
        dismissTimedOut = true;
        continue;
      }
      for (const move of moves) await moveTo(page, move);
      const fresh = await confirmAttachments(page, current);
      const final = moves.at(-1).expected;
      const shown = await order(page);
      if (page.url() !== MEDIA || shown.length !== final.length ||
          shown.some((src, i) => src !== final[i]) || planMoves(images, final, fresh).length) {
        throw Error("Die Galerie hat sich geändert.");
      }
      await page.getByRole("button", { name: "Done" }).click();
    } catch (error) {
      await cancelOrder(page).catch(() => {});
      throw error;
    }
    await sleep(4000);
    return;
  }
  throw Error(dismissTimedOut
    ? "Die Reihenfolge stimmt, aber der Galerie-Editor ließ sich nicht schließen. Bitte mit --check prüfen."
    : "Der Galerie-Editor konnte nicht vollständig geladen werden.");
}

// Author replicas can temporarily disagree on the last upload. Preserve the union
// so a stale replica cannot cause an extra upload or overfill the 20-image gallery.
export async function inventory(page) {
  const seen = new Map();
  for (let n = 0; n < 4; n++) {
    const snapshot = await attachments(page);
    const ids = new Set();
    for (const a of snapshot) {
      if (ids.has(a.id) || (seen.has(a.id) && seen.get(a.id).url !== a.url)) {
        throw Error("Widersprüchliche Bildadressen in der Galerie.");
      }
      ids.add(a.id);
      seen.set(a.id, a);
    }
    if (n !== 3) await sleep(1000);
  }
  return [...seen.values()];
}

async function ensureImages(page, entries) {
  const before = await inventory(page);
  const { missing } = matchGallery(entries, before);
  const pending = join(OUT, "upload-pending.json");
  mkdirSync(OUT, { recursive: true });
  if (missing.length) {
    if (existsSync(pending)) throw Error("Früherer Upload offen. Vor einem erneuten Upload Beleg und Galerie prüfen.");
    const input = missing.map(fileInput);
    await page.getByRole("button", { name: /Add media/i }).click();
    const [chooser] = await Promise.all([page.waitForEvent("filechooser"), page.getByText("Upload or Drag Image").click()]);
    if (new URL(page.url()).origin !== "https://authors.curseforge.com") throw Error("Unexpected author origin");
    writeFileSync(pending, JSON.stringify(missing.map(e => e.name)), { flag: "wx" });
    await chooser.setFiles(input);
  }
  for (let n = 0; n < 60; n++) {
    const current = await attachments(page);
    if (before.every(old => current.some(a => a.id === old.id && a.url === old.url)) &&
        !matchGallery(entries, current).missing.length) {
      const confirmed = await verifyGallery(entries, current);
      writeFileSync(join(OUT, "gallery.json"), JSON.stringify(confirmed, null, 2) + "\n");
      if (existsSync(pending)) unlinkSync(pending);
      return { images: confirmed, current };
    }
    await sleep(3000);
  }
  throw Error("Bilder noch nicht bestätigt. Bestehende Anhänge bleiben erhalten.");
}

const same = (attachment, entry) => attachment?.title === entry.title &&
  attachment.description === entry.description && Boolean(attachment.isFeatured) === entry.featured;

// CurseForge allows multiple stars. Only retire earlier covers from this tool;
// leave independently featured artwork alone and report it to the author.
export function labelChanges(images, current) {
  const changes = images.filter(e => !same(current.find(a => a.id === e.id), e));
  for (const item of current) {
    if (!item.isFeatured || images.some(e => e.id === item.id)) continue;
    const url = new URL(item.url);
    const prefix = "/attachments/" + path(item.id) + "/";
    if (!["https://media.forgecdn.net", "https://mediafilez.forgecdn.net"].includes(url.origin) ||
        !url.pathname.startsWith(prefix) || url.username || url.password || url.search || url.hash ||
        !/^gallery-farms-en-[0-9a-f]{16}(?:-png)?\.png$/.test(url.pathname.slice(prefix.length))) {
      throw Error("Ein anderes Bild ist ebenfalls als Titelbild markiert. Bitte im Autorenportal prüfen.");
    }
    changes.push({ id: item.id, url: item.url, featured: false });
  }
  return changes;
}

// A stale read may lack a card or still have the old caption. A new or
// replaced card is a concurrent edit and must never be sorted automatically.
export async function confirmAttachments(page, before, images = null) {
  const expected = new Map(before.map(a => [a.id, a.url]));
  for (let n = 0; n < 5; n++) {
    if (n) await sleep(1500);
    const after = await attachments(page);
    if (new Set(after.map(a => a.id)).size !== after.length ||
        after.some(a => !expected.has(a.id) || expected.get(a.id) !== a.url)) {
      throw Error("Die Galerie hat sich zwischenzeitlich geändert.");
    }
    if (after.length === expected.size && (!images || !labelChanges(images, after).length)) return after;
  }
  throw Error("Galerie unvollständig oder Bildtexte und Titelbild noch nicht bestätigt.");
}

async function sync(page, draft, args) {
  if (args.includes("--check")) {
    const current = await inventory(page);
    const images = await verifyGallery(draft.entries, current);
    const after = await confirmAttachments(page, current, images);
    await verifyOrder(page, images, after);
    console.log("Bilder, Reihenfolge, Titelbild und Beschriftung bestätigt.");
    return;
  }
  const { images, current } = await ensureImages(page, draft.entries);
  for (const entry of labelChanges(images, current)) {
    if (!await describe(page, entry)) throw Error("Bildtext oder Markierung nicht bestätigt für " + entry.id);
  }
  await arrange(page, images, current);
  const after = await confirmAttachments(page, current, images);
  await verifyOrder(page, images, after);
  console.log("Neue Galerie vorne platziert. Ältere Bilder bleiben erhalten.");
  if (args.includes("--with-description")) await syncDescription(page, draft, true);
}

export function mode(args) {
  if (!args.length || (args.length === 1 && args[0] === "--plan")) return "plan";
  if (args.length === 1 && args[0] === "--check") return "check";
  if (args[0] === "--apply" && (args.length === 1 || (args.length === 2 && args[1] === "--with-description"))) return "apply";
  throw Error("Bitte --plan, --check oder --apply [--with-description] verwenden.");
}

async function main(args) {
  const action = mode(args);
  const draft = readDraft();
  if (action === "plan") {
    console.log(JSON.stringify({ project: PROJECT, gallery: draft.entries }, null, 2));
    return;
  }
  const browser = await connectBrowser(MEDIA);
  let page;
  try {
    page = await mediaPage(browser.contexts()[0]);
    await sync(page, draft, args);
  } finally {
    await page?.close();
    await browser.close();
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) await main(process.argv.slice(2));
