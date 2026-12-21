const $ = (id) => document.getElementById(id);
const send = (msg) => chrome.runtime.sendMessage(msg);

function normalize(v) {
  v = v.trim().toUpperCase();
  if (/^\d+$/.test(v)) v = "C" + v;
  return /^C\d{1,10}$/.test(v) ? v : null;
}

function setMsg(text, cls = "") {
  $("msg").textContent = text;
  $("msg").className = "msg " + cls;
}

async function refresh() {
  const r = await send({ type: "list" });
  $("dot").className = "dot " + (r.ok ? "ok" : "err");
  $("serverText").textContent = r.ok ? "Server running" : "Server offline";
  const altium = $("altium");
  altium.textContent = r.ok && r.altium_open ? "dialog open" : "dialog closed";
  altium.className = "badge" + (r.ok && r.altium_open ? " ok" : "");

  const list = $("queue");
  list.replaceChildren();
  for (const id of r.ok ? r.queued : []) {
    const li = document.createElement("li");
    li.textContent = id;
    const rm = document.createElement("button");
    rm.textContent = "×";
    rm.title = "Remove";
    rm.onclick = async () => { await send({ type: "unqueue", id }); refresh(); };
    li.append(rm);
    list.append(li);
  }
  $("empty").style.display = list.children.length ? "none" : "block";
  if (!r.ok) $("empty").textContent = r.error;
}

$("add").onsubmit = async (e) => {
  e.preventDefault();
  const id = normalize($("id").value);
  if (!id) return setMsg("Enter an LCSC number like C2040.", "err");
  const r = await send({ type: "queue", id });
  r.ok ? setMsg(`${id} queued.`, "ok") : setMsg(r.error, "err");
  if (r.ok) $("id").value = "";
  refresh();
};

$("step").onclick = async () => {
  const id = normalize($("id").value);
  if (!id) return setMsg("Enter an LCSC number like C2040.", "err");
  setMsg("Fetching STEP model...");
  const r = await send({ type: "step", id });
  r.ok ? setMsg("Download started.", "ok") : setMsg(r.error, "err");
};

$("serverUrl").onchange = async () => {
  const v = $("serverUrl").value.trim();
  await chrome.storage.sync.set({ serverUrl: v });
  refresh();
};

(async () => {
  const { serverUrl } = await chrome.storage.sync.get("serverUrl");
  $("serverUrl").value = serverUrl || "";
  $("id").focus();
  refresh();
  setInterval(refresh, 2000);
})();
