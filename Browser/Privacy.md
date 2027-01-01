# Puck — Pause tabs privacy

The browser extension works with a local Mac companion. It receives a list of sites to pause. It matches each permitted page inside the browser and pauses or resumes ordinary audio and video on that page. In Chrome and Firefox the toolbar panel shows the local connection and focus status.

## What the extension can access

The initially requested sites are YouTube, Instagram, X, Twitter, youtu.be and youtube-nocookie.com, including subdomains and matching embedded frames. When you select another site on Mac, open the extension and explicitly allow its domain and subdomains. Deselecting the site removes its script registration. You can revoke the permission in your browser. Browser permissions allow scripts to read and change content on these sites. The extension uses that access to show a pause screen, stop media and prevent playback shortcuts while paused. It keeps references to playing media and its source in memory so that it can try to resume the same media when the session ends.

## What leaves the browser

The extension sends no browsing URLs, page content, form entries, media history or device identifiers to a server. It has no analytics, ads, remote code or external data recipients. The native connector reports its parent process ID to the local Mac app to show connection status. The Safari extension requests a local status snapshot. The Mac app shares its process ID and selected supported domains in an app group for Safari. The extension does not read phone pairing credentials, photos or contacts.

The separate phone and Mac apps can exchange session state directly or through their configured sync service. The extension does not participate in that network exchange. Websites continue communicating with their own servers while paused.

## Your controls

Remove the extension or change its site permissions in your browser. In Safari, turn it off in Settings → Extensions. A browser may need one reload after extension removal. For support use the [project issue tracker](https://github.com/MatthewLones/Puck/issues). Issues are public. Keep private information, pairing codes and browsing details out of reports.
