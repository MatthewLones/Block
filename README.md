# Puck

Free and open source. Use your own NFC sticker or print a reusable QR key. No subscription or proprietary hardware required.

Set a 3D-printed Puck by the door. Scan it to pause distracting apps on your iPhone. Walk back to scan it again when you want them available.

![Puck dial animation sequence](Docs/Dial.png)

Puck uses SwiftUI, Core NFC and Apple's Screen Time APIs. Your iPhone powers a passive NFC sticker during the scan. No battery or charger is needed. Core features work offline.

## One scan on iPhone and Mac

On iPhone choose **Settings → Connect Mac → Get pairing code** between sessions. Enter the 12 characters in Puck for Mac within five minutes. A second Mac replaces the first. The Mac receives the current mode and start time. Its apps and sites are a separate list shared across modes. No Friends profile is required.

1. Under **Mac apps**, pick any desktop apps to pause. Leave Zen and other browsers unchecked and **Pause entire browsers** off to keep browsing. The companion reacts when a selected app comes forward.
2. Use **Setup guide** to choose your browsers and connect the [test extension](Browser/README.md) in each. Select the sites to pause. **Open at login** keeps Puck handy in the menu bar. Close the setup window and click the two bars near the clock to manage it.
3. Test **Websites → Test** beside Instagram, then open Instagram in a new tab. You should see **Paused by Puck**. Choose **End test** to see the site again. No Mac network filter is installed. Only connected browser profiles can pause pages.
4. Play a YouTube video and scan a sticker or paper on iPhone. Check the mode on Mac, switch to an unrelated tab and return. Scan again to release the page. While offline, a running companion keeps its last state.

### Emergency unlock on Mac

Click the menu bar icon during a session and choose **Emergency unlock**. Choose recipients and review a message in Messages, or explicitly confirm a private unlock. The Mac never reads iPhone contacts or selfies. Puck relies on the system share result and cannot verify delivery. The Mac releases locally and requests an end to that exact session on the paired iPhone. Keep both devices online and open Puck on the phone to finish. If they cannot connect, use the iPhone's own recovery option. Requests expire after 24 hours.

### Nearby and remote delivery

Keep Puck running on Mac and allow Local Network on both devices for nearby sync. Existing pairs get a shared key from an authenticated cloud sync after upgrading. Each phone update tries an encrypted message addressed to just that Mac using Bonjour with peer-to-peer Wi-Fi enabled. A successful local acknowledgment normally avoids a cloud write. If the receiver is unavailable or permission is denied, the phone falls back to Cloudflare after about 450 ms or sooner on error.

Open the Mac menu bar icon to check receiver status, the live connection and the last accepted route. **Nearby** is the direct path. **Cloud** covers both pushed sessions and recovery reads. The connection works independently of which browser you use. Each browser needs its own extension for in-page controls.

A paired Mac needs a cloud connection to initialize its receiver on launch. The iPhone revalidates the link periodically. Direct updates can continue through a brief outage once both devices have a key. Keep the phone app open long enough to finish the scan. Network conditions, first-use privacy prompts and sleep can delay delivery.

### Pause open tabs

In **Browsers**, check for **Connected** and use **Test YouTube** for a 30-second preview between sessions. The extension pauses ordinary audio and video inside selected pages and leaves browser controls available. On unlock it asks previously playing media to resume. Autoplay policies, site changes or discarded tabs may require manual playback. The extension keeps addresses inside the browser. No macOS Accessibility permission is needed.

Zen and Firefox use a temporary add-on in this build. The Chromium package is for local development. Safari support is a separate optional development build. Browsers without the extension stay unfiltered. See [publishing and QA](Browser/Publishing.md). See [browser setup and testing](Browser/README.md) for installation, permissions and limitations.

![Puck browser companion showing an active focus session](Docs/Browser.png)

### Building the Mac app

Use the macOS 27.3 SDK or later in Xcode to build for macOS 14 or later after configuring the same service in both apps using [server setup](Backend/README.md). Run `BLOCK_SIGN_ID="Apple Development" zsh Mac/build.sh` and copy `build/Puck for Mac.app` to Applications before connecting browsers. The app and browser helper should be signed by the same Apple team. An ad hoc build supports app testing only. This local build is not notarized.

## Paper instead of a sticker

Choose **Print a paper Puck** during pairing or in Settings when unlocked. Open the system print sheet once per new code. After a successful handoff, Puck saves only a verifier on this phone. Scan that same paper to start and end sessions. If both keys are paired, tap the QR button for paper. A cancelled job keeps the previous key. A successful job can still fail at the printer. Print a replacement to invalidate the previous code and every copy. Screenshots, saved print jobs and photocopies can work until replaced. Keep the page private.

## Optional Messages recovery

