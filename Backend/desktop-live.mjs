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
try {
  const qr=await send(mac,'desktop')
  assert.match(qr.code,/^[a-f0-9]{32}$/)
  const reply=await send(phone,'scan',{...qr,nearby:true})
  assert.equal(reply.linked,true)
  await send(a,'scan',qr,409)
  await send(phone,'publish',{started:Math.floor(Date.now()/1000),mode:'Synthetic',version:1})
  const state=await send(mac,'state',{nearby:true})
  assert.equal(state.mode,'Synthetic')
  assert(state.nearbyKey && state.nearbyKey===reply.nearbyKey)
  await send(phone,'publish',{version:2})
  assert.equal((await send(mac,'state')).started,null)
  console.log("Live disposable QR pair, replay rejection, nearby provisioning and block/unblock passed.")
} finally {
  await send(phone,'unpair')
  await send(mac,'state',{},401)
}
