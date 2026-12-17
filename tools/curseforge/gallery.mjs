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
  .map(e => e.querySelector("img")?.src ?? ""));

async function openOrder(page) {
  await page.goto(MEDIA, { waitUntil: "domcontentloaded" });
  await page.reload({ waitUntil: "domcontentloaded" });
  await page.getByText("Reorder gallery").first().click({ timeout: 20000 });
  await page.getByText("Reorder Media").first().waitFor({ timeout: 10000 });
  await page.locator('[aria-roledescription="draggable"] img').first().waitFor({ timeout: 10000 });
  await sleep(1500);
  return order(page);
}

// Inspect the saved order in the editor. The attachment API sorts by ID, not gallery position.
export function checkOrder(images, cards) {
  if (!images.every((image, i) => cards[i]?.includes(`/attachments/${path(image.id)}/`))) {
    throw Error("Die gespeicherte Galerie beginnt nicht mit den geplanten Bildern.");
  }
}

async function verifyOrder(page, images) {
  const cards = await openOrder(page);
  await page.getByRole("button", { name: "Cancel" }).click();
  checkOrder(images, cards);
}

// A picture to its place in gallery.json (0-based), in the author site's "Reorder Media": the cards sort by keyboard
// (space picks one up, the arrows move it through the grid of three, space drops it). The view's own order is read
// before "Done" is pressed; anything else is cancelled and nothing saved. A picture just uploaded shows up there only
// after a while (08.12.2026: 19 cards a minute after the upload), so the view is asked again for some minutes.
// Returns "ok", "there" (it stood there already) or why not.
async function moveTo(page, id, index) {
  const frag = `/attachments/${path(id)}/`;
  for (let attempt = 0; attempt < 10; attempt++) {
    let at = (await openOrder(page)).findIndex((src) => src.includes(frag));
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
    at = (await order(page)).findIndex((src) => src.includes(frag));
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

// Author replicas can temporarily disagree on the last upload. Preserve the union
// so a stale replica cannot cause an extra upload or overfill the 20-image gallery.
async function inventory(page) {
  const seen = new Map();
  for (let n = 0; n < 4; n++) {
    for (const a of await attachments(page)) seen.set(a.id, a);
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
    if (!matchGallery(entries, current).missing.length) {
      const confirmed = await verifyGallery(entries, current);
      writeFileSync(join(OUT, "gallery.json"), JSON.stringify(confirmed, null, 2) + "\n");
      if (existsSync(pending)) unlinkSync(pending);
      return confirmed;
    }
    await sleep(3000);
  }
  throw Error("Bilder noch nicht bestätigt. Bestehende Anhänge bleiben erhalten.");
}

const same = (attachment, entry) => attachment?.title === entry.title &&
  attachment.description === entry.description && Boolean(attachment.isFeatured) === entry.featured;

async function sync(page, draft, args) {
  if (args.includes("--check")) {
    const current = await attachments(page);
    const images = await verifyGallery(draft.entries, current);
    if (!images.every(e => same(current.find(a => a.id === e.id), e))) throw Error("Galerietexte oder Titelbild weichen ab.");
    await verifyOrder(page, images);
    console.log("Bilder, Reihenfolge, Titelbild und Beschriftung bestätigt.");
    return;
  }
  const images = await ensureImages(page, draft.entries);
  const current = await attachments(page);
  for (const entry of images) {
    if (same(current.find(a => a.id === entry.id), entry)) continue;
    if (!await describe(page, entry.id, entry)) throw Error("Bildtext nicht bestätigt für " + entry.file);
  }
  for (const [index, item] of images.entries()) {
    const status = await moveTo(page, item.id, index);
    if (status !== "ok" && status !== "there") throw Error("Reihenfolge prüfen. " + item.file + " · " + status);
  }
  const after = await attachments(page);
  if (!images.every(e => same(after.find(a => a.id === e.id), e))) throw Error("Bildtexte oder Titelbild noch nicht bestätigt.");
  await verifyOrder(page, images);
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
