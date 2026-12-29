# Block

Set a 3D-printed Block by the door. Scan it to pause distracting apps on your iPhone. Walk back to scan it again when you want them available.

![Block turning, settling and completing a ring in the 10-second preview](Docs/Dial.png)

Block uses SwiftUI, Core NFC and Apple's Screen Time APIs. Your iPhone powers a passive NFC sticker during the scan. No battery or charger is needed. Core features work offline.

## One scan on iPhone and Mac

On iPhone choose **Settings → Connect Mac → Get pairing code** between sessions. Enter the 12 characters in Block for Mac within five minutes. A second Mac replaces the first. The Mac receives the current mode and start time. Its apps and sites are a separate list shared across modes. No Friends profile is required.

1. Under **Mac apps**, pick any desktop apps to pause. Leave Zen and other browsers unchecked and **Pause entire browsers** off to keep browsing. The companion reacts when a selected app comes forward.
2. Under **Websites**, add Instagram, X or YouTube with the shortcuts or enter a domain. Select **Enable filter** and approve the signed helper in **System Settings → General → Login Items & Extensions**. This needs a Mac administrator. Keep Block running in the menu bar.
3. Scan a sticker or paper on iPhone. Watch for the mode on Mac. **Connected · Live** indicates an open cloud channel. Test a new request to a selected site and an unrelated site in Zen, Safari and Chrome. A blocked site should fail to load while the browser stays open. The iPhone displays the Block shield.
4. Scan again. If necessary reopen Block on iPhone and choose **Sync now** on Mac. While disconnected a running companion keeps its last state. Quitting or unlinking the Mac ends its local restrictions. Disable the helper in Websites between sessions before removing the app.

The helper registers a temporary macOS DNS rule only for selected domains and their subdomains. It returns a negative answer locally. X includes twitter.com and YouTube includes youtu.be and youtube-nocookie.com. The rule affects other apps using system DNS too. Cached content, established connections, proxies and browsers using independent DNS can bypass it. Choose system DNS in your browser for coverage. DNS filtering by itself needs no Accessibility permission or browser history access. The companion listens for updates while paired and refreshes on wake.

### Nearby and remote delivery

Keep Block running on Mac and allow Local Network on both devices for nearby sync. Existing pairs get a shared key from an authenticated cloud sync after upgrading. Each phone update tries an encrypted message addressed to just that Mac using Bonjour with peer-to-peer Wi-Fi enabled. A successful local acknowledgment normally avoids a cloud write. If the receiver is unavailable or permission is denied, the phone falls back to Cloudflare after about 450 ms or sooner on error.

Open the Mac menu bar icon to check receiver status, the live connection and the last accepted route. **Nearby** is the direct path. **Cloud** covers both pushed sessions and recovery reads. The connection works independently of which browser you use. The website shield requires separate browser permission.

A paired Mac needs a cloud connection to initialize its receiver on launch. The iPhone revalidates the link periodically. Direct updates can continue through a brief outage once both devices have a key. Keep the phone app open long enough to finish the scan. Network conditions, first-use privacy prompts and sleep can delay delivery.

### Native tab shield

Block for Mac includes a native cover for the front browser. Under **Websites → Allow browser access**, choose a browser. On macOS 27.3, go to **Privacy & Security → System & App Protection Override → + → Block for Mac → Choose Apps** and select just the browser you want to cover. You may need to authenticate. Earlier releases require broader Accessibility permission. Leave **Pause entire browsers** off and leave the browser itself unchecked under Mac apps.

Pick **Test shield → Zen** between focus sessions to open example.org for a 25-second test. Try switching tabs and returning. The preview leaves your focus state, DNS settings and existing tabs untouched. Close the example tab when done. Use the same test for any installed HTTPS browser.

During focus, Block checks the front browser's visible page through macOS Accessibility. It tries the window’s document address when a web area is unavailable. Block matches the address locally, leaves room for navigation and offers **New tab** and **Hide browser**. Use ⌘T or Control-Tab if the browser doesn’t expose its menu commands. The cover never closes, reloads or snapshots a page. The site may still expire or the browser may discard the tab.

