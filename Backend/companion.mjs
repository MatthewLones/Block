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
