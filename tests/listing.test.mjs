import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { arrange, checkOrder, confirmAttachments, inventory, labelChanges, mode, planMoves, verifyOrder } from "../tools/curseforge/gallery.mjs";
import { asset, fileInput, matchGallery, path, publicDescription, readDraft, readGallery, verifiedBytes, verifyGallery } from "../tools/curseforge/listing.mjs";
import { fingerprint, mode as descriptionMode, syncDescription } from "../tools/curseforge/description.mjs";

const draft = readDraft();
const banner = { ...draft.banner, url: "https://media.forgecdn.net/attachments/description/1863739/description_strip.png" };
draft.banner = banner;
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

test("the saved first eight pictures must match the plan even if old pictures are retained", () => {
  const cards = upload.map(a => a.url);
  checkOrder(upload, [...cards, previous.url]);
  assert.throws(() => checkOrder(upload, [previous.url, ...cards]));
  assert.throws(() => checkOrder(upload, cards.slice(0, -1)));
  assert.throws(() => checkOrder(upload, [cards[0], ...cards.slice(1).reverse()]));
});

test("one reorder keeps all older cards and refuses missing, duplicated or changed cards", () => {
  const { found } = matchGallery(entries, upload);
  const old = [previous, {id: 2416430, url: "https://media.forgecdn.net/attachments/2416/430/gallery-session-en-png.png"}];
  const current = [...old, ...upload];
  const cards = [...upload.slice(0, 4), upload[5], ...old, upload[7], upload[4], upload[6], ...upload.slice(8)].map(a => a.url);
  const saved = cards.slice();
  const moves = planMoves(found, cards, current);
  assert.deepEqual(cards, saved);
  for (const {at, index, expected} of moves) {
    assert.ok(at > index);
    saved.splice(index, 0, saved.splice(at, 1)[0]);
    assert.deepEqual(saved, expected);
  }
  assert.deepEqual(saved, [...upload, ...old].map(a => a.url));
  assert.deepEqual(planMoves(found, saved, current), []);
  assert.throws(() => planMoves(found, cards.slice(1), current));
  assert.throws(() => planMoves(found, cards.with(2, cards[0]), current));
  assert.throws(() => planMoves(found, cards.with(2, cards[2] + ".other"), current));
  assert.throws(() => planMoves(found, cards, current.slice(1)));
  assert.throws(() => planMoves(found, cards.slice(1), current.filter(a => a.id !== upload[0].id)));
});

