import assert from 'node:assert/strict'
import {DatabaseSync} from 'node:sqlite'
import {readFileSync} from 'node:fs'
import {companion} from './companion.mjs'
const conn = new DatabaseSync(':memory:')
conn.exec(readFileSync(new URL('schema.sql',import.meta.url),'utf8'))
const sql=(stmt,...args)=>({first:()=>conn.prepare(stmt).get(...args),all:()=>conn.prepare(stmt).all(...args),run:()=>conn.prepare(stmt).run(...args)})
const db = {batch(q) {
  conn.exec('BEGIN')
  try { const rows=q.map(item=>({results:item.all()})); conn.exec('COMMIT'); return rows }
  catch(e) { conn.exec('ROLLBACK'); throw e }
}}
let now=1000
async function call(path,key,data={},expected=200) {
  const res=await companion('/v1/'+path,key,sql,{nearby:true,...data},now,()=>{},db)
  assert.equal(res.status,expected,path)
  return res.json()
}
const first=await call('desktop','mac')
const another=await call('desktop','mac')
await call('scan','phone',first,409)
now+=300
await call('scan','phone',another,409)
const qr=await call('desktop','mac')
await call('scan','mac',qr,409)
await call('scan','phone',{code:'BLOCK-PAPER-1:no'},400)
const pair=await call('scan','phone',qr)
assert(pair.nearbyKey)
await call('scan','other',qr,409)
await call('desktop','mac',{},409)
await call('publish','phone',{version:47,started:now,mode:'Study'})
assert.equal((await call('state','mac')).nearbyKey,pair.nearbyKey)
await call('publish','phone',{version:48})
const old=await call('offer','phone')
await call('scan','phone',await call('desktop','mac2'))
await call('claim','mac3',old,409)
await call('state','mac',{},401)
assert.equal((await call('state','mac2')).version,48)
await call('unpair','phone')
await call('state','mac2',{},401)
await call('claim','mac3',await call('offer','phone'))
console.log('Passed QR expiry, rotation, wrong key, duplicate scan, replacement, nearby provisioning, sync, unpair and manual pairing')
