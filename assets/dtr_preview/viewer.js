async function renderDocument(content) {
  const pages = document.getElementById("pages");
  const status = document.getElementById("status");
  try {
    const bytes = Uint8Array.from(atob(content), character => character.charCodeAt(0));
    await docx.renderAsync(bytes, pages, undefined, {
      className: "docx",
      inWrapper: true,
      breakPages: true,
      ignoreLastRenderedPageBreak: false,
      renderAltChunks: false,
    });
    const wrapper = pages.querySelector(".docx-wrapper");
    const widths = Array.from(wrapper.querySelectorAll("section.docx"), page => page.offsetWidth);
    const width = Math.max(...widths) + 24;
    function fitPages() {
      wrapper.style.zoom = String(Math.min(1, pages.clientWidth / width));
    }
    fitPages();
    window.addEventListener("resize", fitPages);
    status.hidden = true;
  } catch {
    status.textContent = "Unable to display this DTR document.";
  }
}
