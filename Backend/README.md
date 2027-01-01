# Puck Friends and Mac sync

Deploy a dedicated Cloudflare Worker and D1 database. The app works offline without Friends. The public project leaves the server URL blank so forks never send data to another deployment.

1. Sign in with Wrangler and run `wrangler d1 create block-friends-v1`. Use a unique name if you already have a database by that name.
2. Copy `wrangler.example.json` to `wrangler.json` locally. Set the D1 database name and ID, your unique Worker name and a rate limit namespace unused by your account. Keep private configuration out of source control.
3. Run `wrangler d1 execute block-friends-v1 --remote --file schema.sql` for the new database, using the name from step 1.
4. Run `wrangler deploy`. Put the resulting HTTPS origin without a trailing slash in the app’s `FriendsService` key in Config/Info.plist.
5. Use `node smoke.mjs https://your-worker.your-subdomain.workers.dev` on your own deployment. It creates three temporary profiles and removes them after testing.

The iPhone generates a random credential and stores it in the protected, backup-excluded app directory. D1 stores its digest. There is no email, password or recovery service. Removing the app can orphan a profile. Use **Edit profile → Delete Friends profile** before uninstalling or changing phones.

After enrollment, foreground transitions and focus changes sync a display name, small cropped JPEG, current streak and expiration time. The streak resets after a missed day even if the owner stays offline. The open Profile screen refreshes every 30 seconds. Friends see self-reported streaks, with no public directory or leaderboard. Requests expose the display name and username to the recipient. A profile can claim one case-insensitive username. Display names may repeat. Acceptance is required to see photos and streaks. A friend code is a reusable address, never an authentication credential.

For an existing database, apply `wrangler d1 execute block-friends-v1 --remote --file usernames.sql` before deploying the updated Worker. New databases include the table in schema.sql. The compact #code is a lossless representation of the old code. The server continues to accept requests from older clients. Run `node username-test.mjs http://127.0.0.1:8787` against your own local test Worker to check uniqueness, handle lookup, deletion and legacy requests.

Before opening registration to the public, review service limits, orphaned profile retention, abuse reporting, user blocking and moderation for names and photos. This is a friends-and-family beta. No paid service is required within the applicable Cloudflare Free quotas.

## Session relay

Run `wrangler d1 execute block-friends-v1 --remote --file desktop.sql` before upgrading an existing worker. New installations include the table in schema.sql. The Mac requests a single-use invite via /v1/desktop. The camera reads a five-minute ticket with no device credentials. /v1/scan links the devices and consumes the ticket in one D1 transaction. The manual pairing flow remains available. Run `node desktop-test.mjs` locally and `node desktop-live.mjs https://your-worker.your-subdomain.workers.dev` with disposable pairings against your own deployment.

For an existing installation, retain the original D1 database and rate limit namespace. Include the SESSIONS Durable Object binding and its SQLite migration from the example. Deploy worker.mjs, companion.mjs and live.mjs together with Wrangler. For existing databases apply the additive migration with `wrangler d1 execute block-friends-v1 --remote --file release.sql` before deploying. Fresh installs include it in schema.sql. Never deploy the example database ID. The previous phone and Mac clients continue to use the original POST endpoints.

The phone gets a five-minute pairing offer. Claiming it replaces any previous Mac. A linked device can request its shared nearby key over authenticated HTTPS. The two device credentials determine that pair's key, so switching either endpoint rotates it. Neither credential digest is returned. Mac keeps the key in memory, and iPhone keeps it with its existing protected link. The Bonjour service uses an opaque pair-specific name. A nearby observer may recognize repeated advertisements. Local packets use CryptoKit AES-GCM with separate message and acknowledgment contexts, a short freshness window and monotonically increasing session revisions.

When the Mac acknowledges a new session, the phone normally skips publishing it to D1. The cloud copy can therefore lag the actual state. A newer Mac revision takes priority over an older cloud read. Revalidation, pairing and failed local attempts use the relay. The Mac refreshes the current state on connect, reconnect, wake and manual sync. A hibernating WebSocket carries remote changes from the phone without per-second polling. Normal reconciliation runs every three minutes, roughly 480 reads per day for a continuously connected Mac plus reconnects and manual checks. When disconnected the app retries the live socket with backoff and checks HTTP every 15 seconds. Unlink and replacement trigger fresh authorization checks. Offline devices learn about unlinking once they reconnect.

