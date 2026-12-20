import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { execFileSync } from "node:child_process";
import { fileURLToPath } from "node:url";
import FarmHour from "../tools/marketing/hour.js";

const source = path => readFileSync(new URL("../" + path, import.meta.url), "utf8");
const fixture = {day:"2026-12-19", role:"Krieger", route:"Ich bin direkt zu den Bossen geritten.",
  wait:"5:06", runs:"4", loot:"1,0203", vendor:"2.002", repairs:"0.001", supplies:"0.0004",
  rest:"500", gph:"64", confirmed:true};
const generate = attrs => FarmHour.report({...fixture, ...attrs}, "2026-12-20");

test("Gold accepts comma or dot to copper accuracy, never rounded floats or ambiguous thousands", () => {
  for (const [s, n] of [["1.0203", 10203], ["0,1", 1000], [" 0 ", 0], ["0.0001", 1],
    ["99999999,9999", 999999999999]]) assert.equal(FarmHour.copper(s), n);
  for (const bad of [null, undefined, "", "-1", "1.0,2", "1e2", "4.", "1g", "0.00001", "NaN", "1 000"]) {
    assert.equal(FarmHour.copper(bad), null);
  }
  assert.equal(FarmHour.coins(-90031), "−9g 00s 31c");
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
  const names = new Set(posts.map(x => x.id));
  assert.equal(names.size, posts.length);
  assert.equal(posts[0].id, "forever");
  for (const post of posts) {
    assert.match(post.id, /^[a-z0-9-]+$/);
    assert.ok(post.name && post.group && post.place && post.guide);
    assert.equal([post.text, post.source, post.report].filter(Boolean).length, 1);
    if (post.url) assert.equal(new URL(post.url).protocol, "https:");
    if (post.report) assert.ok(generate({}).texts[post.report]);
    if (post.id.includes("reddit-")) {
      assert.match(post.url, /\/comments\/\w+\//);
      assert.match(post.text, /AI tools/);
    }
    if (post.id.startsWith("short-")) assert.ok(post.title.length <= 100 && post.asset.endsWith(".mp4"));
    assert.doesNotMatch(post.text || "", /\/hf goal|1\.1\.3|!!|—|\{\{/);
  }
});

test("Gallery pins still refer to the current artwork and produce public-only portal HTML", () => {
  const tool = fileURLToPath(new URL("../tools/marketing/portal.mjs", import.meta.url));
  const html = execFileSync(process.execPath, [tool], {encoding:"utf8"});
  assert.doesNotMatch(html, /src="art/);
  assert.match(html, /https:\/\/media\.forgecdn\.net\/attachments\/\d+\/\d+\/gallery-timer-en-/);
});
