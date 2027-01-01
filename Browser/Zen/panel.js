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
      info.textContent = active ? "Scan again to return to your tabs." :
        "Choose websites in Puck for Mac.";
    });
    port.onDisconnect.addListener(() => {
      void ext.runtime.lastError;
      if (port === channel) offline();
    });
  } catch { offline(); }
}
document.querySelector("button").addEventListener("click",check);
check();

const access = document.querySelector("#access");
const permissions = ext.runtime.connect({name:"site-access"});
permissions.onMessage.addListener(({pending,approved=[],error})=>{
  access.replaceChildren();
  if (error) { access.textContent = error; return; }
  for (const host of pending) {
    const button = document.createElement("button");
    button.type = "button";
    button.textContent = "Allow " + host;
    button.addEventListener("click",async()=>{
      try {
        const ok = await ext.permissions.request({origins:["*://*."+host+"/*"]});
        if (ok) permissions.postMessage("refresh");
        else button.textContent = "Try again · "+host;
      } catch { button.textContent = "Check permissions · "+host; }
    });
    access.append(button);
  }
  if (approved.length) {
    const details = document.createElement("details");
    const summary = document.createElement("summary");
    summary.textContent = "Website permissions";
    details.append(summary);
    for (const host of approved) {
      const button = document.createElement("button");
      button.textContent = "Revoke " + host;
      button.addEventListener("click", async()=>{
        try {
          const removed = await ext.permissions.remove({origins:["*://*."+host+"/*"]});
          if (removed) permissions.postMessage("refresh");
          else button.textContent = "Check browser settings · " + host;
        } catch { button.textContent = "Check browser settings · " + host; }
      });
      details.append(button);
    }
    access.append(details);
  }
});