Run `node live-test.cjs https://your-worker.your-subdomain.workers.dev` with Node 22+ and the ws package against a deployment you own. It uses disposable pairs. The native tests compile with Swift 5 language mode on macOS. From the app project root use the following commands.

```sh
xcrun swiftc -swift-version 5 -parse-as-library Puck/CompanionTransport.swift Puck/NearbySession.swift Puck/LiveSession.swift Tests/LiveSync.swift -o /tmp/PuckLocalTest
/tmp/PuckLocalTest
xcrun swiftc -swift-version 5 -parse-as-library Puck/CompanionTransport.swift Puck/NearbySession.swift Puck/LiveSession.swift Tests/Relay.swift -o /tmp/PuckRelayTest
/tmp/PuckRelayTest https://your-worker.your-subdomain.workers.dev
```

The local tests run two endpoints on the same Mac. They cannot measure NFC detection, Wi-Fi between two devices, or the time taken for a browser to draw a cover.

## Messages recovery

Build 11 uses the system contact picker and Messages. The Worker no longer accepts recovery uploads. The old table and hourly expiry job remain for cleanup of previous records. Friends profile thumbnails are independent of recovery.


## Mac emergency requests

A paired Mac posts the active start time and revision to `/v1/release`. D1 stores one request per pair. Replacing the paired Mac or unlinking invalidates it. Requests stop matching after 24 hours and hourly cleanup removes expired rows. No photo, recipient or message content goes to the relay.

During foreground focus the phone listens on its own authenticated channel and checks `/v1/pending-release` on activation, refresh events and periodic recovery. It only accepts a matching start and a revision issued during the current session. The phone remains the writer of session history and the actual unlock state. The Mac retries offline requests while running. An OS-suspended app needs to resume to apply a pending request. Use the iPhone recovery flow if the service is unavailable.

Run `sh Tests/emergency-sync.sh https://your-worker.your-subdomain.workers.dev` from the project root to exercise the iPhone sync client with a disposable pair on your service. This uses a temporary link and substitutes a test model for Screen Time. It checks foreground and resumed requests, stale request handling and the state sent back to the Mac. It never opens Messages.

For existing deployments apply activity.sql before updating the Worker. Activity is off by default. Only an explicit enable creates a share. Updates contain 91 local dates of rounded minutes, oldest first, ending on endDay (a local calendar day number since 1970). Only accepted friends can read them. Stale snapshots stop appearing after seven days and scheduled cleanup clears the totals. Disabling deletes the snapshot. Account deletion cascades to the share. Test with node username-test.mjs followed by the service URL.

## Optional friend highlights

Apply highlights.sql after activity.sql before deploying the updated Worker. Share highlights is a separate, off-by-default setting under daily sharing. A settings save explicitly enables the six lifetime totals in profile_highlights. The app derives medal levels from them. Lookup requires an accepted friendship and fresh activity. Revoking highlights deletes those totals while retaining daily activity. Turning off daily sharing or deleting the account cascades to highlights. Late background writes cannot create either share. The scheduled job clears stale totals after seven days. The disposable username-test.mjs checks pending requests, both levels of consent, stale writes and revocation.

## Live status and invitations

Apply presence.sql before upgrading the Worker. New databases already include this table in schema.sql. The authenticated presence route stores an expiry for each opt-in active account. Only accepted friends receive its remaining lifetime through the list route. Ending focus or opting out removes the row. Expired rows are ignored immediately and pruned on the hourly schedule. Run username-test.mjs against a local Worker to check these boundaries.

The /invite page uses a URL fragment for the username. A visitor can open Puck and review a prefilled request. No invitation is sent automatically. Forks should update the project link and use their own URL scheme.

## Friend safety

Apply the additive moderation.sql migration to existing databases before deploying the worker. New installations use schema.sql. Requests and friends can be blocked or reported from their options menu. Reports record the two profile IDs and submission time. They expire after 30 days and are removed when either profile is deleted. Review the profile_reports table daily, investigate each reported profile, and respond to support email. To remove confirmed abusive profiles, use your administrative database access and the profile deletion cascade. Do not post reports or private details in public issues.
