"use strict";
const ext = typeof browser !== "undefined" ? browser : chrome;
const brand = ext.runtime.getManifest().name.split(" — ")[0];
document.querySelector("#brand").textContent = brand;
const title = document.querySelector("h1");
const info = document.querySelector("p");
let channel, timeout;
function offline() {
  title.textContent = "Mac disconnected";
  info.textContent = "Open " + brand + " for Mac. Choose Browsers and connect this browser, then check again here.";
}
function check() {
  clearTimeout(timeout);
  const old = channel;
  channel = null;
  old?.disconnect();
  title.textContent = "Connecting…";
  info.textContent = "Checking your Mac.";
  timeout = setTimeout(offline,2500);
  try {
    const port = channel = ext.runtime.connect({name:"connection-panel"});
    port.onMessage.addListener(({online,active}) => {
      if (port !== channel) return;
      clearTimeout(timeout);
      if (!online) return offline();
      title.textContent = active ? "Focus active" : "Mac connected";
      info.textContent = active ? "Selected pages are paused. Scan again to return to them." :
        "Ready for your next scan. Choose sites or run a 30-second test in Websites on your Mac.";
    });
    port.onDisconnect.addListener(() => {
      void ext.runtime.lastError;
      if (port === channel) offline();
    });
  } catch { offline(); }
}
document.querySelector("button").addEventListener("click",check);
check();
