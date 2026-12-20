import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { checkOrder, mode } from "../tools/curseforge/gallery.mjs";
import { asset, fileInput, matchGallery, path, publicDescription, readDraft, verifiedBytes, verifyGallery } from "../tools/curseforge/listing.mjs";
import { fingerprint, mode as descriptionMode, syncDescription } from "../tools/curseforge/description.mjs";

const draft = readDraft();
const { entries } = draft;
const upload = entries.map((entry, index) => {
  const id = 1900000 + index;
  const url = "https://media.forgecdn.net/attachments/" + path(id) + "/" + entry.name.replace(".png", "-png.png");
  return { id, url, title: entry.title, description: entry.description, isFeatured: entry.featured };
});
const previous = { id: 2417944, url: "https://media.forgecdn.net/attachments/2417/944/showcase-overview-en-png.png" };

async function cdn(url, options) {
  assert.equal(options.credentials, "omit");
  assert.equal(options.redirect, "error");
  const i = upload.findIndex(a => a.url === url);
  assert.notEqual(i, -1);
  return new Response(fileInput(entries[i]).buffer);
}

test("only explicit writes, no legacy delete flags or typos", () => {
  assert.equal(mode([]), "plan");
  assert.equal(mode(["--plan"]), "plan");
  assert.equal(mode(["--check"]), "check");
  assert.equal(mode(["--apply", "--with-description"]), "apply");
  assert.equal(descriptionMode([]), "plan");
  assert.equal(descriptionMode(["--apply", "--force"]), "apply");
  for (const bad of [["--apply,--force"], ["--apply", "--check"], ["--aply"], ["--force"]]) {
    assert.throws(() => descriptionMode(bad));
  }
  for (const arg of ["--clear-first", "--only", "--resume", "--uplod", "--with-description"]) {
    assert.throws(() => mode([arg]));
    if (arg !== "--with-description") assert.throws(() => mode(["--apply", arg]));
  }
});

test("the saved first six pictures must match the plan even if old pictures are retained", () => {
  const cards = upload.map(a => a.url);
  checkOrder(upload, [...cards, previous.url]);
  assert.throws(() => checkOrder(upload, [previous.url, ...cards]));
  assert.throws(() => checkOrder(upload, cards.slice(0, -1)));
  assert.throws(() => checkOrder(upload, [cards[0], ...cards.slice(1).reverse()]));
});

test("featured picture above the page, only the matching micro bar inside the text", () => {
  assert.equal(entries.length, 6);
  assert.equal(entries[0].file, "gallery-farms-en.png");
  assert.equal(entries[0].featured, true);
  assert.ok(!draft.body.includes(entries[0].file));
  assert.ok(!/Personal best|Righteous Orb|Stratholme|12:15/i.test(draft.body + JSON.stringify(entries)));
  const source = readFileSync(new URL("../docs/curseforge/vorschau.html", import.meta.url), "utf8");
  const html = source.split('id="description"')[1].split("<aside>")[0];
  assert.equal(html.split(entries[0].file).length, 2);
  const headline = html.indexOf("Was that a good Zul’Farrak run?");
  assert.ok(html.indexOf(entries[0].file) < headline && headline < html.indexOf("gallery-timer-en.png"));
  const news = html.slice(headline, html.indexOf("gallery-timer-en.png"));
  assert.match(news, /16g 66s\*.*median was 12g 57s\*.*4g 09s/);
  assert.match(news, /\/hf start.*three complete runs.*\/hf stats.*three to five/);
  assert.match(news, /31g 67s.*vendor prices.*21g 07s\*.*estimate/);
  assert.doesNotMatch(news, /bag slot checks|benchmark|\b1\.1\.3\b|\/hf goal/i);
  assert.doesNotMatch(draft.body, /(?<!HIVE )\bFarm\b/);
  assert.match(html, /micro bar[^<]*<\/p>\s*<p><a [^>]+><img src="art\/gallery-timer-en\.png"/i);
  assert.equal(html.match(/<img\b/g).length, 2);
});

test("the approved ForgeCDN palette images are tied to the exact file, source digest and URL", () => {
  const pins = JSON.parse(readFileSync(new URL("../docs/curseforge/verified-cdn.json", import.meta.url), "utf8"));
  assert.equal(pins.length, 6);
  for (const pin of pins) {
    const image = { ...entries.find(e => e.file === pin.file), url: pin.url };
    assert.match(pin.cdn, /^[a-f0-9]{64}$/);
    assert.notEqual(pin.cdn, image.hash);
    assert.ok(verifiedBytes(image, pin.cdn));
    assert.ok(!verifiedBytes({ ...image, url: image.url + "?v=1" }, pin.cdn));
    assert.ok(!verifiedBytes({ ...image, hash: "other" }, pin.cdn));
    assert.ok(!verifiedBytes({ ...image, file: "other.png" }, pin.cdn));
    assert.ok(!verifiedBytes(image, "other"));
  }
});

