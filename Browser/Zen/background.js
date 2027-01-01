"use strict";
if (typeof importScripts === "function") importScripts("sites.js");
// Ports stay inside the browser. Only a pause flag reaches each page.
// The Mac has no channel for reading URLs or tab contents.
const api = typeof browser !== "undefined" ? browser : chrome;
const badge = api.action || api.browserAction;
const pages = new Map();
let sites = [];
const panels = new Set();
let online = false;
function report() {
  for (const panel of panels) {
    try { panel.postMessage({online,active:sites.length>0}); } catch { panels.delete(panel); }
  }
}
let bridge;
let retry = 1000;
let timer;
function send(port, host, resume = true) {
  const paused = sites.some(site => host === site || host.endsWith("." + site));
  try { port.postMessage({paused,resume}); } catch { pages.delete(port); }
}
function publish(blocked,resume = true) {
  sites = blocked;
  report();
  for (const [port,host] of pages) send(port,host,resume);
}
api.runtime.onConnect.addListener(port => {
  if (port.name === "connection-panel") {
    panels.add(port);
    port.onDisconnect.addListener(()=>panels.delete(port));
    connect();
    report();
    return;
  }
  if (port.name !== "block-tab" || !port.sender?.url) return;
  const host = new URL(port.sender.url).hostname.toLowerCase().replace(/\.$/, "");
  pages.set(port,host);
  port.onDisconnect.addListener(() => pages.delete(port));
  port.onMessage.addListener(() => send(port,host));
  send(port,host);
});
function offline() {
  bridge = null;
  online = false;
  publish([],false);
  badge.setBadgeText({text:"!"});
  badge.setTitle({title:"Puck · Open the Mac app to reconnect"});
  clearTimeout(timer);
  timer = setTimeout(connect,retry);
  retry = Math.min(30000,retry*2);
}
function connect() {
  if (bridge) return;
  try { bridge = api.runtime.connectNative("app.blockfocus.tabs"); }
  catch { offline(); return; }
  bridge.onDisconnect.addListener(() => { void api.runtime.lastError; offline(); });
  bridge.onMessage.addListener(({blocked,selected}) => {
    if (!Array.isArray(blocked) || !blocked.every(s=>typeof s==="string")) return;
    retry = 1000;
    online = true;
    publish(blocked);
    globalThis.puckSites?.(selected);
    badge.setBadgeText({text:blocked.length ? "ON" : ""});
    badge.setTitle({title:blocked.length ? "Puck · Focus active" : "Puck · Connected"});
  });
}
connect();
badge.onClicked?.addListener(connect);
api.runtime.onStartup?.addListener(connect);
// Only install on approved sites, including tabs open at first install.
async function attachExisting() {
  const url = api.runtime.getManifest().content_scripts[0].matches;
  for (const tab of await api.tabs.query({url})) {
    if (tab.discarded) continue;
    try {
      if (api.scripting) {
        await api.scripting.executeScript({target:{tabId:tab.id,allFrames:true},files:["pause.js"]});
      } else {
        await api.tabs.executeScript(tab.id,{file:"pause.js",runAt:"document_start",allFrames:true});
      }
    } catch { /* page closed, navigated or withheld by the browser */ }
  }
}
if (api.runtime.getManifest().manifest_version === 3) api.runtime.onInstalled.addListener(attachExisting);
else attachExisting();
