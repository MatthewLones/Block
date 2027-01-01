// Only disposable accounts and relationships created by this run.
import assert from 'node:assert/strict'
const base = process.argv[2]
assert(base.startsWith('https://') || base.startsWith('http://127.0.0.1:'))
const key = () => crypto.randomUUID().replaceAll('-','') + crypto.randomUUID().replaceAll('-','')
const a=key(), b=key(), handle='qa'+key().slice(0,13)
async function send(id,path,data={},status=200) {
  const r=await fetch(base+'/v1/'+path,{method:'POST',headers:{'content-type':'application/json',authorization:'Bearer '+id},body:JSON.stringify(data),signal:AbortSignal.timeout(15000)})
  const body=await r.json()
  assert.equal(r.status,status,path+' '+r.status+' '+(body.error||''))
  return body
}
const profile={name:'Alex',days:4,expires:Math.floor(Date.now()/1000)+43200}
try {
  const one=await send(a,'join',profile), two=await send(b,'join',profile)
  await send(a,'username',{username:'x!'},400)
  await send(a,'username',{username:handle.toUpperCase()})
  await send(a,'username',{username:handle})
  await send(b,'username',{username:handle},409)
  await send(b,'username',{username:handle+'b'})
  const totals={endDay:Math.floor(Date.now()/86400000),minutes:Array(91).fill(42)}
  await send(b,'activity',{...totals,enabled:true,minutes:[1]},400)
  await send(b,'activity',{...totals,enabled:true,endDay:0},400)
  const stats={seconds:7200,days:3,sessions:7,longest:1800,bestWeek:3600,streak:2}
  await send(b,'activity',{...totals,enabled:true,stats:{...stats,longest:-1}},400)
  await send(b,'activity',{...totals,enabled:true,stats:{...stats,unwanted:'omit'}})
  await send(b,'request',{username:handle.toUpperCase()})
  await send(b,'presence',{active:1},400)
  await send(b,'presence',{active:true})
  const received=await send(a,'list')
  assert.equal(received.people[0].activity,undefined)
  assert.equal(received.people[0].stats,undefined)
  assert.equal(received.people[0].liveSeconds,undefined)
  assert.equal(received.username,handle)
  assert.equal(received.people[0].username,handle+'b')
  assert.equal(received.people[0].days,0)
  assert.equal(received.people[0].photo,null)
  assert.equal(received.people[0].name,'Alex')
  await send(a,'accept',two)
  const remaining=(await send(a,'list')).people[0].liveSeconds
  assert.ok(remaining > 0 && remaining <= 180)
  await send(b,'presence',{active:false})
  assert.equal((await send(a,'list')).people[0].liveSeconds,undefined)
  assert.equal((await send(b,'list')).people[0].days,4)
  assert.equal((await send(b,'list')).people[0].activity,undefined)
  assert.deepEqual((await send(a,'list')).people[0].activity,totals)
  assert.deepEqual((await send(a,'list')).people[0].stats,stats)
  await send(b,'activity',{...totals,enabled:true})
  await send(b,'activity',{...totals,stats})
  const limited=(await send(a,'list')).people[0]
  assert.equal(limited.stats,undefined)
  assert.deepEqual(limited.activity,totals)
  await send(b,'activity',{...totals,enabled:true,stats})
  await send(b,'activity',{enabled:false})
  await send(b,'activity',totals,409)
  assert.equal((await send(a,'list')).people[0].activity,undefined)
  await send(b,'activity',{...totals,enabled:true})
  assert.equal((await send(a,'list')).people[0].stats,undefined)
  await send(b,'remove',one)
  assert.deepEqual((await send(a,'list')).people,[])
  await send(b,'request',one)
  await send(a,'delete')
  assert.deepEqual((await send(b,'list')).people,[])
  await send(a,'join',profile)
  await send(a,'username',{username:handle})
  console.log('Private activity, revocation, late writes, unique handles, same names, retry, consent, acceptance, legacy codes and cascade passed.')
} finally {
  for(const token of [a,b]) await send(token,'delete').catch(error=>{if(!error.message.includes('401')) throw error})
}
