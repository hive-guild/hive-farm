import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { execFileSync } from "node:child_process";
import { fileURLToPath } from "node:url";
import FarmHour from "../tools/marketing/hour.js";
import compareDownloads from "../tools/marketing/reach.js";

const source = path => readFileSync(new URL("../" + path, import.meta.url), "utf8");
const fixture = {day:"2026-12-19", role:"Krieger", route:"Ich bin direkt zu den Bossen geritten.",
  wait:"5:06", runs:"4", loot:"1,0203", vendor:"2.002", repairs:"0.001", supplies:"0.0004",
  rest:"500", gph:"64", confirmed:true};
const generate = attrs => FarmHour.report({...fixture, ...attrs}, "2026-12-20");

test("Reach compares daily rates over unequal periods, keeping the target in whole downloads", () => {
  const compare = (before, after) => compareDownloads({before, after, beforeDays:7, afterDays:14});
  const atGoal = compare("70", "161");
  assert.equal(atGoal.target, 161);
  assert.equal(atGoal.summary, "10 → 11,5 pro Tag");
  assert.match(atGoal.detail, /15 % mehr pro Tag/);
  assert.equal(compare(1, 2).target, 3);
  assert.match(compare(1, 2).detail, /gleich geblieben/);
  assert.match(compare(30, 45).detail, /25 % weniger/);
  assert.match(compare(30, 0).detail, /100 % weniger/);
  assert.doesNotMatch(compare(0, 7).detail, /%|NaN|Infinity/);
});

test("Reach leaves incomplete periods and unknown totals out of the percentage comparison", () => {
  const compare = attrs => compareDownloads({before:7, after:8, beforeDays:7, afterDays:7, ...attrs});
  for (const days of ["beforeDays","afterDays"]) {
    const partial = compare({[days]:1});
    assert.match(partial.detail, /in einem Tag/);
    assert.ok(!partial.target && !partial.detail.includes("%"));
    for (const value of ["", 0, "7.5", 367]) assert.equal(compare({[days]:value}).field, days);
  }
  for (const bad of [null, "", "-1", "1.000", "2e5", "9999999999"]) {
    assert.equal(compare({after:bad}).field, "after");
    assert.equal(compare({before:bad}).field, "before");
  }
});

test("Gold accepts comma or dot to copper accuracy, never rounded floats or ambiguous thousands", () => {
  for (const [s, n] of [["1.0203", 10203], ["0,1", 1000], [" 0 ", 0], ["0.0001", 1],
    ["99999999,9999", 999999999999]]) assert.equal(FarmHour.copper(s), n);
  for (const bad of [null, undefined, "", "-1", "1.0,2", "1e2", "4.", "1g", "0.00001", "NaN", "1 000"]) {
    assert.equal(FarmHour.copper(bad), null);
  }
  assert.equal(FarmHour.coins(-90031), "−9g 00s 31c");
  assert.equal(FarmHour.coins(-90031, true), "−9g 31c");
  assert.equal(FarmHour.coins(10000, true), "1g");
  assert.equal(FarmHour.coins(200, true), "2s");
  assert.equal(FarmHour.coins(0, true), "0g");
});

test("Only coins, new vendor receipts, repairs and paid supplies enter the cash total", () => {
  const a = generate({});
  assert.equal(a.cash, 30209);
  assert.equal(a.rest, 5000000);
  assert.equal(a.gph, 640000);
  assert.match(a.texts.forum, /3g 02s 09c/);
  assert.match(a.texts.forum, /500g 00s 00c/);
  assert.match(a.texts.press, /5 min 06 s/);
  assert.match(a.texts.creator, /3g 02s 23c before expenses/);
  const b = generate({rest:"", gph:""});
  assert.equal(a.cash, b.cash);
  assert.doesNotMatch(b.texts.forum, /HUD|undefined|NaN|500g/);
  for (const key of ["press", "forum", "creator"]) {
    assert.ok(a.titles[key] && a.texts[key].includes("HIVE Farm"));
    assert.doesNotMatch(a.texts[key], /16g 66s|12g 57s|https:/);
  }
});

test("A loss, no loot, no waiting, negative HUD and no complete run are valid results", () => {
  const a = generate({loot:"0", vendor:"0", repairs:"1", supplies:"0", wait:"0", runs:"0", gph:"-0,1"});
  assert.equal(a.cash, -10000);
  assert.equal(a.gph, -1000);
  assert.match(a.texts.forum, /−1g 00s 00c/);
  assert.match(a.texts.press, /keinen Run beendet/);
  assert.doesNotMatch(a.texts.press, /0 min 00 s/);
  assert.equal(generate({wait:"60", runs:"0"}).cash, 30209);
});

