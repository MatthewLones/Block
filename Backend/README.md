# Block Friends and Mac sync and Mac sync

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

For an existing deployment apply the additive `schema.sql` first, then deploy both modules with the hourly trigger from the example. Rebuild the iPhone and Mac apps with the same service origin. The public configuration is intentionally blank. Keep Wrangler credentials and D1 configuration private.

The phone requests a five-minute offer. A successful claim consumes it and replaces any previous Mac. The phone publishes the current mode, start time and revision. Older updates are ignored. The Mac reads the latest state about every 12 seconds while running. Both devices can unlink. The relay stores credential digests, connection status and current session metadata separately from Friends. It receives no app or website rules. The hourly job removes expired unused offers and links after 90 days without a phone update. Budget roughly 7,200 reads per continuously running Mac per day plus phone updates. Check deployment quotas before scaling.

## Recovery delivery

Recipients opt in per accepted friend. A send updates all selected consenting recipients in one statement or none. Each pair retains only the most recent notice. It becomes inaccessible through the API after 24 hours and is cleared from active storage by the hourly job. Dismissal, consent withdrawal, unfriending or profile deletion can remove it earlier. Backups and recipient copies can persist longer. The service can read the images. There is no end-to-end encryption. The test script uses a synthetic payload and temporary accounts. Use private beta data only with consent.
