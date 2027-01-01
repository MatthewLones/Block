// Short-lived pairing code. Only the phone may publish a session.
const answer = (data,status=200) => Response.json(data,{status,headers:{'cache-control':'no-store'}})
const error = (message,status=400) => answer({error:message},status)
// Only authenticated participants receive a key. Rotates with either credential.
// No database credential, discovery identifier or key goes through the socket.
async function nearby(data, phone, mac) {
  if (!phone || !mac || data.nearby !== true) return {}
  const context = new TextEncoder().encode('block-nearby-v1:' + phone + ':' + mac)
  const bytes = new Uint8Array(await crypto.subtle.digest('SHA-256',context))
  return {nearbyKey:btoa(String.fromCharCode(...bytes))}
}
export async function companion(route, key, sql, data, now, notify=()=>{}, db) {
  // The QR carries only a one-use invitation. Neither device exposes its bearer key.
  if (route === '/v1/desktop') {
    const code = crypto.randomUUID().replaceAll('-','')
    const result = await sql(`INSERT INTO desktop_invites(mac,code,expires)
      SELECT ?1,?2,?3 WHERE NOT EXISTS(SELECT 1 FROM companions WHERE mac=?1 OR phone=?1)
      ON CONFLICT(mac) DO UPDATE SET code=excluded.code,expires=excluded.expires RETURNING code`,
      key,code,now+300).first()
    return result ? answer({code}) : error('Already linked.',409)
  }
  if (route === '/v1/scan') {
    if (typeof data.code !== 'string' || !/^[a-f0-9]{32}$/.test(data.code)) return error('Invalid pairing QR.')
    // D1 executes the batch atomically, including consuming the invite.
    const [previous,linked] = await db.batch([
      sql('SELECT mac FROM companions WHERE phone=?',key),
      sql(`INSERT INTO companions(phone,mac,updated)
        SELECT ?1,d.mac,?3 FROM desktop_invites d WHERE d.code=?2 AND d.expires>?3 AND d.mac<>?1
          AND NOT EXISTS(SELECT 1 FROM companions WHERE mac=d.mac OR phone=d.mac OR mac=?1)
        ON CONFLICT(phone) DO UPDATE SET mac=excluded.mac,offer=NULL,deadline=NULL,updated=excluded.updated
        RETURNING mac`,key,data.code,now),
      sql('DELETE FROM desktop_invites WHERE code=? AND mac<>?',data.code,key)
    ])
    const mac = linked.results[0]?.mac
    if (!mac) return error('Expired or already used. Refresh the QR on your Mac.',409)
    const old = previous.results[0]?.mac
    if (old && old !== mac) notify(old,'refresh')
    return answer({linked:true,...await nearby(data,key,mac)})
  }
  // Local deliveries may be ahead of D1. The phone verifies both the exact
  // start and the revision range of its own session before clearing Screen Time.
  if (route === '/v1/release') {
    const {started,version}=data
    if (!Number.isSafeInteger(started) || started<=0 || started>now+3600 ||
        !Number.isSafeInteger(version) || version<=0) return error('Invalid session.')
    const row=await sql(`INSERT INTO mac_release(phone,mac,started,version,requested)
      SELECT phone,mac,?,?,? FROM companions WHERE mac=?
      ON CONFLICT(phone) DO UPDATE SET mac=excluded.mac,started=excluded.started,
      version=excluded.version,requested=excluded.requested
      WHERE excluded.version>=mac_release.version RETURNING phone`, started,version,now,key).first()
    if (!row) return error('Pairing or session changed.',409)
    notify(row.phone,'refresh')
    return answer({ok:true})
  }
  if (route === '/v1/pending-release') {
    const row=await sql(`SELECT r.started,r.version,r.requested AS updated FROM mac_release r
      JOIN companions c ON c.phone=r.phone AND c.mac=r.mac WHERE c.phone=? AND r.requested>?`,key,now-86400).first()
    return answer(row || {})
  }
  if (route === '/v1/offer') {
    const code = crypto.randomUUID().replaceAll('-','').slice(0,12).toUpperCase()
    await sql(`INSERT INTO companions(phone,offer,deadline,updated) VALUES(?,?,?,?)
      ON CONFLICT(phone) DO UPDATE SET offer=excluded.offer,deadline=excluded.deadline,updated=excluded.updated`,
      key,code,now+300,now).run()
    return answer({code})
  }
  if (route === '/v1/claim') {
    if (typeof data.code !== "string" || !/^[A-F0-9]{12}$/.test(data.code)) return error('Check the pairing code.')
    const old = await sql('SELECT mac FROM companions WHERE offer=? AND deadline>?',data.code,now).first()
    const row = await sql(`UPDATE companions SET mac=?,offer=NULL,deadline=NULL WHERE offer=? AND deadline>? AND phone<>?
      RETURNING phone,started,mode,version,updated`,key,data.code,now,key).first()
    if (!row) return error('That code is invalid or expired.',409)
    if (old?.mac && old.mac !== key) notify(old.mac,'refresh')
    const {phone,...session} = row
    return answer({...session,...await nearby(data,phone,key)})
  }
  if (route === '/v1/unpair') {
    const removed = await sql('DELETE FROM companions WHERE phone=?1 OR mac=?1 RETURNING mac',key).first()
    if (removed?.mac) notify(removed.mac,'refresh')
    return answer({ok:true})
  }
  if (route === '/v1/publish') {
    const {started=null,mode=null,version} = data
    if (!Number.isSafeInteger(version) || version <= 0 ||
        (started !== null && (!Number.isSafeInteger(started) || started > now+3600 || started < 0 ||
          typeof mode !== 'string' || mode.length > 180 || /[\p{Cc}\p{Bidi_Control}]/u.test(mode)))) return error('Invalid session.')
    const row=await sql(`UPDATE companions SET started=?,mode=?,version=?,updated=?
         WHERE phone=? AND version<? RETURNING mac,offer`,
         started,started === null ? null : mode,version,now,key,version).first()
    if (row) {
      if (row.mac) notify(row.mac,JSON.stringify({started,mode:started === null ? null : mode,version,updated:now}))
      return answer({linked:!!row.mac,code:row.offer,...await nearby(data,key,row.mac)})
    }
    const current=await sql('SELECT mac,offer FROM companions WHERE phone=?',key).first()
    return current ? answer({linked:!!current.mac,code:current.offer,...await nearby(data,key,current.mac)}) : error('Pair this Mac again.',401)
  }
  const row=await sql('SELECT phone,started,mode,version,updated FROM companions WHERE mac=?',key).first()
  if (!row) return error('Pair your iPhone to continue.',401)
  const {phone,...session} = row
  return answer({...session,...await nearby(data,phone,key)})
}
