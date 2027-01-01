# Privacy policy

Last updated: January 1, 2027

Nexus plays media from your own Jellyfin server. **The developer of Nexus runs no server for the app and receives no data from it.** There are no ads, analytics or tracking, and you don't need a Nexus account.

## What stays on your device

- **Sign-ins:** server addresses, profile names, sign-in tokens and, if you signed in with one, your Jellyfin password. They are in Apple's keychain on this device and aren't synced. PINs for parental controls are stored there too, as a scrambled check value.
- **Settings:** your choices in the app, recent searches, the audio and subtitle tracks you picked, and similar preferences.
- **Copies for speed:** pictures, lists and answers from your servers. They can show what you watched and what is on your Watchlist.
- **Downloads** on iPhone and iPad, until you delete them. They are left out of device backups.
- **A diagnostic log** of recent events in the app. It can contain titles and server addresses. Nexus removes passwords and sign-in tokens from it before saving a line. It is only kept after the app closes if you turn on Persistent Log, and it only leaves the device when you copy, share or export it. An export on Apple TV opens a page on your home network for five minutes.

## What Nexus sends, and where

**Your Jellyfin server** gets what it needs to sign you in and play your media: your user name and password or token, what you open, search for, play, rate or mark, and your position in it. It also gets the app's version, the kind of device (such as "iPhone", not the name you gave it) and a random ID for this installation.

**Your Seerr server**, if you connect one, gets your sign-in, what you search for and open there, and your requests. Nexus keeps the sign-in Seerr returns, and may use your saved Jellyfin password to sign in to it.

**A discovery service** can run next to your Jellyfin server and add recommendations, Help Me Pick, a Watchlist and scores. Nexus looks for it at an address derived from your Jellyfin server's, or at the one you enter. That first check contains no sign-in. Only if the service answers does Nexus send it:

- your Jellyfin sign-in token, so it knows which profile is asking, with the same app and device details as above
- the pages, titles and people you open
- what you type in Search
- your answers in Help Me Pick
- titles you add to or remove from your Watchlist

Whoever runs these servers decides what they store and who can see it. Ask them if it isn't you. The connection is only encrypted if the server's address starts with https.

**Other services** see your IP address and what is requested when Nexus loads something from them directly:

- **TMDB** (image.tmdb.org): posters and other pictures
- **YouTube:** preview pictures for trailers, and the trailer itself when you play one on iPhone, iPad or Mac. YouTube's player may use cookies. [Google's privacy policy](https://policies.google.com/privacy) applies.
- **Other picture sources** your Jellyfin server suggests when you choose new artwork for a title
- **Your live TV provider**, if your Jellyfin server hands Nexus a channel's direct address

Nexus sends none of them your name or your Jellyfin sign-in.

**Apple** provides TestFlight and the App Store. If you test Nexus through TestFlight, Apple shares crash reports, usage details of the test and the feedback you send with the developer. [Apple's privacy policy](https://www.apple.com/legal/privacy/) applies.

iCloud Sync and Trakt are turned off in Nexus. A Trakt sign-in from an earlier version stays saved on the device but isn't used.

## Local network and notifications

Nexus asks for the local network to find and reach your servers at home. On iPhone and iPad it can notify you about requests. The device creates these notifications itself.

## Deleting your data

- **One profile:** removing it deletes its saved sign-ins, recent searches and saved lists.
- **Everything you signed in to:** Sign Out in Settings removes every server, profile and saved sign-in on the device. Your settings stay.
- **Copies:** Clear Cached Data in Settings removes them.
- **Everything:** Reset Nexus in Settings also removes your settings, downloads and the log. Use it before you delete the app, because the system may keep keychain entries after an app is removed.

What your servers stored has to be deleted there.

## Changes and contact

Changes to this policy appear on this page with a new date.

Questions: [nexusforjellyfin@gmail.com](mailto:nexusforjellyfin@gmail.com)