test("No text or stale amount is available after clearing a required field, bad date or invalid time", () => {
  for (const [key, values] of Object.entries({day:["", "2026-12-21", "2026-02-29", "yesterday"],
    wait:["60:01","05:60","-1","60",""], runs:["", "6","3.5"], vendor:["", "2,00000"], role:[""],
    route:[""], supplies:["-1"], confirmed:[false], rest:["abc"], gph:["--2"]})) {
    for (const value of values) {
      const row = generate({[key]:value});
      assert.equal(row.field, key);
      assert.ok(row.error && !row.texts && !row.titles && row.cash === undefined);
    }
  }
});

test("Copy stays on the published release and sends readers to the exact destinations", () => {
  const posts = JSON.parse(source("docs/reichweite/ziele.json"));
  const {campaign} = JSON.parse(source("docs/curseforge/project.json"));
  assert.match(campaign, /^\d+\.\d+\.\d+$/);
  assert.ok(source("CHANGELOG.md").split("\n").includes("## " + campaign));
  const names = new Set(posts.map(x => x.id));
  assert.equal(names.size, posts.length);
  assert.equal(posts[0].id, "forever");
  for (const post of posts) {
    assert.match(post.id, /^[a-z0-9-]+$/);
    assert.ok(post.name && post.group && post.place && post.guide);
    assert.equal([post.text, post.source, post.report].filter(Boolean).length, 1);
    if (post.url) assert.equal(new URL(post.url).protocol, "https:");
    if (post.report) assert.ok(generate({}).texts[post.report]);
    if (post.id.startsWith("short-")) assert.ok(post.title.length <= 100 && post.asset.endsWith(".mp4"));
    const body = post.text || "";
    assert.doesNotMatch(body, /-rc\.\d|!!|—|\{\{/);
    for (const version of body.match(/\b1\.\d+\.\d+\b/g) || []) {
      assert.ok([campaign, "1.60.1"].includes(version), post.id + " uses " + version);
    }
  }
});

test("Public posts go straight to the feature without introducing the developer or a team", () => {
  const posts = JSON.parse(source("docs/reichweite/ziele.json"));
  const announcements = JSON.parse(source("docs/curseforge/launch.json"));
  const templates = posts.filter(p => p.group === "Eigene Kanäle" || p.id.startsWith("discord-"));
  const texts = templates.map(p => p.text || announcements[p.source].text);
  for (const body of [...texts, generate({}).texts.forum]) {
    assert.doesNotMatch(body, /\b(?:our|we|my addon|I (?:made|built|work on|developed)|wir|unser\w*|mein Addon|ich entwickle)\b/i);
  }
});

test("Reddit copy keeps the original threads, short posts and disclosure as the last paragraph", () => {
  const posts = JSON.parse(source("docs/reichweite/ziele.json")).filter(p => p.id.startsWith("reddit-"));
  const bySub = Object.fromEntries(posts.map(p => [p.name, p]));
  const existing = {"r/wowaddons":"1yib02i", "r/wowforever":"1yib75i", "r/WowUI":"1yib4j4"};
  assert.deepEqual(Object.keys(bySub).sort(), [...Object.keys(existing), "r/woweconomy"].sort());
  for (const post of posts) {
    const sub = "https://www.reddit.com/" + post.name + "/";
    assert.equal(post.group, "Reddit");
    assert.equal(post.links.Regeln, sub + "about/rules/");
    if (post.name === "r/woweconomy") {
      assert.equal(post.url, sub);
      assert.equal(post.report, "reddit");
    } else {
      assert.ok(post.url.startsWith(sub + "comments/" + existing[post.name] + "/"));
      assert.ok(post.title.length <= 90 && post.text.split(/\s+/).length <= 95);
      assert.match(post.title, /HIVE Farm/);
    }
    const body = post.text || generate({}).texts[post.report];
    assert.doesNotMatch([post.title, body].join("\n"), /\b(?:our|we|my addon|I (?:made|built|work on|developed))\b/i);
    const disclosure = body.split("\n\n").at(-1);
    assert.ok(disclosure !== body && disclosure.length <= 160);
    for (const topic of [/\bAI\b/, /\bcod(?:e|ing)\b/i, /\btest(?:s|ing)?\b/i, /\b(?:post|text|wording)\b/i]) {
      assert.match(disclosure, topic);
    }
    assert.doesNotMatch(body, /\/hf (?:gold|goal)|-rc\.\d|Auctionator|TradeSkillMaster|Goldwright|NaowhForever|auxForever|Auctioneer/i);
  }
  const {text:main, assets} = bySub["r/wowaddons"];
  assert.deepEqual(assets, ["ui-compact-en.png", "ui-pace-en.png", "ui-clam-en.png", "ui-combine-en.png", "ui-stats-en.png"]);
  const media = JSON.parse(source("docs/reichweite/medien.json"));
  for (const file of assets) {
    const item = media.find(item => item.key + "-en." + item.format === file);
    assert.ok(item?.en && item.de, file);
  }
  assert.match(main.split("\n\n").at(-1), /^AI Disclaimer: /);
  const german = source("docs/reichweite/Reddit.md").trim().split(/^## Deutsche Fassung.*$/m).at(-1).trim();
  for (const text of [main, german]) {
    assert.equal(text.split("\n\n").at(-2), "https://www.curseforge.com/wow/addons/hive-farm");
    assert.match(text, /\bZF\b/);
    assert.ok(text.split(/\s+/).length <= 110);
    assert.match(text, /gold per hour|Gold pro Stunde/i);
    assert.match(text, /vendor|Händler/i);
    assert.match(text, /stats|Statistiken/i);
    assert.match(text, /best times|Bestzeiten/i);
    assert.match(text, /instance limit|Instanzlimit/i);
    assert.match(text, /clams|Muscheln/i);
    assert.match(text, /disenchant|Entzaubern/i);
    assert.match(text, /Jang.thraze.*(?:cooldown|Abklingzeit).*Sul.thraze/i);
    assert.doesNotMatch(text, /Maraudon|\b\d+g\b|first screenshot|ersten Bild/i);
    assert.doesNotMatch(text, /\b(?:ich|wir|unser\w*|mein\w*|I|our|my|we)\b/i);
  }
  assert.match(german.split("\n\n").at(-1), /\bKI\b/);
  assert.match(source("docs/reichweite/Reddit.md"), /HUD previews with sample data/);
  assert.equal(bySub["r/WowUI"].asset, "ui-pace-en.png");
  assert.match(bySub["r/WowUI"].text, /example|sample/i);
  const zf = bySub["r/wowforever"];
  assert.ok(!zf.asset);
  assert.match(zf.text, /gold per hour.*run timer.*instance count/i);
  assert.match(zf.text, /clams.*disenchant.*Sul.thraze/i);
  assert.doesNotMatch(zf.text, /\b\d+g\b/);
});

test("The Reddit farm report uses confirmed cash, the actual route and the full hour", () => {
  const entry = {role:"Fury Warrior", route:"I skipped the graves and ran straight to the bosses."};
  const result = generate(entry);
  assert.match(result.titles.reddit, /Fury Warrior, Dec 19, 2026/);
  assert.ok(result.texts.reddit.includes(entry.route));
  assert.match(result.texts.reddit, /4 runs/);
  assert.match(result.texts.reddit, /5 min 06 s/);
  assert.ok(result.texts.reddit.includes("1g 2s 3c in coins + 2g 20c from vendors − 14c for repairs and supplies = 3g 2s 9c."));
  assert.doesNotMatch(result.texts.reddit, /500g|64g|https?:|undefined/);
  assert.equal(result.texts.reddit, generate({...entry, rest:"", gph:""}).texts.reddit);
  const single = generate({...entry, runs:"1", wait:"0"}).texts.reddit;
  assert.match(single, /one run/);
  assert.doesNotMatch(single, /0 min 00 s/);
  const loss = generate({...entry, runs:"0", wait:"60", loot:"0", vendor:"0"}).texts.reddit;
  assert.match(loss, /60 min 00 s/);
  assert.match(loss, /= −14c\./);
  assert.equal(generate({...entry, confirmed:false}).texts, undefined);
  assert.match(source("tools/marketing/kit.html"), /<option value="reddit">r\/woweconomy/);
});

test("Portal HTML uses public pictures only and is refused while a picture still waits for its upload", () => {
  const tool = fileURLToPath(new URL("../tools/marketing/portal.mjs", import.meta.url));
  const {pending} = JSON.parse(source("docs/curseforge/project.json"));
  if (pending.length) {
    assert.throws(() => execFileSync(process.execPath, [tool], {encoding:"utf8", stdio:"pipe"}), /Abweichende Galerie/);
    return;
  }
  const html = execFileSync(process.execPath, [tool], {encoding:"utf8"});
  assert.doesNotMatch(html, /src="art/);
  assert.match(html, /https:\/\/media\.forgecdn\.net\/attachments\/\d+\/\d+\/showcase-overview-en-/);
});
