# Puck browser companion

The Mac app sends changes to each connected browser. A page on a selected site gets a modal inside the page and its playing audio and video pause. Other tabs, the address bar and the browser sidebar stay available. Puck never navigates, reloads, discards or closes a tab. Unlocking asks the same media to resume only if it was playing when focus began and still has the same source. A browser may require a click to play.

[Privacy](Privacy.md) · [Report an issue](https://github.com/MatthewLones/Puck/issues)

## Upgrading from Block

Puck keeps the original browser connector name and Firefox add-on ID. After moving the new Mac app into Applications, open Browsers and connect each browser again so the local connector points to the new app. Keep your pairing and existing paper key.

## Upgrading from the old DNS build

Before replacing a build with the optional network helper, open its Websites tab between sessions and choose Disable. Version 20 no longer contains a daemon, DNS responder or browser-control overlay. Website selection is limited to sites covered by the extension permissions. Update to extension 0.5 or later for custom domains. A connected older extension still covers only the original three sites and aliases.

## Try a local build

1. Build the Mac app as described in the [project README](../README.md) and move it to Applications. Pair your iPhone. Choose browsers after pairing or open **Browsers** later.
2. In **Browsers**, click **Connect** for each browser. This registers the local connector in your user account. Follow the instructions to install the extension in the browser profile you use.
   - **Zen or Firefox 142+** — Open `about:debugging#/runtime/this-firefox`, click **Load Temporary Add-on** and select `Zen/manifest.json`. Repeat after a browser restart. The files are inside the app under `Contents/Resources/Extensions`. Use **Copy path** and ⇧⌘G in the file picker.
   - **Chrome, Chromium, Brave or Edge** — Open `chrome://extensions` or `edge://extensions`, enable developer mode and load the **Chromium** folder from the built app. The source manifest alone is insufficient.
   - **Safari** — Use a Safari-enabled build, choose Connect and grant access to the listed sites in Safari Settings. Refresh existing tabs once after enabling. See [release preparation](Publishing.md) for preview limitations.
3. Wait for **Connected** beside the browser. In **Websites**, select cards or paste a URL. Puck saves the hostname. For additional domains, open the Puck extension in each browser and allow each site. With a hidden toolbar, open the extension’s Preferences or Options page from the browser’s extension manager. Expand **Website permissions** to revoke an extra grant.
4. Start one YouTube video and leave a second one paused. Scan your Puck, switch tabs, verify playback positions and scan again. Check that only the first resumes.

A live browser connection confirms that a native host connected. It cannot confirm access in every profile, private window or tab. Review extension permissions if a particular page stays available. If the Mac app quits, the cover lifts without starting playback. If a browser unloads the extension abruptly and leaves a stale cover, save any work before reloading that page.

## Scope and privacy

The extension can access pages on YouTube, Instagram, X, youtu.be, youtube-nocookie.com and twitter.com, including subdomains. Extra site access is optional. The extension registers scripts for approved selections. No history permission is requested. Addresses are matched inside the browser. No URLs, page contents, media positions or form data are sent to the companion or sync service by the extension. The host identifies its browser locally by process ID and reads selected domain rules from a user-only Unix socket. It waits for events, including when the browser starts first. It opens no network port.

Ordinary HTML audio and video are supported. The extension does not freeze site timers, network activity, live streams, protected players or a browser's own tab eviction. A tab discarded by the browser may have lost its state. A new page loads behind the in-page pause screen. Website traffic continues normally.

## Disconnect

Remove the extension in each browser profile. To uninstall the Mac app, disable **Open at login**, disconnect from the phone and quit Puck. The registration file is `app.blockfocus.tabs.json` under `~/Library/Application Support/<browser>/NativeMessagingHosts/`. Remove only the Puck file pointing at the removed app. Zen and Firefox share the Mozilla folder. Other browser folders are listed in [BrowserSetup.swift](../Mac/BrowserSetup.swift).

## Packaging and QA

Run from the project root with Xcode, Python 3, Node and jsdom available.

```sh
sh Browser/package.sh build/Extensions
node Tests/browser-packages.cjs build/Extensions
node Tests/custom-sites.cjs build/Extensions
node Tests/tabs.cjs
sh Tests/tab-bridge.sh
sh Tests/companion.sh
```

The two ZIPs are development packages. Use [release preparation](Publishing.md) for the three separate store archives, Safari builds and paired acceptance tests. For consumer distribution obtain a signed Mozilla add-on and official Chrome and Edge listings. Configure the Mac build with the approved HTTPS listing URLs in **FirefoxListing**, **ChromeListing** and **EdgeListing**, plus the matching **ChromeExtensionID** and **EdgeExtensionID**. The unpacked development ID is for testing only. Keep the Gecko ID in sync with its native registration. Verify installation from each actual listing, browser relaunch, login, sleep, offline recovery, permissions and uninstall. Sign the Mac app and its native host for distribution and notarize the app before public release.