Between sessions choose **Settings → Accountability → Add contact** and select one phone number at a time. Save up to ten contacts who agree to receive a photo. No Friends account is needed. Multiple recipients share a group draft and may see each other’s numbers and replies. Older Friends selections are ignored. Select actual contacts after upgrading.

Open **Settings → Lost your Puck?** while focused. Take a fresh selfie, tap **Review in Messages**, check the recipients and tap **Send**. The system decides the available messaging service. Messages allows edits, including removing recipients or attachments. Puck ends the session on a sent result, which does not guarantee delivery. Cancellation or failure leaves the session active. If sending is unsafe or unavailable, choose a private unlock. Contact names and numbers stay in protected local storage. The recovery photo goes only to the Messages composer. Recipients and Messages can keep copies.

For iPhone distribution, configure both application IDs and request [Family Controls distribution](https://developer.apple.com/documentation/familycontrols/requesting-the-family-controls-entitlement) for the app and its Shield Configuration extension individually. Run `sh Tests/companion.sh` on Mac for QR and website checks.

## Try it in Simulator

1. Open `Puck.xcodeproj` in Xcode and select the **Puck** scheme and an iPhone simulator. The minimum deployment target is iOS 18. The project was built with Xcode 27.3.
2. Run a Debug build. Choose a sample category and pair **Sticker A**. Scan A again to start a session.
3. Try **Sticker B** to see a mismatched scan, then use A to end the session. Under **Settings**, pair B as an optional spare that can only end sessions.
4. Use **Product → Test** to run the UI tests. They use an isolated local file. The simulator substitutes sample apps and stickers for system authorization, enforcement and NFC hardware.

The ring completes one revolution per hour. The image above shows an earlier accelerated preview.

## Run on an iPhone

Set your development team and unique bundle identifiers in Signing & Capabilities. Keep Family Controls and NFC Tag Reading enabled for the app. Use an NFC-capable iPhone with Developer Mode enabled. For TestFlight or App Store distribution, request [Family Controls distribution access](https://developer.apple.com/documentation/familycontrols/requesting-the-family-controls-entitlement) from Apple.

1. Allow Screen Time access. Choose one nonessential app, save and scan one isolated NTAG215 sticker to pair it. Pairing leaves apps available.
2. Tap **Scan to block** and hold the top of the iPhone against the sticker. Check that the selected app shows the Puck shield and another app still opens.
3. Check the timer after relaunch. The halves roll together on lock and separate on unlock. Tap the cube to replay the movement without changing the session. The outer ring traces one hour per lap in all builds. Up to four inner rings show completed hours. The timer keeps the full elapsed time. Toggle haptics in Settings. Reduce Motion skips the spin.
4. Tap **Scan to unblock** and scan the same sticker. Check that the app reopens and the session appears in Activity.

**Recovery** — Use a paired spare or **Settings → Lost your Puck? → Unblock now**. You can also revoke access in iPhone Screen Time settings. This is a voluntary focus tool. The tag identifier is a convenience check and can be copied.

## Focus modes

Your original selection becomes **Home**. Tap the mode button above Scan to switch lists. Under **Apps → New mode**, pick a preset or name your own mode, choose an emoji and tap Choose apps. Apple’s Screen Time picker handles app, category and website selection. While a session runs, the mode button opens the list read-only. All modes share a sticker and streak.

Puck nests apps and websites added with a single category. It reuses unambiguous matches across modes. For a legacy selection, tap **Match apps**, select one whole category and tap **Group matching apps**. Repeat for each category. This changes grouping only. The pencil allows fine adjustments. Apple supplies separate private tokens, so Puck leaves uncertain matches separate.

Run `sh Tests/modes.sh` for upgrade, switching, persistence and session lock checks.

## Activity and Friends

Select a day in the 13-week grid. Swipe right for earlier weeks or left for later weeks. You can also use the arrows or tap Today to return. Sessions appear eight at a time initially. Dates use local midnight, including daylight saving time. A session that crosses midnight contributes just its portion to each day. The streak counts consecutive days with focus time, including a streak through yesterday until today ends. Tap a duration or the streak share button to preview an image. The preview contains the day and duration or streak, without your app list.

Open **Activity → Profile** and tap the photo or pencil. Choose a photo, pinch or use the zoom slider, and drag to center the crop. The larger source image stays local.

Both people choose **Add a new friend → Get my code** once. Tap your code to copy. One person enters the other’s code and sends a request. The recipient accepts in Profile. Tap a friend to see their profile or remove them. Streaks sync on use, and Profile refreshes every 30 seconds while open. Pull down to refresh sooner.

Friends uses Cloudflare Workers and D1. It needs no iCloud storage. Enrollment uploads your display name, cropped thumbnail, streak and expiry. The account belongs to this installation. Delete your Friends profile in Edit profile before uninstalling. The old iCloud service is unused except for a manual deletion control for previous participants under Help. See [server setup](Backend/README.md) to host a separate deployment.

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
