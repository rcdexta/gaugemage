const meter = document.getElementById("meter");
const fullSize = document.getElementById("meter-link");
const surface = document.getElementById("surface");
function updateMeter() {
  const look = document.querySelector('input[name="look"]:checked');
  const title = surface.selectedOptions[0].text + ", " + look.nextElementSibling.textContent;
  const image = "media/" + surface.value + "-" + look.value + ".webp";
  meter.src = image;
  meter.alt = title + ". " + {
    "panel-cpu": "A run waiting for your reply, a heat map of every core, cluster clock speeds, and the busiest apps and agent runs.",
    "panel-runs": "Claude Code and Codex runs with their CPU and memory, two of them waiting for you.",
    "panel-network": "Throughput, active links, traffic by process and agent run, and the processes open to other machines.",
    window: "Every core, each cluster, total CPU and the GPU on one time axis, above the process table.",
    chip: "Per-core CPU activity and GPU load on an M4 Max, in a floating window.",
    settings: "Appearance and accent color."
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
