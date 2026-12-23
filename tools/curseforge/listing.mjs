// Content-addressed gallery entries keep the draft portable across releases.
// Pure helpers also run in the offline rehearsal, without a browser or login.
import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { ROOT, readProjectId, sleep } from "./_browser.mjs";

export const PROJECT = 1863739;
const BASE = join(ROOT, "docs", "curseforge");
const sha256 = bytes => createHash("sha256").update(bytes).digest("hex");
// ForgeCDN also serves palette PNGs. Bind each reviewed rendition to the
// original file and exact attachment URL. No fuzzy match during publication.
const renditions = JSON.parse(readFileSync(join(BASE, "verified-cdn.json"), "utf8"));

export function verifiedBytes(image, digest) {
  return digest === image.hash || renditions.some(pin =>
    pin.file === image.file && pin.original === image.hash && pin.url === image.url && pin.cdn === digest);
}

export function asset(entry, bytes) {
  if (!/^[a-z0-9-]+\.png$/.test(entry.file) || !entry.title?.trim() || entry.title.length > 128 ||
      !entry.description?.trim() || entry.description.length > 255) throw Error("Ungültiger Galerieeintrag");
  const hash = sha256(bytes);
  const name = entry.file.slice(0, -4) + "-" + hash.slice(0, 16) + ".png";
  return { ...entry, name, hash };
}

export function readDraft() {
  const toc = readFileSync(join(ROOT, "HIVEFarm", "HIVEFarm.toc"), "utf8");
  if (readProjectId() !== PROJECT || !/^## X-Curse-Project-ID: 1863739\s*$/m.test(toc)) {
    throw Error("Dieser Entwurf gehört nur zu HIVE Farm.");
  }
  const input = JSON.parse(readFileSync(join(BASE, "gallery.json"), "utf8"));
  const body = readFileSync(join(BASE, "description-draft.md"), "utf8").trim();
  if (!input.length || input.length > 20 || input.some((e, i) => e.featured !== (i === 0)) ||
      new Set(input.map(e => e.file)).size !== input.length) throw Error("Reihenfolge oder Titelbild prüfen.");
  const entries = input.map(e => asset(e, readFileSync(join(BASE, "art", e.file))));
  const sources = [...body.matchAll(/<img\b[^>]*\bsrc="([^"]+)"/g)].map(m => m[1]);
  // The strip of the sibling addon at the foot. It is no gallery picture: HIVE Combat's tools/curseforge/
  // description_image.mjs uploads it and prints the address that belongs into project.json.
  const { banner } = JSON.parse(readFileSync(join(BASE, "project.json"), "utf8"));
  if (!sources.length || sources.some(s => s !== "art/" + banner.file && !entries.slice(1).some(e => "art/" + e.file === s))) {
    throw Error("Nur Galeriebilder nach dem ersten Bild im Text verwenden.");
  }
  return { entries, body, banner };
}

export function fileInput(entry) {
  const buffer = readFileSync(join(BASE, "art", entry.file));
  if (sha256(buffer) !== entry.hash) throw Error("Bild während der Vorbereitung verändert.");
  return { name: entry.name, mimeType: "image/png", buffer };
}

export const path = id => Math.floor(id / 1000) + "/" + (id % 1000);

function attach(entry, item) {
  // The author portal turns foo.png into foo-png.png. A title alone is not proof.
  const slug = entry.name.replace(/\.png$/, "-png.png");
  const url = new URL(item.url, "https://media.forgecdn.net/");
  if (!url.pathname.endsWith("/" + slug) && !url.pathname.endsWith("/" + entry.name)) return null;
  if (url.protocol !== "https:" || !["media.forgecdn.net", "mediafilez.forgecdn.net"].includes(url.host) ||
      url.username || url.password || url.search || url.hash || !Number.isSafeInteger(item.id) || item.id < 1 ||
      url.pathname !== "/attachments/" + path(item.id) + "/" + url.pathname.split("/").pop()) {
    throw Error("Ungültige Bildadresse für " + entry.file);
  }
  return { ...entry, id: item.id, url: url.href };
}

function checkAttachments(items) {
  if (!Array.isArray(items) || items.some(a => !Number.isSafeInteger(a?.id) || a.id < 1 ||
      typeof a.url !== "string" || !a.url.trim())) throw Error("Unvollständige Galerieantwort.");
}

export function matchGallery(entries, attachments) {
  const found = [], missing = [];
  checkAttachments(attachments);
  if (new Set(attachments.map(a => a.id)).size !== attachments.length) throw Error("Unvollständige Galerieantwort.");
  for (const entry of entries) {
    const matches = attachments.map(a => attach(entry, a)).filter(Boolean);
    if (matches.length > 1) throw Error("Mehrdeutige Zuordnung für " + entry.file);
    if (matches.length) found.push(matches[0]);
    else missing.push(entry);
  }
  if (attachments.length + missing.length > 20) throw Error("Galerie voll. Alle bisherigen Bilder bleiben erhalten.");
  return { found, missing };
}

export async function verifyGallery(entries, attachments, request = fetch) {
  const { found, missing } = matchGallery(entries, attachments);
  if (missing.length) throw Error("Noch nicht in der Galerie: " + missing.map(e => e.file).join(", "));
  for (const image of found) {
    const response = await request(image.url, { redirect: "error", credentials: "omit", signal: AbortSignal.timeout(20000) });
    if (!response.ok || !verifiedBytes(image, sha256(new Uint8Array(await response.arrayBuffer())))) {
      throw Error("Bild auf ForgeCDN nicht bestätigt: " + image.file);
    }
  }
  return found;
}

export function publicDescription(body, verified, banner) {
  if (banner?.url && !new RegExp("^https://media\\.forgecdn\\.net/attachments/description/" + PROJECT + "/[\\w-]+\\.png$").test(banner.url)) {
    throw Error("Banneradresse in project.json prüfen.");
  }
  const byFile = new Map([...verified, ...(banner?.url ? [banner] : [])].map(e => [e.file, e.url]));
  const result = body.replace(/src="art\/([^"]+)"/g, (_, file) => {
    const url = byFile.get(file);
    if (!url) throw Error("Keine bestätigte Bildadresse für " + file);
    return 'src="' + url + '"';
  });
  if (/<img\b[^>]*\bsrc\s*=\s*['"](?!https:\/\/(?:media|mediafilez)\.forgecdn\.net\/attachments\/)/i.test(result)) {
    throw Error("Bildadresse im Entwurf prüfen.");
  }
  return result;
}

export async function attachments(page) {
  const result = await page.evaluate(async id => {
    if (location.origin !== "https://authors.curseforge.com") throw Error("Unexpected author origin");
    const r = await fetch("/_api/image-attachments/" + id +
      "?filter=%7B%7D&range=%5B0%2C99%5D&sort=%5B%22id%22%2C%22DESC%22%5D&_=" + Date.now(),
      { credentials: "include", cache: "no-store" });
    if (!r.ok) throw Error("Galerie nicht lesbar (HTTP " + r.status + ")");
    return r.json();
  }, PROJECT);
  checkAttachments(result);
  return result;
}

// Different replicas can briefly omit a new upload. Repeat only the reads,
// never a file upload, and still reject conflicting identities immediately.
export async function readGallery(page, entries) {
  for (let n = 0; n < 4; n++) {
    if (n) await sleep(1500);
    const current = await attachments(page);
    if (!matchGallery(entries, current).missing.length) return current;
  }
  throw Error("Die neuen Bilder sind noch nicht vollständig in der Galerie sichtbar.");
}
