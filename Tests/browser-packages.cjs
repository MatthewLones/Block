// Run against the exact Extensions directory produced by Browser/package.sh.
const fs = require("node:fs");
const assert = require("node:assert/strict");
const vm = require("node:vm");
const crypto = require("node:crypto");
const {execFileSync} = require("node:child_process");
const root = process.argv[2];
assert(root, "Pass the built Extensions directory");
const sites = ["youtube.com","youtube-nocookie.com","youtu.be","x.com","twitter.com","instagram.com"];
const patterns = sites.map(site => "*://*."+site+"/*").sort();
const native = fs.readFileSync(__dirname+"/../Mac/BrowserSetup.swift","utf8");
function event() {
  const listeners = [];
  return {addListener(fn){listeners.push(fn)},emit(payload){return Promise.all(listeners.map(fn=>fn(payload)))}};
}
async function check(family) {
  const dir = root+"/"+family;
  const gecko = family === "Zen";
  const files = ["background.js","icon.png","manifest.json","panel.css","panel.html","panel.js","pause.js","sites.js"];
  const unzip = (...args) => execFileSync("unzip",args);
  assert.deepEqual(unzip("-Z1",dir+".zip").toString().trim().split("\n").sort(),files);
  for (const f of files) assert(unzip("-p",dir+".zip",f).equals(fs.readFileSync(dir+"/"+f)));
  const m = JSON.parse(fs.readFileSync(dir+"/manifest.json"));
  assert.deepEqual(m.content_scripts[0].matches.slice().sort(),patterns);
  assert.equal(m.content_scripts[0].all_frames,true);
  assert.equal(m.content_scripts[0].run_at,"document_start");
  assert.deepEqual(m.optional_permissions ?? m.optional_host_permissions,["*://*/*"]);
  if (gecko) {
    assert.equal(m.manifest_version,2);
    assert.deepEqual(m.permissions.slice().sort(),[...patterns,"nativeMessaging","scripting"].sort());
    assert(native.includes('["'+m.browser_specific_settings.gecko.id+'"]'));
  } else {
    assert.equal(m.manifest_version,3);
    assert.deepEqual(m.host_permissions.slice().sort(),patterns);
    assert.deepEqual(m.permissions.slice().sort(),["nativeMessaging","scripting"]);
    const id = crypto.createHash("sha256").update(Buffer.from(m.key,"base64")).digest("hex")
      .slice(0,32).replace(/./g,h=>String.fromCharCode(97+parseInt(h,16)));
    assert(native.includes('chromeID = "'+id+'"'));
  }
  const injected = [], deliveries = [], badges = [];
  const host = {onMessage:event(),onDisconnect:event()};
  let connections = 0, retry;
  const runtime = {onInstalled:event(),onStartup:event(),onConnect:event(),getManifest:()=>m,
    connectNative(name) {assert.equal(name,"app.blockfocus.tabs"); connections++; return host;}};
  const api = {runtime, tabs:{query:async({url})=>{
    assert.deepEqual([...url].sort(),patterns);
    return [{id:7},{id:8,discarded:true}];
  }}};
  const badge = {setTitle(){},setBadgeText({text}){badges.push(text)},onClicked:event()};
  if (gecko) {
    api.browserAction=badge;
    api.tabs.executeScript=async(id,opts)=>injected.push([id,opts.file]);
  } else {
    api.action=badge;
    api.scripting={executeScript:async({target,files})=>injected.push([target.tabId,files[0]])};
  }
  vm.runInNewContext(fs.readFileSync(dir+"/background.js","utf8"),{
    [gecko?"browser":"chrome"]:api, URL, setTimeout(fn){retry=fn},clearTimeout(){}
  });
  await runtime.onInstalled.emit();
  await runtime.onStartup.emit();
  assert.equal(connections,1);
  assert.deepEqual(injected,[[7,"pause.js"]]);
  for(const site of sites) {
    const url="https://www."+site+"/private?q=secret";
    await runtime.onConnect.emit({name:"block-tab",sender:{url},onMessage:event(),onDisconnect:event(),
      postMessage(msg){assert.deepEqual(Object.keys(msg).sort(),["paused","resume"]);deliveries.push(msg.paused)}});
  }
  const updates = [];
  await runtime.onConnect.emit({name:"connection-panel",onDisconnect:event(),postMessage(m){updates.push(JSON.stringify(m))}});
  assert.equal(updates.at(-1),JSON.stringify({online:false,active:false}));
  deliveries.length=0;
  await host.onMessage.emit({blocked:sites});
  assert.deepEqual(deliveries,sites.map(()=>true));
  assert.equal(updates.at(-1),JSON.stringify({online:true,active:true}));
  await host.onDisconnect.emit();
  assert.equal(badges.at(-1),"!");
  assert.equal(updates.at(-1),JSON.stringify({online:false,active:false}));
  assert.deepEqual(deliveries.slice(sites.length),sites.map(()=>false));
  retry();
  assert.equal(connections,2);
  console.log(family+": package, host ID, site permissions, injection, six domains and reconnect passed.");
}
check("Zen").then(()=>check("Chromium")).catch(e=>{console.error(e);process.exitCode=1});