test("the editor saves the full order once, never a partial or concurrent change", async t => {
  t.mock.method(globalThis, "setTimeout", resolve => resolve());
  const { found } = matchGallery(entries, upload);
  const current = [previous, ...upload.slice().reverse()];
  const expected = [...upload, previous].map(a => a.url);
  const clicks = [];
  let cards, focused, picked, ignoreArrow, fresh = current;
  const page = {
    url: () => "https://authors.curseforge.com/#/projects/1863739/media",
    goto() {}, reload() {},
    getByText: () => ({first: () => ({click() {}, waitFor() {}})}),
    getByRole: (_, {name}) => ({async click() { clicks.push(name); }}),
    locator: () => ({
      first: () => ({waitFor() {}}),
      nth: i => ({scrollIntoViewIfNeeded() {}, focus() { focused = i; }}),
    }),
    keyboard: { press(key) {
      if (key === "Space") {
        if (picked === undefined) picked = focused;
        else {
          cards.splice(focused, 0, cards.splice(picked, 1)[0]);
          picked = undefined;
        }
      } else if (!ignoreArrow) focused += {ArrowUp:-3, ArrowRight:1, ArrowLeft:-1}[key];
    }},
    evaluate: (_, id) => id === 1863739 ? fresh : cards.slice(),
  };
  cards = current.map(a => a.url);
  await arrange(page, found, current);
  assert.deepEqual(cards, expected);
  assert.deepEqual(clicks, ["Done"]);
  await arrange(page, found, current);
  assert.deepEqual(clicks, ["Done", "Cancel"]);

  cards = current.map(a => a.url);
  ignoreArrow = true;
  await assert.rejects(arrange(page, found, current), /falschen Stelle/);
  ignoreArrow = false;
  fresh = current.slice(1);
  await assert.rejects(arrange(page, found, current), /unvollständig/);
  assert.deepEqual(clicks, ["Done", "Cancel", "Cancel", "Cancel"]);

  clicks.length = 0;
  const stale = current.map(a => a.url);
  const replies = [expected, stale, expected, expected];
  page.evaluate = () => replies.shift() ?? stale;
  await verifyOrder(page, found, current);
  assert.equal(replies.length, 0);
  await assert.rejects(verifyOrder(page, found, current), /noch nicht bestätigt/);
  assert.deepEqual(clicks, Array(9).fill("Cancel"));

  clicks.length = 0;
  const timeout = Object.assign(new Error("Reorder gallery"), {name: "TimeoutError"});
  let loads = 0;
  page.reload = () => { if (++loads === 2) throw timeout; };
  page.evaluate = () => loads === 3 ? expected.slice(1) : expected;
  await verifyOrder(page, found, current);
  assert.equal(loads, 5);
  assert.deepEqual(clicks, Array(5).fill("Cancel"));

  clicks.length = loads = 0;
  page.evaluate = () => loads === 1 ? ["", ...expected.slice(1)] : expected;
  await arrange(page, found, current);
  assert.equal(loads, 3);
  assert.deepEqual(clicks, Array(3).fill("Cancel"));
  page.evaluate = () => [expected[1], ...expected.slice(1)];
  await assert.rejects(arrange(page, found, current), /zwischenzeitlich/);
  assert.equal(loads, 4);
  let dismissals = 0;
  page.evaluate = () => expected;
  page.getByRole = (_, {name}) => ({async click() {
    assert.equal(name, "Cancel");
    if (++dismissals === 2) throw timeout;
  }});
  await verifyOrder(page, found, current);
  assert.equal(dismissals, 4);
  dismissals = 1;
  await arrange(page, found, current);
  assert.equal(dismissals, 3);
  page.reload = () => { throw Error("Session ended"); };
  await assert.rejects(verifyOrder(page, found, current), /Session ended/);
});

test("a slow Cancel waits before reopening and a persistent failure identifies the correct step", async t => {
  const waits = [];
  t.mock.method(globalThis, "setTimeout", (resolve, ms) => { waits.push(ms); resolve(); });
  let closes = 0;
  const page = {
    url: () => "https://authors.curseforge.com/#/projects/1863739/media",
    reload() {},
    getByText: () => ({first: () => ({click() {}, waitFor() {}})}),
    locator: () => ({first: () => ({waitFor() {}})}),
    evaluate: () => upload.map(a => a.url),
    getByRole: (_, {name}) => ({click() {
      assert.equal(name, "Cancel");
      closes++;
      throw Object.assign(new Error("Cancel"), {name: "TimeoutError"});
    }}),
  };
  await assert.rejects(arrange(page, upload, upload), /ließ sich nicht schließen/);
  assert.equal(closes, 10);
  assert.deepEqual(waits.filter(ms => ms >= 2000), Array(9).fill(2000));
});

test("reject malformed snapshots before comparing attachment identities", async () => {
  for (const bad of [null, {}, {id: 1}, {url: previous.url}, {id: "1", url: previous.url},
    {id: -1, url: previous.url}, {id: 1, url: "   "}]) {
    const snapshot = [...upload, bad, bad];
    await assert.rejects(inventory({evaluate: () => snapshot}), /Unvollständige Galerieantwort/);
    assert.throws(() => matchGallery(entries, snapshot), /Unvollständige Galerieantwort/);
  }
});

test("the read-only inventory tolerates a replica missing an older attachment but rejects conflicts", async t => {
  t.mock.method(globalThis, "setTimeout", resolve => resolve());
  const { found } = matchGallery(entries, upload);
  const full = [...upload, previous];
  const snapshots = [upload, full, upload, full, full];
  const page = {evaluate: () => snapshots.shift()};
  const before = await inventory(page);
  assert.deepEqual(before, full);
  assert.deepEqual(await confirmAttachments(page, before, found), full);
  assert.equal(snapshots.length, 0);
  snapshots.push(full, [...upload, {...previous, url:previous.url + ".new"}]);
  await assert.rejects(inventory(page), /Widersprüchliche/);
  snapshots.push([...full, previous]);
  await assert.rejects(inventory(page), /Widersprüchliche/);
});

