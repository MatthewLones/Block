# Block

Set a 3D-printed Block by the door. Scan it to pause distracting apps on your iPhone. Walk back to scan it again when you want them available.

![Block turning, settling and completing a ring in the 10-second preview](Docs/Dial.png)

Block uses SwiftUI, Core NFC and Apple's Screen Time APIs. Your iPhone powers a passive NFC sticker during the scan. No battery or charger is needed. Core features work offline.

## One scan on iPhone and Mac

On iPhone choose **Settings → Connect Mac → Get pairing code** between sessions. Enter the 12 characters in Block for Mac within five minutes. A second Mac replaces the first. The Mac receives the current mode and start time. Its apps and sites are a separate list shared across modes. No Friends profile is required.

1. On the Mac, choose **Mac apps** and select Zen or another app. **Pause all detected browsers** covers recognized browsers and registered HTTPS handlers. Keep Block running in the menu bar.
2. Scan your sticker or paper on the iPhone. While both devices are online, allow about 12 seconds for the Mac to catch up. Bring a selected app forward and check that it hides. The iPhone shield shows the Block logo and *Blocked by Block*.
3. Scan again. Reopen the Mac app you paused. If necessary, bring Block to the foreground on iPhone and choose **Sync now** on Mac. While disconnected, a running Mac keeps its last session. Quitting or disconnecting the companion stops enforcement on that Mac only.

This is voluntary foreground blocking. Background audio, downloads and network access can continue. To pause only selected sites, leave the browser itself unselected and enable **Websites → Check website addresses** with macOS Accessibility permission. Block checks the front window’s URL locally. A matching domain or subdomain hides the whole browser. Some browsers, including some Zen configurations, may expose no URL. Test first or choose **Pause browser if address is unavailable**.

To build locally on macOS 14 or later with Xcode, first configure the same HTTPS service in both apps using [server setup](Backend/README.md). Run `zsh Mac/build.sh` and open `build/Block for Mac.app`. Set `BLOCK_SIGN_ID` for a stable local signing identity. This local build is not a notarized release.

## Paper instead of a sticker

Choose **Print a paper Block** during pairing or in Settings when unlocked. Open the system print sheet once per new code. After a successful handoff, Block saves only a verifier on this phone. Scan that same paper to start and end sessions. If both keys are paired, tap the QR button for paper. A cancelled job keeps the previous key. A successful job can still fail at the printer. Print a replacement to invalidate the previous code and every copy. Screenshots, saved print jobs and photocopies can work until replaced. Keep the page private.

## Optional recovery photos

Each friend must first open your profile in Activity and enable **Receive recovery photos**. Between sessions, choose one to ten consenting friends in **Settings → Accountability**. During a session, open **Settings → Lost your Block?**, take a fresh front-camera photo, check the recipients and confirm **Send photo and unblock**. The service delivers the latest notice inside Block for up to 24 hours. There is no automatic SMS, email or push alert. Recipients can keep copies. If sharing feels unsafe or the service is unavailable, choose a private unlock. No photo is queued for later delivery.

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
- No analytics or third-party dependencies. Optional Friends, recovery photos and Mac sync use Cloudflare.
