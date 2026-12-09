// Charts and map for "The Yemeni Coffee Map". Data: us-states.json, cafes.json, forecast.json, results.json.
// Uses the site's own d3; no tiles and no outside requests. Charts redraw at the real pixel width, so text keeps its size.
(function () {
  "use strict";
  const $ = (s, r) => (r || document).querySelector(s);
  const $$ = (s, r) => Array.from((r || document).querySelectorAll(s));
  const css = n => getComputedStyle(document.documentElement).getPropertyValue(n).trim();
  const fmt = (x, d) => (x < 0 ? "−" : "") + Math.abs(x).toFixed(d === undefined ? 3 : d);
  const MODELS = {
    base:     { name: "Other Arab ancestry (baseline)", short: "Baseline: Other Arab ancestry", shortN: "Ancestry baseline", color: "--base", sym: "square" },
    base_pop: { name: "Population alone", short: "Population alone", color: "--pop", sym: "triangle" },
    glm:      { name: "Hazard logit", short: "Hazard logit", color: "--logit", sym: "circle" },
    xgb:      { name: "Boosted trees", short: "Boosted trees", color: "--trees", sym: "diamond" },
    glm_year: { name: "Hazard logit plus linear year (extra variant)", short: "Logit + linear year", sub: "extra variant", color: "--logit", sym: "circle", hollow: true },
    glm_ic:   { name: "Interval-censored logit (extra variant)", short: "Interval-censored logit", shortN: "Interval-censored", sub: "extra variant", color: "--logit", sym: "cross", hollow: true }
  };
  const SYM = { circle: d3.symbolCircle, square: d3.symbolSquare, diamond: d3.symbolDiamond, triangle: d3.symbolTriangle, cross: d3.symbolCross };
  const SYMSIZE = { circle: 84, square: 76, diamond: 120, triangle: 90, cross: 100 };
  const METRICS = [
    { k: "p20", title: "Precision at 20", d: 3 },
    { k: "brier", title: "Brier score (lower is better)", d: 4 },
    { k: "auc", title: "AUC", d: 3 }
  ];

  // ---- helpers ----
  function watch(el, draw) {
    let last = 0;
    // widths under 200px are transient (hidden or mid-resize), so keep the last drawing
    const run = () => { const w = Math.floor(el.clientWidth); if (w >= 200 && w !== last) { last = w; draw(w); } };
    run();
    if (window.ResizeObserver) new ResizeObserver(run).observe(el); else window.addEventListener("resize", run);
  }
  function svgIn(el, w, h) {
    d3.select(el).selectAll("svg").remove();
    return d3.select(el).insert("svg", ":first-child").attr("viewBox", `0 0 ${w} ${h}`).attr("width", w).attr("height", h);
  }
  function makeTip(host) {
    const t = document.createElement("div");
    t.className = "mm-tip"; t.hidden = true; t.setAttribute("role", "status");
    host.appendChild(t);
    document.addEventListener("pointerdown", ev => { if (!ev.target.closest || !ev.target.closest(".yc-hit, .hit")) t.hidden = true; });
    return {
      show(ev, title, lines) {
        t.replaceChildren();
        const s = document.createElement("strong"); s.textContent = title; t.appendChild(s);
        (lines || []).forEach(l => { const p = document.createElement("span"); p.textContent = l; t.appendChild(p); });
        t.hidden = false;
        const box = host.getBoundingClientRect();
        let x = ev.clientX - box.left + 12, y = ev.clientY - box.top + 12;
        x = Math.max(4, Math.min(x, box.width - t.offsetWidth - 4));
        if (y + t.offsetHeight > box.height) y = ev.clientY - box.top - t.offsetHeight - 12;
        t.style.left = x + "px"; t.style.top = Math.max(2, y) + "px";
      },
      hide() { t.hidden = true; }
    };
  }
  // pointer handlers: hover on a mouse, tap on a touch screen
  function hover(sel, tip, content) {
    sel.on("pointerenter pointermove pointerdown", function (ev, d) {
      const c = content(d); tip.show(ev, c[0], c.slice(1));
      d3.select(this.parentNode).classed("is-hover", true);
    }).on("pointerleave", function (ev) {
      d3.select(this.parentNode).classed("is-hover", false);
      if (ev.pointerType !== "touch") tip.hide();
    });
  }
  function tableRegions() {
    const regions = Array.from(document.querySelectorAll(".table-responsive"));
    const label = el => {
      const cap = el.querySelector("caption"), sum = el.closest("details") && el.closest("details").querySelector("summary");
      return ((cap && cap.textContent.trim()) || (sum && sum.textContent.trim()) || "Table").replace(/\s+/g, " ").slice(0, 110);
    };
    const check = () => regions.forEach(el => {
      if (el.scrollWidth > el.clientWidth + 1) { el.setAttribute("tabindex", "0"); el.setAttribute("role", "region"); el.setAttribute("aria-label", label(el) + " (scrolls sideways)"); }
      else { el.removeAttribute("tabindex"); el.removeAttribute("role"); el.removeAttribute("aria-label"); }
    });
    check();
    window.addEventListener("resize", check);
    document.querySelectorAll("details").forEach(d => d.addEventListener("toggle", check));
  }
  function marker(g, model, size) {
    const m = MODELS[model], col = css(m.color);
    // hollow markers get their outline from CSS (.dot.hollow), because the .dot rule beats stroke attributes
    return g.append("path").attr("class", m.hollow ? "dot hollow" : "dot")
      .attr("d", d3.symbol().type(SYM[m.sym]).size((size || SYMSIZE[m.sym]))())
      .attr("fill", m.hollow ? css("--surface") : col);
  }
  function keyHTML(el, models) {
    el.replaceChildren();
    models.forEach(m => {
      const s = document.createElement("span");
      const ns = "http://www.w3.org/2000/svg";
      const svg = document.createElementNS(ns, "svg"); svg.setAttribute("viewBox", "-8 -8 16 16"); svg.setAttribute("aria-hidden", "true");
      const p = document.createElementNS(ns, "path");
      p.setAttribute("d", d3.symbol().type(SYM[MODELS[m].sym]).size(SYMSIZE[MODELS[m].sym])());
      const col = css(MODELS[m].color);
      p.setAttribute("fill", MODELS[m].hollow ? css("--surface") : col); p.setAttribute("stroke", col); p.setAttribute("stroke-width", MODELS[m].hollow ? 2 : 1);
      svg.appendChild(p); s.appendChild(svg); s.appendChild(document.createTextNode(MODELS[m].name));
      el.appendChild(s);
    });
  }

  Promise.all(["us-states.json", "cafes.json", "forecast.json", "results.json"].map(f =>
    fetch(f).then(r => { if (!r.ok) throw new Error(f + " " + r.status); return r.json(); })))
    .then(([states, cafes, fc, res]) => {
      mapChart(states, cafes, fc, res);
      rankChart(fc);
      hits(res);
      backtest(res);
      tableRegions();
      ["pooled", "oot"].forEach(w => levels(res, w));
      ["main", "extra"].forEach(s => gaps(res, s));
      calibration(res);
      underbars(res);
      importance(res);
      openHashTarget();
    })
    .catch(err => {
      console.error(err);
      $$(".yc-plot").forEach(el => { el.innerHTML = '<p class="ma-widget-error">The chart could not load. Try reloading the page; the tables on this page have the same numbers.</p>'; });
    });

  // ---------------------------------------------------------------- map
  function rewind(f) {   // d3 wants clockwise exterior rings; flip a feature that comes out as the complement
    if (d3.geoArea(f) <= 2 * Math.PI) return f;
    const flip = rings => rings.map(r => r.slice().reverse());
    const g = f.geometry;
    g.coordinates = g.type === "Polygon" ? flip(g.coordinates) : g.coordinates.map(flip);
    return f;
  }
  function mapChart(states, pts, fc, res) {
    const root = $("#yc-map"), box = $(".mm-map", root);
    states.features.forEach(rewind);
    const STATUS = { open: "open", coming_soon: "coming soon", closed: "closed (inferred from older captures)" };
    const F = { g: new Set(["chain", "other"]), st: new Set(["open", "coming_soon"]), fc: false };
    const order = { closed: 0, coming_soon: 1, open: 2 };
    const data = pts.slice().sort((a, b) => order[a.st] - order[b.st]);
    const tip = makeTip(box);

    // buttons: counts are map points
    $$(".mm-btn[data-key]", root).forEach(btn => {
      const key = btn.dataset.key, val = btn.dataset.val;
      if (key !== "fc") {
        const n = pts.filter(p => p[key] === val).length;
        btn.textContent = btn.textContent + " (" + n + ")";
      }
      btn.addEventListener("click", () => {
        const on = btn.getAttribute("aria-pressed") !== "true";
        btn.setAttribute("aria-pressed", on);
        if (key === "fc") F.fc = on; else (on ? F[key].add(val) : F[key].delete(val));
        apply();
      });
    });

    // side panel: venues by chain and by state, counts for every row of the dataset
    const barMax = Math.max(d3.max(res.kinds, d => d.n), d3.max(res.states, d => d.all));   // one scale for both lists
    function fillBars(sel, items) {
      const max = barMax;
      $(sel, root).replaceChildren(...items.map(d => {
        const row = document.createElement("div"); row.className = "mm-bar" + (d.sep ? " sep" : "") + (d.pool ? " pool" : "");
        row.innerHTML = '<span class="mm-bar-label"></span><span class="mm-bar-track"><span class="mm-bar-fill"></span></span><span class="mm-bar-val"></span>';
        row.children[0].textContent = d.k; row.children[2].textContent = d.n;
        row.querySelector(".mm-bar-fill").style.width = Math.min(100, 100 * d.n / max) + "%";
        return row;
      }));
    }
    const firstOther = res.kinds.findIndex(d => d.k === "Small multi-site groups" || d.k === "Independents");
    fillBars("#mm-chain", res.kinds.map((d, i) => ({ k: d.k, n: d.n, sep: i === firstOther })));
    const TOP_STATES = 8, topSt = res.states.slice(0, TOP_STATES), restSt = res.states.slice(TOP_STATES);
    const stItems = topSt.map(d => ({ k: d.name, n: d.all }));
    if (restSt.length) stItems.push({ k: restSt.length + " other " + (restSt.length === 1 ? "state" : "states"), n: d3.sum(restSt, d => d.all), sep: true, pool: true });
    fillBars("#mm-state", stItems);

    let svg, dotsSel, metroSel, draftNote;
    function apply() {
      if (!svg) return;
      const vis = d => F.g.has(d.g) && F.st.has(d.st);
      dotsSel.style("display", d => vis(d) ? null : "none");
      metroSel.style("display", F.fc ? null : "none");
      if (draftNote) draftNote.style("display", F.fc ? null : "none");
      const live = $("#yc-map-status");
      if (live) live.textContent = `Showing ${data.filter(vis).length} of the ${data.length} venues that have a map point (the dataset has ${res.growth.total}).` + (F.fc ? " The draft top 20 metro areas are also shown." : "");
      drawKey();
    }
    function drawKey() {
      const k = $("#yc-map-key"), ns = "http://www.w3.org/2000/svg";
      // two groups: shape tells the venue type (neutral gray), fill tells the status
      const items = [["label", "", "Shape"], ["circle", "shape", "Chain store"], ["square", "shape", "Independent or small group"],
        ["label", "", "Status"], ["circle", "open", "Open"], ["circle", "coming_soon", "Coming soon"]];
      if (F.st.has("closed")) items.push(["circle", "closed", "Closed (inferred from older captures)"]);
      if (F.fc) items.push(["diamond", "metro", "Draft top 20 metro area (not released; the tooltip gives its rank)"]);
      k.replaceChildren();
      let grp;
      const newGrp = () => { grp = document.createElement("span"); grp.className = "kgrp"; k.appendChild(grp); };
      items.forEach(([shape, st, text]) => {
        const s = document.createElement("span");
        if (st === "metro") newGrp();
        if (shape === "label") { newGrp(); s.className = "key-lbl"; s.textContent = text; grp.appendChild(s); return; }
        const svg = document.createElementNS(ns, "svg");
        svg.setAttribute("viewBox", "-8 -8 16 16"); svg.setAttribute("aria-hidden", "true");
        const p = document.createElementNS(ns, "path");
        p.setAttribute("d", d3.symbol().type(SYM[shape]).size(shape === "diamond" ? 150 : 90)());
        const navy = css("--navy");
        if (st === "metro") { p.setAttribute("fill", css("--gold")); p.setAttribute("stroke", css("--ink")); p.setAttribute("stroke-width", 1.5); }
        else if (st === "shape") { p.setAttribute("fill", css("--muted")); p.setAttribute("stroke", css("--muted")); }
        else if (st === "open") { p.setAttribute("fill", navy); p.setAttribute("stroke", navy); }
        else if (st === "coming_soon") { p.setAttribute("fill", css("--surface")); p.setAttribute("stroke", navy); p.setAttribute("stroke-width", 2); }
        else { p.setAttribute("fill", css("--surface")); p.setAttribute("stroke", css("--muted")); p.setAttribute("stroke-width", 1.6); p.setAttribute("stroke-dasharray", "2.5 2"); }
        svg.appendChild(p); s.appendChild(svg); s.appendChild(document.createTextNode(text)); grp.appendChild(s);
      });
    }

    watch(box, w => {
      const h = Math.round(w * (w < 520 ? 0.66 : 0.62));
      svg = svgIn(box, w, h).attr("role", "presentation");
      const proj = d3.geoAlbersUsa().fitExtent([[4, 4], [w - 4, h - 4]], states);
      const path = d3.geoPath(proj);
      const zg = svg.append("g");
      zg.append("g").selectAll("path").data(states.features).join("path").attr("class", "yc-state").attr("d", path);
      const r = w < 520 ? 3.6 : 4.6;
      const shown = data.map(p => ({ ...p, xy: proj([p.x, p.y]) })).filter(p => p.xy);
      const gs = zg.append("g").selectAll("g").data(shown).join("g")
        .attr("class", d => "yc-pt " + d.st).attr("transform", d => `translate(${d.xy[0]},${d.xy[1]})`);
      gs.each(function (d) {
        const g = d3.select(this);
        if (d.g === "chain") g.append("circle").attr("class", "sym").attr("r", r);
        else g.append("rect").attr("class", "sym").attr("x", -r * .92).attr("y", -r * .92).attr("width", r * 1.84).attr("height", r * 1.84);
        g.append("circle").attr("class", "yc-hit").attr("r", Math.max(r + 5, 11));
      });
      hover(gs.selectAll(".yc-hit"), tip, d => [d.n, `${d.c || "City not listed"}, ${d.s}`, `${d.g === "chain" ? "Chain store" : "Independent or small group"}, ${STATUS[d.st] || d.st}`]);
      dotsSel = gs;
      const ms = zg.append("g").selectAll("g").data(fc.metros.map(m => ({ ...m, xy: proj([m.x, m.y]) })).filter(m => m.xy)).join("g")
        .attr("class", "yc-metro").attr("transform", d => `translate(${d.xy[0]},${d.xy[1]})`);
      ms.append("path").attr("class", "sym").attr("d", d3.symbol().type(d3.symbolDiamond).size(w < 520 ? 60 : 230)());
      if (w >= 520) ms.append("text").attr("text-anchor", "middle").attr("dy", "0.35em").attr("pointer-events", "none").text(d => d.rank);
      draftNote = svg.append("text").attr("class", "draft-note").attr("x", 6).attr("y", 16).text("Draft ranking, not a prediction");
      ms.append("circle").attr("class", "yc-hit").attr("r", 12);
      hover(ms.selectAll(".yc-hit"), tip, d => [`Draft rank ${d.rank}: ${d.title}`, `Hazard logit ${d.glm.toFixed(3)}, ancestry rank ${d.base_rank}`, d.announced ? "Chain store listed as coming soon" : "No chain store listed", "Draft, not released"]);
      metroSel = ms;
      // zoom: symbols keep their size, state borders keep their width
      let k = 1;
      const place = sel => sel.attr("transform", d => `translate(${d.xy[0]},${d.xy[1]}) scale(${1 / k})`);
      const zoom = d3.zoom().scaleExtent([1, 40]).translateExtent([[0, 0], [w, h]]).extent([[0, 0], [w, h]])
        .filter(ev => ev.type === "wheel" ? (ev.ctrlKey || ev.metaKey) : ev.type === "touchstart" ? (ev.touches.length > 1 || k > 1) : !ev.button)
        .on("zoom", ev => {
          k = ev.transform.k;
          zg.attr("transform", ev.transform);
          place(gs); place(ms);
          svg.style("touch-action", k > 1 ? "none" : "pan-y");
          box.classList.toggle("is-zoomed", k > 1.01);
        });
      svg.call(zoom).on("dblclick.zoom", null).style("touch-action", "pan-y");
      const zoomTo = (lon, lat, z) => {
        const xy = proj([lon, lat]); if (!xy) return;
        svg.transition().duration(650).call(zoom.transform, d3.zoomIdentity.translate(w / 2, h / 2).scale(z).translate(-xy[0], -xy[1]));
      };
      $$(".mm-zoom", root).forEach(b => { b.onclick = () => {
        const a = b.dataset.zoom;
        if (a === "in") svg.transition().duration(300).call(zoom.scaleBy, 2);
        else if (a === "out") svg.transition().duration(300).call(zoom.scaleBy, 0.5);
        else if (a === "reset") svg.transition().duration(500).call(zoom.transform, d3.zoomIdentity);
        else { const [lon, lat, z] = a.split(",").map(Number); zoomTo(lon, lat, z); }
      }; });
      apply();
    });
  }

  // ---------------------------------------------------------------- rank chart (dumbbell)
  function rankChart(fc) {
    const el = $('[data-chart="rank"]');
    const tip = makeTip(el);
    const rows = fc.metros, K = fc.k;
    watch(el, w => {
      const narrow = w < 520, rowH = narrow ? 26 : 28, top = 30;
      const cRank = 22, cName = 34, cBase = narrow ? w - 96 : Math.min(w - 260, 420), cDiff = cBase + (narrow ? 34 : 52);
      const h = top + rows.length * rowH + 8;
      const svg = svgIn(el, w, h), g = svg.append("g");
      g.append("text").attr("class", "panel-t").attr("x", cName).attr("y", 16).text("Metro area");
      g.append("text").attr("class", "panel-t").attr("x", cBase).attr("text-anchor", "end").attr("y", 16).text(narrow ? "Ancestry" : "Ancestry rank");
      g.append("text").attr("class", "panel-t").attr("x", cDiff).attr("y", 16).text(narrow ? "Move" : "Model vs. ancestry");
      const row = g.selectAll(".row").data(rows).join("g").attr("class", "row").attr("transform", (d, i) => `translate(0,${top + i * rowH + rowH / 2})`);
      row.filter((d, i) => i % 2 === 0).append("rect").attr("class", "band").attr("x", 0).attr("width", w).attr("y", -rowH / 2).attr("height", rowH);
      row.append("text").attr("class", "row-lbl").attr("x", cRank).attr("text-anchor", "end").attr("dy", "0.32em").text(d => d.rank);
      row.append("text").attr("class", "row-lbl").attr("x", cName).attr("dy", "0.32em").attr("opacity", d => d.share < 1 ? 0.6 : 1)
        .each(function (d) { fitText(d3.select(this), [d.label + (d.ct ? " *" : ""), d.label.split(",")[0] + (d.ct ? " *" : "")], cBase - cName - 50); });
      row.append("text").attr("class", "ax-tick").attr("x", cBase).attr("text-anchor", "end").attr("dy", "0.32em").text(d => d.base_rank);
      row.append("text").attr("class", "ax-tick").attr("x", cDiff).attr("dy", "0.32em")
        .attr("fill", d => d.base_rank - d.rank >= 10 ? css("--logit") : css("--muted"))
        .text(d => { const m = d.base_rank - d.rank; return m === 0 ? "same" : (m > 0 ? "▲ " + m + (narrow ? "" : " higher") : "▼ " + (-m) + (narrow ? "" : " lower")); });
      row.append("rect").attr("class", "hit").attr("x", 0).attr("width", w).attr("y", -rowH / 2).attr("height", rowH);
      hover(row.selectAll(".hit"), tip, d => [`${d.rank}. ${d.title}`,
        `Hazard-logit rank ${d.rank}; rank by Other Arab ancestry ${d.base_rank}`,
        `Scores (a rank, not a probability): logit ${d.glm.toFixed(3)}, trees ${d.xgb.toFixed(3)}`,
        `In the top ${K} in ${Math.round(d.share * 100)}% of date draws`,
        (d.ct ? "Connecticut: earlier training years use approximated data. " : "") + (d.announced ? "Chain store listed as coming soon." : "")].filter(Boolean));
    });
  }

  // ---------------------------------------------------------------- rolling backtest diagram
  function backtest(res) {
    const el = $('[data-chart="backtest"]');
    const o = res.origins, y0 = res.years[0].year, y1 = res.years[res.years.length - 1].year;
    const years = d3.range(y0, y1 + 1);
    watch(el, w => {
      const narrow = w < 520, labW = narrow ? 124 : 200, rowH = 36, top = 26, h = top + o.length * rowH + (narrow ? 90 : 44);
      const svg = svgIn(el, w, h);
      const cw = (w - labW - 2) / years.length;
      const defs = svg.append("defs");
      const pat = defs.append("pattern").attr("id", "yc-hatch").attr("width", 6).attr("height", 6).attr("patternUnits", "userSpaceOnUse").attr("patternTransform", "rotate(45)");
      pat.append("rect").attr("width", 6).attr("height", 6).attr("fill", css("--gold"));
      pat.append("line").attr("x1", 0).attr("x2", 0).attr("y1", 0).attr("y2", 6).attr("stroke", css("--surface")).attr("stroke-width", 2.5);
      // on a phone, label every second year so the labels do not run together
      svg.selectAll(".yr").data(years.filter(d => !narrow || (d - y0) % 2 === 0)).join("text").attr("class", "ax-tick").attr("text-anchor", "middle")
        .attr("x", d => labW + (d - y0 + .5) * cw).attr("y", top - 8).text(d => narrow ? "’" + String(d).slice(2) : d);
      o.forEach((r, i) => {
        const g = svg.append("g").attr("transform", `translate(0,${top + i * rowH})`);
        const last = i === o.length - 1, testEnd = last ? y1 : o[i + 1].origin;
        g.append("text").attr("class", "row-lbl").attr("x", labW - 10).attr("text-anchor", "end").attr("y", 13).text((narrow ? "Trained to " : "Trained through ") + r.origin);
        g.append("text").attr("class", "row-lbl sub").attr("x", labW - 10).attr("text-anchor", "end").attr("y", 29)
          .text(narrow ? `${r.train} learned · ${r.test} tested` : `${r.train} first cafes learned · ${r.test} tested`);
        years.forEach(y => {
          const train = y <= r.origin, test = y > r.origin && y <= testEnd;
          const cell = g.append("rect").attr("x", labW + (y - y0) * cw + 1).attr("y", 2).attr("width", Math.max(1, cw - 2)).attr("height", rowH - 10).attr("rx", 3);
          if (train) cell.attr("class", "train");
          else if (test) cell.attr("fill", (last && y === y1) ? "url(#yc-hatch)" : css("--gold"));
          else cell.attr("fill", css("--grid")).attr("stroke", css("--rule")).attr("stroke-width", 1);
        });
        if (last) g.append("text").attr("class", "ax-tick").attr("x", labW + (r.origin + 1 - y0) * cw + 6).attr("y", rowH + 8).text("");
      });
      const by = top + o.length * rowH + 6;
      const items = [["train", "Years the model learned from"], ["test", "Years it was tested on"], ["partial", y1 + " is a partial year"]];
      // key: one row beside the labels on wide screens, one item per row on phones
      const kx0 = narrow ? 4 : labW;
      const kg = svg.append("g").attr("transform", `translate(${kx0},${by + 6})`);
      let kx = 0, ky = 0;
      items.forEach(([t, label], i) => {
        if (narrow) ky = i * 22;
        const rect = kg.append("rect").attr("y", ky).attr("width", 14).attr("height", 14).attr("rx", 3);
        if (t === "train") rect.attr("class", "train"); else if (t === "test") rect.attr("fill", css("--gold")); else rect.attr("fill", "url(#yc-hatch)");
        const tx = kg.append("text").attr("class", "ax-tick").attr("y", ky + 11).text(label);
        const tw = tx.node().getComputedTextLength();
        // wrap to a new key row when the item would pass the right edge
        if (!narrow && kx > 0 && kx0 + kx + 20 + tw > w) { kx = 0; ky += 22; rect.attr("y", ky); tx.attr("y", ky + 11); }
        rect.attr("x", kx); tx.attr("x", kx + 20);
        if (!narrow) kx += 20 + tw + 18;
      });
      if (!narrow && ky > 0) svg.attr("height", h + ky).attr("viewBox", `0 0 ${w} ${h + ky}`);
    });
  }

  // ---------------------------------------------------------------- score and gap panels
  function panelLayout(w, rowsN, extra, rowH0) {
    const wide = w >= 640;
    const labW = wide ? 184 : Math.min(128, Math.round(w * .34));
    const rowH = rowH0 || 28, head = 26, axis = 28 + (extra || 0), gapRow = 10;
    const panelH = head + rowsN * rowH + gapRow + axis;
    const panels = wide
      ? METRICS.map((m, i) => ({ m, x0: labW + i * ((w - labW) / 3) + 10, w: Math.max(40, (w - labW) / 3 - 56), y0: 0 }))
      : METRICS.map((m, i) => ({ m, x0: labW + 8, w: Math.max(40, w - labW - 38), y0: i * panelH }));
    return { wide, labW, rowH, head, axis, gapRow, panelH, panels, height: wide ? panelH : panelH * 3 };
  }
  // use the first candidate wording that fits maxW (the last is used regardless)
  function fitText(sel, cands, maxW) { for (const c of cands) { sel.text(c); if (sel.node().getComputedTextLength() <= maxW) return; } }
  // tick count follows the panel's pixel width, so labels never run together
  const tickN = p => Math.max(2, Math.min(5, Math.floor(p.w / 56)));
  function rowY(L, i, sensitivityStart) { return L.head + i * L.rowH + (i >= sensitivityStart ? L.gapRow : 0) + L.rowH / 2; }
  function rowLabels(g, L, models, p, sensitivityStart) {
    models.forEach((m, i) => {
      const y = p.y0 + rowY(L, i, sensitivityStart), M = MODELS[m];
      const t = g.append("text").attr("class", "row-lbl").attr("x", L.labW - 4).attr("text-anchor", "end").attr("y", y).attr("dy", M.sub ? "-0.3em" : "0.32em").text(L.wide ? M.short : (M.shortN || M.short));
      if (M.sub) g.append("text").attr("class", "row-lbl sub").attr("x", L.labW - 4).attr("text-anchor", "end").attr("y", y).attr("dy", "1.2em").text("(" + M.sub + ")");
    });
  }

  function levels(res, win) {
    const el = $(`[data-chart="levels"][data-window="${win}"]`);
    const W = win === "pooled" ? "all_2021_26" : "oot_2024_26";
    const info = res.windows[win];
    const models = ["base", "base_pop", "glm", "xgb", "glm_year"], sens = 4;
    const tip = makeTip(el);
    const get = (m, k) => res.metrics.find(r => r.window === W && r.model === m && r.metric === k);
    watch(el, w => {
      const L = panelLayout(w, models.length, 12);
      const svg = svgIn(el, w, L.height);
      L.panels.forEach((p, pi) => {
        const k = p.m.k, rows = models.map(m => ({ model: m, ...get(m, k) }));
        const base = rows[0];
        let lo = d3.min(rows, d => d.lo), hi = d3.max(rows, d => d.hi);
        if (k === "p20") { lo = 0; hi = Math.max(hi, info.p20_ceiling) * 1.04; }
        else { const pad = (hi - lo) * 0.06; lo -= pad; hi += pad; if (k === "auc") hi = Math.min(hi, 1); }
        const x = d3.scaleLinear().domain([lo, hi]).range([p.x0, p.x0 + p.w]).nice(4);
        const g = svg.append("g");
        if (L.wide ? pi === 0 : true) rowLabels(g, L, models, p, sens);
        fitText(g.append("text").attr("class", "panel-t").attr("x", p.x0).attr("y", p.y0 + 14), k === "brier" ? [p.m.title, "Brier (lower is better)", "Brier"] : [p.m.title], L.wide ? (w - L.labW) / 3 - 14 : 1e9);
        const top = p.y0 + L.head, bot = p.y0 + L.head + models.length * L.rowH + L.gapRow;
        const ticks = x.ticks(tickN(p));
        g.selectAll(".gl").data(ticks).join("line").attr("class", "ax-grid").attr("x1", d => x(d)).attr("x2", d => x(d)).attr("y1", top - 4).attr("y2", bot + 2);
        g.append("rect").attr("class", "band").attr("x", x(base.lo)).attr("width", x(base.hi) - x(base.lo)).attr("y", top - 4).attr("height", bot - top + 6);
        g.append("line").attr("stroke", css("--base")).attr("stroke-width", 1.5).attr("x1", x(base.est)).attr("x2", x(base.est)).attr("y1", top - 4).attr("y2", bot + 2);
        g.append("line").attr("class", "ax-line").attr("x1", p.x0).attr("x2", p.x0 + p.w).attr("y1", bot + 2).attr("y2", bot + 2);
        g.selectAll(".tk").data(ticks).join("text").attr("class", "ax-tick").attr("text-anchor", "middle").attr("x", d => x(d)).attr("y", bot + 18).text(d => fmt(d, p.m.k === "brier" ? 3 : (p.m.k === "p20" ? 1 : 2)));
        if (k === "brier") g.append("text").attr("class", "ax-tick").attr("x", p.x0).attr("y", bot + 32).text("← better");
        if (k === "p20") {
          g.append("line").attr("stroke", css("--ink")).attr("stroke-dasharray", "3 3").attr("x1", x(info.p20_ceiling)).attr("x2", x(info.p20_ceiling)).attr("y1", top - 4).attr("y2", bot + 2);
          g.append("text").attr("class", "ax-tick").attr("text-anchor", "end").attr("x", x(info.p20_ceiling) - 4).attr("y", bot + 32).text("best possible " + fmt(info.p20_ceiling, 2));
        }
        rows.forEach((r, i) => {
          const y = p.y0 + rowY(L, i, sens), M = MODELS[r.model];
          const rg = g.append("g").attr("class", "row");
          rg.append("line").attr("class", "whisk").attr("stroke", css(M.color)).attr("x1", x(r.lo)).attr("x2", x(r.hi)).attr("y1", y).attr("y2", y);
          rg.append("g").attr("transform", `translate(${x(r.est)},${y})`).each(function () { marker(d3.select(this), r.model); });
          rg.append("rect").attr("class", "hit").attr("x", p.x0 - 4).attr("width", p.w + 8).attr("y", y - L.rowH / 2).attr("height", L.rowH)
            .datum({ r, k, title: p.m.title, d: p.m.d });
        });
        hover(g.selectAll(".hit"), tip, d => [MODELS[d.r.model].name, `${d.title}: ${fmt(d.r.est, d.d)}`, `95% interval ${fmt(d.r.lo, d.d)} to ${fmt(d.r.hi, d.d)}`,
          `${info.events} first cafes in this window (${info.events_lo} to ${info.events_hi})`]);
      });
    });
  }

  // Gap charts: one row per model and test period, one panel per measure. Right of zero always means better than the baseline.
  const GAP_SETS = {
    main:  [{ win: "pooled", models: ["glm", "xgb"] }, { win: "oot", models: ["glm", "xgb"] }],
    extra: [{ win: "pooled", models: ["base_pop", "glm_year"] }, { win: "oot", models: ["base_pop", "glm_year", "glm_ic"] }]
  };
  const WIN_KEY = { pooled: "all_2021_26", oot: "oot_2024_26" };
  function gaps(res, set) {
    const el = $(`[data-chart="gaps"][data-set="${set}"]`);
    const groups = GAP_SETS[set];
    const winTitle = win => (win === "pooled" ? "Pooled backtest, " : "Out-of-time check, ") + res.windows[win].label;
    const winShort = win => { const y = res.windows[win].years; return (win === "pooled" ? "Pooled, " : "Out of time, ") + y[0] + "–" + String(y[1]).slice(2); };
    const items = [];
    groups.forEach(g => { items.push({ head: winTitle(g.win), headN: winShort(g.win) }); g.models.forEach(m => items.push({ win: g.win, model: m })); });
    const tip = makeTip(el);
    const keyEl = el.parentNode.querySelector(`[data-key="models-${set}"]`);
    if (keyEl) keyHTML(keyEl, Array.from(new Set(items.filter(d => d.model).map(d => d.model))));
    const get = (win, m, k) => res.gaps.find(r => r.window === WIN_KEY[win] && r.model === m && r.metric === k);
    watch(el, w => {
      const L = panelLayout(w, items.length, 12, set === "extra" ? 34 : 28);
      const svg = svgIn(el, w, L.height);
      L.panels.forEach((p, pi) => {
        const k = p.m.k, sign = k === "brier" ? -1 : 1;   // the Brier gap is flipped, because lower is better
        const rows = items.map(it => {
          if (it.head) return it;
          const r = get(it.win, it.model, k);
          return { ...it, verdict: r.verdict, gap: sign * r.gap, lo: sign > 0 ? r.lo : -r.hi, hi: sign > 0 ? r.hi : -r.lo };
        });
        const data = rows.filter(d => !d.head);
        let lo = Math.min(0, d3.min(data, d => d.lo)), hi = Math.max(0, d3.max(data, d => d.hi));
        const pad = (hi - lo) * .06; lo -= pad; hi += pad;
        const x = d3.scaleLinear().domain([lo, hi]).range([p.x0, p.x0 + p.w]).nice(4);
        const g = svg.append("g");
        const NOSENS = 1e9;
        if (L.wide ? pi === 0 : true) {
          rows.forEach((it, i) => {
            const y = p.y0 + rowY(L, i, NOSENS);
            if (it.head) { g.append("text").attr("class", "row-lbl grp").attr("x", 2).attr("y", y).attr("dy", "0.32em").text(L.wide ? it.head : it.headN); return; }
            const M = MODELS[it.model];
            g.append("text").attr("class", "row-lbl").attr("x", L.labW - 4).attr("text-anchor", "end").attr("y", y).attr("dy", M.sub ? "-0.3em" : "0.32em").text(L.wide ? M.short : (M.shortN || M.short));
            if (M.sub) g.append("text").attr("class", "row-lbl sub").attr("x", L.labW - 4).attr("text-anchor", "end").attr("y", y).attr("dy", "1.2em").text("(" + M.sub + ")");
          });
        }
        fitText(g.append("text").attr("class", "panel-t").attr("x", p.x0).attr("y", p.y0 + 14),
          k === "brier" ? (L.wide ? ["Brier score (baseline minus model)", "Brier (baseline − model)", "Brier"] : ["Brier (baseline − model)"]) : [p.m.title.replace(" (lower is better)", "")],
          L.wide ? (w - L.labW) / 3 - 14 : 1e9);
        const top = p.y0 + L.head, bot = p.y0 + L.head + items.length * L.rowH + L.gapRow;
        const ticks = x.ticks(tickN(p));
        g.selectAll(".gl").data(ticks).join("line").attr("class", "ax-grid").attr("x1", d => x(d)).attr("x2", d => x(d)).attr("y1", top - 4).attr("y2", bot + 2);
        g.append("line").attr("class", "ax-ref").attr("x1", x(0)).attr("x2", x(0)).attr("y1", top - 4).attr("y2", bot + 2);
        g.append("line").attr("class", "ax-line").attr("x1", p.x0).attr("x2", p.x0 + p.w).attr("y1", bot + 2).attr("y2", bot + 2);
        g.selectAll(".tk").data(ticks).join("text").attr("class", "ax-tick").attr("text-anchor", "middle").attr("x", d => x(d)).attr("y", bot + 18).text(d => fmt(d, k === "brier" ? 3 : 2));
        g.append("text").attr("class", "ax-tick").attr("x", p.x0).attr("y", bot + 34).text("← worse");
        g.append("text").attr("class", "ax-tick").attr("x", p.x0 + p.w).attr("text-anchor", "end").attr("y", bot + 34).text("better →");
        rows.forEach((r, i) => {
          if (r.head) return;
          const y = p.y0 + rowY(L, i, NOSENS), M = MODELS[r.model];
          const rg = g.append("g").attr("class", "row");
          rg.append("line").attr("class", "whisk").attr("stroke", css(M.color)).attr("x1", x(r.lo)).attr("x2", x(r.hi)).attr("y1", y).attr("y2", y);
          rg.append("g").attr("transform", `translate(${x(r.gap)},${y})`).each(function () { marker(d3.select(this), r.model); });
          rg.append("rect").attr("class", "hit").attr("x", p.x0 - 4).attr("width", p.w + 8).attr("y", y - L.rowH / 2).attr("height", L.rowH)
            .datum({ r, k, excl: r.lo > 0 || r.hi < 0 });
        });
        hover(g.selectAll(".hit"), tip, d => {
          const dd = d.k === "brier" ? 5 : 3;
          return [MODELS[d.r.model].name + ", " + winTitle(d.r.win),
            (d.k === "brier" ? "Baseline minus model: " : "Model minus baseline: ") + fmt(d.r.gap, dd),
            `95% interval ${fmt(d.r.lo, dd)} to ${fmt(d.r.hi, dd)}`,
            d.excl ? "The interval excludes zero." : "The interval includes zero.",
            d.r.verdict];
        });
      });
      svg.selectAll(".row-lbl.grp").raise();
    });
  }

  // ---------------------------------------------------------------- calibration
  function calibration(res) {
    const el = $('[data-chart="calibration"]');
    const tip = makeTip(el);
    const keyEl = el.parentNode.querySelector('[data-key="cal"]');
    if (keyEl) { keyHTML(keyEl, ["glm", "xgb"]); const s = document.createElement("span"); s.innerHTML = '<svg class="line" viewBox="0 0 24 4" aria-hidden="true"><line x1="0" x2="24" y1="2" y2="2" stroke="currentColor" stroke-dasharray="4 3" stroke-width="1.5"/></svg>A perfectly calibrated model'; keyEl.appendChild(s); }
    const bins = res.calibration.map(d => ({ ...d }));
    watch(el, w => {
      const size = Math.min(w, 520), narrow = w < 520;
      const m = { l: 52, r: 14, t: 10, b: 46 }, h = Math.round(size * (narrow ? .9 : .78));
      const svg = svgIn(el, w, h);
      const ox = Math.max(0, (w - size) / 2);
      const sq = d3.scaleSqrt().domain([0, 0.5]).range([0, 1]);
      const x = d3.scaleSqrt().domain([0, 0.2]).range([ox + m.l, ox + size - m.r]);
      const y = d3.scaleSqrt().domain([0, 0.5]).range([h - m.b, m.t]);
      const tx = [0, 0.01, 0.05, 0.1, 0.2], ty = [0, 0.01, 0.05, 0.1, 0.2, 0.4];
      const g = svg.append("g");
      g.selectAll(".gx").data(tx).join("line").attr("class", "ax-grid").attr("x1", d => x(d)).attr("x2", d => x(d)).attr("y1", m.t).attr("y2", h - m.b);
      g.selectAll(".gy").data(ty).join("line").attr("class", "ax-grid").attr("x1", x(0)).attr("x2", x(0.2)).attr("y1", d => y(d)).attr("y2", d => y(d));
      g.selectAll(".tx").data(tx).join("text").attr("class", "ax-tick").attr("text-anchor", "middle").attr("x", d => x(d)).attr("y", h - m.b + 16).text(d => d || "0");
      g.selectAll(".ty").data(ty).join("text").attr("class", "ax-tick").attr("text-anchor", "end").attr("x", x(0) - 8).attr("y", d => y(d)).attr("dy", "0.32em").text(d => d || "0");
      g.append("text").attr("class", "ax-title").attr("x", (x(0) + x(0.2)) / 2).attr("text-anchor", "middle").attr("y", h - 8).text("Predicted hazard (mean in bin)");
      g.append("text").attr("class", "ax-title").attr("transform", `translate(${ox + 12},${(m.t + h - m.b) / 2}) rotate(-90)`).attr("text-anchor", "middle").text("Observed first-cafe rate");
      g.append("line").attr("class", "ax-line").attr("x1", x(0)).attr("x2", x(0.2)).attr("y1", y(0)).attr("y2", y(0));
      g.append("line").attr("class", "ax-line").attr("x1", x(0)).attr("x2", x(0)).attr("y1", y(0)).attr("y2", y(0.5));
      // diagonal: observed equals predicted
      const diag = d3.range(0, 0.2001, 0.002).map(v => [x(v), y(v)]);
      g.append("path").attr("d", d3.line()(diag)).attr("fill", "none").attr("stroke", css("--ink-2")).attr("stroke-width", 1.5).attr("stroke-dasharray", "5 4");
      const pts = g.selectAll(".b").data(bins).join("g").attr("class", "row");
      pts.append("line").attr("class", "whisk").attr("stroke", d => css(MODELS[d.model].color)).attr("stroke-opacity", .6).attr("x1", d => x(d.p)).attr("x2", d => x(d.p)).attr("y1", d => y(d.lo)).attr("y2", d => y(d.hi));
      pts.append("g").attr("transform", d => `translate(${x(d.p)},${y(d.obs)})`).each(function (d) { marker(d3.select(this), d.model, 100); });
      pts.append("circle").attr("class", "hit").attr("cx", d => x(d.p)).attr("cy", d => y(d.obs)).attr("r", 14);
      hover(pts.selectAll(".hit"), tip, d => [MODELS[d.model].name + ", bin " + d.bin, `Predicted ${fmt(d.p, 4)}, observed ${fmt(d.obs, 4)}`, `95% interval ${fmt(d.lo, 4)} to ${fmt(d.hi, 4)}`, `Observed is ${(d.obs / d.p).toFixed(1)} times the prediction`, `About ${Math.round(d.n)} metro-area-years and ${d.events} first cafes per date draw`]);
    });
  }

  // ---------------------------------------------------------------- predicted vs observed bars
  function underbars(res) {
    const el = $('[data-chart="underbars"]');
    const tip = makeTip(el);
    const o = res.calibration_overall.filter(d => d.window === "oot_2024_26");
    const get = m => o.find(d => d.model === m);
    const obs = get("glm").observed;
    const rows = [
      { k: "glm", label: "Hazard logit", v: get("glm").predicted, color: css("--logit") },
      { k: "xgb", label: "Boosted trees", v: get("xgb").predicted, color: css("--trees") },
      { k: "glm_year", label: "Logit + linear year", sub: "(extra variant)", v: get("glm_year").predicted, color: css("--logit"), hollow: true },
      { k: "glm_ic", label: "Interval-censored logit", nlabel: "Interval-censored", sub: "(extra variant)", v: get("glm_ic").predicted, color: css("--logit"), hatch: true }
    ];
    watch(el, w => {
      const narrow = w < 520, labW = narrow ? 120 : 176, rowH = 36, top = 30, h = top + rows.length * rowH + 36;
      const svg = svgIn(el, w, h);
      const defs = svg.append("defs");
      const pat = defs.append("pattern").attr("id", "yc-hatch-navy").attr("width", 6).attr("height", 6).attr("patternUnits", "userSpaceOnUse").attr("patternTransform", "rotate(45)");
      pat.append("rect").attr("width", 6).attr("height", 6).attr("fill", css("--logit"));
      pat.append("line").attr("x1", 0).attr("x2", 0).attr("y1", 0).attr("y2", 6).attr("stroke", css("--surface")).attr("stroke-width", 2.5);
      const x = d3.scaleLinear().domain([0, 0.04]).range([labW, w - (narrow ? 44 : 56)]);
      const g = svg.append("g");
      const ticks = [0, 0.01, 0.02, 0.03, 0.04], bodyH = rows.length * rowH;
      g.selectAll(".gl").data(ticks).join("line").attr("class", "ax-grid").attr("x1", d => x(d)).attr("x2", d => x(d)).attr("y1", top).attr("y2", top + bodyH);
      g.selectAll(".tk").data(ticks).join("text").attr("class", "ax-tick").attr("text-anchor", "middle").attr("x", d => x(d)).attr("y", top + bodyH + 16).text(d => d.toFixed(2));
      g.append("text").attr("class", "ax-title").attr("x", x(0)).attr("y", top + bodyH + 32).text("First cafes per metro area and year");
      const row = g.selectAll(".row").data(rows).join("g").attr("class", "row").attr("transform", (d, i) => `translate(0,${top + i * rowH + rowH / 2})`);
      row.append("text").attr("class", "row-lbl").attr("x", labW - 10).attr("text-anchor", "end").attr("dy", d => d.sub ? "-0.3em" : "0.32em").text(d => narrow && d.nlabel ? d.nlabel : d.label);
      row.filter(d => d.sub).append("text").attr("class", "row-lbl sub").attr("x", labW - 10).attr("text-anchor", "end").attr("dy", "1.2em").text(d => d.sub);
      row.append("path").attr("d", d => `M${x(0)},-10 H${x(d.v) - 4} a4,4 0 0 1 4,4 V6 a4,4 0 0 1 -4,4 H${x(0)} Z`)
        .attr("fill", d => d.hollow ? css("--surface") : (d.hatch ? "url(#yc-hatch-navy)" : d.color)).attr("stroke", d => (d.hollow || d.hatch) ? d.color : "none").attr("stroke-width", 2);
      row.append("rect").attr("class", "hit").attr("x", 0).attr("width", w).attr("y", -rowH / 2).attr("height", rowH);
      // the observed rate: one vertical line across all rows
      g.append("line").attr("stroke", css("--surface")).attr("stroke-width", 6).attr("x1", x(obs)).attr("x2", x(obs)).attr("y1", top - 8).attr("y2", top + bodyH);
      g.append("line").attr("stroke", css("--ink")).attr("stroke-width", 2).attr("x1", x(obs)).attr("x2", x(obs)).attr("y1", top - 8).attr("y2", top + bodyH);
      g.append("text").attr("class", "panel-t").attr("x", x(obs) - 6).attr("text-anchor", "end").attr("y", top - 12).text("Observed rate " + obs.toFixed(4));
      // value labels go on top of the observed line, with a halo
      const vals = g.selectAll(".val").data(rows).join("text").attr("class", "row-lbl val").attr("x", d => x(d.v) + 8).attr("y", (d, i) => top + i * rowH + rowH / 2).attr("dy", "0.32em")
        .text(d => d.v.toFixed(4) + (d.k === "glm" && !narrow ? "  (observed is " + (obs / d.v).toFixed(1) + " times higher)" : ""));
      if (narrow) vals.each(function (d) { if (d.v < obs && x(d.v) + 8 + this.getComputedTextLength() > x(obs) - 6) d3.select(this).attr("x", x(obs) + 8); });
      hover(row.selectAll(".hit"), tip, d => [d.label + (d.sub ? " " + d.sub : ""), "Average predicted: " + d.v.toFixed(4) + " per metro area and year",
        "Observed rate: " + obs.toFixed(4) + " (" + (obs / d.v).toFixed(1) + " times the prediction)"]);
    });
  }
  // ---------------------------------------------------------------- hits among each year's top 20
  function hits(res) {
    const el = $('[data-chart="hits"]');
    const K = res.k, tip = makeTip(el), models = ["base", "glm", "xgb"];
    const groups = [{ win: "pooled", W: "all_2021_26" }, { win: "oot", W: "oot_2024_26" }].map(g => ({ ...g, info: res.windows[g.win],
      rows: models.map(m => ({ model: m, ...res.metrics.find(r => r.window === g.W && r.model === m && r.metric === "p20") })) }));
    const hiAll = d3.max(groups, g => Math.max(g.info.p20_ceiling, d3.max(g.rows, r => r.hi))) * K;
    watch(el, w => {
      const narrow = w < 520, labW = narrow ? 118 : 190, rowH = 30, gh = 26, gap = 26, axis = 40;
      const h = groups.length * (gh + models.length * rowH + gap) + axis;
      const svg = svgIn(el, w, h);
      const x = d3.scaleLinear().domain([0, Math.ceil(hiAll + 0.5)]).range([labW, w - (narrow ? 44 : 70)]);
      const g = svg.append("g"), ticks = x.ticks(narrow ? 4 : 8).filter(Number.isInteger);
      g.selectAll(".gl").data(ticks).join("line").attr("class", "ax-grid").attr("x1", d => x(d)).attr("x2", d => x(d)).attr("y1", 4).attr("y2", h - axis);
      g.selectAll(".tk").data(ticks).join("text").attr("class", "ax-tick").attr("text-anchor", "middle").attr("x", d => x(d)).attr("y", h - axis + 16).text(d => d);
      g.append("text").attr("class", "ax-title").attr("x", narrow ? 0 : x(0)).attr("y", h - axis + 34).text(narrow ? `Top-${K} picks that got a first cafe, per year` : `Metro areas in the top ${K} that got a first cafe, per year`);
      let y0 = 0;
      groups.forEach(G => {
        const top = y0 + gh, bot = top + models.length * rowH, best = G.info.p20_ceiling * K;
        g.append("text").attr("class", "panel-t").attr("x", 0).attr("y", y0 + 17).text((G.win === "pooled" ? "All test years, " : "Newest years only, ") + G.info.label + ` (${G.info.events} first cafes)`);
        g.append("line").attr("stroke", css("--ink")).attr("stroke-dasharray", "3 3").attr("x1", x(best)).attr("x2", x(best)).attr("y1", top).attr("y2", bot);
        g.append("text").attr("class", "ax-tick").attr("x", x(best)).attr("text-anchor", "end").attr("y", bot + 13).text("best possible " + best.toFixed(1));
        G.rows.forEach((r, i) => {
          const y = top + i * rowH + rowH / 2, M = MODELS[r.model], rg = g.append("g").attr("class", "row");
          rg.append("text").attr("class", "row-lbl").attr("x", labW - 8).attr("text-anchor", "end").attr("dy", "0.32em").attr("y", y).text(r.model === "base" ? (narrow ? "Ancestry" : "Ancestry ranking") : (narrow ? (M.shortN || M.short) : M.short));
          rg.append("rect").attr("x", x(0)).attr("y", y - 8).attr("height", 16).attr("width", x(r.est * K) - x(0)).attr("fill", css(M.color)).attr("fill-opacity", r.model === "base" ? 0.9 : 0.75);
          rg.append("line").attr("class", "whisk").attr("stroke", css("--ink")).attr("x1", x(r.lo * K)).attr("x2", x(r.hi * K)).attr("y1", y).attr("y2", y);
          rg.append("text").attr("class", "ax-tick").attr("dy", "0.32em").attr("y", y).attr("x", x(r.hi * K) + 6).text((r.est * K).toFixed(1));
          rg.append("rect").attr("class", "hit").attr("x", 0).attr("width", w).attr("y", y - rowH / 2).attr("height", rowH).datum({ r, G });
        });
        y0 = bot + gap;
      });
      hover(g.selectAll(".hit"), tip, d => [MODELS[d.r.model].name, `${(d.r.est * K).toFixed(1)} of its top ${K} got a first cafe, on average per year`,
        `95% interval ${(d.r.lo * K).toFixed(1)} to ${(d.r.hi * K).toFixed(1)}`, `${d.G.info.events} first cafes in ${d.G.info.label}`]);
    });
  }

  // ---------------------------------------------------------------- what the models lean on
  function importance(res) {
    const el = $('[data-chart="importance"]');
    const tip = makeTip(el);
    const rows = res.importance;
    const terms = rows.filter(d => d.model === "xgb").map(d => ({ term: d.term, label: d.label }));
    const get = (mod, t) => rows.find(d => d.model === mod && d.term === t);
    const PANELS = [
      { id: "glm", title: "Hazard logit: weight", zero: true, lo: "← lowers the score", hi: "raises it →", loN: "← lowers", hiN: "raises →" },
      { id: "xgb", title: "Boosted trees: effect on score", zero: false, lo: "← less", hi: "more →", loN: "← less", hiN: "more →" }
    ];
    watch(el, w => {
      const wide = w >= 640, narrow = w < 520, labW = wide ? 160 : Math.min(140, Math.round(w * .42));
      const rowH = 30, head = 28, axis = 44, panelH = head + terms.length * rowH + axis;
      const panels = wide
        ? PANELS.map((p, i) => ({ ...p, x0: labW + i * ((w - labW) / 2) + 10, w: Math.max(60, (w - labW) / 2 - 40), y0: 0 }))
        : PANELS.map((p, i) => ({ ...p, x0: labW + 8, w: Math.max(60, w - labW - 36), y0: i * panelH }));
      const svg = svgIn(el, w, wide ? panelH : panelH * 2);
      panels.forEach((p, pi) => {
        const data = terms.map(t => ({ ...get(p.id, t.term), label: t.label }));
        let lo = d3.min(data, d => d.lo), hi = d3.max(data, d => d.hi);
        if (p.zero) lo = Math.min(lo, 0); else lo = 0;
        const pad = (hi - lo) * .05; hi += pad; if (p.zero) lo -= pad;
        const x = d3.scaleLinear().domain([lo, hi]).range([p.x0, p.x0 + p.w]); if (!p.zero) x.nice(4);
        const g = svg.append("g"), top = p.y0 + head, bot = top + terms.length * rowH;
        if (wide ? pi === 0 : true) terms.forEach((t, i) =>
          g.append("text").attr("class", "row-lbl").attr("x", labW - 4).attr("text-anchor", "end").attr("y", top + i * rowH + rowH / 2).attr("dy", "0.32em").text(t.label));
        g.append("text").attr("class", "panel-t").attr("x", narrow ? 0 : p.x0).attr("y", p.y0 + 14).text(p.title);
        const ticks = x.ticks(tickN(p));
        g.selectAll(".gl").data(ticks).join("line").attr("class", "ax-grid").attr("x1", d => x(d)).attr("x2", d => x(d)).attr("y1", top - 4).attr("y2", bot + 2);
        if (p.zero) g.append("line").attr("class", "ax-ref").attr("x1", x(0)).attr("x2", x(0)).attr("y1", top - 4).attr("y2", bot + 2);
        g.append("line").attr("class", "ax-line").attr("x1", p.x0).attr("x2", p.x0 + p.w).attr("y1", bot + 2).attr("y2", bot + 2);
        g.selectAll(".tk").data(ticks).join("text").attr("class", "ax-tick").attr("text-anchor", "middle").attr("x", d => x(d)).attr("y", bot + 18).text(d => fmt(d, 1));
        g.append("text").attr("class", "ax-tick").attr("x", p.x0).attr("y", bot + 34).text(narrow ? p.loN : p.lo);
        g.append("text").attr("class", "ax-tick").attr("x", p.x0 + p.w).attr("text-anchor", "end").attr("y", bot + 34).text(narrow ? p.hiN : p.hi);
        data.forEach((d, i) => {
          const yy = top + i * rowH + rowH / 2, rg = g.append("g").attr("class", "row");
          rg.append("line").attr("class", "whisk").attr("stroke", css(MODELS[p.id].color)).attr("x1", x(d.lo)).attr("x2", x(d.hi)).attr("y1", yy).attr("y2", yy);
          rg.append("g").attr("transform", `translate(${x(d.est)},${yy})`).each(function () { marker(d3.select(this), p.id); });
          rg.append("rect").attr("class", "hit").attr("x", p.x0 - 4).attr("width", p.w + 8).attr("y", yy - rowH / 2).attr("height", rowH).datum({ ...d, id: p.id, zero: p.zero });
        });
        hover(g.selectAll(".hit"), tip, d => [d.label + ", " + MODELS[d.id].name,
          (d.zero ? "Weight " : "Mean absolute SHAP value ") + fmt(d.est, 2),
          `Range across date draws ${fmt(d.lo, 2)} to ${fmt(d.hi, 2)}`,
          d.zero ? (d.lo > 0 || d.hi < 0 ? "The range stays away from zero." : "The range includes zero.") : ""].filter(Boolean));
      });
    });
  }

  // a link into a closed details block opens it, so an anchor never lands on hidden text
  function openHashTarget() {
    let id = "";
    try { id = decodeURIComponent(location.hash.slice(1)); } catch (e) { return; }
    const el = id && document.getElementById(id);
    if (!el) return;
    let d = el.closest("details"), opened = false;
    while (d) { if (!d.open) { d.open = true; opened = true; } d = d.parentElement && d.parentElement.closest("details"); }
    if (opened) setTimeout(() => el.scrollIntoView(), 60);
  }
  window.addEventListener("hashchange", openHashTarget);
})();