test("retry missing images and stale labels without replaying writes or accepting replaced cards", async t => {
  t.mock.method(globalThis, "setTimeout", resolve => resolve());
  const { found } = matchGallery(entries, upload);
  const stale = upload.map((a, i) => i ? a : {...a, isFeatured: false});
  const replies = [upload.slice(1), upload, stale, upload.slice(1), upload];
  const page = {evaluate(_, id) {
    assert.equal(id, 1863739);
    return replies.shift() ?? stale;
  }};
  assert.deepEqual(await readGallery(page, entries), upload);
  assert.deepEqual(await confirmAttachments(page, upload, found), upload);
  assert.equal(replies.length, 0);
  await assert.rejects(confirmAttachments(page, upload, found), /noch nicht bestätigt/);
  for (const bad of [[...upload, previous], [upload[1], ...upload.slice(1)], [{...upload[0],url:previous.url}, ...upload.slice(1)]]) {
    replies.push(bad, upload);
    await assert.rejects(confirmAttachments(page, upload), /zwischenzeitlich/);
    assert.deepEqual(replies.shift(), upload);
  }
  page.evaluate = () => upload.slice(1);
  await assert.rejects(readGallery(page, entries), /nicht vollständig/);
});

test("only the current cover is featured and old captions are not overwritten", () => {
  const { found } = matchGallery(entries, upload);
  const prior = { ...previous, isFeatured: true, title: "Keep me", description: "Earlier run",
    url: "https://media.forgecdn.net/attachments/2417/944/gallery-farms-en-0c73110d3841d001-png.png" };
  const current = [{...upload[0], isFeatured:false}, ...upload.slice(1), prior];
  const changes = labelChanges(found, current);
  assert.deepEqual(changes, [found[0], {id: prior.id, url: prior.url, featured: false}]);
  assert.deepEqual(labelChanges(found, [...upload, {...prior, isFeatured:false}]), []);
  assert.ok(prior.isFeatured);
  for (const url of [previous.url, prior.url.replace("2417/944", "2417/945"),
    prior.url.replace("media.", "fake."), prior.url + "?v=1", prior.url.replace("/gallery-", "/extra/gallery-")]) {
    assert.throws(() => labelChanges(found, [...upload, {...prior, url}]), /Titelbild/);
  }
});

