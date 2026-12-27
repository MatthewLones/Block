# Block

Set a 3D-printed Block by the door. Scan it to pause distracting apps on your iPhone. Walk back to scan it again when you want them available.

![Block turning, settling and completing a ring in the 10-second preview](Docs/Dial.png)

Block uses SwiftUI, Core NFC and Apple's Screen Time APIs. Your iPhone powers a passive NFC sticker during the scan. No battery or charger is needed. Core features work offline.

## Try it in Simulator

1. Open `Block.xcodeproj` in Xcode and select the **Block** scheme and an iPhone simulator. The minimum deployment target is iOS 18. The project was built with Xcode 27.3.
2. Run a Debug build. Choose a sample category and pair **Sticker A**. Scan A again to start a session.
3. Try **Sticker B** to see a mismatched scan, then use A to end the session. Under **Settings**, pair B as an optional spare that can only end sessions.
4. Use **Product → Test** to run the UI tests. They use an isolated local file. The simulator substitutes sample apps and stickers for system authorization, enforcement and NFC hardware.

In Debug, **Settings → 10-second rings** previews each hour in 10 seconds. This preview defaults on for development builds 4 through 6. The timer and Activity still use real time.

## Run on an iPhone

Set your development team and unique bundle identifiers in Signing & Capabilities. Keep Family Controls and NFC Tag Reading enabled for the app. Use an NFC-capable iPhone with Developer Mode enabled. For TestFlight or App Store distribution, request [Family Controls distribution access](https://developer.apple.com/documentation/familycontrols/requesting-the-family-controls-entitlement) from Apple.

1. Allow Screen Time access. Choose one nonessential app, save and scan one isolated NTAG215 sticker to pair it. Pairing leaves apps available.
2. Tap **Scan to block** and hold the top of the iPhone against the sticker. Check that the selected app shows the system shield and another app still opens.
3. Check the timer after relaunch. The halves roll together on lock and separate on unlock. Tap the cube to replay the movement without changing the session. The outer ring traces the current hour in Release. Up to four inner rings show completed hours. The timer keeps the full elapsed time. Toggle haptics in Settings. Reduce Motion skips the spin.
4. Tap **Scan to unblock** and scan the same sticker. Check that the app reopens and the session appears in Activity.

**Recovery** — Use a paired spare or **Lost your Block? → Unblock now**. You can also revoke access in iPhone Screen Time settings. This is a voluntary focus tool. The tag identifier is a convenience check and can be copied.

## Activity and Friends

Select a day in the 13-week grid. Use the arrows for older weeks or Today to return. Sessions appear eight at a time initially. Dates use local midnight, including daylight saving time. A session that crosses midnight contributes just its portion to each day. The streak counts consecutive days with focus time, including a streak through yesterday until today ends. Tap a duration or the streak share button to preview an image. The preview contains the day and duration or streak, without your app list.

Friends is optional. Sign into iCloud, then open Activity → Friends and save a display name. Saving enables automatic updates of just the name, streak and update day in iCloud as you use the app. Use Invite or manage to share read-only access. Open the invitation on a second physical phone with a different Apple account. Invite back to share both ways. Apple may show participant identities. Refresh to see the last reported streak. Use the menu to stop following, manage access in the invitation sheet or delete your own profile. Deleting local data stops updates. Your iCloud profile is managed separately in Friends or Help → Manage iCloud profile.

For device builds, enable iCloud with CloudKit and associate a private container matching the entitlement. Save one profile in development to create the FocusProfile record type, then verify a private share with two devices. Deploy the schema to production before TestFlight. Simulation uses no iCloud. Run `sh Tests/day-report.sh` for the 10,000-session and daylight saving tests.

## Print the enclosure

[Print guide](Hardware/README.md) · [18 mm starter STL](Hardware/Block-51x18mm.stl) · [Offline height picker](Hardware/Choose-height.html)

![Block shells in 12, 18, 24 and 30 mm heights](Hardware/Heights.png)

One 25 mm sticker sits inside the lid. Download the height picker and open it locally to export a custom 10–36 mm shell. Dry fit both parts and verify a scan before gluing.

## Privacy and scope

- Block reads the sticker identifier without writing to the tag. Pairing, Screen Time selections and session records stay on the device. Delete them in Settings between sessions.
- Activity totals measure how long sessions ran. Block does not inspect which apps you used.
- The system picker returns separate sets of opaque tokens. Block groups items added alongside a newly selected category. Older selections may need the category deselected and reselected. Long-press a nested item and choose Show separately to correct a grouping. Display groups never control enforcement.
- No analytics or third-party dependencies. Only optional Friends uses iCloud.
