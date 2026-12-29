# Block Friends and Mac sync

Deploy a dedicated Cloudflare Worker and D1 database. The app works offline without Friends. The public project leaves the server URL blank so forks never send data to another deployment.

1. Sign in with Wrangler and run `wrangler d1 create block-friends-v1`. Use a unique name if you already have a database by that name.
2. Copy `wrangler.example.json` to `wrangler.json` locally. Set the D1 database name and ID, your unique Worker name and a rate limit namespace unused by your account. Keep private configuration out of source control.
3. Run `wrangler d1 execute block-friends-v1 --remote --file schema.sql` for the new database, using the name from step 1.
4. Run `wrangler deploy`. Put the resulting HTTPS origin without a trailing slash in the app’s `FriendsService` key in Config/Info.plist.
5. Use `node smoke.mjs https://your-worker.your-subdomain.workers.dev` on your own deployment. It creates three temporary profiles and removes them after testing.

The iPhone generates a random credential and stores it in the protected, backup-excluded app directory. D1 stores its digest. There is no email, password or recovery service. Removing the app can orphan a profile. Use **Edit profile → Delete Friends profile** before uninstalling or changing phones.

After enrollment, foreground transitions and focus changes sync a display name, small cropped JPEG, current streak and expiration time. The streak resets after a missed day even if the owner stays offline. The open Profile screen refreshes every 30 seconds. Friends see self-reported streaks, with no public directory or leaderboard. Requests expose a display name to the recipient. Acceptance is required to see photos and streaks. A friend code is a reusable address, never an authentication credential.

Before opening registration to the public, review service limits, orphaned profile retention, abuse reporting, user blocking and moderation for names and photos. This is a friends-and-family beta. No paid service is required within the applicable Cloudflare Free quotas.

## Session relay

For an existing installation, retain the original D1 database and rate limit namespace. Include the SESSIONS Durable Object binding and its SQLite migration from the example. Deploy worker.mjs, companion.mjs and live.mjs together with Wrangler. For existing databases apply the additive migration with `wrangler d1 execute block-friends-v1 --remote --file release.sql` before deploying. Fresh installs include it in schema.sql. Never deploy the example database ID. The previous phone and Mac clients continue to use the original POST endpoints.

The phone gets a five-minute pairing offer. Claiming it replaces any previous Mac. A linked device can request its shared nearby key over authenticated HTTPS. The two device credentials determine that pair's key, so switching either endpoint rotates it. Neither credential digest is returned. Mac keeps the key in memory, and iPhone keeps it with its existing protected link. The Bonjour service uses an opaque pair-specific name. A nearby observer may recognize repeated advertisements. Local packets use CryptoKit AES-GCM with separate message and acknowledgment contexts, a short freshness window and monotonically increasing session revisions.

When the Mac acknowledges a new session, the phone normally skips publishing it to D1. The cloud copy can therefore lag the actual state. A newer Mac revision takes priority over an older cloud read. Revalidation, pairing and failed local attempts use the relay. The Mac refreshes the current state on connect, reconnect, wake and manual sync. A hibernating WebSocket carries remote changes from the phone without per-second polling. Normal reconciliation runs every three minutes, roughly 480 reads per day for a continuously connected Mac plus reconnects and manual checks. When disconnected the app retries the live socket with backoff and checks HTTP every 15 seconds. Unlink and replacement trigger fresh authorization checks. Offline devices learn about unlinking once they reconnect.

Run `node live-test.cjs https://your-worker.your-subdomain.workers.dev` with Node 22+ and the ws package against a deployment you own. It uses disposable pairs. The native tests compile with Swift 5 language mode on macOS. From the app project root use the following commands.

```sh
xcrun swiftc -swift-version 5 -parse-as-library Block/CompanionTransport.swift Block/NearbySession.swift Block/LiveSession.swift Tests/LiveSync.swift -o /tmp/BlockLocalTest
/tmp/BlockLocalTest
xcrun swiftc -swift-version 5 -parse-as-library Block/CompanionTransport.swift Block/NearbySession.swift Block/LiveSession.swift Tests/Relay.swift -o /tmp/BlockRelayTest
/tmp/BlockRelayTest https://your-worker.your-subdomain.workers.dev
```

The local tests run two endpoints on the same Mac. They cannot measure NFC detection, Wi-Fi between two devices, or the time taken for a browser to draw a cover.

## Messages recovery

Build 11 uses the system contact picker and Messages. The Worker no longer accepts recovery uploads. The old table and hourly expiry job remain for cleanup of previous records. Friends profile thumbnails are independent of recovery.


## Mac emergency requests

A paired Mac posts the active start time and revision to `/v1/release`. D1 stores one request per pair. Replacing the paired Mac or unlinking invalidates it. Requests stop matching after 24 hours and hourly cleanup removes expired rows. No photo, recipient or message content goes to the relay.

During foreground focus the phone listens on its own authenticated channel and checks `/v1/pending-release` on activation, refresh events and periodic recovery. It only accepts a matching start and a revision issued during the current session. The phone remains the writer of session history and the actual unlock state. The Mac retries offline requests while running. An OS-suspended app needs to resume to apply a pending request. Use the iPhone recovery flow if the service is unavailable.

Run `sh Tests/emergency-sync.sh https://your-worker.your-subdomain.workers.dev` from the project root to exercise the iPhone sync client with a disposable pair on your service. This uses a temporary link and substitutes a test model for Screen Time. It checks foreground and resumed requests, stale request handling and the state sent back to the Mac. It never opens Messages.