On supported YouTube pages the shield looks for the visible player’s Pause button once and lets you retry. It checks button labels locally, never sends a global play/pause command and leaves playback under your control on unlock. Hidden controls, localized buttons, background tabs, picture-in-picture and split views can defeat this. Verify with an actual playing video before relying on it. A successful example.org preview tests the cover only.

There is no browser polling outside focus or a requested preview. During a session the companion listens for browser activation, coalesces changes and checks for missed updates every 1.5 seconds only while a supported browser is frontmost. The shield checks the front browser immediately when a focus change arrives.

For in-page media controls there is a separate [experimental Zen add-on](Browser/README.md). It is optional and requires explicit installation. No extension or browser helper is installed by the Mac build.

### Building the Mac app

Use the macOS 27.3 SDK or later in Xcode to build for macOS 14 or later after configuring the same service in both apps using [server setup](Backend/README.md). Run `BLOCK_SIGN_ID="Apple Development" zsh Mac/build.sh` and copy `build/Block for Mac.app` to Applications before enabling website filtering. Both executables must be signed by the same Apple team. An ad hoc build supports app testing only. This local build is not notarized.

## Paper instead of a sticker

Choose **Print a paper Block** during pairing or in Settings when unlocked. Open the system print sheet once per new code. After a successful handoff, Block saves only a verifier on this phone. Scan that same paper to start and end sessions. If both keys are paired, tap the QR button for paper. A cancelled job keeps the previous key. A successful job can still fail at the printer. Print a replacement to invalidate the previous code and every copy. Screenshots, saved print jobs and photocopies can work until replaced. Keep the page private.

## Optional Messages recovery

Between sessions choose **Settings → Accountability → Add contact** and select one phone number at a time. Save up to ten contacts who agree to receive a photo. No Friends account is needed. Multiple recipients share a group draft and may see each other’s numbers and replies. Older Friends selections are ignored. Select actual contacts after upgrading.

Open **Settings → Lost your Block?** while focused. Take a fresh selfie, tap **Review in Messages**, check the recipients and tap **Send**. The system decides the available messaging service. Messages allows edits, including removing recipients or attachments. Block ends the session on a sent result, which does not guarantee delivery. Cancellation or failure leaves the session active. If sending is unsafe or unavailable, choose a private unlock. Contact names and numbers stay in protected local storage. The recovery photo goes only to the Messages composer. Recipients and Messages can keep copies.

