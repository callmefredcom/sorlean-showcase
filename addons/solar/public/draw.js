// Brightfield Solar: the linework. Everything here draws figures the API returned; nothing here decides anything.
(function () {
  "use strict";
  var NS = "http://www.w3.org/2000/svg";
  function s(tag, attrs) {
    var el = document.createElementNS(NS, tag), k, i, c;
    for (k in attrs || {}) { if (attrs[k] != null) el.setAttribute(k, attrs[k]); }
    for (i = 2; i < arguments.length; i++) {
      c = arguments[i];
      if (c == null || c === false) continue;
      if (Array.isArray(c)) c.forEach(function (x) { if (x) el.appendChild(x); });
      else el.appendChild(typeof c === "string" ? document.createTextNode(c) : c);
    }
    return el;
  }
  function txt(x, y, text, cls, anchor) { return s("text", { x: x, y: y, class: cls || "ann", "text-anchor": anchor || "start" }, text); }
  function num(n, d) { return Number(n).toFixed(d == null ? 2 : d).replace(/\.?0+$/, ""); }

  // the five stations of the single-line diagram, as schematic symbols in a 48 x 48 box
  var SYMBOL = {
    survey: function () {       // a roof with its dimension line
      return [s("path", { d: "M8 30 24 12l16 18" }), s("path", { d: "M8 38h32M8 35v6M40 35v6" }), s("path", { d: "M24 12v18", "stroke-dasharray": "2 3" })];
    },
    design: function () {       // a photovoltaic module
      return [s("rect", { x: 9, y: 12, width: 30, height: 24 }), s("path", { d: "M9 20h30M9 28h30M19 12v24M29 12v24" }), s("path", { d: "M34 4l6 6M40 4v6h-6" })];
    },
    permit: function () {       // a sheet with its approval seal
      return [s("path", { d: "M12 6h18l8 8v28H12Z" }), s("path", { d: "M30 6v8h8" }), s("circle", { cx: 25, cy: 29, r: 7 }), s("path", { d: "M21.5 29l2.6 2.8 4.6-5.4" })];
    },
    install: function () {      // an inverter: direct current in, alternating current out
      return [s("rect", { x: 8, y: 8, width: 32, height: 32 }), s("path", { d: "M8 40 40 8" }), s("path", { d: "M13 14h9M13 18h9" }), s("path", { d: "M26 33c2-5 4-5 6 0s4 5 6 0", transform: "translate(-3 0)" })];
    },
    commissioned: function () { // the meter at the grid connection
      return [s("circle", { cx: 24, cy: 24, r: 15 }), s("path", { d: "M15 26c3-7 6-7 9 0s6 7 9 0" }), s("path", { d: "M24 4v5M24 39v5" })];
    },
    cancelled: function () {
      return [s("rect", { x: 9, y: 9, width: 30, height: 30 }), s("path", { d: "M9 9l30 30M39 9 9 39" })];
    }
  };
  function symbol(name) {
    return s("svg", { viewBox: "0 0 48 48", class: "sym", "aria-hidden": "true", focusable: "false" }, (SYMBOL[name] || SYMBOL.cancelled)());
  }

  // the conductor between two stations: a closed switch where the installation has passed, an open one ahead
  function connector(closed) {
    var h = s("svg", { viewBox: "0 0 64 48", class: "conn conn-h" + (closed ? " live" : ""), "aria-hidden": "true", preserveAspectRatio: "none" },
      closed ? [s("path", { d: "M0 24h64", class: "bus" }), s("circle", { cx: 22, cy: 24, r: 2.5, class: "dot" }), s("circle", { cx: 42, cy: 24, r: 2.5, class: "dot" })]
        : [s("path", { d: "M0 24h22M42 24h22", class: "bus" }), s("path", { d: "M22 24 40 12", class: "blade" }), s("circle", { cx: 22, cy: 24, r: 2.5, class: "dot" }), s("circle", { cx: 42, cy: 24, r: 2.5, class: "dot" })]);
    var v = s("svg", { viewBox: "0 0 48 36", class: "conn conn-v" + (closed ? " live" : ""), "aria-hidden": "true" },
      closed ? [s("path", { d: "M24 0v36", class: "bus" }), s("circle", { cx: 24, cy: 11, r: 2.5, class: "dot" }), s("circle", { cx: 24, cy: 25, r: 2.5, class: "dot" })]
        : [s("path", { d: "M24 0v11M24 25v11", class: "bus" }), s("path", { d: "M24 25 34 12", class: "blade" }), s("circle", { cx: 24, cy: 11, r: 2.5, class: "dot" }), s("circle", { cx: 24, cy: 25, r: 2.5, class: "dot" })]);
    var f = document.createDocumentFragment();
    f.appendChild(h); f.appendChild(v);
    return f;
  }

  // a tick box of the inspection sheet
  function box(state) {
    return s("svg", { viewBox: "0 0 20 20", class: "box " + (state === true ? "pass" : state === false ? "fail" : "open"), "aria-hidden": "true" },
      s("rect", { x: 2, y: 2, width: 16, height: 16 }),
      state === true ? s("path", { d: "M5 10.5 8.6 14 15.5 5.5" }) : state === false ? s("path", { d: "M5.5 5.5l9 9M14.5 5.5l-9 9" }) : null);
  }

  // a horizontal or vertical dimension line with its figure
  function dim(x1, y1, x2, y2, label) {
    var horiz = y1 === y2, g = s("g", { class: "dim" });
    g.appendChild(s("path", { d: "M" + x1 + " " + y1 + "L" + x2 + " " + y2 }));
    if (horiz) {
      g.appendChild(s("path", { d: "M" + x1 + " " + (y1 - 5) + "v10M" + x2 + " " + (y2 - 5) + "v10M" + (x1 - 3) + " " + (y1 + 3) + "l6 -6M" + (x2 - 3) + " " + (y2 + 3) + "l6 -6" }));
      g.appendChild(txt((x1 + x2) / 2, y1 - 6, label, "ann", "middle"));
    } else {
      g.appendChild(s("path", { d: "M" + (x1 - 5) + " " + y1 + "h10M" + (x2 - 5) + " " + y2 + "h10M" + (x1 - 3) + " " + (y1 + 3) + "l6 -6M" + (x2 - 3) + " " + (y2 + 3) + "l6 -6" }));
      var t = txt(x1 - 7, (y1 + y2) / 2, label, "ann", "middle");
      t.setAttribute("transform", "rotate(-90 " + (x1 - 7) + " " + ((y1 + y2) / 2) + ")");
      g.appendChild(t);
    }
    return g;
  }

  // The roof as a plan. The survey gives an area, a pitch and a shading percentage, not a shape: the plan is a
  // nominal 3:2 rectangle of that area, the shaded share hatched at one end, the panels of the design set out on it.
  function roofPlan(i) {
    var W = 460, H = 268, svg = s("svg", { viewBox: "0 0 " + W + " " + H, class: "plan", role: "img",
      "aria-label": i.roof_area_sqm == null ? "Roof plan: not surveyed" : "Roof plan: " + num(i.roof_area_sqm) + " square metres, pitch " + num(i.roof_pitch_deg) + " degrees, " + num(i.shading_percent) + " percent shaded" });
    svg.appendChild(s("defs", null, s("pattern", { id: "hatch", width: 7, height: 7, patternUnits: "userSpaceOnUse", patternTransform: "rotate(45)" },
      s("path", { d: "M0 0v7", class: "hatch-line" }))));
    var x0 = 50, y0 = 44, bw = 250, bh = 166;   // the box the roof is drawn in
    if (i.roof_area_sqm == null) {
      svg.appendChild(s("rect", { x: x0, y: y0, width: bw, height: bh, class: "roof unknown" }));
      svg.appendChild(s("path", { d: "M" + x0 + " " + y0 + "l" + bw + " " + bh + "M" + (x0 + bw) + " " + y0 + "l-" + bw + " " + bh, class: "thin" }));
      svg.appendChild(txt(x0 + bw / 2, y0 + bh / 2 - 6, "ROOF NOT SURVEYED", "ann big", "middle"));
      svg.appendChild(txt(x0 + bw / 2, y0 + bh / 2 + 12, "survey figures to be recorded", "ann", "middle"));
      svg.appendChild(txt(x0, H - 14, "PLAN · NO SURVEY ON RECORD", "ann dimmed"));
      return svg;
    }
    var area = Number(i.roof_area_sqm), wm = Math.sqrt(area * 1.5), hm = area / wm;
    var k = Math.min(bw / wm, bh / hm), w = wm * k, h = hm * k, x = x0 + (bw - w) / 2, y = y0 + (bh - h) / 2;
    var shade = Number(i.shading_percent || 0) / 100, sw = w * shade;
    svg.appendChild(s("rect", { x: x, y: y, width: w, height: h, class: "roof" }));
    svg.appendChild(s("path", { d: "M" + x + " " + (y + h / 2) + "h" + w, class: "thin dashed" }));
    if (sw > 0.5) {
      svg.appendChild(s("rect", { x: x + w - sw, y: y, width: sw, height: h, class: "shade", fill: "url(#hatch)" }));
    }
    // the panels of the design, set out on the unshaded part
    var n = i.panel_qty ? Number(i.panel_qty) : 0;
    if (n) {
      var uw = w - sw - 16, uh = h - 16, rows = Math.max(1, Math.round(Math.sqrt(n * uh / (uw * 1.5)))), cols = Math.ceil(n / rows);
      var pw = Math.min(uw / cols, (uh / rows) / 1.5), ph = pw * 1.5, gx = x + 8 + (uw - pw * cols) / 2, gy = y + 8 + (uh - ph * rows) / 2, p, g = s("g", { class: "panels" });
      for (p = 0; p < n; p++) {
        g.appendChild(s("rect", { x: gx + (p % cols) * pw + 1, y: gy + Math.floor(p / cols) * ph + 1, width: Math.max(1, pw - 2), height: Math.max(1, ph - 2) }));
      }
      svg.appendChild(g);
    }
    svg.appendChild(dim(x, y - 16, x + w, y - 16, num(wm) + " m"));
    svg.appendChild(dim(x - 18, y, x - 18, y + h, num(hm) + " m"));
    // callouts, with leader lines
    var cx = x0 + bw + 30, g2 = s("g", { class: "callout" });
    g2.appendChild(s("path", { d: "M" + (x + w - Math.max(sw / 2, 2)) + " " + (y + h * 0.28) + "L" + (cx - 4) + " " + (y0 + 8) + "h8" }));
    svg.appendChild(g2);
    svg.appendChild(txt(cx + 8, y0 + 4, "SHADING", "ann dimmed"));
    svg.appendChild(txt(cx + 8, y0 + 20, num(i.shading_percent) + " %", "ann big"));
    svg.appendChild(txt(cx + 8, y0 + 48, "AREA", "ann dimmed"));
    svg.appendChild(txt(cx + 8, y0 + 64, num(area) + " m²", "ann big"));
    svg.appendChild(txt(cx + 8, y0 + 92, "PANELS", "ann dimmed"));
    svg.appendChild(txt(cx + 8, y0 + 108, n ? String(n) : "TBC", "ann big"));
    // the pitch, as a section
    var px = cx + 8, py = y0 + bh - 4, a = Number(i.roof_pitch_deg) * Math.PI / 180, L = 44;
    svg.appendChild(s("path", { d: "M" + px + " " + py + "h" + L + "M" + px + " " + py + "L" + (px + L * Math.cos(a)) + " " + (py - L * Math.sin(a)), class: "roof" }));
    svg.appendChild(s("path", { d: "M" + (px + 20) + " " + py + "A20 20 0 0 0 " + (px + 20 * Math.cos(a)) + " " + (py - 20 * Math.sin(a)), class: "thin" }));
    svg.appendChild(txt(px + L + 8, py - 4, num(i.roof_pitch_deg) + "°", "ann big"));
    svg.appendChild(txt(px, py + 14, "PITCH · SECTION", "ann dimmed"));
    svg.appendChild(txt(x0, H - 14, "PLAN · NOMINAL 3:2 FROM SURVEYED AREA · NOT TO SCALE", "ann dimmed"));
    return svg;
  }

  window.Draw = { symbol: symbol, connector: connector, box: box, roofPlan: roofPlan, num: num };
})();
