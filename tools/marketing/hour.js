/* Currency is entered in gold. Keep the entire calculation in integer copper. */
"use strict";

const FarmHour = (() => {
  function copper(input, signed = false) {
    const m = /^(-?)(\d{1,8})(?:[,.](\d{1,4}))?$/.exec(String(input ?? "").trim());
    if (!m || (m[1] && !signed)) return null;
    const value = Number(m[2]) * 10000 + Number((m[3] || "").padEnd(4, "0"));
    return m[1] && value ? -value : value;
  }

  function coins(value, compact = false) {
    const n = Math.abs(value);
    const sign = value < 0 ? "−" : "";
    const g = Math.floor(n / 10000), s = Math.floor(n / 100) % 100, c = n % 100;
    if (compact) return sign + ([g && g + "g", s && s + "s", c && c + "c"].filter(Boolean).join(" ") || "0g");
    const unit = n => String(n).padStart(2, "0");
    return sign + g + "g " + unit(s) + "s " + unit(c) + "c";
  }

  function dateHere(now = new Date()) {
    return [now.getFullYear(), String(now.getMonth() + 1).padStart(2, "0"),
      String(now.getDate()).padStart(2, "0")].join("-");
  }

  function report(input, today = dateHere()) {
    const invalid = (field, error) => ({field, error});
    const field = key => String(input[key] ?? "").trim();
    const day = field("day");
    const date = new Date(day + "T12:00:00Z");
    if (!/^\d{4}-\d\d-\d\d$/.test(day) || !Number.isFinite(date.valueOf()) ||
        date.toISOString().slice(0, 10) !== day || day > today) {
      return invalid("day", "Wähle den Tag deiner Messung. Er darf nicht in der Zukunft liegen.");
    }
    const role = field("role");
    const route = field("route");
    if (role.length < 2 || role.length > 60) return invalid("role", "Gib deine Klasse und bei Bedarf die Spezialisierung an.");
    if (route.length < 5 || route.length > 300) return invalid("route", "Beschreib in einem Satz, welche Route du gelaufen bist.");
    const runs = field("runs");
    if (!/^[0-5]$/.test(runs)) return invalid("runs", "Wie viele der höchstens fünf neuen Instanzen hast du in der Stunde abgeschlossen?");
    const time = /^([0-5]?\d|60)(?::([0-5]\d))?$/.exec(field("wait"));
    const seconds = time && Number(time[1]) * 60 + Number(time[2] || 0);
    if (!time || seconds > 3600 || (seconds === 3600 && runs !== "0")) {
      return invalid("wait", "Gib die Wartezeit am Limit in Minuten oder als MM:SS an. Ohne Wartezeit trägst du 0 ein.");
    }
    const wait = Math.floor(seconds / 60) + " min " + String(seconds % 60).padStart(2, "0") + " s";
    const amounts = {};
    for (const [k, label] of Object.entries({loot:"Münzen", vendor:"Verkäufe", repairs:"Reparaturen",
      supplies:"Verbrauch", rest:"Restbeute", gph:"HUD-Wert"})) {
      if ((k === "rest" || k === "gph") && !field(k)) continue;
      const n = copper(field(k), k === "gph");
      if (n === null) return invalid(k, label + " bitte in Gold mit bis zu vier Nachkommastellen eintragen. 1,0203 entspricht 1g 02s 03c.");
      amounts[k] = n;
    }
    if (!input.confirmed) return invalid("confirmed", "Bestätige die Messdauer und die Herkunft der Beute, bevor du den Text übernimmst.");

    const {loot, vendor, repairs, supplies, gph, rest} = amounts;
    const cash = loot + vendor - repairs - supplies;
    const result = coins(cash);
    const stamp = day.split("-").reverse().join(".");
    const runsDE = runs === "0" ? "keinen Run beendet" : runs === "1" ? "einen Run beendet" : runs + " Runs beendet";
    const waiting = seconds ? "Am Instanzlimit habe ich " + wait + " gewartet." : "Am Instanzlimit musste ich diesmal nicht warten.";
    const sold = "Aus den Gegnern und Truhen kamen " + coins(loot) + " in Münzen. Beim Händler gab es " +
      coins(vendor) + " für Beute aus dieser Stunde.";
    const cost = "Bezahlt habe ich " + coins(repairs) + " für Reparaturen und " + coins(supplies) + " für Verbrauchsmaterial.";
    const leftover = rest === undefined ? "Unverkaufte Beute habe ich weggelassen." :
      "Der geschätzte Wert der übrigen Beute (" + coins(rest) + ") ist in der Bilanz nicht enthalten.";
    const display = gph === undefined ? "" : " Im HUD standen am Ende " + coins(gph) + " pro Stunde. Das ist die Hochrechnung der Session mit meinen Preiseinstellungen.";
    const runsEN = runs === "0" ? "I didn’t finish a run" : "I finished " + (runs === "1" ? "one run" : runs + " runs");
    const waitEN = seconds ? " and spent " + wait + " waiting to get back in." : ". No time lost to lockouts.";
    const dateEN = date.toLocaleDateString("en-US", {month:"short", day:"numeric", year:"numeric", timeZone:"UTC"});
    const titles = {
      forum:"Eine Stunde Zul’Farrak als " + role + " – wie messt ihr die Wartezeit?",
      press:"Eine Stunde Zul’Farrak als " + role + " in WoW Forever",
      reddit:"An hour in Zul’Farrak on WoW Forever (" + role + ", " + dateEN + ")",
      creator:"A question about the timer in your Zul’Farrak route"
    };
    const texts = {
      forum:[
        "Am " + stamp + " war ich als " + role + " eine Stunde in Zul’Farrak. " + route,
        "Ich habe beim ersten Eintritt die Stoppuhr gestartet und sie 60 Minuten durchlaufen lassen. In der Zeit habe ich " + runsDE +
          ". " + waiting,
        sold + " " + cost + " Meine Bilanz nach 60 Minuten war " + result + ". " + leftover,
        "Ich entwickle HIVE Farm und wollte wissen, wie viel Gold in einer echten Stunde zusammenkommt." + display +
          " Wie messt ihr das? Lasst ihr die Uhr beim Warten laufen oder fangt ihr beim nächsten Eintritt wieder an?"
      ].join("\n\n"),
      press:[
        "Hallo PlayCentral-Team,",
        "nach eurem Artikel vom 14. Dezember wollte ich wissen, wie viel Gold in einer Stunde Zul’Farrak in der Tasche landet. " +
          "Am " + stamp + " habe ich die Zeit als " + role + " mitgestoppt. " + route,
        "In den 60 Minuten vom ersten Eintritt an habe ich " + runsDE + ". " + waiting + " " +
          sold + " " + cost + " Das ergibt " + result + " für die volle Stunde. " + leftover,
        "Ich entwickle HIVE Farm für WoW Forever. Wäre die Aufteilung nach Münzen, Händler und Wartezeit etwas für eine Ergänzung zu eurem Artikel? Das ist eine einzelne Messung auf dieser Route."
      ].join("\n\n"),
      reddit:[
        "I started the clock as soon as I zoned into ZF and let it run for an hour. " + route,
        runsEN + waitEN,
        coins(loot, true) + " in coins + " + coins(vendor, true) + " from vendors − " + coins(repairs + supplies, true) +
          " for repairs and supplies = " + coins(cash, true) + ". I left unsold drops out.",
        "I work on HIVE Farm. Do you pause the timer when you hit the instance cap?",
        "We used AI tools for coding, testing and drafting this post."
      ].join("\n\n"),
      creator:[
        "Hi ATD, I work on HIVE Farm for WoW Forever. I’m comparing an hour on the clock with the rate shown during a ZF run.",
        "I timed 60 minutes from the first entry on " + day + ", with " + wait + " spent waiting for the instance limit. " +
          "Coins plus vendor sales from that hour came to " + coins(loot + vendor) + " before expenses. I left unsold drops out.",
        "In your warrior farm, do you keep the clock running while waiting for the next entry? I want to make sure I’m comparing the same thing."
      ].join("\n\n")
    };
    return {cash, loot, vendor, repairs, supplies, rest, gph, titles, texts};
  }

  return {copper, coins, dateHere, report};
})();

if (typeof module !== "undefined" && module.exports) module.exports = FarmHour;
