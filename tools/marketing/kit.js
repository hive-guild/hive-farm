"use strict";

(() => {
  const $ = id => document.getElementById(id);
  const {posts, media, answers} = JSON.parse($("data").textContent);
  const form = $("hourform");
  let language = "de";
  let activePost = posts[0].id;
  let activeArt = media[0].file;
  let currentView;
  let calculation;
  let feedbackTimer;

  function node(tag, label) {
    const el = document.createElement(tag);
    if (label) el.textContent = label;
    return el;
  }

  function link(label, url) {
    const a = node("a", label);
    a.href = url;
    if (!url.startsWith("#")) {
      a.rel = "noopener noreferrer";
      a.target = "_blank";
    }
    return a;
  }

  function announce(message) {
    clearTimeout(feedbackTimer);
    $("feedback").textContent = message;
    feedbackTimer = setTimeout(() => { $("feedback").textContent = ""; }, 3400);
  }

  answers.forEach(([question, de, en], index) => {
    const details = node("details");
    details.append(node("summary", question));
    for (const [lang, text] of Object.entries({de, en})) {
      const row = node("div");
      row.className = "line";
      const reply = node("div", text.replaceAll("`", ""));
      reply.id = "answer-" + index + lang;
      reply.lang = lang;
      reply.className = "content";
      const copy = node("button", lang.toUpperCase() + " kopieren");
      copy.dataset.copy = reply.id;
      row.append(reply, copy);
      details.append(row);
    }
    $("answers").append(details);
  });

  document.addEventListener("click", async event => {
    const button = event.target.closest("[data-copy]");
    if (!button) return;
    const source = $(button.dataset.copy);
    if (!source.textContent || source.closest("[hidden]")) return;
    try {
      await navigator.clipboard.writeText(source.textContent);
      announce("Kopiert");
    } catch {
      const range = document.createRange();
      range.selectNodeContents(source);
      const selection = window.getSelection();
      selection.removeAllRanges();
      selection.addRange(range);
      announce("Text markiert. Jetzt Strg+C oder „Kopieren“ wählen.");
    }
  });

  function selectList(id, selectId, options, target, prefix) {
    const rail = $(id);
    const select = $(selectId);
    const y = rail.scrollTop;
    rail.replaceChildren();
    select.replaceChildren();
    let group, parent = select;
    for (const opt of options) {
      if (opt.group && opt.group !== group) {
        group = opt.group;
        rail.append(node("h3", group));
        parent = node("optgroup");
        parent.label = group;
        select.append(parent);
      }
      const a = link(opt.name, "#" + prefix + "/" + opt.key);
      a.append(node("small", opt.tag));
      a.dataset.key = opt.key;
      if (opt.key === target) a.setAttribute("aria-current", "true");
      rail.append(a);
      const option = new Option(opt.name + " · " + opt.tag, opt.key);
      parent.append(option);
    }
    select.value = target;
    select.disabled = !options.length;
    select.onchange = () => { location.hash = prefix + "/" + select.value; };
    rail.scrollTop = y;
    const active = rail.querySelector("[aria-current]");
    if (active && rail.clientHeight) {
      const outer = rail.getBoundingClientRect();
      const bounds = active.getBoundingClientRect();
      if (bounds.top < outer.top || bounds.bottom > outer.bottom) rail.scrollTop += bounds.top - outer.top - 20;
    }
  }

  function renderPosts() {
    const q = $("filter").value.trim().toLowerCase();
    const matches = posts.filter(x => [x.name, x.group, x.place, x.title, x.text, x.guide, x.lang]
      .some(value => value && value.toLowerCase().includes(q)));
    const post = matches.find(x => x.id === activePost) || matches[0];
    selectList("targetlist", "targetselect", matches.map(x =>
      ({name:x.name, group:x.group, key:x.id, tag:x.lang})), post?.id, "beitraege");
    $("count").textContent = matches.length + " von " + posts.length + " Zielen";
    $("empty").hidden = !!post;
    $("post").hidden = !post;
    if (!post) return;
    activePost = post.id;
    $("when").textContent = post.when + " · " + post.lang;
    $("destination").textContent = post.name;
    $("place").textContent = post.place;
    $("guidance").textContent = post.guide;
    $("visit").hidden = !post.url;
    if (post.url) $("visit").href = post.url;
    else $("visit").removeAttribute("href");
    $("links").replaceChildren(...Object.entries(post.links || {}).map(([title, url]) => link(title, url)));
    $("scheduled").hidden = !post.report;
    $("copyarea").hidden = !!post.report;
    if (post.report) $("goform").href = "#stunde/" + post.report;
    $("posttitle").hidden = !post.title;
    $("headline").textContent = post.title || "";
    $("copytext").textContent = post.text || "";
    $("headline").lang = $("copytext").lang = post.lang.toLowerCase();
    $("textlabel").textContent = post.id === "curseforge" ? "Kurztext" : post.id === "github" ? "Description" : "Text";
    $("length").textContent = (post.text || "").length + " Zeichen";
    $("raw").href = post.file || "#";
    const box = $("postasset");
    box.replaceChildren();
    const assets = post.assets || [];
    box.classList.toggle("gallery", assets.length > 1);
    for (const [index, file] of assets.entries()) {
      const art = media.find(x => x.file === file);
      const a = link("", "#motive/" + art.file);
      const thumb = node("img");
      thumb.alt = "";
      thumb.src = "medien/" + (art.format === "mp4" ? "story-" + art.lang + ".png" : art.file);
      const label = assets.length > 1 ? (index + 1) + ". " + art.name : art.file + " · Motiv und Bildtext →";
      a.append(thumb, node("span", label));
      box.append(a);
    }
  }

  function renderArt(file) {
    const chosen = media.find(x => x.file === file) || media[0];
    if (chosen.lang !== "alle") language = chosen.lang;
    activeArt = chosen.file;
    for (const btn of document.querySelectorAll("[data-lang]")) {
      btn.setAttribute("aria-pressed", String(btn.dataset.lang === language));
    }
    const available = media.filter(x => x.lang === "alle" || x.lang === language);
    selectList("medialist", "mediaselect", available.map(x =>
      ({name:x.name, key:x.file, tag:x.format.toUpperCase()})), activeArt, "motive");
    $("artname").textContent = chosen.name;
    $("artmeta").textContent = chosen.width + " × " + chosen.height + " px · " + chosen.use;
    $("saveart").href = "medien/" + chosen.file;
    $("alt").textContent = chosen[language];
    $("alt").lang = language;
    const video = chosen.format === "mp4";
    $("subtitles").hidden = !video;
    const src = "medien/" + chosen.file;
    const element = node(video ? "video" : "img");
    element.src = src;
    if (video) {
      element.controls = true;
      element.playsInline = true;
      element.preload = "metadata";
      element.poster = "medien/story-" + language + ".png";
      element.setAttribute("aria-label", chosen[language]);
      $("subtitles").href = src.replace(".mp4", ".srt");
      $("picture").replaceChildren(element);
    } else {
      element.alt = chosen[language];
      element.lang = language;
      const full = link("", src);
      full.append(element);
      $("picture").replaceChildren(full);
    }
  }

  $("filter").oninput = renderPosts;
  for (const button of document.querySelectorAll("[data-lang]")) {
    button.onclick = () => {
      language = button.dataset.lang;
      const art = media.find(x => x.file === activeArt);
      const next = media.find(x => x.key === art.key && x.format === art.format && x.lang === language);
      if (next && next.file !== activeArt) location.hash = "motive/" + next.file;
      else renderArt(activeArt);
    };
  }

  function showReport() {
    const channel = $("channel").value;
    const target = posts.find(x => x.report === channel);
    $("report").hidden = !calculation;
    $("subject").textContent = calculation?.titles[channel] || "";
    $("reporttext").textContent = calculation?.texts[channel] || "";
    $("subject").lang = $("reporttext").lang = target.lang.toLowerCase();
    $("reportlink").href = "#beitraege/" + target.id;
  }

  function clearReport() {
    calculation = null;
    $("cash").textContent = "Noch keine Bilanz";
    $("cash").classList.remove("loss");
    $("validation").classList.remove("error");
    $("validation").textContent = "Die Hochrechnung aus dem HUD und die übrige Beute fließen hier nicht ein.";
    for (const field of form.querySelectorAll("[aria-invalid]")) field.removeAttribute("aria-invalid");
    showReport();
  }

  form.elements.day.max = FarmHour.dateHere();
  form.addEventListener("input", event => {
    if (event.target.name !== "confirmed") form.elements.confirmed.checked = false;
    clearReport();
  });
  form.onsubmit = event => {
    event.preventDefault();
    clearReport();
    const data = Object.fromEntries(new FormData(form));
    const result = FarmHour.report(data);
    if (result.error) {
      $("validation").classList.add("error");
      $("validation").textContent = result.error;
      const field = form.elements[result.field];
      field.setAttribute("aria-invalid", "true");
      field.focus();
      announce(result.error);
      return;
    }
    calculation = result;
    $("cash").textContent = FarmHour.coins(result.cash);
    $("cash").classList.toggle("loss", result.cash < 0);
    $("validation").textContent = "In 60 Minuten nach bezahlten Kosten. Unverkaufte Beute bleibt separat.";
    showReport();
    if (window.innerWidth <= 830) $("cash").scrollIntoView({block:"start"});
  };
  $("channel").onchange = showReport;
  const reach = $("reachform");
  function clearComparison() {
    $("rate").textContent = $("ratenote").textContent = "";
    $("ratenote").classList.remove("error");
    for (const field of reach.querySelectorAll("[aria-invalid]")) field.removeAttribute("aria-invalid");
  }
  reach.oninput = clearComparison;
  reach.onsubmit = event => {
    event.preventDefault();
    clearComparison();
    const result = compareDownloads(Object.fromEntries(new FormData(reach)));
    if (result.error) {
      const field = reach.elements[result.field];
      field.setAttribute("aria-invalid", "true");
      field.focus();
      $("ratenote").classList.add("error");
      $("ratenote").textContent = result.error;
      return;
    }
    $("rate").textContent = result.summary;
    $("ratenote").textContent = result.detail;
  };
  $("savereport").onclick = () => {
    if (!calculation) return;
    const data = Object.fromEntries(new FormData(form));
    const record = [
      "HIVE Farm · WoW Forever · 60 Minuten in Zul’Farrak", data.day, data.role, data.route,
      "Volle Runs  " + data.runs, "Wartezeit am Limit  " + data.wait + (data.wait.includes(":") ? " (min:s)" : " min"),
      "Münzen  " + FarmHour.coins(calculation.loot), "Händler  " + FarmHour.coins(calculation.vendor),
      "Reparatur  " + FarmHour.coins(calculation.repairs), "Verbrauch  " + FarmHour.coins(calculation.supplies),
      "Bilanz  " + FarmHour.coins(calculation.cash),
      "Unverkaufte Beute  " + (data.rest || "ohne Angabe") + (data.rest ? "g geschätzt" : ""),
      "HUD  " + (data.gph ? data.gph + "g/h" : "ohne Angabe"),
      "", $("subject").textContent, "", $("reporttext").textContent, ""
    ].join("\n");
    const a = node("a");
    a.href = URL.createObjectURL(new Blob([record], {type:"text/plain;charset=utf-8"}));
    a.download = "HIVE-Farm-ZF-" + data.day + "-" + $("channel").value + ".txt";
    a.click();
    setTimeout(() => URL.revokeObjectURL(a.href), 1500);
  };

  function route() {
    const [requested, key] = location.hash.slice(1).split("/");
    const view = ["beitraege", "motive", "stunde", "plan", "addon"].includes(requested) ? requested : "beitraege";
    if (view !== "motive") $("picture").querySelector("video")?.pause();
    for (const el of document.querySelectorAll(".view")) el.hidden = el.id !== view;
    for (const a of document.querySelectorAll("nav a")) {
      if (a.hash === "#" + view) a.setAttribute("aria-current", "page");
      else a.removeAttribute("aria-current");
    }
    if (view === "beitraege") {
      if (key || currentView !== view) $("filter").value = "";
      if (key) activePost = key;
      renderPosts();
    } else if (view === "motive") renderArt(key || activeArt);
    else if (view === "stunde") {
      if (posts.some(x => x.report && x.report === key)) $("channel").value = key;
      showReport();
    }
    if (currentView && currentView !== view) window.scrollTo(0, 0);
    if (key && view === "beitraege" && currentView !== view) $("post").scrollIntoView({block:"start"});
    currentView = view;
  }
  // Skipping the navigation must keep the active view and form in place.
  document.querySelector(".skip").onclick = event => {
    event.preventDefault();
    $("inhalt").focus();
    $("inhalt").scrollIntoView();
  };
  window.addEventListener("hashchange", route);
  route();
})();
