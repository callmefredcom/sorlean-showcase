// Sets the phosphor and the glow before the first paint: amber with glow by default, what was chosen earlier otherwise.
(function () {
  try {
    var p = localStorage.getItem("shed.phosphor"), g = localStorage.getItem("shed.glow");
    if (p === "amber" || p === "green") document.documentElement.setAttribute("data-phosphor", p);
    if (g === "on" || g === "off") document.documentElement.setAttribute("data-glow", g);
  } catch (e) { /* storage is off: the defaults stay */ }
})();
