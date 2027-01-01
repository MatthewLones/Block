import assert from 'node:assert/strict'
import { DatabaseSync } from 'node:sqlite'
import { readFileSync } from 'node:fs'
import api from './worker.mjs'
const db = new DatabaseSync(':memory:')
for (const file of ['schema.sql','moderation.sql']) db.exec(readFileSync(new URL(file, import.meta.url),'utf8'))
const env={ LIMIT:{limit:()=>({success:true})}, DB:{
  prepare: query=>({bind:(...values)=>{
    const stmt=db.prepare(query)
    const args=query.includes('?1')?[Object.fromEntries(values.map((v,i)=>[i+1,v]))]:values
    return {
      first: key=>stmt.get(...args)?.[key],
      run: ()=>({meta:stmt.run(...args)}),
      all: ()=>({results:stmt.all(...args)})
    }
  }}),
  batch: items=>items.map(i=>i.run())
}}
async function post(id,path,data={},status=200){
  const body=JSON.stringify(data)
  const res=await api.fetch(new Request('https://test.invalid/v1/'+path,{method:'POST',body,headers:{authorization:'Bearer '+id.repeat(64),'content-type':'application/json','content-length':String(body.length)}}),env,{})
  const json=await res.json()
  assert.equal(res.status,status,path+' '+json.error)
  return json
}
const profile={name:'Alex',days:1,expires:Math.floor(Date.now()/1000)+86400}
await post('a','join',{...profile,name:'https://bad.invalid'},400)
const [a,b,c]=await Promise.all(['a','b','c'].map(id=>post(id,'join',profile)))
await post('a','request',b)
await post('c','report',a,409)
await post('b','report',a)
assert.deepEqual((await post('a','list')).people,[])
await post('a','request',b,409)
await post('b','request',a,409)
await post('c','request',a)
await post('a','accept',c)
await post('a','block',c)
await post('c','request',a,409)
assert.equal(db.prepare('select count(*) n from profile_reports').get().n,1)
await post('a','delete')
for(const table of ['profile_reports','profile_blocks']) assert.equal(db.prepare('select count(*) n from '+table).get().n,0)
console.log('Passed request and friend safety, two-way blocking, report scope, account deletion')
