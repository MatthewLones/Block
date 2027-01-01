import {download} from './download.mjs'
import {companion} from './companion.mjs'
export { SessionChannel } from './live.mjs'
const devices = ['desktop','scan','offer','claim','publish','state','unpair','release','pending-release']
// No public directory or lookups. Requesting a friendship reveals only the
// sender's name and username to the recipient. Both streaks and photos require acceptance.
const reply = (body, status = 200) => Response.json(body, {
  status, headers: { "cache-control": "private, no-store", "x-content-type-options": "nosniff" }
})
const fail = (error, status = 400) => reply({ error }, status)
// Requests are text only. Photos are restricted to mutually accepted friends.
function unsafe(value) {
  const words = value.normalize('NFKC').toLowerCase().replace(/[_\W]+/g,' ')
  return /\b(?:fuck|shit|cunt|kill yourself|kys|nigger|faggot|porn)\b/.test(words) || /(?:https?:\/\/|www\.)/i.test(value)
}
function username(value) {
  if (typeof value !== 'string' || !/^[a-zA-Z][a-zA-Z0-9_]{2,19}$/.test(value)) return null
  return value.toLowerCase()
}
const hex = bytes => Array.from(bytes, x => x.toString(16).padStart(2, '0')).join('')

async function handle(request, env, ctx) {
  const route = new URL(request.url).pathname
  if ((route === '/download' || route === '/download/') && ['GET','HEAD'].includes(request.method))
    return download(request.method === 'HEAD')
  if (route === '/invite' && request.method === 'GET') return invite()
  const live = route === '/v1/live' && request.method === 'GET'
  if (!live && (request.method !== 'POST' || ![...devices,'join','username','sync','activity','presence','list','request','accept','remove','block','report','delete'].some(x => route === '/v1/' + x)))
    return fail('Unknown endpoint', 404)
  const header = request.headers.get('authorization') || ''
  if (!/^Bearer [a-f0-9]{64}$/.test(header)) return fail('Invalid account', 401)
  const credential = hex(new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(header))))
  const ip = request.headers.get("cf-connecting-ip") || "local"
  const key = ['/v1/desktop','/v1/scan','/v1/offer','/v1/claim','/v1/join','/v1/username','/v1/request'].includes(route) ? 'invite:' + ip : 'device:' + credential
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
  if (devices.includes(route.slice(4))) return companion(route,credential,sql,data,now,notify,db)
  let me = await sql('SELECT code FROM profiles WHERE credential=?', credential).first('code')
  if (!me && route !== '/v1/join') return fail('Profile unavailable', 401)
  if (route === '/v1/join' || route === '/v1/sync') {
    const {name, photo = null, days, expires} = data
    if (typeof name !== 'string' || !name.trim() || unsafe(name) || name.length > 100 || /[\p{Cc}\p{Bidi_Control}\p{Zl}\p{Zp}]/u.test(name))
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
  // One immutable handle per profile. Let D1 resolve simultaneous claims.
  if (route === '/v1/username') {
    const handle = username(data.username)
    if (!handle || unsafe(handle)) return fail('Use 3–20 letters, digits or underscores. Start with a letter.')
    await sql('INSERT OR IGNORE INTO usernames(username,code) VALUES (?,?)',handle,me).run()
    const saved = await sql('SELECT username FROM usernames WHERE code=?',me).first('username')
    if (saved !== handle) return fail(saved ? 'You already have a username.' : 'That username is taken.',409)
    return reply({username:saved,ok:true})
  }
  if (route === '/v1/delete') {
    await sql('DELETE FROM profiles WHERE credential=?', credential).run()
    return reply({ok:true})
  }
  // Day numbers are local calendar dates counted from 1970-01-01, without a time zone.
  const today = Math.floor(now / 86400)
  if (route === '/v1/activity') {
    if (data.enabled === false) {
      await sql('DELETE FROM focus_activity WHERE code=?',me).run()
      return reply({ok:true})
    }
    const {endDay, minutes} = data
    if (!Number.isInteger(endDay) || Math.abs(endDay-today)>1 ||
        !Array.isArray(minutes) || minutes.length!==91 ||
        !minutes.every(m => Number.isInteger(m) && m>=0 && m<=1500))
      return fail('Invalid activity totals.')
    // Only an explicit settings save creates a share. Background sync
    // can refresh an existing one but cannot undo a later revocation.
    const stats = data.stats
    const fields = ['seconds','days','sessions','longest','bestWeek','streak']
    if (stats !== undefined && (!stats || fields.some(k => !Number.isSafeInteger(stats[k]) ||
        stats[k]<0 || stats[k]>10000000000) || stats.bestWeek>8*86400 || stats.longest>stats.seconds ||
        stats.bestWeek>stats.seconds || stats.streak>stats.days)) return fail('Invalid highlights.')
    const metrics = stats ? JSON.stringify(Object.fromEntries(fields.map(k => [k,stats[k]]))) : null
    const values = [endDay, JSON.stringify(minutes), now, me]
    if (data.enabled === true) {
      await db.batch([
        sql(`INSERT INTO focus_activity(end_day,minutes,updated,code) VALUES (?,?,?,?)
          ON CONFLICT(code) DO UPDATE SET end_day=excluded.end_day,minutes=excluded.minutes,updated=excluded.updated`,...values),
        metrics ? sql(`INSERT INTO profile_highlights(metrics,updated,code) VALUES (?,?,?)
          ON CONFLICT(code) DO UPDATE SET metrics=excluded.metrics,updated=excluded.updated`,metrics,now,me)
          : sql('DELETE FROM profile_highlights WHERE code=?',me)
      ])
    } else {
      const updates=[sql('UPDATE focus_activity SET end_day=?,minutes=?,updated=? WHERE code=?',...values)]
      if (metrics) updates.push(sql('UPDATE profile_highlights SET metrics=?,updated=? WHERE code=?',metrics,now,me))
      const [{meta}]=await db.batch(updates)
      if (!meta.changes) return fail('Enable activity sharing to resume.',409)
    }
    return reply({ok:true})
  }
  if (route === '/v1/presence') {
    if (typeof data.active !== 'boolean') return fail('Invalid status.')
    // No session log. Short leases expire even after a crash or lost connection.
    if (data.active) await sql('INSERT OR REPLACE INTO friend_presence(code,expires) VALUES (?,?)',me,now+180).run()
    else await sql('DELETE FROM friend_presence WHERE code=?',me).run()
    return reply({ok:true})
  }
  if (route === '/v1/list') {
    const {results} = await sql(`SELECT p.code, u.username, a.end_day, a.minutes, h.metrics, l.expires AS live_until,
      CASE WHEN f.accepted OR f.recipient=?1 THEN p.name ELSE '' END AS name,
      CASE WHEN f.accepted THEN p.photo END AS photo,
      CASE WHEN f.accepted AND p.expires>?2 THEN p.days ELSE 0 END AS days,
      CASE WHEN f.accepted THEN 'friend' WHEN f.sender=?1 THEN 'sent' ELSE 'received' END AS status
      FROM friendships f JOIN profiles p ON p.code=CASE WHEN f.sender=?1 THEN f.recipient ELSE f.sender END
      LEFT JOIN friend_presence l ON f.accepted=1 AND l.code=p.code AND l.expires>?2
      LEFT JOIN usernames u ON u.code=p.code
      LEFT JOIN focus_activity a ON f.accepted=1 AND a.code=p.code AND a.updated>?2-604800
      LEFT JOIN profile_highlights h ON h.code=a.code AND h.updated>?2-604800
      WHERE f.sender=?1 OR f.recipient=?1 ORDER BY p.name COLLATE NOCASE`,me,now).all()
    const handle = await sql('SELECT username FROM usernames WHERE code=?',me).first('username')
    const people = results.map(({end_day, minutes, metrics, live_until, ...person}) => {
      if (live_until) person.liveSeconds = live_until - now
      if (minutes !== null) {
        if (metrics) person.stats = JSON.parse(metrics)
        const trim = Math.max(0, today - end_day - 1)
        person.activity = {endDay:end_day, minutes:JSON.parse(minutes).slice(trim)}
      }
      return person
    })
    return reply({people,username:handle})
  }
  let code = data.code
  if (route === '/v1/request' && data.username !== undefined) {
    const handle = username(data.username)
    if (!handle) return fail('Check the username.')
    code = await sql('SELECT code FROM usernames WHERE username=?',handle).first('code')
    if (!code || code === me) return fail('Check the username or your existing requests.',409)
  }
  if (typeof code !== 'string' || !/^[A-F0-9]{10}$/.test(code) || code === me) return fail('Check the friend code.')
  if (route === '/v1/report' || route === '/v1/block') {
    const related = ' FROM friendships WHERE (sender=?1 AND recipient=?2) OR (sender=?2 AND recipient=?1)'
    const actions = [sql('INSERT OR IGNORE INTO profile_blocks(owner,target) SELECT ?1,?2'+related,me,code)]
    if (route === '/v1/report') actions.push(sql('INSERT OR IGNORE INTO profile_reports(reporter,target,created) SELECT ?1,?2,?3'+related,me,code,now))
    actions.push(sql('DELETE'+related,me,code))
    const result = await db.batch(actions)
    if (!result[0].meta.changes) return fail('This connection is no longer available.',409)
    return reply({ok:true})
  }
  if (route === '/v1/request') {
    const {meta} = await sql(`INSERT OR IGNORE INTO friendships(sender,recipient)
      SELECT ?1,code FROM profiles WHERE code=?2
      AND NOT EXISTS (SELECT 1 FROM profile_blocks WHERE (owner=?1 AND target=?2) OR (owner=?2 AND target=?1))
      AND (SELECT count(*) FROM friendships WHERE sender=?1 OR recipient=?1)<100
      AND (SELECT count(*) FROM friendships WHERE sender=?2 OR recipient=?2)<100`,me,code).run()
    if (!meta.changes) return fail('Check the username, code or existing requests.',409)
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
      env.DB.prepare('UPDATE profile_highlights SET metrics=NULL WHERE updated<=? AND metrics IS NOT NULL').bind(now-604800),
      env.DB.prepare("UPDATE focus_activity SET minutes='[]' WHERE updated<=? AND minutes!='[]'").bind(now-604800),
      env.DB.prepare('DELETE FROM profile_reports WHERE created<=?').bind(now-30*86400),
      env.DB.prepare('DELETE FROM friend_presence WHERE expires<=?').bind(now),
      env.DB.prepare('DELETE FROM desktop_invites WHERE expires<=?').bind(now),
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

// The handle is a URL fragment. It never reaches the server and the page
// neither queries the directory nor creates a friendship.
function invite() {
  return new Response(`<!doctype html><html lang="en"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>Join me on Puck</title>
<style>body{margin:0;min-height:100svh;display:grid;place-items:center;background:#191b1e;color:#f5faf7;text-align:center;font:17px system-ui}
main{padding:24px;max-width:340px}h1{font:48px Georgia;margin:0}strong{color:#a5eed6}a{display:block;color:inherit;margin-top:22px}
#open{padding:14px;background:#a5eed6;color:#131b19;border-radius:32px;text-decoration:none;font-weight:650}</style>
<main><h1>Puck</h1><p>Focus together with <strong id="user">a friend</strong>.</p>
<p>In Puck, open Friends, tap Add and enter their username.</p><a id="open" hidden>Open Puck</a>
<a href="https://github.com/MatthewLones/Puck">About the pre-release</a></main>
<script>const h=location.hash.slice(1),el=document.getElementById('open');
if(/^[a-z][a-z0-9_]{2,19}$/.test(h)){document.getElementById('user').textContent='@'+h;
el.href='puckfocus://friend/'+h;el.hidden=false}else el.remove()</script></html>`, {
    headers:{'content-type':'text/html; charset=utf-8','referrer-policy':'no-referrer',
      'content-security-policy':"default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'"}
  })
}
