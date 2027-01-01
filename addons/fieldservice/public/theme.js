// Sets the theme before the first paint: night by default, daylight when chosen earlier.
(function () {
  try {
    var t = localStorage.getItem("harbour.theme");
    if (t === "day" || t === "night") document.documentElement.setAttribute("data-theme", t);
  } catch (e) { /* storage is off: the default stays */ }
})();