test("the page opens with the question every farmer has and shows each claim in a picture", () => {
  const project = JSON.parse(readFileSync(new URL("../docs/curseforge/project.json", import.meta.url), "utf8"));
  assert.match(project.title, /^HIVE Farm . Gold per Hour, Loot Tracker, Dungeon Timer & Instance Lockouts$/);
  assert.match(project.summary, /gold farming.*WoW Forever.*gold per hour \(GPH\).*dungeon timer.*instance lockouts/i);
  // CurseForge only finds the straight apostrophe people type.
  assert.match(project.summary, /Zul'Farrak/);
  assert.equal(entries.length, 11);
  assert.deepEqual(entries.slice(0, 4).map(e => e.file), [
    "gallery-farms-en.png", "showcase-overview-en.png", "gallery-loot-en.png", "gallery-sessions-en.png",
  ]);
  assert.equal(entries[0].featured, true);
  assert.ok(!draft.body.includes(entries[0].file));
  const described = Object.fromEntries(entries.map(e => [e.file, e.description]));
  assert.match(described["gallery-item-rules-en.png"], /Market value.*Vendor price.*Custom price.*0g.*Big-mouth Clams/i);
  assert.match(described["gallery-sulthraze-en.png"], /Jang'thraze.*30 seconds.*Sang'thraze.*Sul'thraze.*goes back on/);
  const source = readFileSync(new URL("../docs/curseforge/vorschau.html", import.meta.url), "utf8");
  const html = source.split('id="description"')[1].split("<aside>")[0];
  assert.equal(html.split(entries[0].file).length, 2);
  assert.equal(html.match(/<img\b/g).length, 9);
  const text = draft.body.replace(/<[^>]+>/g, " ").replace(/\s+/g, " ");
  for (const claim of [
    /What did your last hour of farming really pay\?.*gold per hour.*WoW Forever/, /\/hf start before your first pull/,
    /median of your last three to five full runs/, /last 30 sessions/, /by item, worth most first.*newest on top/, /older gear stays put/, /five instances per hour/, /LibDataBroker plugins, like XIV Databar Continued.*EllesmereUI/,
    /TradeSkillMaster.*Auctionator.*NaowhForever.*Goldwright.*AuctionDB \(AHDB\).*Auctioneer.*auxForever.*vendor/,
    /\/hf gold.*before expenses/, /Jang'thraze.*Sang'thraze.*Sul'thraze the Lasher.*goes back on by itself/,
    /Mail and auction house payouts are not tracked/, /English and German/,
  ]) assert.match(text, claim);
  // The addon re-equips the weapon itself since 1.2.1.
  assert.doesNotMatch(text, /put your usual weapon back|New in \d|\b1\.\d\.\d\b(?<!1\.60\.1)/i);
  assert.doesNotMatch(draft.body, /(?<!HIVE )\bFarm\b/);
  // Headings carry the structure where WowUp drops every style.
  assert.equal(draft.body.match(/<h2>/g).length, 7);
});

test("the four Hub images follow the current gallery without older duplicate slots", () => {
  const root = new URL("../.previews/", import.meta.url);
  const names = entries.slice(0, 4).map((e, i) => "0" + (i + 1) + "-" + e.file);
  assert.deepEqual(readdirSync(root).filter(name => name.endsWith(".png")).sort(), names);
  for (const [i, name] of names.entries()) {
    assert.deepEqual(readFileSync(new URL(name, root)), fileInput(entries[i]).buffer);
  }
});

test("the approved ForgeCDN palette images are tied to the exact file, source digest and URL", () => {
  const pins = JSON.parse(readFileSync(new URL("../docs/curseforge/verified-cdn.json", import.meta.url), "utf8"));
  // Every picture is either confirmed on the CDN or listed as waiting for its upload.
  const { pending } = JSON.parse(readFileSync(new URL("../docs/curseforge/project.json", import.meta.url), "utf8"));
  assert.deepEqual(entries.filter(e => !pending.includes(e.file)).map(e => e.file), pins.map(pin => pin.file));
  assert.ok(pending.every(file => entries.some(e => e.file === file)));
  assert.equal(new Set(pins.map(pin => pin.url)).size, pins.length);
  for (const pin of pins) {
    const entry = entries.find(e => e.file === pin.file);
    assert.equal(pin.original, entry.hash);
    const image = { ...entry, url: pin.url };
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
  const all = upload.map((a, i) => ({ ...entries[i], url: a.url }));
  assert.ok(publicDescription(draft.body, all, banner).includes(banner.url));
  assert.throws(() => publicDescription(draft.body, all, { ...banner, url: null }), /hive-combat-banner/);
  for (const url of [banner.url.replace("1863739", "1796230"), banner.url + "?v=1", banner.url.replace("media.", "fake.")]) {
    assert.throws(() => publicDescription(draft.body, all, { ...banner, url }), /Banneradresse/);
  }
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
  const html = publicDescription(draft.body, verified, banner);
  assert.match(html, /src="https:\/\/media\.forgecdn\.net\/attachments\/1900\/1\/showcase-overview-en-/);
  assert.match(html, /src="https:\/\/media\.forgecdn\.net\/attachments\/1900\/2\/gallery-loot-en-/);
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
  t.mock.method(globalThis, "setTimeout", resolve => resolve());
  const author = "https://authors.curseforge.com";
  let html = "<p>Existing page</p>", changes = 0, concurrent = false, staleReads = 0;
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
      if (staleReads > 0) {
        staleReads--;
        return { status: 200, body: { Description: "<p>Previous revision</p>" } };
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
  staleReads = 2;
  assert.equal(await syncDescription(page, draft), true);
  assert.equal(staleReads, 0);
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
