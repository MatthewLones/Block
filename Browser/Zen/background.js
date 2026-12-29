"use strict";
// Keep the tab's host in memory only. Never send page information to the Mac.
const pages = new Map();
let sites = [];
let bridge;
let retry = 1000;
function send(port, host) {
  const paused = sites.some(site => host === site || host.endsWith("." + site));
  try { port.postMessage({paused}); } catch { pages.delete(port); }
}
function publish(blocked) {
  sites = blocked;
  for (const [port,host] of pages) send(port,host);
}
browser.runtime.onConnect.addListener(port => {
  if (port.name !== "block-tab" || !port.sender?.url) return;
  const host = new URL(port.sender.url).hostname.toLowerCase().replace(/\.$/, "");
  pages.set(port,host);
  port.onDisconnect.addListener(() => pages.delete(port));
  port.onMessage.addListener(() => send(port,host));
  send(port,host);
});
function offline() {
  bridge = null;
  publish([]);
  browser.browserAction.setBadgeText({text:"!"});
  browser.browserAction.setTitle({title:"Block · Mac helper unavailable"});
  setTimeout(connect, retry);
  retry = Math.min(30000, retry*2);
}
function connect() {
  try { bridge = browser.runtime.connectNative("app.blockfocus.tabs"); }
  catch { offline(); return; }
  bridge.onDisconnect.addListener(offline);
  bridge.onMessage.addListener(({blocked}) => {
    if (!Array.isArray(blocked)) return;
    retry = 1000;
    publish(blocked);
    browser.browserAction.setBadgeText({text:blocked.length ? "ON" : ""});
    browser.browserAction.setTitle({title:blocked.length ? "Block · Tabs paused" : "Block · Ready"});
  });
}
connect();
// Firefox only attaches static content scripts to future navigations.
const url = browser.runtime.getManifest().content_scripts[0].matches;
browser.tabs.query({url}).then(tabs => {
  for (const tab of tabs) {
    if (!tab.discarded) browser.tabs.executeScript(tab.id, {
      file:"pause.js", runAt:"document_start", allFrames:true
    }).catch(() => {});
  }
});
