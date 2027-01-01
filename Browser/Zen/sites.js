// Runs only in the background context. Never send a browsing URL to the Mac.
"use strict";
globalThis.puckSites = (() => {
  const ext = typeof browser !== "undefined" ? browser : chrome;
  const builtIn = ext.runtime.getManifest().content_scripts[0].matches;
  const origin = host => "*://*." + host + "/*";
  const panels = new Set();
  let selected, queue = Promise.resolve(), status = {pending:[]}, first = true;
  function report() {
    for (const panel of panels) {
      try { panel.postMessage(status); } catch { panels.delete(panel); }
    }
  }
  async function attach(url) {
    if (!url.length) return;
    for (const tab of await ext.tabs.query({url})) {
      if (tab.discarded || tab.id == null) continue;
      try {
        await ext.scripting.executeScript({target:{tabId:tab.id,allFrames:true}, files:["pause.js"]});
      } catch { /* Tab closed, restricted page or withheld permission. */ }
    }
  }
  async function sync() {
    if (!selected) return;
    const matches = [], pending = [];
    const scripts = ext.scripting;
    for (const host of selected) {
      const pattern = origin(host);
      if (await ext.permissions.contains({origins:[pattern]})) matches.push(pattern);
      else pending.push(host);
    }
    // One registration per domain. A new grant never displaces an existing one.
    const registrations = (await scripts.getRegisteredContentScripts()).filter(s=>s.id.startsWith("puck-"));
    const obsolete = registrations.filter(s=>!matches.includes(s.matches[0])).map(s=>s.id);
    if (obsolete.length) await scripts.unregisterContentScripts({ids:obsolete});
    const added = matches.filter(pattern=>!registrations.some(s=>s.matches[0]===pattern));
    if (added.length) {
      await scripts.registerContentScripts(added.map(pattern=>({
        id:"puck-"+pattern.slice(6,-2), matches:[pattern], js:["pause.js"],
        allFrames:true, runAt:"document_start"
      })));
    }
    await attach(first ? matches : added);
    first = false;
    status = {pending, approved:matches.map(m=>m.slice(6,-2))};
    report();
  }
  function refresh() {
    queue = queue.then(sync).catch(()=>{
      status = {pending:[],error:"Couldn’t update website access. Reopen the extension or check browser permissions."};
      report();
    });
    return queue;
  }
  ext.permissions.onAdded.addListener(refresh);
  ext.permissions.onRemoved.addListener(refresh);
  ext.runtime.onConnect.addListener(port=>{
    if (port.name !== "site-access" || (port.sender?.url && port.sender.url !== ext.runtime.getURL("panel.html"))) return;
    panels.add(port);
    port.onDisconnect.addListener(()=>panels.delete(port));
    port.onMessage.addListener(refresh);
    report();
    refresh();
  });
  return hosts=>{
    if (!Array.isArray(hosts)) return;
    const next = [...new Set(hosts.filter(h=>typeof h==="string" && /^[a-z0-9.-]+$/.test(h) &&
      h.includes(".") && !builtIn.includes(origin(h))))].sort();
    if (JSON.stringify(selected)===JSON.stringify(next)) return queue;
    selected = next;
    return refresh();
  };
})();
