// Run against a deployment you own. Synthetic test profiles are deleted in finally.
import assert from 'node:assert/strict'
const base = process.argv[2]
assert(base && base.startsWith("https://"))
const device = () => crypto.randomUUID().replaceAll('-','') + crypto.randomUUID().replaceAll('-','')
const a = device(), b = device(), c = device(), phone = device(), mac = device()
async function send(device, path, body = {}, expected = 200) {
  const response = await fetch(base+'/v1/'+path, {method:'POST',headers:{
    'Authorization':'Bearer '+device,'Content-Type':'application/json'
  },body: JSON.stringify(body),signal:AbortSignal.timeout(20000)})
  if (!response.headers.get("content-type")?.includes("json")) throw Error(path+" HTTP "+response.status+" "+(await response.text()).match(/<title>.*?<\/title>/i)?.[0])
  const json = await response.json()
  assert.equal(response.status, expected, path + ' ' + response.status + ' ' + (json.error || ''))
  return json
}
const profile = (name,days) => ({name,days,expires:Math.floor(Date.now()/1000)+86400})
try {
  const pair = await send(phone,'offer')
  const started = Math.floor(Date.now()/1000)
  await send(phone,'publish',{started,mode:"Study",version:1})
  const first = await send(mac,'claim',pair)
  assert.equal(first.started,started)
  assert.equal((await send(mac,'state')).mode,'Study')
  await send(phone,'publish',{version:3})
  await send(phone,'publish',{started,mode:"Work",version:2})
  assert.equal((await send(mac,'state')).started,null)
  await send(phone,'unpair')
  console.log("Phone → Mac pairing, lock, unlock and stale-update handling passed.")
  const alex = await send(a,'join',profile('Block Test A',2))
  const blair = await send(b,'join',profile('Block Test B',5))
  await send(c,'join',profile('Block Test C',1))
  await send(a,'request',blair)
  const pending = (await send(b,'list')).people
  assert.equal(pending[0].status,'received')
  assert.equal(pending[0].days,0)
  await send(b,'accept',alex)
  assert.equal((await send(a,'list')).people[0].days,5)
  await send(b,'sync',profile('Block Test B',6))
  assert.equal((await send(a,'list')).people[0].days,6)
  assert.deepEqual((await send(c,'list')).people,[])
  await send(b,'consent',{code:alex.code,allow:true})
  const synthetic = '/9j/' + 'A'.repeat(76)
  const allowed = (await send(a,'list')).people[0]
  assert.equal(allowed.canSend,1)
  await send(a,'notice',{codes:[blair.code],photo:synthetic})
  assert.equal((await send(b,'read-notice',alex)).photo,synthetic)
  await send(b,'dismiss',alex)
  assert.equal((await send(b,'list')).people[0].notice,null)
  await send(b,'consent',{code:alex.code,allow:false})
  assert.equal((await send(a,'list')).people[0].canSend,0)
  console.log("Recovery consent, synthetic payload, receipt, dismissal and revocation passed.")
  await send(a,'remove',blair)
  assert.deepEqual((await send(b,'list')).people,[])
  await send(b,'request',alex)
  await send(a,'accept',blair)
  await send(b,'delete')
  assert.deepEqual((await send(a,'list')).people,[])
  console.log('Requests, consent, mutual streaks, automatic refresh data, isolation, removal and cascade passed.')
} finally {
  await send(phone,'unpair').catch(()=>{})
  for (const token of [a,b,c]) {
    try { await send(token,'delete') } catch (e) { if(!e.message.includes('401')) console.log(e.message.slice(0,100)) }
  }
}
