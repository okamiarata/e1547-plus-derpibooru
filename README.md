<table>
  <tr>
    <td width="20%">
      <img src="assets/icon/app/round.png"/>
    </td>
    <td width="80%">
      <h1>e1547</h1>
      <h4>A sophisticated e621 browser</h4>
      <a href="https://github.com/clynamic/e1547/commits/master"><img src="https://img.shields.io/github/commit-activity/m/clynamic/e1547"></a>
      <a href="https://github.com/clynamic/e1547/commits/master"><img src="https://img.shields.io/github/last-commit/clynamic/e1547"></a>
      <a href="blob/master/LICENSE"><img src="https://img.shields.io/github/license/clynamic/e1547"></a>
      <a href="https://discord.gg/MRwKGqfmUz"><img src="https://img.shields.io/discord/763321712766877727.svg?label=&logo=discord&logoColor=ffffff&color=7389D8&labelColor=6A7EC2"></a>
      <a href="https://e1547.clynamic.net"><img src="https://img.shields.io/badge/website-clynamic-FDB245"></a>
      <a href="https://f-droid.org/packages/net.e1547"><img src="https://img.shields.io/f-droid/v/net.e1547"></a>
      <a href="https://play.google.com/store/apps/details?id=net.e1547"><img src="https://img.shields.io/endpoint?color=green&logo=google-play&logoColor=green&url=https%3A%2F%2Fplay.cuzi.workers.dev%2Fplay%3Fi%3Dnet.e1547%26gl%3DUS%26hl%3Den%26l%3DGoogle%2520Play%26m%3D%24version"></a>
      <a href="https://github.com/clynamic/e1547/releases/latest"><img src="https://img.shields.io/github/downloads/clynamic/e1547/total"></a>
    </td>
  </tr>
</table>

## Derpibooru and Tantabus support — fork notes

