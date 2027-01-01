const repo = 'https://github.com/MatthewLones/Puck'
const release = repo + '/releases/tag/mac-v1.0-31'
const zip = repo + '/releases/download/mac-v1.0-31/Puck-Mac-1.0-31.zip'
export function download(head = false) {
  return new Response(head ? null : `<!doctype html>
<html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="color-scheme" content="dark"><title>Download Puck for Mac</title>
<style>
*{box-sizing:border-box}body{margin:0;min-height:100svh;background:radial-gradient(ellipse 65% 56% at 50% 0%,#233a37,transparent),#181a1d;color:#fbfaf6;font:16px/1.5 system-ui,sans-serif}
main,header,footer{width:min(650px,90%);margin:auto}header,footer,.row,.label{display:flex;align-items:center;justify-content:space-between;gap:14px}
header{padding:32px 0}strong,h1{font:500 34px Georgia,serif;letter-spacing:-1.6px}
a{color:#a4ecd5;text-underline-offset:4px}header a,footer a{color:#bdc7c7;font-size:14px}
.hero{text-align:center;margin:clamp(24px,6vh,64px) auto 34px}.hero svg{width:98px;height:98px;border-radius:24%;box-shadow:0 14px 34px #0005}
h1{font-size:clamp(38px,7.2vw,58px);line-height:1.07;margin:24px 0 14px}p{margin:0;color:#b7bfc2}
.hero p{max-width:415px;margin:auto;font-size:17px}.panel{border-radius:28px;background:linear-gradient(145deg,#303537,#212326);border:1px solid #ffffff14;padding:0 24px;box-shadow:0 18px 42px #0002,inset 0 1px #fff1}
.row{padding:24px 0}.row+.row{border-top:1px solid #ffffff19}.row svg{width:30px;flex:none;color:#a4ecd5}
b{font-size:19px;display:block}small{font-size:14px;color:#bbc2c4}.cta{padding:13px 21px;border-radius:32px;color:#18221f;text-decoration:none;font-weight:650;background:linear-gradient(white,#e3eee9);box-shadow:inset 0 1px 2px white,0 3px 7px #0004}
.cta:hover{background:#acf1da}.tag{color:#a4ecd5;font:600 12px system-ui;border:1px solid #a4ecd532;border-radius:24px;padding:5px 10px}
details{margin:24px 4px;color:#c3cbcb}summary{cursor:pointer;color:#fbfaf6;font-weight:550}li{margin-bottom:8px}
footer{padding:20px 0 36px;border-top:1px solid #fff2}
@media(max-width:520px){.panel{padding:0 18px}.row:first-child{flex-direction:column;align-items:stretch}.cta{text-align:center}.label{justify-content:flex-start}.hero{margin-top:6px}.hero p{font-size:16px}.row{padding:19px 0}header{padding:22px 0}.hero svg{width:78px;height:78px}}
</style>
<header><strong>Puck</strong><a href="${repo}">GitHub ↗</a></header>
<main>
<div class="hero"><svg aria-hidden="true" xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 208 208">
<defs>
<radialGradient id="slate" cx="42%" cy="24%" r="84%"><stop stop-color="#485d60"/><stop offset=".63" stop-color="#303d42"/><stop offset="1" stop-color="#22282f"/></radialGradient>
<linearGradient id="cap" x1=".1" x2=".8" y1=".22" y2=".84"><stop stop-color="#fcfff7"/><stop offset=".53" stop-color="#dbffed"/><stop offset="1" stop-color="#a6eed9"/></linearGradient>
<linearGradient id="shade" x2="0" y2="1"><stop stop-color="#e9fff8" stop-opacity=".52"/><stop offset=".48" stop-color="#e9fff8" stop-opacity=".12"/><stop offset="1" stop-color="#003c3c" stop-opacity=".25"/></linearGradient>
<linearGradient id="rim" x2=".1" y2="1"><stop stop-color="#e6fff2"/><stop offset="1" stop-color="#7cdbc6"/></linearGradient>
<linearGradient id="mint"><stop stop-color="#8cedd0"/><stop offset=".21" stop-color="#a3f3d7"/><stop offset=".32" stop-color="#86e1c3"/><stop offset=".45" stop-color="#43b29d"/><stop offset=".84" stop-color="#319486"/><stop offset="1" stop-color="#2a867d"/></linearGradient>
<linearGradient id="teal"><stop stop-color="#8cedd0"/><stop offset=".21" stop-color="#a3f3d7"/><stop offset=".32" stop-color="#72d1b7"/><stop offset=".45" stop-color="#22786f"/><stop offset=".84" stop-color="#174646"/><stop offset="1" stop-color="#165450"/></linearGradient>
<radialGradient id="ground"><stop stop-color="#071e21" stop-opacity=".55"/><stop offset="1" stop-color="#0d2525" stop-opacity="0"/></radialGradient>
</defs><rect width="208" height="208" fill="url(#slate)"/><ellipse cx="105" cy="168" rx="77" ry="29" fill="url(#ground)"/><g transform="translate(83 92.45)">
<path d="M32.143 -51.721Q19 -58.95 5.857 -51.721L-35.857 -28.779Q-49 -21.55 -49.000 -6.550L-49.000 27.450Q-49 42.45 -35.857 49.679L-32.143 51.721Q-19 58.95 -5.857 51.721L35.857 28.779Q49 21.55 49.000 6.550L49.000 -27.450Q49 -42.45 35.857 -49.679Z" fill="url(#teal)"/>
<path d="M32.143 -51.721Q19 -58.95 5.857 -51.721L-35.857 -28.779Q-49 -21.55 -49.000 -6.550L-49.000 27.450Q-49 42.45 -35.857 49.679L-32.143 51.721Q-19 58.95 -5.857 51.721L35.857 28.779Q49 21.55 49.000 6.550L49.000 -27.450Q49 -42.45 35.857 -49.679Z" fill="url(#shade)"/>
<clipPath id="clip-teal"><path d="M32.143 -51.721Q19 -58.95 5.857 -51.721L-35.857 -28.779Q-49 -21.55 -49.000 -6.550L-49.000 27.450Q-49 42.45 -35.857 49.679L-32.143 51.721Q-19 58.95 -5.857 51.721L35.857 28.779Q49 21.55 49.000 6.550L49.000 -27.450Q49 -42.45 35.857 -49.679Z"/></clipPath>
<g clip-path="url(#clip-teal)"><path d="M32.143 -51.721Q19 -58.95 5.857 -51.721L-35.857 -28.779Q-49 -21.55 -35.857 -14.321L-32.143 -12.279Q-19 -5.05 -5.857 -12.279L35.857 -35.221Q49 -42.45 35.857 -49.679Z" fill="url(#rim)" transform="translate(0 2.6)"/>
<path d="M32.143 -51.721Q19 -58.95 5.857 -51.721L-35.857 -28.779Q-49 -21.55 -35.857 -14.321L-32.143 -12.279Q-19 -5.05 -5.857 -12.279L35.857 -35.221Q49 -42.45 35.857 -49.679Z" fill="url(#cap)" stroke="#f6fff6" stroke-opacity=".45" stroke-width=".65"/></g></g><g transform="translate(125 115.55)">
<path d="M32.143 -51.721Q19 -58.95 5.857 -51.721L-35.857 -28.779Q-49 -21.55 -49.000 -6.550L-49.000 27.450Q-49 42.45 -35.857 49.679L-32.143 51.721Q-19 58.95 -5.857 51.721L35.857 28.779Q49 21.55 49.000 6.550L49.000 -27.450Q49 -42.45 35.857 -49.679Z" fill="url(#mint)"/>
<path d="M32.143 -51.721Q19 -58.95 5.857 -51.721L-35.857 -28.779Q-49 -21.55 -49.000 -6.550L-49.000 27.450Q-49 42.45 -35.857 49.679L-32.143 51.721Q-19 58.95 -5.857 51.721L35.857 28.779Q49 21.55 49.000 6.550L49.000 -27.450Q49 -42.45 35.857 -49.679Z" fill="url(#shade)"/>
<clipPath id="clip-mint"><path d="M32.143 -51.721Q19 -58.95 5.857 -51.721L-35.857 -28.779Q-49 -21.55 -49.000 -6.550L-49.000 27.450Q-49 42.45 -35.857 49.679L-32.143 51.721Q-19 58.95 -5.857 51.721L35.857 28.779Q49 21.55 49.000 6.550L49.000 -27.450Q49 -42.45 35.857 -49.679Z"/></clipPath>
<g clip-path="url(#clip-mint)"><path d="M32.143 -51.721Q19 -58.95 5.857 -51.721L-35.857 -28.779Q-49 -21.55 -35.857 -14.321L-32.143 -12.279Q-19 -5.05 -5.857 -12.279L35.857 -35.221Q49 -42.45 35.857 -49.679Z" fill="url(#rim)" transform="translate(0 2.6)"/>
<path d="M32.143 -51.721Q19 -58.95 5.857 -51.721L-35.857 -28.779Q-49 -21.55 -35.857 -14.321L-32.143 -12.279Q-19 -5.05 -5.857 -12.279L35.857 -35.221Q49 -42.45 35.857 -49.679Z" fill="url(#cap)" stroke="#f6fff6" stroke-opacity=".45" stroke-width=".65"/></g></g></svg><h1>Focus on both screens.</h1>
<p>Scan your Puck on iPhone to pause selected apps and websites on your Mac.</p></div>
<div class="panel">
<div class="row"><div class="label"><svg viewBox="0 0 32 32" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="2"><rect x="4" y="6" width="24" height="17" rx="2.5"/><path d="M1 26h30"/></svg><div><b>Mac <span class="tag">Build 31</span></b><small>macOS 14+ · Apple silicon and Intel</small></div></div>
<a class="cta" href="${zip}">Download for Mac ↓</a></div>
<div class="row"><div class="label"><svg viewBox="0 0 32 32" aria-hidden="true" fill="#abb1b6"><path d="M4 4h11v11H4zm13 0h11v11H17zM4 17h11v11H4zm13 0h11v11H17z"/></svg><b>Windows</b></div><small>Not available yet</small></div></div>
<details open><summary>Pair with the Puck iPhone beta</summary>
<ol><li>Unzip the download and move Puck for Mac to Applications.</li><li>Open it. In Puck on iPhone, tap your profile, then Connect Mac. Scan the QR code.</li><li>Choose apps and sites. Websites require the included manual browser setup for Firefox, Zen or Chromium browsers. Safari is unavailable in this build.</li></ol></details>
<details><summary>What syncs?</summary><p>Focus changes travel directly over your local network or through a cloud relay. During focus, your iPhone can send emergency numbers to your paired Mac over the encrypted local connection. Puck keeps them in memory for that session. Contact photos and names stay on iPhone. Messages requires your confirmation.</p></details>
</main><footer><a href="${release}">Release notes and checksum</a><a href="${repo}/issues">Report a problem ↗</a></footer></html>`, {
    headers:{'content-type':'text/html; charset=utf-8','referrer-policy':'no-referrer','x-content-type-options':'nosniff',
      'content-security-policy':"default-src 'none'; style-src 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'"}
  })
}
