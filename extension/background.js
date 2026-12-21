// Talks to lcsc_server.py. Content scripts can't reach localhost themselves
// (page CORS), so everything goes through here.

const DEFAULT_SERVER = "http://127.0.0.1:5000";
const HEADERS = { "X-Lcsc-Import": "1" };

async function server() {
  const { serverUrl } = await chrome.storage.sync.get("serverUrl");
  return (serverUrl || DEFAULT_SERVER).replace(/\/+$/, "");
}

async function call(method, path) {
  const base = await server();
  let res;
  try {
    res = await fetch(base + path, { method, headers: HEADERS });
  } catch {
    return { ok: false, error: `Server not running at ${base}` };
  }
  const text = await res.text();
  if (!res.ok) {
    return { ok: false, error: text.replace(/^error=/, "").trim() || `HTTP ${res.status}` };
  }
  try {
    return { ok: true, ...JSON.parse(text) };
  } catch {
    return { ok: true, text };
  }
}

async function downloadStep(id) {
  // Check first so a missing model gives a message instead of a failed download.
  const info = await call("GET", `/info/${id}`);
  if (!info.ok) return info;
  const filename = /filename=(.*)/.exec(info.text || "")?.[1]?.trim() || `${id}.step`;
  await chrome.downloads.download({
    url: `${await server()}/step/${id}`,
    filename: `${id}_${filename}`,
  });
  return { ok: true };
}

chrome.runtime.onMessage.addListener((msg, _sender, reply) => {
  const handlers = {
    queue: () => call("POST", `/queue/${msg.id}`),
    unqueue: () => call("DELETE", `/queue/${msg.id}`),
    list: () => call("GET", "/queue"),
    step: () => downloadStep(msg.id),
    server: async () => ({ ok: true, url: await server() }),
  };
  const handler = handlers[msg.type];
  if (!handler) return false;
  handler().then(reply, (e) => reply({ ok: false, error: String(e) }));
  return true; // reply is async
});