For iPhone distribution, configure both application IDs and request [Family Controls distribution](https://developer.apple.com/documentation/familycontrols/requesting-the-family-controls-entitlement) for the app and its Shield Configuration extension individually. Run `sh Tests/companion.sh` on Mac for QR and website checks.

## Try it in Simulator

1. Open `Block.xcodeproj` in Xcode and select the **Block** scheme and an iPhone simulator. The minimum deployment target is iOS 18. The project was built with Xcode 27.3.
2. Run a Debug build. Choose a sample category and pair **Sticker A**. Scan A again to start a session.
3. Try **Sticker B** to see a mismatched scan, then use A to end the session. Under **Settings**, pair B as an optional spare that can only end sessions.
4. Use **Product → Test** to run the UI tests. They use an isolated local file. The simulator substitutes sample apps and stickers for system authorization, enforcement and NFC hardware.

The ring completes one revolution per hour. The image above shows an earlier accelerated preview.

## Run on an iPhone

Set your development team and unique bundle identifiers in Signing & Capabilities. Keep Family Controls and NFC Tag Reading enabled for the app. Use an NFC-capable iPhone with Developer Mode enabled. For TestFlight or App Store distribution, request [Family Controls distribution access](https://developer.apple.com/documentation/familycontrols/requesting-the-family-controls-entitlement) from Apple.

1. Allow Screen Time access. Choose one nonessential app, save and scan one isolated NTAG215 sticker to pair it. Pairing leaves apps available.
2. Tap **Scan to block** and hold the top of the iPhone against the sticker. Check that the selected app shows the Block shield and another app still opens.
3. Check the timer after relaunch. The halves roll together on lock and separate on unlock. Tap the cube to replay the movement without changing the session. The outer ring traces one hour per lap in all builds. Up to four inner rings show completed hours. The timer keeps the full elapsed time. Toggle haptics in Settings. Reduce Motion skips the spin.
4. Tap **Scan to unblock** and scan the same sticker. Check that the app reopens and the session appears in Activity.

**Recovery** — Use a paired spare or **Settings → Lost your Block? → Unblock now**. You can also revoke access in iPhone Screen Time settings. This is a voluntary focus tool. The tag identifier is a convenience check and can be copied.

## Focus modes

Your original selection becomes **Home**. Tap the mode button above Scan to switch lists. Under **Apps → New mode**, pick a preset or name your own mode, choose an emoji and tap Choose apps. Apple’s Screen Time picker handles app, category and website selection. While a session runs, the mode button opens the list read-only. All modes share a sticker and streak.

Block nests apps and websites added with a single category. It reuses unambiguous matches across modes. For a legacy selection, tap **Match apps**, select one whole category and tap **Group matching apps**. Repeat for each category. This changes grouping only. The pencil allows fine adjustments. Apple supplies separate private tokens, so Block leaves uncertain matches separate.

Run `sh Tests/modes.sh` for upgrade, switching, persistence and session lock checks.

## Activity and Friends

Select a day in the 13-week grid. Swipe right for earlier weeks or left for later weeks. You can also use the arrows or tap Today to return. Sessions appear eight at a time initially. Dates use local midnight, including daylight saving time. A session that crosses midnight contributes just its portion to each day. The streak counts consecutive days with focus time, including a streak through yesterday until today ends. Tap a duration or the streak share button to preview an image. The preview contains the day and duration or streak, without your app list.

Open **Activity → Profile** and tap the photo or pencil. Choose a photo, pinch or use the zoom slider, and drag to center the crop. The larger source image stays local.

Both people choose **Add a new friend → Get my code** once. Tap your code to copy. One person enters the other’s code and sends a request. The recipient accepts in Profile. Tap a friend to see their profile or remove them. Streaks sync on use, and Profile refreshes every 30 seconds while open. Pull down to refresh sooner.

Friends uses Cloudflare Workers and D1. It needs no iCloud storage. Enrollment uploads your display name, cropped thumbnail, streak and expiry. The account belongs to this installation. Delete your Friends profile in Edit profile before uninstalling. The old iCloud service is unused except for a manual deletion control for previous participants under Help. See [server setup](Backend/README.md) to host a separate deployment.

Run `sh Tests/friends.sh` for crop boundaries, expiry, grouping and sync fields. Run `sh Tests/day-report.sh` for time changes and 10,000 sessions.

## Print the enclosure

[Print guide](Hardware/README.md) · [18 mm starter STL](Hardware/Block-51x18mm.stl) · [Offline height picker](Hardware/Choose-height.html)

![Block shells in 12, 18, 24 and 30 mm heights](Hardware/Heights.png)

One 25 mm sticker sits inside the lid. Download the height picker and open it locally to export a custom 10–36 mm shell. Dry fit both parts and verify a scan before gluing.

## Privacy and scope

- Block reads the sticker identifier without writing to the tag. Pairing, Screen Time selections and session records stay on the device. Delete them in Settings between sessions.
- Activity totals measure how long sessions ran. Block does not inspect which apps you used.
- The system picker returns separate sets of opaque tokens. Block groups items added alongside a newly selected category. Older selections may need the category deselected and reselected. Long-press a nested item and choose Show separately to correct a grouping. Display groups never control enforcement.
- No analytics or third-party dependencies. Optional Friends and Mac sync use Cloudflare. Recovery uses Messages.
