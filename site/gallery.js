const meter = document.getElementById("meter");
const fullSize = document.getElementById("meter-link");
function updateMeter() {
  const selected = document.querySelector('input[name="theme"]:checked');
  const theme = selected.nextElementSibling.textContent;
  const image = "media/" + selected.value + ".webp";
  meter.src = image;
  meter.alt = theme + " chip meter showing the same M4 Max CPU and GPU readings.";
  fullSize.href = image;
  fullSize.setAttribute("aria-label", "Open full-size " + theme + " chip meter");
}
document.querySelector(".meter fieldset").addEventListener("change", updateMeter);
window.addEventListener("pageshow", updateMeter);

const preview = document.querySelector("dialog");
const previewImage = document.getElementById("preview-image");
for (const link of document.querySelectorAll("#meter-link, .detail")) {
  link.addEventListener("click", event => {
    if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey || !preview.showModal) return;
    event.preventDefault();
    previewImage.src = link.href;
    previewImage.alt = link.querySelector("img").alt;
    document.getElementById("preview-title").textContent =
      link === fullSize ? document.querySelector('input[name="theme"]:checked + span').textContent + " chip meter" :
      link.closest("section").querySelector("h2").textContent;
    preview.showModal();
  });
}
preview.querySelector("button").addEventListener("click", () => preview.close());
preview.addEventListener("click", event => {
  if (event.target !== preview) return;
  const bounds = preview.getBoundingClientRect();
  if (event.clientX < bounds.left || event.clientX > bounds.right ||
      event.clientY < bounds.top || event.clientY > bounds.bottom) preview.close();
});
