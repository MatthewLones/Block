// Use an isolated temporary pair. Requires Node 22+ and the ws package.
const assert = require('node:assert/strict')
const WebSocket = require('ws')
const base = process.argv[2]
assert(/^https:\/\//.test(base) || base==='http://127.0.0.1:8869')
const token=()=>require('node:crypto').randomBytes(32).toString('hex')
const phone=token(), mac=token(), other=token()
const headers=key=>({Authorization:'Bearer '+key})
async function send(key, route, body={}, status=200) {
  const r=await fetch(base+'/v1/'+route,{method:'POST',headers:{...headers(key),'Content-Type':'application/json'},body:JSON.stringify(body),signal:AbortSignal.timeout(9000)})
  assert.equal(r.status,status,route+' status '+r.status)
  const value=await r.json()
  assert(!('mac' in value || 'phone' in value))
  return value
}
function connect(key) {
  const ws=new WebSocket(base.replace(/^http/,'ws')+'/v1/live',{headers:headers(key),handshakeTimeout:8000})
  const pending=[],queue=[]
  ws.on('message',m=>{if(pending.length)pending.shift()(m.toString());else queue.push(m.toString())})
  ws.on('error',err=>{if(key===mac) console.log('WebSocket error:',err.message.slice(0,85))})
  ws.on('open',()=>console.log('Socket opened'))
  ws.on('close',code=>console.log('Socket closed',code))
  ws.next=()=>queue.length?Promise.resolve(queue.shift()):new Promise((resolve,reject)=>{
    const timer=setTimeout(()=>reject(Error('Missing live update')),9000)
    pending.push(m=>{clearTimeout(timer);resolve(m)})
  })
  return ws
}
;(async()=>{
 let a,b,receiver
 try {
   const offer=await send(phone,'offer')
   const start=await send(mac,'claim',{...offer,nearby:true})
   assert(start.nearbyKey && !('nearbyKey' in await send(mac,'state')))
   a=connect(mac)
   assert.equal(await a.next(),'ready');console.log('Ready received')
   const bad=connect(other)
   await new Promise((resolve,reject)=>{bad.on('unexpected-response',(_,res)=>{assert.equal(res.statusCode,401);res.resume();bad.terminate();resolve()});bad.on('open',()=>reject(Error('Unpaired socket accepted')));bad.on('error',reject)})
   for (const version of [1,2,3,4]) {
     const started=version%2?Math.floor(Date.now()/1000):null
     const t=performance.now()
     const [reply,result]=await Promise.all([send(phone,'publish',{mode:started?'Study':null,started,version,nearby:true}),a.next().then(m=>[JSON.parse(m),performance.now()-t])])
     assert(reply.nearbyKey===start.nearbyKey)
     const [event,ms]=result
     assert.equal(event.version,version);assert.equal(event.started,started)
     assert.deepEqual(Object.keys(event).sort(),['mode','started','updated','version'])
     console.log(started?'lock':'unlock',Math.round(ms),'ms to socket')
   }
   await send(phone,'publish',{version:2,mode:'Old',started:1})
   assert.equal((await send(mac,'state')).version,4)
   receiver=connect(phone)
   assert.equal(await receiver.next(),'ready')
   const marker={started:Math.floor(Date.now()/1000),version:7}
   await send(other,'release',marker,409)
   await send(phone,'release',marker,409)
   await send(mac,'release',{},400)
   assert.deepEqual(await send(mac,'release',marker),{ok:true})
   assert.equal(await receiver.next(),'refresh')
   const pending=await send(phone,'pending-release')
   assert.equal(pending.started,marker.started)
   assert.equal(pending.version,marker.version)
   assert.deepEqual(await send(other,'pending-release'),{})
   assert.equal((await send(mac,'state')).version,4)
   await send(mac,'release',{...marker,version:4},409)
   console.log('Paired emergency signal, phone refresh, isolation and stale request checks passed.')
   const replacement=await send(other,'claim',{...await send(phone,'offer'),nearby:true})
   assert.deepEqual(await send(phone,'pending-release'),{})
   assert(replacement.nearbyKey!==start.nearbyKey)
   assert.equal(await a.next(),'refresh')
   await send(mac,'state',{},401)
   b=connect(other);assert.equal(await b.next(),'ready')
   await send(phone,'unpair')
   assert.equal(await b.next(),'refresh')
   await send(other,'state',{},401)
   console.log('Pair isolation, key rotation, stale updates and unlink passed.')
 } finally {
   a?.terminate();b?.terminate();receiver?.terminate()
   await send(phone,'unpair').catch(()=>{})
 }
})().catch(e=>{console.error(e.message);process.exitCode=1})
