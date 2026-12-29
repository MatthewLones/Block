# Pause tabs in Zen

This optional test add-on covers open Instagram, X and YouTube pages during a focus session. It also covers matching frames, Twitter, youtu.be and youtube-nocookie.com. Other custom domains still use Block’s usual DNS filter. Leave **Pause entire browsers** off.

## Try it

1. Pair Block for Mac and enable the website filter. Pick your sites.
2. From this directory on macOS, run `sh install-mac.sh` once with the Xcode command line tools installed. An Apple signing identity is optional for this user-level helper. There is no additional daemon or administrator permission.
3. In Zen, open `about:debugging#/runtime/this-firefox`, select **Load Temporary Add-on** and choose `Zen/manifest.json` or a ZIP with that manifest at its root. This development install lasts until the browser restarts. You can close the setup tab. An exclamation mark on the add-on means the local helper is unavailable.
4. Play a YouTube video, leave another paused, and scan on iPhone. Wait for **Filtering websites** on Mac, or click **Sync now**. Both pages should be covered without navigation. Scan again to reveal them. Only the playing video should attempt to resume.

The Mac checks the phone session about every 18 seconds. The add-on responds to local DNS configuration changes. No page refresh is needed. The test add-on pauses HTML audio and video, blocks page interaction and leaves the document loaded. It does not terminate sockets, stop background scripts, or snapshot browser state. Autoplay restrictions can require pressing Play. A site can still change its own content, expire a login or replace a player. Reloading a blocked page, discarding a tab or restarting the browser can lose page state.

## Privacy and removal

The browser launches a local native messaging host when the add-on connects. The host watches macOS for loopback DNS entries matching the Block filter’s format and emits only matching names from the six supported domains. Another local DNS tool using the same format could also trigger it. Pages and tab details are never sent to the host. The add-on keeps playback references in memory and has no backend. The extension has permission to run on the six sites and their subdomains. It does not request browser history or unrestricted website access.

Remove the temporary add-on in the same setup screen or restart Zen. The browser's host process exits on disconnect. To remove the remaining helper files, move both of the following items to Trash in Finder.

- `~/Library/Application Support/Mozilla/NativeMessagingHosts/app.blockfocus.tabs.json`
- `~/Library/Application Support/BlockTabs/BlockTabs`

To run the simulated page tests with Node and jsdom 29 installed, use `node ../Tests/tabs.cjs`. See [Mozilla’s testing guide](https://extensionworkshop.com/documentation/develop/temporary-installation-in-firefox/) for installation details.
