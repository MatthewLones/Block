// Run with jsdom installed in your test environment. No real sites or native host.
const {JSDOM} = require("jsdom");
const fs = require("node:fs");
const assert = require("node:assert/strict");
const vm = require("node:vm");
const root = __dirname+"/../Browser/Zen/";
const pause = fs.readFileSync(root+"pause.js","utf8");
const manifest = require(root+"manifest.json");
const event = () => {
  const listeners=[];
  return {addListener(fn){listeners.push(fn)},send(arg){listeners.forEach(f=>f(arg))}};
};
const host = {onMessage:event(),onDisconnect:event()};
const runtime = {getManifest:()=>manifest, onConnect:event(), connectNative:()=>host};
const browser = {runtime, browserAction:{setBadgeText(){},setTitle(){}}, tabs:{query:async()=>[]}};
vm.runInNewContext(fs.readFileSync(root+"background.js","utf8"),{browser,URL,setTimeout(){},clearTimeout(){}});
function setup(index,url) {
  const {window:w} = new JSDOM('<textarea>draft</textarea><video></video>',{url,runScripts:"outside-only"});
  const d = w.document;
  const media = d.querySelector("video");
  media.currentTime = 120*index+23;
  let paused = index===3;
  Object.defineProperty(media,"paused",{get:()=>paused});
  media.pause = ()=>{paused=true};
  media.play = async()=>{paused=false;media.dispatchEvent(new w.Event("play"))};
  w.HTMLDialogElement.prototype.showModal = function(){this.open=true};
  w.HTMLDialogElement.prototype.close = function(){this.open=false};
  const incoming = event(), outgoing = event(), disconnected = event();
  let queued;
  const port = {name:"block-tab", sender:{url}, onMessage:outgoing, onDisconnect:disconnected, postMessage(m){queued=m;incoming.send(m)}};
  w.browser={runtime:{connect(){
    runtime.onConnect.send(port);
    return {postMessage:m=>outgoing.send(m),onMessage:incoming,onDisconnect:disconnected};
  }}};
  w.eval(pause);
  w.eval(pause);
  incoming.send(queued);
  return {w,media,disconnected,check(active,interrupted=false) {
    assert.equal(d.querySelectorAll("dialog[open]").length,active?1:0);
    assert.equal(media.paused,interrupted || active || index===3);
    assert.equal(media.currentTime,120*index+23);
    assert.equal(w.location.href,url);
    assert.equal(d.querySelector("textarea").value,"draft");
  }};
}
const tabs=Array.from({length:5},(_,i)=>setup(i,"https://www.youtube.com/watch?v="+i));
const other=setup(6,"https://youtube.com.example.org/");
const on=()=>host.onMessage.send({blocked:["youtube.com"]});
const off=()=>host.onMessage.send({blocked:[]});
on();on();
other.check(false);
tabs.forEach(t=>t.check(true));
tabs[3].media.play();
tabs[3].check(true);
const later=setup(7,"https://m.youtube.com/");
later.check(true);
tabs.push(later);
off();off();
tabs.forEach(t=>t.check(false));
on();
tabs[0].disconnected.send();
tabs[0].check(false,true);
host.onDisconnect.send();
tabs.forEach(t=>t.check(false,true));
[...tabs,other].forEach(t=>t.w.close());
console.log("Five tabs, paused vs playing, blocked replays, late tab, exact domain boundary, repeated scans, disconnect and draft preservation passed.");
