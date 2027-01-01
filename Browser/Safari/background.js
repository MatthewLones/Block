"use strict";
// Safari's native port delivers invalidations. Read a fresh snapshot from the
// containing app's extension at startup and on every change, including wake.
const pages = new Map(), panels = new Set();
const app = "app.blockfocus.companion";
let sites = [], online = false, generation = 0, nativePort, lastCheck = 0, retry;
function send(port, host) {
  const paused = sites.some(s => host === s || host.endsWith("." + s));
  try { port.postMessage({paused, resume:online}); } catch { pages.delete(port); }
}
async function refresh() {
  const request = ++generation;
  lastCheck = Date.now();
  let value;
  try { value = await browser.runtime.sendNativeMessage(app,{type:"snapshot"}); } catch {}
  if (generation !== request) return;
  online = value?.online === true && Array.isArray(value.blocked);
  sites = online ? value.blocked : [];
  if (online) globalThis.puckSites?.(value.selected);
  for (const panel of panels) {
    try { panel.postMessage({online, active:sites.length>0}); } catch { panels.delete(panel); }
  }
  for (const [port,host] of pages) send(port,host);
}
function connect() {
  if (!nativePort) {
    try {
      nativePort = browser.runtime.connectNative(app);
      nativePort.onMessage.addListener(refresh);
      nativePort.onDisconnect.addListener(() => {
        nativePort = null;
        refresh();
        clearTimeout(retry);
        if (pages.size || panels.size) retry = setTimeout(connect,2000);
      });
    } catch {
      nativePort = null;
      clearTimeout(retry);
      if (pages.size || panels.size) retry = setTimeout(connect, 3000);
    }
  }
  refresh();
}
browser.runtime.onConnect.addListener(port => {
  if (port.name === "connection-panel") {
    panels.add(port);
    port.onDisconnect.addListener(()=>panels.delete(port));
    connect();
    return;
  }
  if (port.name !== "block-tab" || !port.sender?.url) return;
  const host = new URL(port.sender.url).hostname.toLowerCase().replace(/\.$/,"");
  pages.set(port,host);
  port.onDisconnect.addListener(() => pages.delete(port));
  port.onMessage.addListener(() => {
    // Coalesce simultaneous checks from blocked tabs.
    if (!nativePort || Date.now()-lastCheck > 3000) connect();
    else send(port,host);
  });
  send(port,host);
  connect();
});
// Reconnect when a nonpersistent background page wakes for a new grant.
browser.permissions?.onAdded?.addListener(connect);
browser.runtime.onStartup?.addListener(connect);
connect();
