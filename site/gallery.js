const meter = document.getElementById("meter");
const fullSize = document.getElementById("meter-link");
const surface = document.getElementById("surface");
function updateMeter() {
  const selected = document.querySelector('input[name="theme"]:checked');
  const title = selected.nextElementSibling.textContent + " " + surface.selectedOptions[0].text;
  const suffix = surface.value === "chip" ? "" : "-" + surface.value;
  const image = "media/" + selected.value + suffix + ".webp";
  meter.src = image;
  meter.alt = title + ". " + {
    inspector: "Network throughput, active links, and traffic by process.",
    settings: "Appearance controls, four theme tiles, and a chip meter preview.",
    chip: "Per-core CPU activity and GPU load on an M4 Max."
  }[surface.value];
  fullSize.href = image;
  fullSize.dataset.title = title;
  fullSize.setAttribute("aria-label", "Open full-size " + title);
}
document.querySelector(".meter figcaption").addEventListener("change", updateMeter);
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
      link === fullSize ? fullSize.dataset.title :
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
