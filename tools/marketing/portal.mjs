// Produce an offline copy for the author. A live upload still verifies the portal
// and every CDN response through the normal gallery tool.
import { readFileSync } from "node:fs";
import { readDraft, matchGallery, publicDescription } from "../curseforge/listing.mjs";

const pins = JSON.parse(readFileSync(new URL("../../docs/curseforge/verified-cdn.json", import.meta.url), "utf8"));
const {body, entries, banner} = readDraft();
const attachments = pins.map(({url}) => {
  const [, high, low] = new URL(url).pathname.match(/^\/attachments\/(\d+)\/(\d+)\//);
  return {url, id:Number(high)*1000 + Number(low)};
});
const {found, missing} = matchGallery(entries, attachments);
if (missing.length || found.length !== pins.length || found.some(entry => !pins.some(pin =>
  pin.file === entry.file && pin.original === entry.hash && pin.url === entry.url && /^[a-f0-9]{64}$/.test(pin.cdn)))) {
  throw Error("Abweichende Galerie. Öffentliche Bilder vor dem Packen erneut prüfen.");
}
process.stdout.write(publicDescription(body, found, banner) + "\n");
