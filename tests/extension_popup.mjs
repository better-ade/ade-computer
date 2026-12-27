// For tests/test_image.sh image_switches_off: node extension_popup.mjs <debugging port> <extension id>
// Opens the ADE Browser extension's real toolbar popup (the extension answers no other page) and prints what it says of
// the waiting folder and what is stored. It presses nothing. Node's own WebSocket; nothing to install.
const [port, id] = process.argv.slice(2);
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const { webSocketDebuggerUrl } = await (await fetch(`http://127.0.0.1:${port}/json/version`)).json();
const ws = new WebSocket(webSocketDebuggerUrl);
await new Promise((ok, no) => { ws.onopen = ok; ws.onerror = () => no(new Error("no debugging socket")); });
let n = 0; const waiting = new Map();
ws.onmessage = ({ data }) => { const m = JSON.parse(data), w = waiting.get(m.id); if (w) { waiting.delete(m.id); m.error ? w[1](new Error(m.error.message)) : w[0](m.result); } };
const send = (method, params = {}, sessionId) => new Promise((ok, no) => { waiting.set(++n, [ok, no]); ws.send(JSON.stringify({ id: n, method, params, sessionId })); });
async function target(type, start) {
  for (let i = 0; i < 40; i++, await sleep(250)) {
    const t = (await send("Target.getTargets", { filter: [{}] })).targetInfos.find((x) => (!type || x.type === type) && x.url.startsWith(start));
    if (t) return (await send("Target.attachToTarget", { targetId: t.targetId, flatten: true })).sessionId;
  }
  throw new Error("no target " + start);
}
async function run(session, expression) {
  const r = await send("Runtime.evaluate", { expression, awaitPromise: true, returnByValue: true, userGesture: true }, session);
  if (r.exceptionDetails) throw new Error(r.exceptionDetails.exception?.description || r.exceptionDetails.text);
  return r.result.value;
}
const worker = await target("service_worker", `chrome-extension://${id}/`);
await run(worker, "chrome.action.openPopup()");
const popup = await target("", `chrome-extension://${id}/popup.html`);
let state;
for (let i = 0; i < 40; i++, await sleep(250)) { state = await run(popup, 'chrome.runtime.sendMessage({ type: "state" })'); if (state?.waiting?.length) break; }
await sleep(500);
const folder = state.waiting[0];
console.log("folder " + folder.folder);
console.log(`switches any-site=${folder.anySite} automation=${folder.automation} sites=${folder.sites.length} shared=${state.shared !== null}`);
console.log("popup " + (await run(popup, "document.body.innerText")).replace(/\s+/g, " ").trim());
console.log("stored " + JSON.stringify(await run(worker, "chrome.storage.local.get()")));
ws.close();
