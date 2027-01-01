// Run against a built macOS Safari Web Extension, with an in-memory native port.
const fs = require("node:fs");
const vm = require("node:vm");
const assert = require("node:assert/strict");
const dir = process.argv[2]+"/Contents/PlugIns/PauseTabs.appex/Contents/Resources/";
const manifest = JSON.parse(fs.readFileSync(dir+"manifest.json"));
const original = require("../Browser/Zen/manifest.json");
assert.deepEqual(manifest.permissions,original.permissions);
assert.deepEqual(manifest.optional_permissions,original.optional_permissions);
assert.deepEqual(manifest.background.scripts,["sites.js","background.js"]);
assert.equal(manifest.version,original.version);
assert(fs.readFileSync(dir+"sites.js").equals(fs.readFileSync(__dirname+"/../Browser/Zen/sites.js")));
assert.deepEqual(manifest.content_scripts,original.content_scripts);
assert(!manifest.browser_specific_settings && manifest.browser_action.default_popup === "panel.html");
assert.equal(manifest.background.persistent,false);
assert(fs.readFileSync(dir+"pause.js").equals(fs.readFileSync(__dirname+"/../Browser/Zen/pause.js")));
function event() {
  let listener;
  return {addListener(fn){listener=fn},emit(msg){return listener(msg)}};
}
let snapshot = {online:true,blocked:["instagram.com"],selected:["example.org"]};
let configured;
let calls = 0;
const messages=event(), connect=event(), records=[];
const runtime={onConnect:connect, connectNative(){return {onMessage:messages,onDisconnect:event()}},
  async sendNativeMessage(name,body) {
    assert.equal(name,"app.blockfocus.companion");
    assert.equal(JSON.stringify(body),'{"type":"snapshot"}');
    calls++;
    return snapshot;
  }};
vm.runInNewContext(fs.readFileSync(dir+"background.js","utf8"),{browser:{runtime},URL,puckSites:list=>{configured=list}});
async function test() {
  const tab={name:"block-tab",sender:{url:"https://www.instagram.com/example"},onDisconnect:event(),onMessage:event(),
    postMessage(value){records.push({...value})}};
  connect.emit(tab);
  await new Promise(setImmediate);
  assert.deepEqual(records.at(-1),{paused:true,resume:true});
  assert.deepEqual(configured,["example.org"]);
  const current=calls;
  tab.onMessage.emit("check");
  assert.equal(calls,current);
  snapshot={online:true,blocked:[]};
  await messages.emit({name:"changed"});
  assert.deepEqual(records.at(-1),{paused:false,resume:true});
  snapshot={online:false,blocked:["instagram.com"]};
  await messages.emit({});
  assert.deepEqual(records.at(-1),{paused:false,resume:false});
  tab.onDisconnect.emit();
  const total=records.length;
  await messages.emit({});
  assert.equal(records.length,total);
  console.log("Safari package and simulated native events passed: start during focus, unlock, Mac offline, tab close.");
}
test().catch(e=>{console.error(e);process.exitCode=1});
