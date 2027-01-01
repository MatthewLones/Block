# Puck

[Mac download](https://puck.mattlones.ca/) · [Support](https://puck.mattlones.ca/support) · [Privacy](https://puck.mattlones.ca/privacy)

Free and open source. Use your own NFC sticker or print a reusable QR key. No subscription or proprietary hardware required.

Set a 3D-printed Puck by the door. Scan it to pause distracting apps on your iPhone. Walk back to scan it again when you want them available.

![Puck dial animation sequence](Docs/Dial.png)

Puck uses SwiftUI, Core NFC and Apple's Screen Time APIs. Your iPhone powers a passive NFC sticker during the scan. No battery or charger is needed. Core features work offline.

## iPhone navigation

The tabs are Home, Apps, Metrics and Friends. On Home, tap your photo at the top right to edit your profile or open Settings. Choose a mode, then tap **New mode** to start from a suggestion or type your own name.

In this development build, the four setup screens replay when Puck opens or returns from the background between sessions. Tap the × to skip. Trying different apps in the walkthrough leaves your saved mode unchanged. The first setup still saves your actual choices. Active sessions go directly to the app so you can unblock. Release builds use normal first-run setup.

## My Pucks

Give the first sticker a name when pairing, or let Puck choose one. Tap your photo on Home and choose **My Pucks → Add Puck** for more. Each sticker can start or end the same session. Use the ••• menu to rename or remove one. Pairing changes are available between sessions. Removing the last key returns you to pairing and keeps your modes and history intact.

## One scan on iPhone and Mac

Open Puck for Mac. On iPhone tap **Scan Mac QR code** after pairing a Puck or open your profile photo and choose **Connect Mac → Scan Mac QR code**. Point the camera at the Mac screen. No photo is saved. The code works once. The Mac renews it automatically before the five-minute expiry. To pair manually, tap **Use a pairing code** on iPhone and **Enter a code** on Mac. A second Mac replaces the first. The Mac receives the current mode and start time. Its apps and sites are a separate list shared across modes. No Friends profile is required.

1. Under **Mac apps**, pick any desktop apps to pause. Browsers stay available for other tabs. The companion reacts when a selected app comes forward.
2. Use **Browsers** to choose your browsers and connect the [test extension](Browser/README.md) in each. Select the sites to pause. **Open at login** keeps Puck handy in the menu bar. Close the setup window and click the two bars near the clock to manage it.
3. Open **Websites**, select a card or paste a URL and click **Add**. For additional sites open the Puck extension in each browser and choose **Allow** for that domain. The choice covers the domain and subdomains. A path or query is discarded. Right-click a custom card to remove it.
4. Play a YouTube video and scan a sticker or paper on iPhone. Check the mode on Mac, switch to an unrelated tab and return. Scan again to release the page. While offline, a running companion keeps its last state.

### Emergency unlock on Mac

The regular Quit command and Command-Q are disabled during a focus session. Closing the window leaves the companion running. Force Quit still stops Mac enforcement.

During focus choose **Emergency unlock** on the Mac. Open Puck on your nearby iPhone if the contacts have not synced. Only emergency phone numbers travel in the encrypted nearby packet. They stay in Mac memory during the session. Cloud sync carries no contact information. When Messages reports a successful share, the Mac releases locally and requests an end to that same session on iPhone. Keep both devices online and open Puck on iPhone to finish. Requests expire after 24 hours.

### Nearby and remote delivery

Keep Puck running on Mac and allow Local Network on both devices for nearby sync. Existing pairs get a shared key from an authenticated cloud sync after upgrading. Each phone update tries an encrypted message addressed to just that Mac using Bonjour with peer-to-peer Wi-Fi enabled. A successful local acknowledgment normally avoids a cloud write. If the receiver is unavailable or permission is denied, the phone falls back to Cloudflare after about 450 ms or sooner on error.

Open the Mac menu bar icon to check receiver status, the live connection and the last accepted route. **Nearby** is the direct path. **Cloud** covers both pushed sessions and recovery reads. The connection works independently of which browser you use. Each browser needs its own extension for in-page controls.

A paired Mac needs a cloud connection to initialize its receiver on launch. The iPhone revalidates the link periodically. Direct updates can continue through a brief outage once both devices have a key. Keep the phone app open long enough to finish the scan. Network conditions, first-use privacy prompts and sleep can delay delivery.

### Pause open tabs

In **Browsers**, check for **Connected** and verify the extension has permission for each site. The extension pauses ordinary audio and video inside selected pages and leaves browser controls available. On unlock it asks previously playing media to resume. Autoplay policies, site changes or discarded tabs may require manual playback. The extension keeps addresses inside the browser. No macOS Accessibility permission is needed.

Mac build 32 links Zen and Firefox to the [signed Mozilla add-on](https://addons.mozilla.org/firefox/addon/puck-pause-tabs/) and includes a Safari extension. Chrome and Edge currently use manual setup. Browsers without the extension stay unfiltered. See [publishing and QA](Browser/Publishing.md). See [browser setup and testing](Browser/README.md) for installation, permissions and limitations.

![Puck browser companion showing an active focus session](Docs/Browser.png)

### Building the Mac app

Use the macOS 27.3 SDK or later in Xcode to build for macOS 14 or later after configuring the same service in both apps using [server setup](Backend/README.md). Run `BLOCK_SIGN_ID="Apple Development" zsh Mac/build.sh` and copy `build/Puck for Mac.app` to Applications before connecting browsers. The app and browser helper should be signed by the same Apple team. An ad hoc build supports app testing only. This local build is not notarized.

## Paper instead of a sticker

Choose **Print a paper Puck** during pairing or in Settings when unlocked. Open the system print sheet once per new code. After a successful handoff, Puck saves only a verifier on this phone. Scan that same paper to start and end sessions. If both keys are paired, tap the QR button for paper. A cancelled job keeps the previous key. A successful job can still fail at the printer. Print a replacement to invalidate the previous code and every copy. Screenshots, saved print jobs and photocopies can work until replaced. Keep the page private.

## Strict mode for Mac

Turn on **Strict** next to a connected browser in Browsers before focusing. When websites are selected, loss of the last native extension connection for three seconds hides the browser, keeping the process and tabs open. Reconnection or ending focus restores windows hidden by Puck. If necessary, open Puck and use the once-per-browser 20-second repair window to turn the extension back on. This allows full browser access for those seconds.

This is a voluntary focus aid. Hiding an app can leave sound playing. The connection is per browser, so another profile may keep it live. Other browsers, private windows without permission and force quitting Puck can bypass coverage. The development Safari extension does not support strict mode.

## Emergency contacts and Messages recovery

During setup choose one to ten emergency contacts. We recommend three to five people who agree to receive a photo. Adding or editing a contact never sends a message. Change these numbers between sessions under **Settings → Accountability**. No Friends account is needed. Multiple recipients share a group draft and may see each other’s numbers and replies. Older Friends selections are ignored. Select actual contacts after upgrading.

Open **Settings → Lost your Puck?** during focus. Take a fresh selfie, tap **Review in Messages**, check the recipients and tap **Send**. Group recipients may see each other’s numbers. Puck requires a successful Messages result. This does not prove delivery or verify the final text, photo or recipients. If Screen Time limits communication, check that each selected number is allowed. A paired spare or paper Puck also ends a session.

For iPhone distribution, configure both application IDs and request [Family Controls distribution](https://developer.apple.com/documentation/familycontrols/requesting-the-family-controls-entitlement) for the app and its Shield Configuration extension individually. Run `sh Tests/companion.sh` on Mac for QR and website checks.

## Try it in Simulator

1. Open `Puck.xcodeproj` in Xcode and select the **Puck** scheme and an iPhone simulator. The minimum deployment target is iOS 18. The project was built with Xcode 27.3.
2. Run a Debug build. Choose a sample category and pair **Sticker A**. Scan A again to start a session.
3. Try **Sticker B** to see a mismatched scan, then use A to end the session. Under **Settings**, add B as a second Puck and test both directions.
4. Use **Product → Test** to run the UI tests. They use an isolated local file. The simulator substitutes sample apps and stickers for system authorization, enforcement and NFC hardware.

The ring completes one revolution per hour. The image above shows an earlier accelerated preview.

## Run on an iPhone

Set your development team and unique bundle identifiers in Signing & Capabilities. Keep Family Controls and NFC Tag Reading enabled for the app. Use an NFC-capable iPhone with Developer Mode enabled. For TestFlight or App Store distribution, request [Family Controls distribution access](https://developer.apple.com/documentation/familycontrols/requesting-the-family-controls-entitlement) from Apple.

1. Allow Screen Time access. Choose one nonessential app, save and scan one isolated NTAG215 sticker to pair it. Pairing leaves apps available.
2. Tap **Scan to block** and hold the top of the iPhone against the sticker. Check that the selected app shows the Puck shield and another app still opens.
3. Check the timer after relaunch. The halves roll together on lock and separate on unlock. Tap the cube to replay the movement without changing the session. The outer ring traces one hour per lap in all builds. Up to four inner rings show completed hours. The timer keeps the full elapsed time. Toggle haptics in Settings. Reduce Motion skips the spin.
4. Tap **Scan to unblock** and scan the same sticker. Check that the app reopens and the session appears in Activity.

**Recovery** — Use a paired spare or **Settings → Lost your Puck? → Take a photo → Review in Messages**. You can also revoke access in iPhone Screen Time settings. This is a voluntary focus tool. The tag identifier is a convenience check and can be copied.

## Focus modes

Your original selection becomes **Home**. Tap the mode button above Scan, choose a mode and confirm with **Select**. Use the ••• next to any mode to change its name or emoji, or delete it. Under **Apps**, tap the current mode, then **New mode**. Tap the round icon to pick or paste an emoji. Name the mode and tap Choose apps. Apple’s Screen Time picker handles app, category and website selection. While a session runs, the mode button opens the list read-only. All modes share a sticker and streak.

Expand a folder to see its apps. Websites appear at the bottom. Apple supplies separate, private selections. Puck groups whole-category edits and reuses unambiguous matches across modes. Puck rechecks saved groups on launch and after edits. Apps without a clear category stay visible on their own. The ••• beside a folder lets you correct individual assignments. Changing folders never changes Screen Time restrictions.

Run `sh Tests/modes.sh` for upgrade, switching, persistence and session lock checks.

## Metrics and Friends

Select a day in the 13-week grid. Swipe right for earlier weeks or left for later weeks. You can also use the arrows or tap Today to return. Sessions appear eight at a time initially. Dates use local midnight, including daylight saving time. A session that crosses midnight contributes just its portion to each day. The streak counts consecutive days with focus time, including a streak through yesterday until today ends. Tap a duration or the streak share button to preview an image. The preview contains the day and duration or streak, without your app list.

Open **Metrics → Highlights** for the current week. Swipe right or use the arrows for past weeks. Weeks run Sunday through Saturday in local time. Tap a bar to see that day's duration. Tap Share to swipe through the displayed week, personal records and your highest earned medal for each track. Tap one card to open the system share sheet.

The weekly view includes active sessions. Personal records and milestones count completed sessions back to your first saved session. An overnight session can set a single duration record even though its time is split between days on the chart. Tap a medal to see the next goal and the dates you earned earlier ones. Highlights run locally and work without a Friends profile.

Swipe between personal records or use the arrows. Hold a recap, record or medal dial and move your finger around to tilt it. Let go to spring back with one click. Reduce Motion and the Haptics setting are respected. Each new medal changes the rim. Higher tiers add rays, stars and a second rim. The dial shows your total as a percentage of the next target.

In development builds, open your photo on Puck and toggle **Activity preview** to switch between a year of examples and your own sessions. This setting persists across launches. Preview data stays in memory, separate from saved sessions and Friends. Share a card with Messages or the iOS share sheet. Example exports are labeled “Sample preview”.

Tap your photo on Puck. Tap the pencil, then choose or change a photo. Adjust the framing and tap **Use photo**, or cancel to discard it. Use **Adjust crop** to reframe an existing photo. Save changes to commit the edit. The larger source image stays local. Swipe right from the left edge to exit the profile.

Open **Friends** at the bottom right. Tap the **+** at the left of the photo row to claim a unique @username once. Enter another person's @username or #code to send a request. Old ten-character codes still work. Accept requests in Friends to share streaks and photos. The first profile opens automatically. Tap another photo to switch. Open the ••• menu for removal. Use Messages or Share to invite someone. Opening the link fills in the username. The recipient still sends the request and the other person accepts it. Enable **Live focus status** in Edit profile to show accepted friends a glowing dot while focusing. It expires within three minutes without updates, including when iOS suspends Puck. Development builds include ten local samples, four with a simulated live dot. Turn off **Sample friends** in Settings to hide them. Use **Copy link** to copy just the invite URL. Use **Copy image** for a progress card.

Daily activity sharing starts off. An additional **Share highlights** toggle under Edit profile lets you share your all-time focus time, active days, session count, three personal records and earned medal levels. It starts off even if daily sharing was already enabled. To enable it, go to **Puck → Profile photo → Edit profile → Share daily activity** and save. Accepted friends can see daily totals rounded to minutes for 13 weeks. Apps, individual sessions and session times stay private. Turn it off and save to delete the shared totals. In a friend's grid, tap a square for that date's total. Both active counts calendar dates when each of you focused, calculated on your iPhone.

Friends uses Cloudflare Workers and D1. It needs no iCloud storage. Enrollment uploads your username, display name, cropped thumbnail, streak and expiry. The account belongs to this installation. Delete your Friends profile in Edit profile before uninstalling. The old iCloud service is unused except for a manual deletion control for previous participants under Help. See [server setup](Backend/README.md) to host a separate deployment.

Run `sh Tests/friends.sh` for crop boundaries, expiry, grouping and sync fields. Run `sh Tests/day-report.sh` for time changes and 10,000 sessions.

## Print the enclosure

[Print guide](Hardware/README.md) · [18 mm starter STL](Hardware/Puck-51x18mm.stl) · [Offline height picker](Hardware/Choose-height.html)

![Puck shells in 12, 18, 24 and 30 mm heights](Hardware/Heights.png)

One 25 mm sticker sits inside the lid. Download the height picker and open it locally to export a custom 10–36 mm shell. Dry fit both parts and verify a scan before gluing.

## Privacy and scope

- Puck reads the sticker identifier without writing to the tag. Pairing, Screen Time selections and session records stay on the device. Delete them in Settings between sessions.
- Activity totals measure how long sessions ran. Puck does not inspect which apps you used.
- The system picker returns separate sets of opaque tokens. Puck groups items added alongside a newly selected category. Older selections may need the category deselected and reselected. Long-press a nested item and choose Show separately to correct a grouping. Display groups never control enforcement.
- No analytics or third-party dependencies. Optional Friends and Mac sync use Cloudflare. Recovery uses Messages.

## Compatibility

The app was previously called Block. The Apple bundle IDs, Screen Time store, saved data keys, QR format, network service, Mac pairing folder and browser connector identifiers stay stable so existing installations can upgrade. New developers should use their own signing identifiers and service deployment.

## License

The original software, documentation and printable designs in this repository are available under the [MIT License](LICENSE). Keep the copyright and license notice with copies. The license grants no trademark rights. Third-party app names and icons shown in screenshots belong to their respective owners.
