"use strict";

// Normalize project download totals to days from the same source. Keep the
// threshold in whole downloads so rounding cannot mark a near miss as a hit.
function compareDownloads(input) {
  const counts = {};
  for (const key of ["before", "after", "beforeDays", "afterDays"]) {
    const raw = String(input[key] ?? "").trim();
    const days = key.endsWith("Days");
    if (!/^\d{1,9}$/.test(raw) || (days && (+raw < 1 || +raw > 366))) {
      return {field:key, error:days ? "Gib 1 bis 366 volle Tage an." :
        "Trag die Downloads als ganze Zahl ohne Tausenderpunkte ein. Auch 0 ist möglich."};
    }
    counts[key] = Number(raw);
  }
  const {before, after, beforeDays, afterDays} = counts;
  const fmt = n => n.toLocaleString("de-DE", {maximumFractionDigits:3});
  const span = days => days === 1 ? "einem Tag" : days + " Tagen";
  const totals = `Vorher ${fmt(before)} in ${span(beforeDays)}, danach ${fmt(after)} in ${span(afterDays)}.`;
  if (beforeDays < 7 || afterDays < 7) {
    return {summary:"Noch zu wenige Tage", detail:totals +
      " Warte mit dem Vergleich, bis du auf beiden Seiten mindestens sieben vergleichbare Tage hast."};
  }
  const a = before / beforeDays, b = after / afterDays;
  const summary = `${fmt(a)} → ${fmt(b)} pro Tag`;
  if (before === 0) {
    return {summary, detail:totals + " Bei einem Startwert von null gibt es keinen Prozentvergleich."};
  }
  const target = Math.ceil(115 * before * afterDays / (100 * beforeDays));
  const delta = after * beforeDays - before * afterDays;
  const pct = Math.abs(delta) * 100 / (before * afterDays);
  const change = delta === 0 ? "Die Tagesrate ist gleich geblieben." :
    (pct < 0.001 ? "Weniger als 0,001" : fmt(pct)) + (delta > 0 ? " % mehr pro Tag." : " % weniger pro Tag.");
  const goal = `Für 15 % Zuwachs in ${afterDays} Tagen brauchst du mindestens ${fmt(target)} Downloads.`;
  return {summary, target, detail:[totals, change, goal].join(" ")};
}

if (typeof module !== "undefined" && module.exports) module.exports = compareDownloads;
