import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const page = readFileSync(new URL("../docs/reichweite/messblatt.html", import.meta.url), "utf8");
const holder = {exports: {}};
new Function("module", page.match(/<script id="logic">([\s\S]*?)<\/script>/)[1])(holder);
const M = holder.exports;

const hour = extra => ({day: "2026-12-27", start: "19:00", end: "20:00", before: "100g", after: "150g", runs: "4", wait: "6", ...extra});

test("Amounts read the way the addon prints them, and ambiguous ones are refused", () => {
  for (const [text, value] of [["12g 34s 56c", 123456], ["1,234g 05s 06c", 12340506], ["12,3456", 123456], ["12.5", 125000],
    ["93s", 9300], ["7c", 7], ["0g", 0], ["62g", 620000], ["16g 66s*", 166600]]) assert.equal(M.copper(text), value, text);
  for (const text of ["", "1.234", "1,234", "abc", "-5", "12g 345s", "12 34"]) assert.equal(M.copper(text), null, text);
  assert.equal(M.coins(-123406), "−12g 34s 06c");
});

test("The rate uses the real time, also past midnight", () => {
  assert.equal(M.block(hour()).perHour, 500000);
  assert.equal(M.block(hour({start: "23:30", end: "00:45"})).min, 75);
  assert.equal(M.block(hour({start: "23:30", end: "00:45"})).perHour, 400000);
  assert.equal(M.block(hour({after: "90g"})).net, -100000);
});

test("Short or unfinished hours stay out of the total", () => {
  assert.equal(M.total([hour({end: "19:59"}), hour({after: ""}), {}]).n, 0);
  const t = M.total([hour(), hour({end: "20:30", after: "130g"}), hour({end: "19:30", after: "900g"})]);
  assert.deepEqual([t.n, t.net, t.min, t.perHour, t.low, t.high], [2, 800000, 150, 320000, 200000, 500000]);
});

test("The purse is checked against /hf gold after repairs and purchases", () => {
  assert.equal(M.block(hour({received: "53g", repairs: "2g", bought: "1g"})).gap, 0);
  assert.equal(M.block(hour({received: "50g", repairs: "2g"})).gap, 20000);
  assert.equal(M.block(hour()).gap, undefined);
});

test("The notes name the author and leave estimates out of the result", () => {
  const d = {role: "Warrior", realm: "EU", version: "1.5.1", route: "Bosses", blocks: [hour({unsold: "20g"}), {}, {}]};
  assert.match(M.facts(d), /50,0g pro Stunde über 60 Minuten \(50g 00s 00c\)/);
  assert.match(M.facts(d), /mit meinem eigenen Addon, HIVE Farm 1\.5\.1/);
  assert.match(M.stacks(d), /50\.0g per hour/);
  assert.match(M.stacks(d), /I make HIVE Farm/);
  assert.equal(M.facts({blocks: [{}, {}, {}]}), "Noch keine volle Stunde.");
});
