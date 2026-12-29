(() => {
  "use strict";
  if (globalThis.__blockAttached) return;
  globalThis.__blockAttached = true;
  const api = typeof browser !== "undefined" ? browser : chrome;
  let locked = false, dialog, observer, port, guard;
  const playing = new Map();
  function pause(media) {
    if (!media.paused && !media.ended) media.pause();
  }
  function stopPlay(event) {
    if (locked && event.target instanceof HTMLMediaElement) pause(event.target);
  }
  function stopKeys(event) {
    // Keep site shortcuts from seeking or resuming a paused video.
    if (!event.metaKey && !event.ctrlKey && !event.altKey) event.stopImmediatePropagation();
  }
  function cover() {
    if (!locked || !document.documentElement) return;
    if (!dialog) {
      dialog = document.createElement("dialog");
      dialog.setAttribute("aria-label","Paused by Block");
      dialog.addEventListener("cancel", e => e.preventDefault());
      dialog.addEventListener("close", () => { if (locked) cover(); });
      dialog.style.cssText = [
        "all:initial","position:fixed","inset:0","margin:0","border:0","padding:0",
        "display:grid","place-items:center","width:100vw","height:100vh",
        "max-width:none","max-height:none","background:#1b1d1f","color:#f8f8f5",
        "overflow:hidden","z-index:2147483647","pointer-events:auto","opacity:1"
      ].map(rule => rule+" !important").join(";");
      const box = document.createElement("div");
      box.style.cssText = "text-align:center;font:16px -apple-system,system-ui,sans-serif;letter-spacing:normal";
      const mark = document.createElement("div");
      mark.style.cssText = "margin:auto auto 25px;display:flex;gap:5px;justify-content:center;transform:skewY(-23deg)";
      for (let i=0;i<2;i++) {
        const half=document.createElement("div");
        half.style.cssText = "width:26px;height:52px;border-radius:10px;background:linear-gradient(145deg,#d6ffef,#6ac8b1 70%,#398c80)";
        mark.append(half);
      }
      const heading = document.createElement("div");
      heading.style.cssText = "font:500 42px Georgia,serif;letter-spacing:-1.5px";
      heading.textContent = "Paused by Block";
      const sub = document.createElement("div");
      sub.style.cssText = "margin-top:12px;color:#a9b1af;font-size:15px";
      sub.textContent = "Your tab will be here when you’re done.";
      box.append(mark,heading,sub);
      const wrap = document.createElement("div");
      wrap.attachShadow({mode:"closed"}).append(box);
      dialog.append(wrap);
    }
    if (!dialog.isConnected) document.documentElement.append(dialog);
    if (!dialog.open) dialog.showModal();
  }
  function update({paused,resume=true}) {
    if (locked === paused) return;
    locked = paused;
    if (locked) {
      document.addEventListener("play",stopPlay,true);
      document.addEventListener("playing",stopPlay,true);
      window.addEventListener("keydown",stopKeys,true);
      for (const media of document.querySelectorAll("video,audio")) {
        if (media.paused || media.ended) continue;
        playing.set(media,media.currentSrc);
        pause(media);
      }
      if (document.fullscreenElement) document.exitFullscreen().catch(()=>{});
      if (document.pictureInPictureElement) document.exitPictureInPicture?.().catch(()=>{});
      observer = new MutationObserver(cover);
      observer.observe(document,{childList:true});
      if (document.documentElement) observer.observe(document.documentElement,{childList:true});
      cover();
      // Do not strand a cover in the page when an add-on is removed.
      guard = setInterval(() => {
        try { port.postMessage("check"); } catch { release(); }
      },5000);
      return;
    }
    clearInterval(guard);
    observer?.disconnect();
    window.removeEventListener("keydown",stopKeys,true);
    document.removeEventListener("play",stopPlay,true);
    document.removeEventListener("playing",stopPlay,true);
    if (dialog) { dialog.close(); dialog.remove(); dialog = null; }
    for (const [media,src] of playing) {
      if (resume && media.isConnected && media.paused && !media.ended && media.currentSrc === src) {
        media.play().catch(()=>{}); // Browser autoplay restrictions can require a click.
      }
    }
    playing.clear();
  }
  function release() {
    update({paused:false,resume:false});
    if (!globalThis.__blockAttached) return;
    globalThis.__blockAttached = false;
    // Reattach after browser worker recovery. An unloaded extension cannot reconnect.
    try {
      if (api.runtime.id) setTimeout(() => {
        if (!globalThis.__blockAttached && api.runtime.id) {
          globalThis.__blockAttached = true;
          attach();
        }
      },1500);
    } catch {}

  }
  function attach() {
    try {
      port = api.runtime.connect({name:"block-tab"});
      port.onMessage.addListener(update);
      port.onDisconnect.addListener(release);
    } catch { release(); }
  }
  window.addEventListener("pageshow",event => {
    if (event.persisted) {
      try { port.postMessage("check"); } catch { attach(); }
    }
  });
  attach();
})();
