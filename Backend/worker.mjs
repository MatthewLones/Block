import {companion} from './companion.mjs'
export { SessionChannel } from './live.mjs'
const devices = ['offer','claim','publish','state','unpair','release','pending-release']
// No public directory or lookups. Requesting a friendship reveals only the
// sender's name to the recipient. Both streaks and photos require acceptance.
const reply = (body, status = 200) => Response.json(body, {
  status, headers: { "cache-control": "private, no-store", "x-content-type-options": "nosniff" }
})
const fail = (error, status = 400) => reply({ error }, status)
const hex = bytes => Array.from(bytes, x => x.toString(16).padStart(2, '0')).join('')

async function handle(request, env, ctx) {
  const route = new URL(request.url).pathname
  const live = route === '/v1/live' && request.method === 'GET'
  if (!live && (request.method !== 'POST' || ![...devices,'join','sync','list','request','accept','remove','delete'].some(x => route === '/v1/' + x)))
    return fail('Unknown endpoint', 404)
  const header = request.headers.get('authorization') || ''
  if (!/^Bearer [a-f0-9]{64}$/.test(header)) return fail('Invalid account', 401)
  const credential = hex(new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(header))))
  const ip = request.headers.get("cf-connecting-ip") || "local"
  const key = ['/v1/offer','/v1/claim','/v1/join','/v1/request'].includes(route) ? 'invite:' + ip : 'device:' + credential
  if (!(await env.LIMIT.limit({ key })).success) return fail('Please wait a minute and try again.', 429)
  const channel = mac => env.SESSIONS.get(env.SESSIONS.idFromName(mac))
  if (live) {
    if (request.headers.get('upgrade')?.toLowerCase() !== 'websocket') return fail('WebSocket required',426)
    const paired = await env.DB.prepare('SELECT 1 AS linked FROM companions WHERE mac=?1 OR (phone=?1 AND mac IS NOT NULL)').bind(credential).first()
    if (!paired) return fail('Pair this Mac again.',401)
    return channel(credential).fetch('https://relay.invalid/live',{headers:{Upgrade:'websocket'}})
  }
  // A dropped channel never prevents the durable phone write or HTTP recovery.
  function notify(mac, message) {
    if (!mac || !env.SESSIONS) return
    ctx.waitUntil((async () => {
      await channel(mac).fetch('https://relay.invalid/event',{method:'POST',body:message})
    })().catch(()=>{}))
  }
  if (!request.headers.get('content-type')?.startsWith('application/json') ||
      Number(request.headers.get('content-length') ?? Infinity) > 48000) return fail('Invalid request size', 413)
  const data = await request.json().catch(() => null)
  if (!data || typeof data !== 'object') return fail('Invalid request')
  const db = env.DB
  const sql = (text, ...args) => db.prepare(text).bind(...args)
  const now = Math.floor(Date.now()/1000)
  if (devices.includes(route.slice(4))) return companion(route,credential,sql,data,now,notify)
  let me = await sql('SELECT code FROM profiles WHERE credential=?', credential).first('code')
  if (!me && route !== '/v1/join') return fail('Profile unavailable', 401)
  if (route === '/v1/join' || route === '/v1/sync') {
    const {name, photo = null, days, expires} = data
    if (typeof name !== 'string' || !name.trim() || name.length > 100 || /[\p{Cc}\p{Bidi_Control}\p{Zl}\p{Zp}]/u.test(name))
      return fail('Choose a short display name.')
    if (!Number.isInteger(days) || days < 0 || days > 100000 || !Number.isInteger(expires) ||
        expires < now - 86400 || expires > now + 3*86400) return fail('Check your date and time.')
    if (photo !== null && (typeof photo !== 'string' || photo.length > 44000 || !/^\/9j\/[a-zA-Z0-9+/]+={0,2}$/.test(photo))) return fail('Invalid photo')
    if (!me) {
      const code = hex(crypto.getRandomValues(new Uint8Array(5))).toUpperCase()
      await sql('INSERT INTO profiles(code,credential,name,photo,days,expires) VALUES (?,?,?,?,?,?) ON CONFLICT(credential) DO NOTHING',
        code,credential,name.trim(),photo,days,expires).run()
      me = await sql('SELECT code FROM profiles WHERE credential=?', credential).first('code')
    } else {
      await sql('UPDATE profiles SET name=?1,photo=?2,days=?3,expires=?4 WHERE code=?5 AND (name IS NOT ?1 OR photo IS NOT ?2 OR days!=?3 OR expires!=?4)',
        name.trim(),photo,days,expires,me).run()
    }
    return reply({code:me})
  }
  if (route === '/v1/delete') {
    await sql('DELETE FROM profiles WHERE credential=?', credential).run()
    return reply({ok:true})
  }
  if (route === '/v1/list') {
    const {results} = await sql(`SELECT p.code,
      CASE WHEN f.accepted OR f.recipient=?1 THEN p.name ELSE '' END AS name,
      CASE WHEN f.accepted THEN p.photo END AS photo,
      CASE WHEN f.accepted AND p.expires>?2 THEN p.days ELSE 0 END AS days,
      CASE WHEN f.accepted THEN 'friend' WHEN f.sender=?1 THEN 'sent' ELSE 'received' END AS status
      FROM friendships f JOIN profiles p ON p.code=CASE WHEN f.sender=?1 THEN f.recipient ELSE f.sender END
      WHERE f.sender=?1 OR f.recipient=?1 ORDER BY p.name COLLATE NOCASE`,me,now).all()
    return reply({people:results})
  }
  const code = data.code
  if (typeof code !== 'string' || !/^[A-F0-9]{10}$/.test(code) || code === me) return fail('Check the friend code.')
  if (route === '/v1/request') {
    const {meta} = await sql(`INSERT OR IGNORE INTO friendships(sender,recipient)
      SELECT ?1,code FROM profiles WHERE code=?2
      AND (SELECT count(*) FROM friendships WHERE sender=?1 OR recipient=?1)<100
      AND (SELECT count(*) FROM friendships WHERE sender=?2 OR recipient=?2)<100`,me,code).run()
    if (!meta.changes) return fail('Check the code or your existing requests.',409)
  } else if (route === '/v1/accept') {
    const {meta} = await sql('UPDATE friendships SET accepted=1 WHERE recipient=? AND sender=? AND accepted=0',me,code).run()
    if (!meta.changes) return fail('Request no longer available.',409)
  } else {
    await sql('DELETE FROM friendships WHERE (sender=?1 AND recipient=?2) OR (sender=?2 AND recipient=?1)',me,code).run()
  }
  return reply({ok:true})
}

export default {
  async scheduled(_,env) {
    const now=Math.floor(Date.now()/1000)
    await env.DB.batch([
      env.DB.prepare('DELETE FROM mac_release WHERE requested<=?').bind(now-86400),
      env.DB.prepare('UPDATE recovery SET sent=NULL,photo=NULL WHERE sent<=?').bind(now-86400),
      env.DB.prepare('DELETE FROM companions WHERE (mac IS NULL AND deadline<=?) OR updated<?').bind(now,now-90*86400)
    ])
  },
  async fetch(request, env, ctx) {
    try { return await handle(request, env, ctx) }
    catch { return fail('Friends is temporarily unavailable.',503) }
  }
}