This is a fork of [e1547](https://github.com/clynamic/e1547) by
[clragon](https://github.com/clragon), adapted to support Derpibooru
and Tantabus as first-class sources — so furries and bronies can
enjoy their favorite artists in one place, next to e621. All credit
for the app itself goes to the original e1547 project; this fork
only adds the Philomena support described below. The goal is to
enable the same functions e621 has (search, favorites, likes and
votes, profiles, pools, forums, tag info) on Derpibooru and
Tantabus, and to tune them for the best experience for bronies and
furries alike. Download the APK from the
[Releases page](https://github.com/okamiarata/e1547-plus-derpibooru/releases).

**Installing:** this build uses the same package name as the
original e1547 (`net.e1547`) but a different signing key, so if
you have the original app installed, uninstall it first — Android
will not install this build over it. The same applies once to
fork releases v21.2.1-derpibooru.1 and .2, which were signed with
a one-off debug key: uninstall them before installing a newer
release; from v21.2.1-derpibooru.3 on, all fork builds share one
signing key and install over each other.

Derpibooru and Tantabus (like Furbooru and Ponybooru) run on
Philomena, a different API from e621's, so the fork adapts Philomena
to be read by the app: it translates e621 searches into Philomena
queries, maps Philomena posts and tags onto e1547's models, reads
comics and series as pools, reads the forums, and runs likes and
votes through a signed-in website session — the same requests the
site's own JavaScript makes. See [PHILOMENA.md](PHILOMENA.md) for
the full field mapping, query translation, what is out of scope
and how to build the APK.

### Sign in with Derpibooru or Tantabus

1. In the app, add an account with the site's host:
   - Derpibooru: `https://derpibooru.org`
   - Tantabus: `https://tantabus.ai`
   - (Also Furbooru: `https://furbooru.org`, Ponybooru:
     `https://ponybooru.org`.)
2. Enter your **username** (not your email) and your **API key**.
   Philomena has no password login for its API: the key is a token
   from your account settings on the website (Derpibooru:
   https://derpibooru.org/registrations/edit; Tantabus:
   https://tantabus.ai/registrations/edit — the "Where do I find
   my API key?" link in the app opens that page). The key syncs
   your Favorites page (`my:faves`) and the fave/vote state on
   posts. Without a username and key the account still works, but
   anonymous: no favorites, no voting.
3. **To make likes and votes actually work**, connect the website
   session. This is an extra step, because the API alone cannot
   like or vote: right after adding the account the app offers the
   website sign-in — or later, from the account's Edit page,
   "Website session" → "Sign in on the website". Sign in there
   with your **email and password** (the website login takes an
   email, not your username — the username is only for the app
   account in step 2), solve the bot check if it appears, and tick
   **"Remember me"** so the session lasts. Then tap the check
   button to save it. The heart and vote buttons then work like on
   e621; if the session ever expires, the app tells you to
   reconnect it from the same place. Repeat this for each site:
   Derpibooru and Tantabus each need their own account and their
   own website session.

The content filter is set to "Everything" (filter id 56027 on
Derpibooru, 2 on Tantabus), so nothing is hidden by default; see
PHILOMENA.md to change it. Still out of scope: posting, replying
in forums (read-only), commenting, uploading, editing and wikis.

## Features

- Crossplatform (Android, iOS)
- Browse posts and pools
- Edit posts
- Comment on posts
- Download Images
- Favorite, Up and down vote posts
- Follow tags with notifications
- Local blacklist
- DText parsing
- Video support
- Multiple logins
- Multiple App Themes

## Screenshots

<p align="center">
  <img src="fastlane/metadata/android/en-US/images/phoneScreenshots/1_en-US.png" width="30%">
  <img src="fastlane/metadata/android/en-US/images/phoneScreenshots/2_en-US.png" width="30%">
  <img src="fastlane/metadata/android/en-US/images/phoneScreenshots/3_en-US.png" width="30%">
</p>

## Download

APK and IPA files can be found over at
the [releases](https://github.com/clynamic/e1547/releases/latest).

A great tool for managing updates for this app is [obtainium](https://github.com/ImranR98/Obtainium) (see [Using Obtainium](#Using-Obtainium) for a more detailed guide).

You can also find the app on the Google PlayStore:

<a href="https://play.google.com/store/apps/details?id=net.e1547">
    <img src="https://github.com/steverichey/google-play-badge-svg/blob/266d2b2df26f10d3c00b8129a0bd9f6da6b19f00/img/en_get.svg" width="30%"/>
</a>

### Certificate Fingerprints

To verify the authenticity of downloaded APK files, you can check the signing certificate fingerprints:

- **SHA1:** `8B:4B:8C:D7:FF:D6:04:DB:36:69:1B:D2:1A:BD:0E:54:0A:95:C8:28`
- **SHA256:** `8D:32:4E:43:4B:97:5A:A3:38:A7:A9:C7:F3:07:7E:1F:C0:DB:F1:30:3E:C5:D9:B9:63:4F:E8:3E:9D:DB:63:80`

via a tool like [AppVerifier](https://github.com/soupslurpr/AppVerifier).

## Installation

### Installing on Android

- Install through the [Google PlayStore](https://play.google.com/store/apps/details?id=net.e1547)

or

1. Download the [latest APK](https://github.com/clynamic/e1547/releases/latest)
2. Open it on your Android device with a file manager
3. Click install

#### Using Obtainium

1. Install and open obtainium from [F-Droid](https://f-droid.org/en/packages/dev.imranr.obtainium.fdroid/) or from their [Github](https://github.com/ImranR98/Obtainium)
2. Click on "Add app" on the bottom app drawer
3. Paste https://github.com/clynamic/e1547/releases/ into the "App source URL*" field
4. Hit the add button, next to the App source URL field
5. Hit the install button in the following menu

#### Which APK should I download?

- New phone (2019+) -> `e1547-arm64.apk`
- Old phone -> `e1547-armv7.apk`
- Doesn't work? -> `e1547-universal.apk`

### Installing on iOS

The app is not available in the AppStore.

- Follow the instructions on [Sideloadly](https://sideloadly.io/)

or

- Jailbreak your device and install the [IPA](https://github.com/clynamic/e1547/releases/latest) directly

## Compilation

You can compile the app from source:

1. Install [Flutter](https://flutter.dev/docs/get-started/install)
2. Clone this github repository
3. Run `flutter build <file>` where `<file>` is either `apk` or `ipa`

## Status

Is the app currently under development?

The project is currently under limited support. I no longer have as much time to develop this project as I used to.  
If you would like to help out, drop by in [#167](https://github.com/clynamic/e1547/issues/167) or shoot us a message!

<a href="https://github.com/clynamic/e1547/commits/master"><img src="https://img.shields.io/github/last-commit/clynamic/e1547"></a>

## Community

Places to talk about this thing.

Discord:

[![Discord](https://img.shields.io/discord/763321712766877727.svg?label=&logo=discord&logoColor=ffffff&color=7389D8&labelColor=6A7EC2)](https://discord.gg/MRwKGqfmUz)

Forum thread:

[![Forum](https://img.shields.io/badge/e621-forum-00549f)](https://e926.net/forum_topics/25854)

Github issues:

[![GitHub issues](https://img.shields.io/github/issues/clynamic/e1547)](https://github.com/clynamic/e1547/issues)

## Credit

[<img src="https://github.com/clragon.png" width="100px;"/>](https://github.com/clragon)

I am [clragon](https://github.com/clragon)! I wrote (most of) the code for this app.

This is a passion project. If you enjoy using it, I am glad you do!

#### Additional thanks to

- [<img src="https://github.com/purrfecto114-lgtm.png?size=40" width="20"/>](https://github.com/purrfecto114-lgtm) [aza0](https://github.com/purrfecto114-lgtm) for extensive bug hunting.
- [<img src="https://github.com/miyoyo.png?size=40" width="20"/>](https://github.com/miyoyo) [Miyoyo](https://github.com/miyoyo) for performance optimisations.
- [<img src="https://github.com/perlatus.png?size=40" width="20"/>](https://github.com/perlatus) [Perlatus](https://github.com/perlatus) for writing the original code base.
