// Short-lived pairing code. Only the phone may publish a session.
const answer = (data,status=200) => Response.json(data,{status,headers:{'cache-control':'no-store'}})
const error = (message,status=400) => answer({error:message},status)
export async function companion(route, key, sql, data, now) {
  if (route === '/v1/offer') {
    const code = crypto.randomUUID().replaceAll('-','').slice(0,12).toUpperCase()
    await sql(`INSERT INTO companions(phone,offer,deadline,updated) VALUES(?,?,?,?)
      ON CONFLICT(phone) DO UPDATE SET offer=excluded.offer,deadline=excluded.deadline,updated=excluded.updated`,
      key,code,now+300,now).run()
    return answer({code})
  }
  if (route === '/v1/claim') {
    if (typeof data.code !== "string" || !/^[A-F0-9]{12}$/.test(data.code)) return error('Check the pairing code.')
    const row = await sql(`UPDATE companions SET mac=?,offer=NULL,deadline=NULL WHERE offer=? AND deadline>? AND phone<>?
      RETURNING started,mode,version,updated`,key,data.code,now,key).first()
    return row ? answer(row) : error('That code is invalid or expired.',409)
  }
  if (route === '/v1/unpair') {
    await sql('DELETE FROM companions WHERE phone=?1 OR mac=?1',key).run()
    return answer({ok:true})
  }
  if (route === '/v1/publish') {
    const {started=null,mode=null,version} = data
    if (!Number.isSafeInteger(version) || version <= 0 ||
        (started !== null && (!Number.isSafeInteger(started) || started > now+3600 || started < 0 ||
          typeof mode !== 'string' || mode.length > 180 || /[\p{Cc}\p{Bidi_Control}]/u.test(mode)))) return error('Invalid session.')
    const row=await sql(`UPDATE companions SET started=?,mode=?,version=?,updated=?
         WHERE phone=? AND version<=? RETURNING mac IS NOT NULL AS linked,offer`,
         started,started === null ? null : mode,version,now,key,version).first()
    if (row) return answer({linked:!!row.linked,code:row.offer})
    const current=await sql('SELECT mac IS NOT NULL AS linked FROM companions WHERE phone=?',key).first()
    return current ? answer({linked:!!current.linked}) : error('Pair this Mac again.',401)
  }
  const row=await sql('SELECT started,mode,version,updated FROM companions WHERE mac=?',key).first()
  return row ? answer(row) : error('Pair your iPhone to continue.',401)
}

export async function recovery(route, me, sql, data, now) {
  if (route === '/v1/notice') {
    const {codes,photo} = data
    if (!Array.isArray(codes) || !codes.length || codes.length>10 || new Set(codes).size !== codes.length ||
        !codes.every(c=>typeof c==='string' && /^[A-F0-9]{10}$/.test(c)) ||
        typeof photo!=='string' || photo.length<64 || photo.length>44000 || !/^\/9j\/[a-zA-Z0-9+/]+={0,2}$/.test(photo))
        return error('Check the photo and recipients.')
    // One atomic write. Never send a partial set if someone withdrew consent.
    const result = await sql(`UPDATE recovery SET photo=?1,sent=?2
        WHERE sender=?3 AND recipient IN (SELECT value FROM json_each(?4))
        AND (SELECT count(*) FROM recovery WHERE sender=?3 AND recipient IN
        (SELECT value FROM json_each(?4)))=?5`,photo,now,me,JSON.stringify(codes),codes.length).run()
    return result.meta.changes === codes.length ? answer({ok:true}) : error('Someone is unavailable. No photo sent.',409)
  }
  const {code} = data
  if (typeof code!=='string' || !/^[A-F0-9]{10}$/.test(code) || code===me) return error('Unknown friend.')
  if (route === '/v1/consent') {
    if (data.allow === true) {
      const result = await sql(`INSERT OR IGNORE INTO recovery(sender,recipient)
          SELECT ?1,?2 FROM friendships WHERE accepted=1 AND ((sender=?1 AND recipient=?2)
          OR (sender=?2 AND recipient=?1))`,code,me).run()
      if (!result.meta.changes && !await sql('SELECT 1 FROM recovery WHERE sender=? AND recipient=?',code,me).first())
        return error('Add this friend first.',409)
    } else await sql('DELETE FROM recovery WHERE sender=? AND recipient=?',code,me).run()
    return answer({ok:true})
  }
  if (route==='/v1/dismiss') {
    await sql('UPDATE recovery SET photo=NULL,sent=NULL WHERE sender=? AND recipient=?',code,me).run()
    return answer({ok:true})
  }
  const row=await sql('SELECT photo,sent FROM recovery WHERE sender=? AND recipient=? AND sent>?',code,me,now-86400).first()
  return row ? answer(row) : error('This photo is no longer available.',404)
}
