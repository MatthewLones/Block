const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const root = process.argv[2];
const event = () => {
  const listeners = [];
  return { addListener: f=>listeners.push(f), emit: v=>Promise.all(listeners.map(f=>f(v))) };
};
async function test(family) {
  const dir = family === 'Safari' ? process.argv[3]+'/Contents/PlugIns/PauseTabs.appex/Contents/Resources' : root+'/'+family;
  const manifest = JSON.parse(fs.readFileSync(dir+'/manifest.json'));
  const origins = new Set(), scripts = new Map(), injected = [], reports = [];
  const ext = {
    runtime:{getManifest:()=>manifest,getURL:file=>"moz-extension://test/"+file,onConnect:event()},
    permissions:{
      onAdded:event(),onRemoved:event(),
      contains:async v=>origins.has(v.origins[0])
    },
    tabs:{query:async({url})=>{
      assert.deepEqual([...url],['*://*.example.org/*']);
      return [{id:5},{id:6,discarded:true}];
    }},
    scripting:{
      getRegisteredContentScripts:async()=>Array.from(scripts.values()),
      registerContentScripts:async entries=>{
        for (const script of entries) {
          assert(!scripts.has(script.id));
          assert.equal(script.runAt,'document_start');
          assert.equal(script.allFrames,true);
          assert.deepEqual([...script.js],['pause.js']);
          scripts.set(script.id,script);
        }
      },
      unregisterContentScripts:async v=>v.ids.forEach(id=>scripts.delete(id)),
      executeScript:async v=>injected.push(v.target.tabId)
    }
  };
  const context = {[family==='Chromium'?'chrome':'browser']:ext};
  vm.runInNewContext(fs.readFileSync(dir+'/sites.js','utf8'),context);
  await ext.runtime.onConnect.emit({name:'site-access',sender:{url:'moz-extension://test/panel.html',tab:{id:4}},onDisconnect:event(),onMessage:event(),
    postMessage:m=>reports.push(JSON.parse(JSON.stringify(m)))});
  const sites = ['example.org','example.org','youtube.com','*.com','https://example.org/query'];
  await context.puckSites(sites);
  assert.deepEqual(reports.at(-1).pending,['example.org']);
  assert.equal(scripts.size,0);
  origins.add('*://*.example.org/*');
  await ext.permissions.onAdded.emit();
  assert.deepEqual(reports.at(-1).pending,[]);
  assert.equal(scripts.size,1);
  await context.puckSites(sites);
  assert.deepEqual(injected,[5]);
  origins.clear();
  await ext.permissions.onRemoved.emit();
  assert.equal(scripts.size,0);
  assert.deepEqual(reports.at(-1).pending,['example.org']);
  origins.add('*://*.example.org/*');
  await ext.permissions.onAdded.emit();
  await context.puckSites([]);
  assert.equal(scripts.size,0);
  console.log(family+' custom domains: consent, registration, existing tab, deduplication, revocation and deselection passed.');
}
test('Zen').then(()=>test('Chromium')).then(()=>process.argv[3] && test('Safari')).catch(e=>{ console.error(e); process.exitCode=1; });