test("a resumed upload reuses only the exact files and preserves unrelated attachments", () => {
  const input = [previous, ...upload.slice(1).reverse()];
  const state = structuredClone(input);
  const { found, missing } = matchGallery(entries, input);
  assert.deepEqual(found.map(e => e.id), upload.slice(1).map(e => e.id));
  assert.deepEqual(missing, [entries[0]]);
  assert.deepEqual(input, state);
  const changed = asset(entries[0], Buffer.from("new file"));
  assert.deepEqual(matchGallery([changed], upload).missing, [changed]);
});

test("missing, ambiguous and over-limit media fail closed", async () => {
  assert.throws(() => matchGallery(entries, [{ id: 1 }]));
  assert.throws(() => matchGallery(entries, [...upload, { id: 2000200, url: upload[0].url.replace("1900/0", "2000/200") }]));
  const full = Array.from({ length: 20 }, (_, i) => ({ id: i+1, url: "https://media.forgecdn.net/other.png" }));
  assert.throws(() => matchGallery(entries, full), /voll/);
  await assert.rejects(verifyGallery(entries, [previous], cdn), /Noch nicht/);
  await assert.rejects(verifyGallery(entries, upload, async () => new Response("wrong bytes")), /nicht bestätigt/);
  assert.throws(() => publicDescription(draft.body, []));
});

test("reject non-CDN URLs, wrong IDs, ambiguous alternate origins and redirects", async () => {
  for (const url of [upload[0].url.replace("https:", "http:"), upload[0].url.replace("1900/0", "1900/2"),
    upload[0].url.replace("media.", "media.forgecdn.net.bad."), upload[0].url.replace("media.", "user@media.")]) {
    assert.throws(() => matchGallery(entries, [{ id: upload[0].id, url }]));
  }
  await assert.rejects(verifyGallery(entries, upload, async () => Response.redirect(upload[0].url)));
});

test("verified picture URLs are inserted only into the outgoing copy", async () => {
  const verified = await verifyGallery(entries, [previous, ...upload], cdn);
  const html = publicDescription(draft.body, verified);
  assert.match(html, /src="https:\/\/media\.forgecdn\.net\/attachments\/1900\/3\//);
  assert.ok(!html.includes("art/"));
  assert.ok(draft.body.includes('src="art/'));
  assert.ok(!html.includes(upload[0].url));
});

test("HTML normalization keeps the full destination, order and scope of each link and image", () => {
  const input = '<a title="open" href="https://example.org/a?x=1&amp;y=2">Tips &amp; tricks</a>';
  const expected = fingerprint(input);
  assert.equal(fingerprint("<A HREF='https://EXAMPLE.ORG:443/a?x=1&#38;y=2' title='x > y'>Tips &#38; tricks</a>"), expected);
  for (const changed of [input.replace("href=", "data-href="), input.replace("href=", 'href="other" href='),
    input.replace("/a?", "/b?"), input.replace("x=1", "x=2"), input.replace(">Tips", "></a>Tips").slice(0, -4),
    "<!-- " + input + " -->Tips &amp; tricks", input.replace("href=", "title=")]) {
    assert.notEqual(fingerprint(changed), expected);
  }
});

test("simulate read-only, approved, repeated and conflicting description updates", async t => {
  t.mock.method(globalThis, "fetch", cdn);
  const author = "https://authors.curseforge.com";
  let html = "<p>Existing page</p>", changes = 0, concurrent = false;
  const page = {
    async goto(url) { assert.equal(new URL(url).origin, author); },
    async evaluate(fn, arg) {
      if (fn.toString().includes("image-attachments")) return upload;
      if (typeof arg === "object") {
        assert.equal(arg.id, 1863739);
        changes++;
        html = arg.html;
        return true;
      }
      const result = { status: 200, body: { Description: html } };
      if (concurrent) html += " edit";
      return result;
    },
  };
  assert.equal(await syncDescription(page, draft), false);
  assert.equal(changes, 0);
  concurrent = true;
  await assert.rejects(syncDescription(page, draft, true), /zwischenzeitlich/);
  assert.equal(changes, 0);
  concurrent = false;
  assert.equal(await syncDescription(page, draft, true), true);
  assert.equal(await syncDescription(page, draft, true), true);
  assert.equal(changes, 1);
  const original = html;
  for (const changed of [
    original.replace("/hive-farm/gallery", "/hive-farm/files"), original.replace("/hive-combat", "/other"),
    original.replace(/href="[^"]+"/, ""), original.replace(/href="[^"]+hive-combat"/, ""),
    original.replace("media.forgecdn.net", "other.example"), original.replace("-png.png", "-new.png"),
    original.replace('src="https:', 'data-src="https:'), original.replace(/<a [^>]+>/g, "").replaceAll("</a>", ""),
  ]) {
    assert.notEqual(changed, original);
    html = changed;
    assert.equal(await syncDescription(page, draft), false);
    assert.equal(changes, 1);
  }
});
