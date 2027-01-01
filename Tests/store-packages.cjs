const assert=require("node:assert/strict");
const {execFileSync}=require("node:child_process");
const fs=require("node:fs");
for(const name of ["Mozilla","Chrome","Edge"]) {
  const archive=process.argv[2]+"/"+name+".zip";
  const files=execFileSync("unzip",["-Z1",archive],{encoding:"utf8"}).trim().split("\n");
  assert.deepEqual(files.slice().sort(),["LICENSE","background.js","icon.png","manifest.json","panel.css","panel.html","panel.js","pause.js","sites.js"]);
  const read=f=>execFileSync("unzip",["-p",archive,f]);
  const manifest=JSON.parse(read("manifest.json"));
  const src=require("../Browser/"+(name==="Mozilla"?"Zen":"Chromium")+"/manifest.json");
  delete src.key;
  assert.deepEqual(manifest,src);
  assert.equal(manifest.name, "Puck — Pause tabs");
  assert.equal((manifest.action ?? manifest.browser_action).default_title, "Puck · Connecting");
  assert(read("panel.html").toString().includes('id="brand">Puck<'));
  assert(read("pause.js").toString().includes("Paused by Puck"));
  assert(manifest.description.includes("Puck for Mac"));
  assert(!manifest.key && !manifest.update_url);
  for(const f of files.filter(f=>f!=="manifest.json")) {
    const path=f==="LICENSE"?"../Browser/LICENSE":"../Browser/Zen/"+f;
    assert(read(f).equals(fs.readFileSync(__dirname+"/"+path)));
  }
  console.log(name+" store package: source, permissions, notice and file list verified.");
}
