# Browser release runbook

These artifacts are for internal checks. A local archive has no store signature. Puck is free and open source. Confirm publisher identity, permanent identifiers and support URLs before uploading. Preserve identifiers used by existing installations unless there is a migration plan. Rebuild after any branding changes.

## Channels

| Browsers | Distribution | Status |
| --- | --- | --- |
| Zen, Firefox | One listed [Mozilla Add-ons](https://extensionworkshop.com/documentation/publish/submitting-an-add-on/) release. [Zen uses Mozilla’s store](https://docs.zen-browser.app/user-manual/extensions). Choose desktop only. | The [permanent listing](https://addons.mozilla.org/firefox/addon/puck-pause-tabs/) is wired into build 32. Validate the signed update in both browsers. |
| Chrome | [Chrome Web Store](https://developer.chrome.com/docs/webstore/publish) | Manifest V3. Register the publisher, complete two-step verification and confirm the one-time fee before paying. |
| Edge | [Microsoft Partner Center](https://learn.microsoft.com/en-us/microsoft-edge/extensions/publish/publish-extension) | Separate Edge ID, listing, privacy disclosure and review. |
| Safari on Mac | [Safari Web Extension](https://developer.apple.com/documentation/safariservices/distributing-your-safari-web-extension) included in the Mac app | Included in build 32. Test the shared container, native port, signed app and website grants in Safari. |
| Other Mac browsers | Use the compatible Mozilla or Chromium package only where the browser supports it. | Setup recognizes Brave, Chromium, Arc, Opera, Vivaldi, Dia, LibreWolf, Floorp and select preview channels. Detection is not proof of compatibility. Verify each browser before listing it publicly. |

A browser may require separate approval in every profile. Users control installation and site access. Unsupported browsers have no site enforcement. Browser apps are excluded from Mac app selection.

## Local checks

Run from the repo root. Use a fresh build directory and Xcode, Node, jsdom, Python 3 and Mozilla web-ext. No step below uploads anything.

```sh
sh Browser/package.sh build/Extensions
node Tests/browser-packages.cjs build/Extensions
node Tests/custom-sites.cjs build/Extensions
node Tests/tabs.cjs
sh Tests/tab-bridge.sh
sh Browser/store-packages.sh build/review
node Tests/store-packages.cjs build/review
web-ext lint --source-dir build/review/Mozilla.zip --warnings-as-errors
(cd build/review && shasum -a 256 -c SHA256SUMS)
BLOCK_SIGN_ID="Apple Development" BLOCK_SAFARI=1 zsh Mac/build.sh "$PWD/build/safari/Puck for Mac.app"
node Tests/safari.cjs "$PWD/build/safari/Puck for Mac.app"
node Tests/custom-sites.cjs build/Extensions "$PWD/build/safari/Puck for Mac.app"
codesign --verify --deep --strict "$PWD/build/safari/Puck for Mac.app"
```

Chrome.zip and Edge.zip omit the development key. Mozilla.zip carries the Gecko identifier. Each ZIP contains the MIT notice. Never upload an app with a development signature as the public companion. The Safari build signs the extension inside the app and shares a team-prefixed container. Verify entitlement and profile compatibility with the distribution identity. Run the Mac distribution and notarization checks before inviting consumers.

## Store handoff

1. Use **Puck — Pause tabs**. Keep the existing Gecko ID and native host name in sync with the companion. Keep unpublished drafts private.
2. Prepare the [listing and permission explanations](Listing.md), [privacy page](Privacy.md), support contact, working Mac download, icon and real product screenshots. Chrome accepts a 1280 × 800 or 640 × 400 screenshot. Follow the [current listing guide](https://developer.chrome.com/docs/webstore/cws-dashboard-listing). Check each portal for regional business disclosures.
3. After owner approval, create store drafts and record the IDs. The native host restricts connections to authorized extension IDs. Build the companion with FirefoxListing, ChromeListing, ChromeExtensionID, EdgeListing and EdgeExtensionID for approved URLs and IDs. Do not use example IDs or a Chrome ID for the Edge store. Test the reviewer build with matching identities before submitting. Connect again to refresh the host registration after switching from a development package.
4. Test the signed package on a clean Mac user account. Install, approve site access, restart the browser, restart the Mac, check login, wake, reconnect after quitting the companion and uninstall. Check that no development switches or temporary setup steps remain. Use a staged rollout with manual publication where supported.

## Acceptance tests

Pair a test iPhone with the Mac. Connect a browser, open two YouTube tabs and an unrelated site. Play one video and pause the other. Scan a Puck, check timestamps, switch tabs and use Mission Control. Scan again to end the session. Only previously playing media should resume, subject to browser autoplay rules. Check a new Instagram tab during focus, a second browser, an embedded player, a discarded tab and a profile that withheld site access. Disabling or crashing the helper must not close tabs or unexpectedly start media.

For paired tests use a separate test phone and consenting recipients. Exercise nearby delivery, cloud fallback, private recovery, cancelled Messages, offline retry and a delayed release after starting another session. Verify real Screen Time state on iPhone. A simulated relay test cannot cover that last check.
