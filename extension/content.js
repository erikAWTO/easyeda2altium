// Adds "Import to Altium" to LCSC and JLCPCB pages:
//  - a card on part detail pages
//  - a small chip next to each part in search results and tables

const ID_IN_URL = /(?:^|[\/_\-])(C\d{2,10})(?:\.html)?(?:[\/?#]|$)/;
const ID_TEXT = /^\s*(C\d{3,10})\s*$/;

const send = (msg) => chrome.runtime.sendMessage(msg);

const STYLE = `
  :host { all: initial; }
  * { box-sizing: border-box; font-family: "Segoe UI", system-ui, -apple-system, Roboto, "Helvetica Neue", Arial, sans-serif; }
  .card {
    position: fixed; right: 20px; bottom: 20px; z-index: 2147483647;
    width: 280px; padding: 14px 16px 12px; border-radius: 12px;
    background: #fff; color: #1d2433; border: 1px solid #e3e7ee;
    box-shadow: 0 8px 28px rgba(16, 24, 40, .16);
    font-size: 13px; line-height: 1.35;
  }
  .top { display: flex; align-items: center; justify-content: space-between; margin-bottom: 10px; }
  .brand { font-size: 11px; font-weight: 600; letter-spacing: .04em; text-transform: uppercase; color: #8a94a6; }
  .close { border: 0; background: none; color: #8a94a6; font-size: 16px; cursor: pointer; padding: 0 2px; }
  .close:hover { color: #1d2433; }
  .id { font-size: 18px; font-weight: 700; margin-bottom: 12px; }
  .row { display: flex; gap: 8px; }
  button.btn {
    flex: 1; height: 34px; border-radius: 8px; font-size: 13px; font-weight: 600;
    cursor: pointer; transition: background .15s, border-color .15s;
  }
  .primary { background: #1f6feb; color: #fff; border: 1px solid #1f6feb; }
  .primary:hover { background: #1a5fd0; }
  .secondary { flex: 0 0 72px !important; background: #fff; color: #1d2433; border: 1px solid #d0d7e2; }
  .secondary:hover { border-color: #8a94a6; }
  button.btn:disabled { opacity: .6; cursor: default; }
  .status { min-height: 18px; margin-top: 9px; font-size: 12px; color: #5b6577; }
  .status.ok { color: #1a7f37; }
  .status.err { color: #cf222e; }
  .chip {
    display: inline-flex; align-items: center; margin-left: 6px; height: 18px; padding: 0 7px;
    border-radius: 9px; border: 1px solid #c9d6f2; background: #f1f6ff; color: #1f6feb;
    font-size: 11px; font-weight: 600; cursor: pointer; vertical-align: middle; white-space: nowrap;
  }
  .chip:hover { background: #e2ecff; }
  .chip.ok { color: #1a7f37; border-color: #b7e1c2; background: #effaf2; }
  .chip.err { color: #cf222e; border-color: #f2c4c7; background: #fff3f3; }
`;

function queuedMessage(r) {
  if (r.altium_open) return "Queued. The Altium dialog will pick it up.";
  if (r.launched) return "Queued. Opening the Altium dialog...";
  return "Queued. Run ImportLcsc in Altium to import it.";
}

// --- detail page card -----------------------------------------------------------

let card = null;
let cardId = null;
let dismissed = new Set();

function showCard(id) {
  if (cardId === id && card) return;
  removeCard();
  if (!id || dismissed.has(id)) return;
  cardId = id;

  card = document.createElement("lcsc-altium-card");
  const root = card.attachShadow({ mode: "closed" });
  root.innerHTML = `
    <style>${STYLE}</style>
    <div class="card">
      <div class="top"><span class="brand">easyeda2altium</span><button class="close" title="Hide">&times;</button></div>
      <div class="id"></div>
      <div class="row">
        <button class="btn primary import">Import to Altium</button>
        <button class="btn secondary step" title="Download the STEP model">STEP</button>
      </div>
      <div class="status"></div>
    </div>`;
  root.querySelector(".id").textContent = id;
  const status = root.querySelector(".status");
  const setStatus = (text, cls = "") => { status.textContent = text; status.className = "status " + cls; };

  root.querySelector(".close").onclick = () => { dismissed.add(id); removeCard(); };

  const importBtn = root.querySelector(".import");
  importBtn.onclick = async () => {
    importBtn.disabled = true;
    setStatus("Sending...");
    const r = await send({ type: "queue", id });
    importBtn.disabled = false;
    r.ok ? setStatus(queuedMessage(r), "ok") : setStatus(r.error, "err");
  };

  const stepBtn = root.querySelector(".step");
  stepBtn.onclick = async () => {
    stepBtn.disabled = true;
    setStatus("Fetching STEP model...");
    const r = await send({ type: "step", id });
    stepBtn.disabled = false;
    r.ok ? setStatus("Download started.", "ok") : setStatus(r.error, "err");
  };

  document.documentElement.appendChild(card);
}

function removeCard() {
  card?.remove();
  card = null;
  cardId = null;
}

// --- chips next to LCSC numbers in lists ------------------------------------------

const chips = new Map();  // id -> chip element, so each part gets one chip

// Inserts the chip right after textNode, so it sits inline next to the part name.
// Clicks are stopped so a surrounding link doesn't navigate.
function addChip(textNode, id) {
  if (chips.get(id)?.isConnected || id === cardId) return;
  const host = document.createElement("lcsc-altium-chip");
  chips.set(id, host);
  const root = host.attachShadow({ mode: "closed" });
  root.innerHTML = `<style>${STYLE}</style><span class="chip" title="Import ${id} to Altium">Altium</span>`;
  const chip = root.querySelector(".chip");
  chip.onclick = async (e) => {
    e.preventDefault();
    e.stopPropagation();
    chip.textContent = "...";
    const r = await send({ type: "queue", id });
    chip.textContent = r.ok ? "Queued" : "Error";
    chip.className = "chip " + (r.ok ? "ok" : "err");
    chip.title = r.ok ? queuedMessage(r) : r.error;
  };
  const marker = textNode.parentElement.closest("a") || textNode.parentElement;
  marker.dataset.lcscAltium = "1";
  textNode.after(host);
}

function firstText(el) {
  const w = document.createTreeWalker(el, NodeFilter.SHOW_TEXT, {
    acceptNode: (n) => (n.data.trim() ? NodeFilter.FILTER_ACCEPT : NodeFilter.FILTER_REJECT),
  });
  return w.nextNode();
}

function visible(el) {
  return el.getClientRects().length > 0;
}

function scanForIds() {
  // Product links first (search results), so the chip sits next to the part title.
  for (const a of document.querySelectorAll('a[href*="product-detail"], a[href*="partdetail"]')) {
    if (a.dataset.lcscAltium || !a.textContent.trim() || a.querySelector("img") || !visible(a)) continue;
    const id = ID_IN_URL.exec(new URL(a.href, location.href).pathname)?.[1];
    const text = firstText(a);
    if (id && text) addChip(text, id);
  }

  // Then bare LCSC numbers in tables.
  const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, {
    acceptNode(node) {
      const el = node.parentElement;
      if (!el || !ID_TEXT.test(node.data)) return NodeFilter.FILTER_REJECT;
      if (el.closest("script, style, input, textarea, [contenteditable], lcsc-altium-card")) {
        return NodeFilter.FILTER_REJECT;
      }
      if (el.dataset.lcscAltium || el.closest("a")?.dataset.lcscAltium) return NodeFilter.FILTER_REJECT;
      return visible(el) ? NodeFilter.FILTER_ACCEPT : NodeFilter.FILTER_REJECT;
    },
  });
  const found = [];
  while (walker.nextNode()) found.push(walker.currentNode);
  for (const node of found.slice(0, 200)) addChip(node, ID_TEXT.exec(node.data)[1]);
}


// --- page changes (both sites are single-page apps) -------------------------------

let lastUrl = null;
let scanTimer = null;

function onPageChange() {
  if (location.href !== lastUrl) {
    lastUrl = location.href;
    showCard(ID_IN_URL.exec(location.pathname)?.[1] || null);
  }
  clearTimeout(scanTimer);
  scanTimer = setTimeout(scanForIds, 400);
}

new MutationObserver(onPageChange).observe(document.body, { childList: true, subtree: true });
onPageChange();
