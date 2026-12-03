<table>
  <tr>
    <td width="20%">
      <img src="assets/icon/app/round.png"/>
    </td>
    <td width="80%">
      <h1>FluffyHoof</h1>
      <h4>A sophisticated e621, Derpibooru and Tantabus browser</h4>
      <a href="https://github.com/okamiarata/e1547-plus-derpibooru/commits/master"><img src="https://img.shields.io/github/commit-activity/m/okamiarata/e1547-plus-derpibooru"></a>
      <a href="https://github.com/okamiarata/e1547-plus-derpibooru/commits/master"><img src="https://img.shields.io/github/last-commit/okamiarata/e1547-plus-derpibooru"></a>
      <a href="blob/master/LICENSE"><img src="https://img.shields.io/github/license/okamiarata/e1547-plus-derpibooru"></a>
      <a href="https://github.com/okamiarata/e1547-plus-derpibooru/releases/latest"><img src="https://img.shields.io/github/downloads/okamiarata/e1547-plus-derpibooru/total"></a>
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
   button to save it. On desktop the sign-in opens in a browser
   window instead of inside the app: sign in there, then tap Save
   in the app (or just close the browser window). The heart and vote buttons then work like on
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

APK, Windows and Linux files can be found over at
the [releases](https://github.com/okamiarata/e1547-plus-derpibooru/releases).

- Android: `e1547-v<version>.apk`
- Windows: `e1547-v<version>-windows-setup.exe` (installer)
- Linux: `e1547-v<version>-linux.deb`, `-linux.rpm`, `-linux.AppImage`, `-linux.tar.gz` and `-linux.flatpak`

A great tool for managing updates for this app is [obtainium](https://github.com/ImranR98/Obtainium) (see [Using Obtainium](#Using-Obtainium) for a more detailed guide).

This fork is not on the Google Play Store or F-Droid — install it from the releases above.

### Certificate Fingerprints

To verify the authenticity of downloaded APK files, you can check the signing certificate fingerprints:

- **SHA1:** `C8:B3:1B:E3:54:D7:A4:F9:6E:74:67:05:27:B5:00:1A:2E:51:38:00`
- **SHA256:** `03:F4:54:55:4B:D4:6B:4B:FC:BF:37:C1:0E:81:F6:81:7F:D4:9A:AC:AD:78:C7:01:26:FB:29:C1:4F:22:D2:7D`

These are the fork's stable signing key, used from release v21.2.1-derpibooru.3 on. Releases .1 and .2 were signed with one-off keys, and the original app's fingerprints (listed in the [upstream README](https://github.com/clynamic/e1547#certificate-fingerprints)) are different.

via a tool like [AppVerifier](https://github.com/soupslurpr/AppVerifier).

## Installation

### Installing on Android

1. Download the [latest APK](https://github.com/okamiarata/e1547-plus-derpibooru/releases/latest)
2. Open it on your Android device with a file manager
3. Click install

If you have the original e1547 or fork release .1/.2 installed, uninstall it first — this build uses a different signing key, so Android will not install it over them (see the note in the fork notes above).

#### Using Obtainium

1. Install and open obtainium from [F-Droid](https://f-droid.org/en/packages/dev.imranr.obtainium.fdroid/) or from their [Github](https://github.com/ImranR98/Obtainium)
2. Click on "Add app" on the bottom app drawer
3. Paste https://github.com/okamiarata/e1547-plus-derpibooru/releases/ into the "App source URL*" field
4. Hit the add button, next to the App source URL field
5. Hit the install button in the following menu

#### Which APK should I download?

The fork publishes a single APK per release (`e1547-v<version>.apk`) that works on any Android phone.

### Installing on iOS

The app is not available in the AppStore, and this fork does not publish IPA files. You can compile the app yourself — see [Compilation](#Compilation) below.

### Installing on Windows

1. Download the [latest Windows installer](https://github.com/okamiarata/e1547-plus-derpibooru/releases/latest) (`e1547-v<version>-windows-setup.exe`)
2. Run it and follow the installer

### Installing on Linux

Pick the format for your system, all from the [latest release](https://github.com/okamiarata/e1547-plus-derpibooru/releases/latest):

- Debian/Ubuntu and derivatives: install the `.deb` (`sudo dpkg -i e1547-v<version>-linux.deb`)
- Fedora/openSUSE and derivatives: install the `.rpm`
- Any distro: make the `.AppImage` executable and run it, or extract the `.tar.gz` and run the `e1547` binary inside
- Flatpak: `flatpak install e1547-v<version>-linux.flatpak` (needs the GNOME 48 runtime; the app ID is `net.e1547.e1547`)

Linux needs system GTK3. The AppImage and the tarball also need libmpv2 installed for video playback. The Flatpak builds mpv from source against the GNOME runtime's ffmpeg, so video works there too.

On desktop, likes and votes work the same way, through a website session in a browser window: sign in from the account's Edit page ("Website session"), and the heart and vote buttons work like on e621. The sign-in opens in a separate browser window on desktop (WebView2 on Windows, WebKitGTK on Linux); the app needs the WebView2 runtime on Windows and libwebkit2gtk-4.1 on Linux for it. If the site's bot check does not complete in that window, the like fails with a message telling you to reconnect the session.

## Compilation

You can compile the app from source:

1. Install [Flutter](https://flutter.dev/docs/get-started/install)
2. Clone this github repository
3. Run `flutter build <file>` where `<file>` is either `apk` or `ipa`

## Status

This fork — FluffyHoof — tracks upstream e1547 21.2.1 and adds the Derpibooru and Tantabus support described above. Issues about the fork go to this repository's [issue tracker](https://github.com/okamiarata/e1547-plus-derpibooru/issues); the original project's status is described in the [upstream README](https://github.com/clynamic/e1547#status).

<a href="https://github.com/okamiarata/e1547-plus-derpibooru/commits/master"><img src="https://img.shields.io/github/last-commit/okamiarata/e1547-plus-derpibooru"></a>

## Community

Places to talk about this thing.

Github issues (for this fork):

[![GitHub issues](https://img.shields.io/github/issues/okamiarata/e1547-plus-derpibooru)](https://github.com/okamiarata/e1547-plus-derpibooru/issues)

The original app's community (Discord, forum thread) lives on the [upstream repository](https://github.com/clynamic/e1547#community).

## Credit

[<img src="https://github.com/clragon.png" width="100px;"/>](https://github.com/clragon)

I am [clragon](https://github.com/clragon)! I wrote (most of) the code for this app.

This is a passion project. If you enjoy using it, I am glad you do!

#### Additional thanks to

- [<img src="https://github.com/purrfecto114-lgtm.png?size=40" width="20"/>](https://github.com/purrfecto114-lgtm) [aza0](https://github.com/purrfecto114-lgtm) for extensive bug hunting.
- [<img src="https://github.com/miyoyo.png?size=40" width="20"/>](https://github.com/miyoyo) [Miyoyo](https://github.com/miyoyo) for performance optimisations.
- [<img src="https://github.com/perlatus.png?size=40" width="20"/>](https://github.com/perlatus) [Perlatus](https://github.com/perlatus) for writing the original code base.
