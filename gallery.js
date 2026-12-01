const meter = document.getElementById("meter");
const fullSize = document.getElementById("meter-link");
for (const option of document.querySelectorAll('input[name="theme"]')) {
  option.addEventListener("change", () => {
    const theme = option.nextElementSibling.textContent;
    const image = "media/" + option.value + ".webp";
    meter.src = image;
    meter.alt = theme + " chip meter showing the same M4 Max CPU and GPU readings.";
    fullSize.href = image;
    fullSize.setAttribute("aria-label", "Open full-size " + theme + " chip meter");
  });
}
