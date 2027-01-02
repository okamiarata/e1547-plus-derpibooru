import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui' show ImageFilter;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/data/file_listing.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// §319: extracts the embedded album art of the audio file
/// at [filePath] into the app's cover cache and returns its
/// path, or null when the file carries none. Shared by
/// import and the Playlist backfill; the saved coverPath
/// then shows in Playlist, Currently Playing and Downloads
/// Music/Video like a manual cover. Never throws.
const MethodChannel _mediaCoverChannel = MethodChannel(
  'fluffyhoof/media_cover',
);

Future<String?> saveEmbeddedAudioCover(String filePath) =>
    saveEmbeddedMediaCover(filePath, video: false);

/// §365: embedded cover for audio AND video files, plus a
/// useful first frame for video with no embedded picture
/// (Android MediaMetadataRetriever fallback for containers
/// the pure-Dart parser does not know). Persisted like a
/// manual cover; automatic paths never overwrite one.
Future<String?> saveEmbeddedMediaCover(
  String filePath, {
  required bool video,
}) async {
  try {
    Uint8List? bytes = await extractEmbeddedAudioCover(filePath);
    if ((bytes == null || bytes.isEmpty) && Platform.isAndroid) {
      try {
        bytes = await _mediaCoverChannel.invokeMethod<Uint8List>('extract', {
          'path': filePath,
          'video': video,
        });
      } on Object {
        bytes = null;
      }
    }
    if (bytes == null || bytes.isEmpty) return null;
    final Directory dir = Directory(
      p.join(
        (await getApplicationSupportDirectory()).path,
        'studio_playlist_covers',
      ),
    );
    if (!dir.existsSync()) await dir.create(recursive: true);
    final File source = File(filePath);
    final int stamp = source.existsSync()
        ? source.lengthSync() ^ source.lastModifiedSync().millisecondsSinceEpoch
        : bytes.length;
    final String name =
        'embedded_${p.basenameWithoutExtension(filePath)}_$stamp'
        '.${embeddedCoverExtension(bytes)}';
    final File cover = File(p.join(dir.path, name));
    if (!cover.existsSync()) await cover.writeAsBytes(bytes);
    return cover.path;
  } on Object {
    return null;
  }
}

/// Playlist (§189): general section in every mode. Folders
/// are playlists; songs/videos arrive from Gallery posts
/// (the post "+" menu), local audio/video files, or links.
/// §247 (Okami 2026-12-13): what Playlist is playing right
/// now, so a playback bar can sit at the bottom of the app
/// and control it while navigating (drawer included).
/// §470: playback mode of the bar: normal order, repeat
/// the queue, repeat one, or shuffle the next pick.
enum PlaylistPlaybackMode { off, repeatAll, repeatOne, shuffle }

class PlaylistPlayback extends ChangeNotifier {
  PlaylistPlayback() {
    _sessions.add(this);
    EmbedPlayerControls.addListener(_embedControlsChanged);
  }
  PlaylistPlayback._() {
    _sessions.add(this);
    EmbedPlayerControls.addListener(_embedControlsChanged);
  }
  static final PlaylistPlayback instance = PlaylistPlayback._();

  /// §946 (Okami 2026-12-24 04:03 CST, PC: Picarto
  /// live + flechita, «la barra de reproducción se
  /// trabo de nuevo, no me deja cerrarla» over an
  /// Anikoto detail): every panel/tab owns its own
  /// session (§653), and a live stream key can rotate
  /// (fresh token) when the player reloads — so the
  /// §934 dismissal, one exact key in one session,
  /// missed both the sibling session still holding
  /// the same live and the same detail re-adopting
  /// under the rotated key. Dismissal is now shared
  /// across sessions and keyed by item identity
  /// (page URL and stream key, host+path), and the X
  /// clears sibling sessions holding the same item.
  static final Set<PlaylistPlayback> _sessions = {};
  static final Set<String> _dismissedIdentities = {};

  static String _identityOf(String raw) {
    final Uri? uri = Uri.tryParse(raw.trim());
    if (uri == null || uri.host.isEmpty) return raw.trim().toLowerCase();
    String path = uri.path.toLowerCase();
    if (path.length > 1 && path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    return '${uri.host.toLowerCase()}$path';
  }

  static bool isDismissedIdentity(String raw) =>
      raw.isNotEmpty && _dismissedIdentities.contains(_identityOf(raw));

  @override
  void dispose() {
    _sessions.remove(this);
    EmbedPlayerControls.removeListener(_embedControlsChanged);
    super.dispose();
  }

  /// §698: a mounted embed surface registering (detail
  /// WebView ready) enables the bar's play/mute buttons.
  void _embedControlsChanged() {
    if (isEmbed) notifyListeners();
  }

  /// §653: the playback session of the panel/tab/window
  /// [context] lives in — its own bar, queue and origin
  /// like, never a shared global across split panels or
  /// workspace tabs. Falls back to the primary [instance]
  /// outside any panel scope (phone, tests).
  static PlaylistPlayback of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<PlaylistPlaybackScope>()
          ?.playback ??
      instance;

  static PlaylistPlayback? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<PlaylistPlaybackScope>()
      ?.playback;

  PlaylistItem? item;
  String? playerKey;

  /// §698: the playing item is an embed/page player
  /// (Twitch/Kick live, YouTube/Vimeo/Picarto embed,
  /// episode page). It sounds in the detail/fullscreen
  /// WebView, never in mpv (§683/§685), but the session
  /// still owns the bar below it — title, like/bookmark
  /// of the origin item, play/pause/mute through the
  /// registered embed control, close. Okami 2026-12-18:
  /// Twitch detail reproduced with no bar at all.
  bool get isEmbed => playerKey != null && isEmbedPlayerUrl(playerKey!);

  /// §711 (Okami 2026-12-19 00:07 CST): closing the bar
  /// on an embed (to watch it fullscreen in its own
  /// surface) dismisses the bar for that embed. The
  /// detail/fullscreen adoption must not resurrect it
  /// on the next dependency change — that left the
  /// bar's reserved height as a black box under the
  /// video with no bar in it. An explicit play (card,
  /// queue) or leaving the detail forgets the dismissal.
  /// §934 (Okami 2026-12-23 10:45 CST, live integrado
  /// en PC: «no deja cerrar la barra de reproducción»):
  /// the same dismissal now covers native integrated
  /// playback too — the X cleared the session and the
  /// detail/fullscreen frame re-registered the very
  /// same player on its next rebuild, resurrecting the
  /// bar (and its 160dp) over the fullscreen stage.
  /// The field keeps its §711 name; it holds the
  /// dismissed player key, embed or native.
  String? dismissedEmbedKey;
  bool embedPaused = false;
  bool embedMuted = false;

  EmbedPlayerControl? get _embedControl => isEmbed
      ? EmbedPlayerControls.controlFor(scope: this, url: playerKey!)
      : null;

  /// False on desktop (no WebView embed) and in the
  /// frame before the detail surface mounts: the bar
  /// disables play/mute instead of faking control.
  bool get hasEmbedControl => _embedControl != null;

  void setEmbedPaused(bool paused) {
    if (!isEmbed || embedPaused == paused) return;
    embedPaused = paused;
    notifyListeners();
    unawaited(_embedControl?.call(play: !paused));
  }

  void toggleEmbed() => setEmbedPaused(!embedPaused);

  void toggleEmbedMuted() {
    if (!isEmbed) return;
    embedMuted = !embedMuted;
    notifyListeners();
    // §971 (Okami 2026-12-24 13:48 CST Anikoto PC):
    // drive the integrated native player directly
    // too — the registered embed control can belong
    // to a surface whose WebView JS never reaches
    // the mpv player actually sounding, so the bar
    // mute painted off and kept sounding.
    setIntegratedPlayerMuted(playerKey!, embed: embedMuted);
    unawaited(_embedControl?.call(muted: embedMuted));
  }

  /// §698: leaving the last embed surface (detail pop)
  /// ends the session honestly — the WebView is gone,
  /// so a bar claiming the stream still plays would lie.
  void clearEmbedIf(String key) {
    if (isEmbed && playerKey == key) clear();
  }

  /// §711: the embed's detail left for good; reopening
  /// it adopts the bar again like a fresh open.
  void forgetDismissedEmbed(String key) {
    if (dismissedEmbedKey == key) dismissedEmbedKey = null;
    // §946: leaving the detail forgets the shared
    // identity too (page URL or stream key alike).
    _dismissedIdentities.remove(_identityOf(key));
  }

  /// §368: honest playback failure (radio offline/bad
  /// stream, dead direct link), shown in the bar and
  /// Currently Playing instead of pretending it plays.
  String? error;
  StreamSubscription<String>? _errorSubscription;

  /// §436: live ICY song info (`Artist - Song`) of the
  /// radio stream playing now, shown in the bar, Currently
  /// Playing and the open detail instead of the bare
  /// station host. Null when the station sends none.
  String? nowPlaying;
  StreamSubscription<String?>? _titleSubscription;

  /// §693: LISTEN.moe now-playing from its public
  /// gateway WebSocket (title/artists/album cover),
  /// richer than the MP3 fallback's ICY title. The ICY
  /// path stays as backstop until the first gateway
  /// song lands; after that the gateway wins so the
  /// bar/detail/cover never flap between the two.
  StreamSubscription<ListenMoeNowPlaying>? _listenSubscription;
  bool _listenSongReceived = false;

  /// §1432: rich now-playing for every other radio
  /// shape (AzuraCast/laut.fm/Icecast/Shoutcast public
  /// metadata, song art included). Same rule as §693:
  /// ICY is the backstop until the first rich song
  /// lands, then the rich leg wins so bar/detail/cover
  /// never flap. A station with no rich leg keeps ICY
  /// plus the source icon as its cover.
  StreamSubscription<RadioNowPlayingInfo>? _radioInfoSubscription;
  bool _radioSongReceived = false;

  /// §1440: true while [item.thumbnailUrl] holds a live
  /// song cover / source icon this session applied, so a
  /// later song with no art reverts to the source icon
  /// instead of keeping the previous song's cover. A
  /// saved station thumbnail is never marked live.
  bool _liveCoverApplied = false;

  /// Session-only song cover: paints the bar
  /// background, fullscreen and synthetic detail;
  /// never persisted over a saved station cover
  /// (coverPath still wins on those surfaces).
  void _applySongCover(String coverUrl) {
    if (coverUrl.isEmpty || item == null) return;
    _liveCoverApplied = true;
    if (item!.thumbnailUrl == coverUrl) return;
    item = item!.copyWith(thumbnailUrl: coverUrl);
    if (queueIndex >= 0 && queueIndex < queue.length) {
      queue = [...queue]..[queueIndex] = item!;
    }
  }

  void _watchListenMoe(String playerKey) {
    unawaited(_listenSubscription?.cancel());
    _listenSubscription = null;
    _listenSongReceived = false;
    if (listenMoeChannelForUrl(playerKey) == null) return;
    _listenSubscription = listenMoeNowPlayingStream(playerKey).listen((song) {
      if (item == null || this.playerKey != playerKey) return;
      _listenSongReceived = true;
      nowPlaying = song.display;
      if (song.coverUrl.isNotEmpty) {
        _applySongCover(song.coverUrl);
      } else if (_liveCoverApplied) {
        _applySongCover(radioSourceIconUrl(playerKey));
      }
      notifyListeners();
    });
  }

  void _watchRadioInfo(PlaylistItem playing, String playerKey) {
    unawaited(_radioInfoSubscription?.cancel());
    _radioInfoSubscription = null;
    _radioSongReceived = false;
    _liveCoverApplied = false;
    if (!playing.isRadio) return;
    // §1432: no song art yet — the source icon is the
    // cover, never the generic radio glyph. A saved
    // thumbnail/manual cover is left alone.
    if (playing.thumbnailUrl.isEmpty && playing.coverPath.isEmpty) {
      _applySongCover(radioSourceIconUrl(playerKey));
    }
    if (listenMoeChannelForUrl(playerKey) != null) return;
    _radioInfoSubscription = radioNowPlayingStream(playerKey).listen((info) {
      if (item == null || this.playerKey != playerKey) return;
      _radioSongReceived = true;
      nowPlaying = info.display;
      // §1440: a song with no art falls back to the
      // source icon, never the previous song's cover
      // (only when this session applied that cover; a
      // saved station thumbnail stays).
      if (info.coverUrl.isNotEmpty) {
        _applySongCover(info.coverUrl);
      } else if (_liveCoverApplied) {
        _applySongCover(radioSourceIconUrl(playerKey));
      }
      notifyListeners();
    });
  }

  /// §249: Play All / Shuffle queue.
  /// §624: the queue is the visible context the item was
  /// opened from — source section (New/Follows/
  /// Subscriptions/Favourites), search, folder, filter
  /// and visible order — not a lone track. [queueLoader]
  /// fetches the next page of that same context when
  /// stepping past the loaded end, where the source
  /// allows paging.
  List<PlaylistItem> queue = const [];
  int queueIndex = -1;
  Future<List<PlaylistItem>> Function()? queueLoader;
  bool queueLoading = false;

  /// §635: resolve a queue entry whose list partial had
  /// no playable file yet (SoFurry Music list rows carry
  /// only the JPG cover; the MP3 arrives with the detail
  /// fetch). Without this the queue collapsed to the one
  /// playing song and next/back silently did nothing.
  Future<PlaylistItem?> Function(PlaylistItem item)? queueResolver;
  bool queueStepping = false;

  void setQueueStepping(bool value) {
    queueStepping = value;
    notifyListeners();
  }

  /// §624: like from the bar syncs with the exact source
  /// account for Gallery queue items (SoFurry Music…);
  /// null keeps the local Playlist favourite behavior.
  Future<void> Function(PlaylistItem item, bool liked)? onToggleLike;

  /// §800: no local like — a Streaming item whose source
  /// has no account-synced like hides the bar heart
  /// (bookmarks are the local save). Personal/Gallery
  /// items keep their favourite heart.
  bool hideLike = false;

  bool get hasNext =>
      queueIndex >= 0 && (queueIndex + 1 < queue.length || queueLoader != null);
  bool get hasPrevious => queueIndex > 0;
  bool get hasQueue => queue.length > 1 || queueLoader != null;

  /// §624: append the next page of the queue context,
  /// deduped by source post / playable URL. Returns how
  /// many items were added.
  Future<int> loadMoreQueue() async {
    final Future<List<PlaylistItem>> Function()? loader = queueLoader;
    if (loader == null || queueLoading) return 0;
    queueLoading = true;
    notifyListeners();
    try {
      final List<PlaylistItem> more = await loader();
      final Set<String> seen = {
        for (final PlaylistItem item in queue)
          '${item.sourceHost}|${item.sourcePostId}|${item.playableUrl}',
      };
      final List<PlaylistItem> fresh = [
        for (final PlaylistItem item in more)
          if (seen.add(
            '${item.sourceHost}|${item.sourcePostId}|${item.playableUrl}',
          ))
            item,
      ];
      if (fresh.isNotEmpty) queue = [...queue, ...fresh];
      return fresh.length;
    } on Object {
      return 0;
    } finally {
      queueLoading = false;
      notifyListeners();
    }
  }

  /// §470: current repeat mode (bar button cycles it).
  PlaylistPlaybackMode mode = PlaylistPlaybackMode.off;

  /// §1459 (Okami 2027-01-02 10:14 CST): «tambien debe
  /// haber boton de random» — shuffle is its own bar
  /// button, independent of repeat (the old §470 cycle
  /// hid it as the repeat button's fourth tap, so the
  /// bar read as having no random at all). Repeat-one
  /// still wins on completion (§1458: next unless loop).
  bool shuffle = false;

  bool get shuffleOn => shuffle || mode == PlaylistPlaybackMode.shuffle;

  void toggleShuffle() {
    shuffle = !shuffleOn;
    if (mode == PlaylistPlaybackMode.shuffle) {
      mode = PlaylistPlaybackMode.off;
    }
    notifyListeners();
  }

  void cycleMode() {
    // §1459: repeat cycles normal → queue → one only;
    // shuffle lives on its own button now.
    mode = switch (mode) {
      PlaylistPlaybackMode.off => PlaylistPlaybackMode.repeatAll,
      PlaylistPlaybackMode.repeatAll => PlaylistPlaybackMode.repeatOne,
      PlaylistPlaybackMode.repeatOne => PlaylistPlaybackMode.off,
      PlaylistPlaybackMode.shuffle => PlaylistPlaybackMode.off,
    };
    notifyListeners();
  }

  /// §470: queue index to play when the current track ends,
  /// or null to stop. Repeat-one is handled by restarting
  /// the player, so it returns null here.
  int? completionIndex({Random? random}) {
    if (queue.length < 2 || queueIndex < 0) {
      return mode == PlaylistPlaybackMode.repeatAll && queue.isNotEmpty
          ? 0
          : null;
    }
    if (shuffleOn && mode != PlaylistPlaybackMode.repeatOne) {
      final Random rng = random ?? Random();
      int next = rng.nextInt(queue.length - 1);
      if (next >= queueIndex) next++;
      return next;
    }
    switch (mode) {
      case PlaylistPlaybackMode.off:
        return queueIndex + 1 < queue.length ? queueIndex + 1 : null;
      case PlaylistPlaybackMode.repeatAll:
        return (queueIndex + 1) % queue.length;
      case PlaylistPlaybackMode.repeatOne:
        return null;
      case PlaylistPlaybackMode.shuffle:
        final Random rng = random ?? Random();
        int next = rng.nextInt(queue.length - 1);
        if (next >= queueIndex) next++;
        return next;
    }
  }

  /// §1458: the bar's completed StreamBuilder rebuilds
  /// while `completed` stays true; without a claim each
  /// rebuild queued another advance and tracks were
  /// skipped. One claim per playing item + queue slot;
  /// [start] of the next track re-arms it.
  String? _completionClaimedFor;

  bool claimCompletion() {
    final PlaylistItem? current = item;
    if (current == null) return false;
    // Live/radio never auto-advances (§438/§654): a
    // station ending is a drop, not a finished song.
    if (current.isRadio || current.tags.contains('live')) return false;
    final String key = '$queueIndex|${current.playableUrl}';
    if (_completionClaimedFor == key) return false;
    _completionClaimedFor = key;
    return true;
  }

  /// §470: like toggle from the bar updates the playing
  /// item (and its queue entry) in place.
  void setItemLiked(bool liked) {
    final PlaylistItem? current = item;
    if (current == null) return;
    setItemLikedFor(current, liked);
  }

  /// §653: the bar like belongs only to the post that is
  /// playing. A like that resolves after Okami already
  /// switched to another video/song must never paint (or
  /// revert) the new item's heart: identity is origin
  /// host + origin post + playlist id, checked again at
  /// apply time. Returns false when [target] is no longer
  /// the playing item.
  bool setItemLikedFor(PlaylistItem target, bool liked) {
    final PlaylistItem? current = item;
    if (current == null ||
        current.sourceHost != target.sourceHost ||
        current.sourcePostId != target.sourcePostId ||
        current.id != target.id ||
        // §698: streaming embeds share host with no post
        // id (every Twitch channel is twitch.tv/null/null);
        // the playable URL is the origin identity there.
        current.playableUrl != target.playableUrl) {
      return false;
    }
    item = current.copyWith(liked: liked);
    if (queueIndex >= 0 && queueIndex < queue.length) {
      queue = [...queue]..[queueIndex] = item!;
    }
    notifyListeners();
    return true;
  }

  /// §506: the bar leases its player so leaving the
  /// song/video detail keeps it sounding in the
  /// background: the detail releases its own lease on
  /// dispose, and without this one the player was
  /// paused (and could be evicted/recycled) the moment
  /// Okami navigated away.
  VideoPlayer? _leasedPlayer;

  void _leasePlayer(VideoPlayer? player) {
    if (identical(_leasedPlayer, player)) return;
    if (_leasedPlayer case final VideoPlayer previous) {
      VideoService.releasePlayer(previous);
    }
    _leasedPlayer = player;
    if (player != null) VideoService.acquirePlayer(player);
  }

  /// §506: lease the player the bar is about to control
  /// (resolved after [start], e.g. Playlist queue play).
  void adoptPlayer(VideoPlayer player) => _leasePlayer(player);

  void start(
    PlaylistItem item,
    String playerKey, {
    List<PlaylistItem> queue = const [],
    int queueIndex = -1,
    VideoPlayer? player,
    Future<List<PlaylistItem>> Function()? queueLoader,
    Future<void> Function(PlaylistItem item, bool liked)? onToggleLike,
    Future<PlaylistItem?> Function(PlaylistItem item)? queueResolver,
    bool hideLike = false,
  }) {
    this.hideLike = hideLike;
    // §963 (Okami 2026-12-24 12:03 CST: «la barra de
    // reproducción esta bugeada», anipm.pk bar with
    // no title/time/line under an Anikoto detail):
    // playbackExpanded outlived its item, so the
    // collapsed bar rendered the expanded layout
    // (no title row, no X) for the next source.
    // A different item starts collapsed; adopting
    // the same item keeps the expanded page.
    if (this.item == null || this.item!.url != item.url) {
      playbackExpanded.value = false;
    }
    // §946 (Okami 2026-12-24 04:07 CST): «al usar la
    // flechita, estando en anikoto si me abre la zona
    // de anikoto pero sigue dando información abajo de
    // picarto» — two sessions held two items, so the
    // expanded page named Anikoto while the bar below
    // still named the Picarto live. One playback
    // identity app-wide: starting an item stops and
    // clears every sibling session holding a different
    // one, so bar and expanded always name the same
    // post and the X closes the only session there is.
    for (final PlaylistPlayback other in _sessions.toList()) {
      if (identical(other, this) || other.item == null) continue;
      if (other.playerKey == playerKey) continue;
      // Same item under a rotated stream key is the
      // same identity, not a different source.
      if (item.url.isNotEmpty && other.item!.url == item.url) continue;
      other.clear();
    }
    // §698: replacing an embed with anything else pauses
    // its WebView first — no double audio under the new
    // item. Re-starting the same embed keeps it sounding.
    if (isEmbed && this.playerKey != playerKey) {
      unawaited(_embedControl?.call(play: false));
    }
    // §902: replacing a native session pauses the
    // player it leaves — releasing its lease alone
    // left the old item sounding under the new one
    // (ghost audio with nothing open, Okami desktop
    // 2026-12-21 23:58 CST). Same key keeps playing.
    if (!isEmbed && this.playerKey != null && this.playerKey != playerKey) {
      final VideoPlayer? previous = _leasedPlayer;
      if (previous != null) unawaited(previous.pause());
    }
    // §711: an explicit start is a fresh play, never
    // blocked by an earlier bar dismissal. Adoption
    // paths check [dismissedEmbedKey] before starting.
    dismissedEmbedKey = null;
    // §946: explicit play forgets the shared dismissal
    // for this item, whatever key it now carries.
    _dismissedIdentities.remove(_identityOf(playerKey));
    if (item.url.isNotEmpty) {
      _dismissedIdentities.remove(_identityOf(item.url));
    }
    this.item = item;
    this.playerKey = playerKey;
    this.queue = queue;
    this.queueIndex = queueIndex;
    this.queueLoader = queueLoader;
    this.onToggleLike = onToggleLike;
    this.queueResolver = queueResolver;
    queueLoading = false;
    queueStepping = false;
    _completionClaimedFor = null;
    error = null;
    nowPlaying = null;
    embedPaused = false;
    embedMuted = false;
    _watchListenMoe(playerKey);
    _watchRadioInfo(item, playerKey);
    // §698: an embed never leases (or creates) a native
    // player; the WebView surface is its player.
    _leasePlayer(
      isEmbed ? null : player ?? VideoService.playerForKey(playerKey),
    );
    notifyListeners();
  }

  void clear({
    bool userStopped = false,
    bool pauseEmbed = true,
    bool fromSibling = false,
  }) {
    // §698: Stop on an embed pauses its WebView; the
    // detail underneath stays readable, silent.
    // §711: the bar's X on an embed only dismisses the
    // bar (pauseEmbed false) so the episode keeps
    // playing fullscreen in its own surface, and the
    // dismissal stops adoption resurrecting the bar.
    if (isEmbed && pauseEmbed) {
      unawaited(_embedControl?.call(play: false));
    }
    // §934: dismissal is not embed-only anymore (see
    // dismissedEmbedKey) — a user stop on native
    // integrated playback must also stick until an
    // explicit play or leaving the detail.
    if (userStopped) {
      dismissedEmbedKey = playerKey;
      // §946: shared identity dismissal + sibling
      // sessions holding the same item close too, so
      // no panel/tab bar survives the X.
      final String? key = playerKey;
      final String url = item?.url ?? '';
      if (key != null) _dismissedIdentities.add(_identityOf(key));
      if (url.isNotEmpty) _dismissedIdentities.add(_identityOf(url));
      if (!fromSibling) {
        for (final PlaylistPlayback other in _sessions.toList()) {
          if (identical(other, this) || other.item == null) continue;
          final bool same =
              (key != null && other.playerKey == key) ||
              (url.isNotEmpty && other.item!.url == url);
          if (same) {
            other.clear(userStopped: true, fromSibling: true);
          }
        }
      }
    }
    // §902: clearing a native session stops its
    // player here, in the shared session — not only
    // in the bar X handler. Error-bar Stop, shell
    // dispose and media stop all land in clear();
    // releasing the lease alone left audio sounding
    // with no bar and nothing open.
    if (!isEmbed) {
      final VideoPlayer? held = _leasedPlayer;
      if (held != null) unawaited(held.pause());
    }
    embedPaused = false;
    embedMuted = false;
    // §963: no item, no expanded bar layout.
    playbackExpanded.value = false;
    _leasePlayer(null);
    item = null;
    playerKey = null;
    queue = const [];
    queueIndex = -1;
    queueLoader = null;
    onToggleLike = null;
    hideLike = false;
    queueResolver = null;
    queueLoading = false;
    queueStepping = false;
    _completionClaimedFor = null;
    error = null;
    nowPlaying = null;
    unawaited(_errorSubscription?.cancel());
    _errorSubscription = null;
    unawaited(_titleSubscription?.cancel());
    _titleSubscription = null;
    unawaited(_listenSubscription?.cancel());
    _listenSubscription = null;
    _listenSongReceived = false;
    unawaited(_radioInfoSubscription?.cancel());
    _radioInfoSubscription = null;
    _radioSongReceived = false;
    notifyListeners();
  }

  /// §386 honest playback failure, shown in the bar.
  void reportError(PlaylistItem playing) {
    if (item?.id != playing.id || playerKey != playing.playableUrl) return;
    // §701: a finite file from Streaming (Nextcloud mp4)
    // is not a stream; its error says so honestly.
    error = playing.isLive
        ? '${playing.isStreaming ? 'Stream' : 'Radio stream'} could not play. Check your '
              'connection and the stream URL.'
        : 'This item could not play.';
    notifyListeners();
  }

  void watchErrors(VideoPlayer player, PlaylistItem playing) {
    unawaited(_errorSubscription?.cancel());
    // §404: stream errors AND load failures/timeouts (a
    // stalled SoFurry file never emits a stream error, it
    // just loads forever) both become the honest bar error.
    _errorSubscription = player.loadErrors.listen((message) {
      reportError(playing);
    });
    if (player.failed) reportError(playing);
    // §436: follow the station's live song info; only the
    // item still playing may update it.
    unawaited(_titleSubscription?.cancel());
    _titleSubscription = player.streamTitle.listen((title) {
      // §654: the stream itself is the identity — opening
      // the synthetic detail must not orphan the ICY
      // subscription (section entry lost the song info
      // while Home kept it).
      if (item == null || playerKey != playing.playableUrl) {
        return;
      }
      // §693/§1432: once a rich metadata leg delivered
      // a song, it wins over the ICY title.
      if (_listenSongReceived || _radioSongReceived) return;
      if (nowPlaying == title) return;
      nowPlaying = title;
      notifyListeners();
    });
  }
}

/// §367: only direct files/URLs can advance through the
/// Playlist queue. Embeds stay openable from their tile,
/// but never enter Play/Shuffle and stall the queue.
/// §368: a radio stream is an http(s) URL; extensions are
/// optional because live streams often have none.
bool playlistRadioStreamUrlValid(String value) {
  final Uri? uri = Uri.tryParse(value.trim());
  return uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.host.isNotEmpty;
}

bool playlistItemDirectlyPlayable(PlaylistItem item) {
  final String key = item.playableUrl;
  final Uri? uri = Uri.tryParse(key);
  final bool web =
      uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.host.isNotEmpty;
  return key.isNotEmpty &&
      // §683: embed/page players (Twitch live, Kick,
      // YouTube, Picarto popout) are HTML for the
      // viewer's embedded WebView, never native-bar
      // media — a Twitch live handed to mpv as a
      // streaming URL did not play (Okami tablet).
      !isEmbedPlayerUrl(key) &&
      (item.sourceKind == PlaylistSourceKind.file ||
          // §368: radio streams often have no extension.
          ((item.isRadio || item.isStreaming) && web) ||
          isDirectAudioUrl(key) ||
          isDirectVideoUrl(key));
}

/// §698: live badge for the embed bar's bottom row (the
/// seek row a live embed cannot honestly show). The
/// Streaming entry carries a `live` tag; channel embeds
/// are live by construction. A YouTube/Vimeo VOD embed
/// is not labelled live.
bool playbackEmbedIsLive(PlaylistItem item, String playerKey) {
  final Uri? uri = Uri.tryParse(playerKey);
  if (uri == null) return item.tags.contains('live');
  final String host = uri.host.toLowerCase();
  // §833: a Twitch clip/VOD embed is never live, even
  // when a stale live tag rode in from its channel.
  if (host == 'clips.twitch.tv') return false;
  if (host == 'player.twitch.tv' &&
      (uri.queryParameters['video'] ?? '').isNotEmpty) {
    return false;
  }
  if (item.tags.contains('live')) return true;
  if (host == 'player.twitch.tv') {
    return (uri.queryParameters['channel'] ?? '').isNotEmpty;
  }
  if (host == 'player.kick.com') return uri.pathSegments.isNotEmpty;
  if (host.contains('picarto.tv')) {
    return uri.path.contains('streampopout');
  }
  return false;
}

/// §367: queue for the Playlist section/folder/filter on
/// screen. [visibleItems] are already search/favorites/
/// sort/NSFW filtered. When [expandFolders] is true (no
/// search/favorites filter), visible folders contribute
/// their recursive items too; a filtered view never pulls
/// unfiltered folder contents back in. [mediaKind] keeps a
/// root Audio/Video queue inside its section, including
/// legacy mixed folders. Duplicates and non-direct items
/// are removed, and the current sort decides Play order.
List<PlaylistItem> playlistVisibleQueue({
  required List<PlaylistItem> visibleItems,
  required List<PlaylistFolder> visibleFolders,
  required List<PlaylistItem> everyItem,
  required List<PlaylistFolder> everyFolder,
  required bool expandFolders,
  required bool hideNsfw,
  required PlaylistSort sort,
  required bool ascending,
  PlaylistMediaKind? mediaKind,
}) {
  final List<PlaylistItem> candidates = [...visibleItems];
  if (expandFolders && visibleFolders.isNotEmpty) {
    final Set<int> folderIds = {
      for (final PlaylistFolder folder in visibleFolders)
        if (folder.id != null) folder.id!,
    };
    for (int i = 0; i < folderIds.length; i++) {
      for (final PlaylistFolder folder in everyFolder) {
        if (folder.id != null &&
            folder.parentId != null &&
            folderIds.contains(folder.parentId)) {
          folderIds.add(folder.id!);
        }
      }
    }
    candidates.addAll(
      everyItem.where((item) => folderIds.contains(item.folderId)),
    );
  }
  final Set<Object> seen = {};
  final List<PlaylistItem> queue = [
    for (final PlaylistItem item in candidates)
      if (!item.isRadio &&
          !item.isStreaming &&
          (mediaKind == null || item.mediaKind == mediaKind) &&
          (!hideNsfw || !item.nsfw) &&
          playlistItemDirectlyPlayable(item) &&
          seen.add(item.id ?? '${item.playableUrl}\n${item.title}'))
        item,
  ];
  return sortPlaylistItems(queue, sort, ascending: ascending);
}

/// §653: one panel/tab/window playback session.
class PlaylistPlaybackScope extends InheritedNotifier<PlaylistPlayback> {
  const PlaylistPlaybackScope({
    super.key,
    required this.playback,
    required super.child,
  }) : super(notifier: playback);

  final PlaylistPlayback playback;

  @override
  bool updateShouldNotify(PlaylistPlaybackScope oldWidget) =>
      playback != oldWidget.playback;
}

/// §968 (Okami 2026-12-24 12:39 CST PC Bilibili
/// flechita: «el reproductor aun sigue estando encima
/// del menu y no solo en el area del contenido»):
/// §947 inset only the bar; the expanded page route
/// still covered the collapsed rail. One shared inset
/// for bar and expanded stage alike.
double playbackContentStartInset(
  BuildContext context, {
  required bool hasInlineMenu,
  required bool collapsed,
}) {
  if (!hasInlineMenu) return 0;
  final MediaQueryData media = MediaQuery.of(context);
  // §968 (Okami 2026-12-24 12:40 CST: «No solo es al
  // expandirse, de forma normal tambien esta encima
  // del menu»): §947 only inset the collapsed rail;
  // the expanded inline drawer (wide window, menu
  // beside content) still had the normal bar under
  // it. Content starts after whichever menu form is
  // beside it; overlay drawer (narrow) insets nothing.
  if (!collapsed) {
    return media.size.width >= 1200
        ? (DrawerTheme.of(context).width ?? RouterDrawerRail.fullWidth)
        : 0;
  }
  final double startInset = Directionality.of(context) == TextDirection.ltr
      ? media.viewPadding.left
      : media.viewPadding.right;
  return RouterDrawerRail.widthForSize(media.size) + startInset;
}

/// §653: a panel/tab/window with its OWN playback bar at
/// its bottom: own [PlaylistPlayback] session (queue,
/// origin account like, expand/minimize), own bar-height
/// reserve so the other panel does not jump, and its own
/// Navigator for expand/title. The primary panel passes
/// the shared primary instance + media session; split
/// panels and extra tabs get a fresh session each.
class PanelPlaybackShell extends StatefulWidget {
  const PanelPlaybackShell({
    super.key,
    required this.child,
    this.playback,
    this.navigatorKey,
    this.mediaSession = false,
    this.hasInlineMenu = false,
  });

  final Widget child;
  final PlaylistPlayback? playback;
  final GlobalKey<NavigatorState>? navigatorKey;
  final bool mediaSession;

  /// §947: this panel carries the one inline menu
  /// (collapsed rail beside the content), so the bar
  /// lives in the content area only, never over the
  /// rail. Split secondary panels have no rail and
  /// keep the full panel width.
  final bool hasInlineMenu;

  @override
  State<PanelPlaybackShell> createState() => _PanelPlaybackShellState();
}

class _PanelPlaybackShellState extends State<PanelPlaybackShell> {
  late final PlaylistPlayback _playback = widget.playback ?? PlaylistPlayback();
  final ValueNotifier<double> _barHeight = ValueNotifier<double>(0);

  @override
  void initState() {
    super.initState();
    _playback.addListener(_syncBarHeight);
  }

  /// §711: the reserved height follows the session, not
  /// the bar widget. Closing the bar while it was hidden
  /// (fullscreen interface, drawer) unmounted the height
  /// reporter before it could reset, so the shell kept
  /// reserving the bar's height as a black box under
  /// the fullscreen video. No session, no reserve.
  void _syncBarHeight() {
    if (_playback.item != null || _barHeight.value == 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _playback.item == null) _barHeight.value = 0;
    });
  }

  @override
  void dispose() {
    _playback.removeListener(_syncBarHeight);
    if (widget.playback == null) {
      _playback.clear();
      _playback.dispose();
    }
    _barHeight.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PlaylistPlaybackScope(
    playback: _playback,
    child: Stack(
      children: [
        // §971 (Okami 2026-12-24 13:48 CST Anikoto
        // PC: «la barra de reproducción aun se
        // encima en el menu, solo la imagen de la
        // barra de reproducción se encaja
        // correctamente dentro del contenido»):
        // §968 inset the bar itself, but the shell
        // reserve padded the whole child — menu
        // included — so the rail still ended where
        // the bar begins. With an inline menu the
        // reserve travels by scope and the menu
        // layout pads only its content; the menu
        // keeps the full height beside the bar.
        if (widget.hasInlineMenu)
          PlaybackBarHeightScope(
            heightNotifier: _barHeight,
            child: widget.child,
          )
        else
          PlaybackShellPadding(heightNotifier: _barHeight, child: widget.child),
        // §947 (Okami 2026-12-24 04:05 CST): «habra
        // manera de hacer que la barra de reproducción
        // sea parte solo de el contenido y que no se
        // encime al menu colapsado?» The shell wraps the
        // menu layout, so the bar spanned the whole
        // panel including under the collapsed rail.
        // Inset it by the rail (plus the side cutout
        // inset, §455) exactly like the content beside
        // it; the rail stays present above its own
        // strip (§933) and unrolling the menu still
        // hides the bar (§386). No rail (not collapsed,
        // split secondary, Android expanded) = the bar
        // keeps the full width as before.
        ValueListenableBuilder<bool>(
          valueListenable: drawerCollapsedSwitch,
          builder: (context, collapsed, _) {
            final double railInset = playbackContentStartInset(
              context,
              hasInlineMenu: widget.hasInlineMenu,
              collapsed: collapsed,
            );
            return PositionedDirectional(
              start: railInset,
              end: 0,
              bottom: 0,
              child: PlaylistPlaybackBar(
                playback: _playback,
                navigatorKey: widget.navigatorKey,
                heightNotifier: _barHeight,
                mediaSession: widget.mediaSession,
                hasInlineMenu: widget.hasInlineMenu,
              ),
            );
          },
        ),
      ],
    ),
  );
}

/// §249: play [item] as part of [queue] (Play All /
/// Shuffle / next / previous). Direct media only; returns
/// false when the item has no direct file to control.
bool playPlaylistQueueItem(
  BuildContext context,
  PlaylistItem item, {
  List<PlaylistItem> queue = const [],
  int queueIndex = -1,
  Future<List<PlaylistItem>> Function()? queueLoader,
  Future<void> Function(PlaylistItem item, bool liked)? onToggleLike,
  Future<PlaylistItem?> Function(PlaylistItem item)? queueResolver,
  bool hideLike = false,
}) {
  final String key = item.playableUrl;
  if (!playlistItemDirectlyPlayable(item)) return false;
  if (item.id != null) {
    try {
      unawaited(
        PlaylistRepository(
          database: context.read<AppStorage>().sqlite,
        ).markPlayed(item.id!),
      );
    } on Object {
      // History never blocks playback.
    }
  }
  final PlaylistPlayback playback = PlaylistPlayback.of(context);
  playback.start(
    item,
    key,
    queue: queue,
    queueIndex: queueIndex,
    queueLoader: queueLoader,
    onToggleLike: onToggleLike,
    queueResolver: queueResolver,
    hideLike: hideLike,
  );
  try {
    final VideoPlayer player = context.read<VideoService>().getVideo(
      key,
      live: item.isLive,
    );
    // §506: background lease (start ran before the
    // player existed, so it could not lease it yet).
    playback.adoptPlayer(player);
    playback.watchErrors(player, item);
    unawaited(
      player.play().catchError((Object _) {
        playback.reportError(item);
      }),
    );
  } on Object {
    // §386: honest error in the bar, never a grey screen.
    playback.reportError(item);
    return false;
  }
  return true;
}

/// §624: one Gallery post as a queue item, with the
/// playable file the detail player itself would pick
/// (closest video variant), title/artist/cover/like from
/// the post — so stepping the queue updates the bar and
/// the media-session notification (§620) per track.
PlaylistItem playlistItemForPost(
  Post post, {
  required String host,
  String? playerKey,
  int? targetPixels,
}) {
  String playable = playerKey ?? post.file ?? '';
  if (playerKey == null &&
      post.variants != null &&
      post.variants!.isNotEmpty &&
      targetPixels != null) {
    int? closestDifference;
    for (final MapEntry(:key, :value) in post.variants!.entries) {
      if (value == null) continue;
      if (!value.endsWith('mp4') &&
          !value.endsWith('webm') &&
          !value.endsWith('m3u8')) {
        continue;
      }
      final List<String> dimensions = key.split('x');
      if (dimensions.length != 2) continue;
      final int? width = int.tryParse(dimensions[0]);
      final int? height = int.tryParse(dimensions[1]);
      if (width == null || height == null) continue;
      final int difference = (targetPixels - width * height).abs();
      if (closestDifference == null || difference < closestDifference) {
        closestDifference = difference;
        playable = value;
      }
    }
  }
  return PlaylistItem(
    title: manualTitleFromDescription(
      post.description,
      host: host,
      postId: post.id,
    ),
    mediaKind: post.type == PostType.video
        ? PlaylistMediaKind.video
        : PlaylistMediaKind.audio,
    sourceKind: PlaylistSourceKind.gallery,
    artist:
        (post.tags['artist'] ?? const <String>[]).firstOrNull ??
        post.uploaderName ??
        '',
    // §963: a synthetic Streaming post (negative id)
    // names its own source host from its page URL —
    // the active account host painted anipm.pk under
    // Anikoto/Haven details (Okami 2026-12-24 12:03
    // and 12:08 CST, Haven integrated playing well).
    sourceHost: post.id < 0
        ? (Uri.tryParse(postPageUrl(post: post, host: host))?.host.isNotEmpty ??
                  false)
              ? Uri.parse(postPageUrl(post: post, host: host)).host
              : host
        : host,
    sourcePostId: post.id,
    url: postPageUrl(post: post, host: host),
    filePath: playable,
    thumbnailUrl: (post.preview ?? post.sample ?? '').startsWith('http')
        ? (post.preview ?? post.sample ?? '')
        : '',
    coverPath: (post.preview ?? post.sample ?? '').startsWith('http')
        ? ''
        : (post.preview ?? post.sample ?? ''),
    nsfw: post.rating != Rating.s,
    liked: post.isFavorited,
  );
}

/// §624: the visible list a detail was opened from
/// (search, folder, pool, Multimedia source section…),
/// in visible order, filtered to the playing kind so
/// Music steps through music and Video through video.
/// [loader] pages the same context; [onToggleLike] syncs
/// the bar like with the exact source account.
class MediaQueueScope extends InheritedWidget {
  const MediaQueueScope({
    super.key,
    required this.posts,
    required this.host,
    this.loader,
    this.onToggleLike,
    this.resolvePost,
    required super.child,
  });

  final List<Post> posts;
  final String host;
  final Future<List<Post>> Function()? loader;
  final Future<void> Function(PlaylistItem item, bool liked)? onToggleLike;

  /// §635: fetch the full detail post (exact account)
  /// for a queue entry whose list partial has no file.
  final Future<Post?> Function(int postId)? resolvePost;

  static MediaQueueScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MediaQueueScope>();

  @override
  bool updateShouldNotify(MediaQueueScope oldWidget) =>
      posts != oldWidget.posts ||
      host != oldWidget.host ||
      loader != oldWidget.loader ||
      resolvePost != oldWidget.resolvePost;
}

/// §1458: queue + index for the tapped item inside the
/// visible list it was opened from (Pony.fm Songs, a
/// Music/Video/Podcast source listing): same media kind,
/// directly playable, never live/radio/embed/folder —
/// those have no honest completion to advance on. The
/// tapped item itself is always the queue slot, even
/// when a sibling filter would drop it.
({List<PlaylistItem> queue, int index}) visiblePlaybackQueue(
  List<PlaylistItem> items,
  PlaylistItem tapped,
) {
  final List<PlaylistItem> queue = [];
  int index = -1;
  for (final PlaylistItem candidate in items) {
    final bool isTapped = candidate.playableUrl == tapped.playableUrl;
    if (!isTapped &&
        (candidate.mediaKind != tapped.mediaKind ||
            candidate.isRadio ||
            candidate.tags.contains('live') ||
            !playlistItemDirectlyPlayable(candidate) ||
            !(isDirectAudioUrl(candidate.playableUrl) ||
                isDirectVideoUrl(candidate.playableUrl)))) {
      continue;
    }
    if (isTapped && index < 0) index = queue.length;
    queue.add(isTapped ? tapped : candidate);
  }
  if (index < 0 || queue.length < 2) {
    return (queue: const [], index: -1);
  }
  return (queue: queue, index: index);
}

/// §624: queue + index for [post] inside [posts], or an
/// empty queue when the post is not a playable member.
({List<PlaylistItem> queue, int index}) mediaQueueForPost(
  List<Post> posts,
  Post post, {
  required String host,
  String? playerKey,
  int? targetPixels,
}) {
  final List<PlaylistItem> queue = [];
  int index = -1;
  for (final Post candidate in posts) {
    if (candidate.type != post.type) continue;
    if (candidate.type != PostType.audio && candidate.type != PostType.video) {
      continue;
    }
    final PlaylistItem item = playlistItemForPost(
      candidate,
      host: host,
      playerKey: candidate.id == post.id ? playerKey : null,
      targetPixels: targetPixels,
    );
    // §635: keep list partials with no playable file yet
    // (SoFurry/FA music rows: cover only) as queue
    // entries; stepping resolves their detail first.
    // Dropping them left a one-song queue.
    if (!playlistItemDirectlyPlayable(item) &&
        !(item.sourcePostId != null && host.isNotEmpty)) {
      continue;
    }
    if (candidate.id == post.id) index = queue.length;
    queue.add(item);
  }
  if (index < 0) return (queue: const [], index: -1);
  return (queue: queue, index: index);
}

/// §505/§506/§624: a Gallery song OR video playing in
/// its detail adopts the shared playback bar with the
/// queue of the context it was opened from (visible
/// list/order via [MediaQueueScope], paging loader and
/// exact-account like), so bar/media-controls next/back
/// step through that source/section. Same player key,
/// so the bar controls the very player already sounding
/// and leases it (§506). A player already in the bar
/// with a queue keeps it untouched.
void registerGalleryMediaPlayback(
  Post post, {
  required String playerKey,
  required String host,
  BuildContext? context,
}) {
  final PlaylistPlayback playback = context == null
      ? PlaylistPlayback.instance
      : PlaylistPlayback.of(context);
  // §711/§934: the user closed the bar on this player
  // (embed or native integrated); the detail/fullscreen
  // re-adopting on every dependency change must not
  // bring it (and its black reserve) back. Explicit
  // plays use start() directly.
  if (playback.dismissedEmbedKey == playerKey) return;
  // §946: rotated stream key / sibling session — the
  // shared identity (page URL in sources, or the key
  // itself) still names the dismissed item.
  if (PlaylistPlayback.isDismissedIdentity(playerKey) ||
      post.sources.any(PlaylistPlayback.isDismissedIdentity)) {
    return;
  }
  if (playback.playerKey == playerKey && playback.item != null) {
    // §654: a radio/streaming item already playing keeps
    // its station identity, ICY subscription and local
    // like — the synthetic detail adopting itself used
    // to overwrite it with a Gallery item, resetting
    // nowPlaying and orphaning the title listener, so
    // entering from the Radio section showed no song
    // info while Multimedia Home (queued) did.
    if (playback.item!.isRadio || playback.item!.isStreaming) return;
    // §698: an embed already in the bar (Streaming card
    // opened its synthetic detail, fullscreen over the
    // detail) keeps its session, pause/mute and origin
    // like — re-registering would reset them.
    if (playback.isEmbed) return;
    // Already adopted (queue play opened the detail, or
    // the detail re-registered): keep queue/context.
    if (playback.queue.isNotEmpty) return;
    if (context == null) return;
  }
  final MediaQueueScope? scope = context == null
      ? null
      : MediaQueueScope.maybeOf(context);
  int? targetPixels;
  if (context != null) {
    try {
      targetPixels = context.read<Settings>().videoResolution.value.pixels;
    } on Object {
      targetPixels = null;
    }
  }
  final ({List<PlaylistItem> queue, int index}) built = scope == null
      ? (queue: const <PlaylistItem>[], index: -1)
      : mediaQueueForPost(
          scope.posts,
          post,
          host: scope.host.isNotEmpty ? scope.host : host,
          playerKey: playerKey,
          targetPixels: targetPixels,
        );
  final PlaylistItem item = built.index >= 0
      ? built.queue[built.index]
      : playlistItemForPost(post, host: host, playerKey: playerKey);
  playback.start(
    item,
    playerKey,
    queue: built.queue,
    queueIndex: built.index,
    queueLoader: scope?.loader == null
        ? null
        : () async {
            final List<Post> more = await scope!.loader!();
            return [
              for (final Post candidate in more)
                if (candidate.type == post.type &&
                    (candidate.type == PostType.audio ||
                        candidate.type == PostType.video))
                  playlistItemForPost(
                    candidate,
                    host: scope.host.isNotEmpty ? scope.host : host,
                    targetPixels: targetPixels,
                  ),
            ];
          },
    onToggleLike: scope?.onToggleLike,
    queueResolver: scope?.resolvePost == null
        ? null
        : (item) async {
            final int? id = item.sourcePostId;
            if (id == null) return null;
            final Post? resolved = await scope!.resolvePost!(id);
            if (resolved == null) return null;
            return playlistItemForPost(
              resolved,
              host: scope.host.isNotEmpty ? scope.host : host,
              targetPixels: targetPixels,
            );
          },
  );
}

/// §405: the full Gallery detail post for a Multimedia
/// item with no resolvable Gallery post (local file, radio,
/// streaming, direct link): same viewer, artist, tags,
/// player, file and source sections as Gallery, built from
/// what Multimedia knows about the item.

/// §1440 (Okami 2027-01-02 01:50 CST, Mew Wave: «Si la
/// radio tiene imagen solo se ve en la barra de
/// reproduccion abajo pero no en la parte de arriba»):
/// the live cover for the radio detail/fullscreen top.
/// The bar paints the session item, whose thumbnail the
/// now-playing leg keeps updating (§1432 song art, else
/// source icon); the synthetic detail post is a snapshot
/// taken when it opened, so its preview kept the blurred
/// source icon while the bar showed the song cover.
/// Detail and fullscreen resolve through here on every
/// session notify instead: saved manual cover first
/// (same as the bar), then the live song cover, then
/// the source icon. Null when [post] is not the radio
/// playing now — other posts keep their own cover.
String? liveRadioCoverUrl(PlaylistPlayback playback, Post post) {
  final PlaylistItem? item = playback.item;
  if (item == null || !item.isRadio) return null;
  final bool mine =
      post.file == item.playableUrl ||
      post.sources.contains(item.url) ||
      post.sources.contains(item.playableUrl);
  if (!mine) return null;
  if (item.coverPath.isNotEmpty) return item.coverPath;
  if (item.thumbnailUrl.isNotEmpty) return item.thumbnailUrl;
  final String icon = radioSourceIconUrl(
    item.url.isNotEmpty ? item.url : item.playableUrl,
  );
  return icon.isEmpty ? null : icon;
}

Post playlistItemPost(PlaylistItem item, {String? nowPlaying}) {
  final String playable = item.playableUrl;
  // §754: items saved before the clean-Artist fix carry
  // the raw DAV route as artist; show the folder inside
  // the user's files instead, never remote.php/…
  final String artist = item.artist.contains('remote.php/')
      ? cleanFileParentDisplay(item.artist)
      : item.artist.trim();
  final String path = Uri.tryParse(playable)?.path ?? playable;
  final int dot = path.lastIndexOf('.');
  String ext = dot > 0 ? path.substring(dot + 1).toLowerCase() : '';
  if (!RegExp(r'^[a-z0-9]{2,5}$').hasMatch(ext)) {
    ext = item.isVideo || item.isStreaming ? 'mp4' : 'mp3';
  }
  final String cover = item.thumbnailUrl.isNotEmpty
      ? item.thumbnailUrl
      : item.coverPath;
  return Post(
    // §624: a Gallery queue item bookmarks/likes the
    // real source post, not a synthetic hash id.
    id: item.sourcePostId ?? -(item.id ?? playable.hashCode.abs() + 1),
    file: playable.isEmpty ? null : playable,
    sample: cover.isEmpty ? null : cover,
    preview: cover.isEmpty ? null : cover,
    width: 400,
    height: 400,
    ext: ext,
    size: 0,
    variants: null,
    tags: {
      if (artist.isNotEmpty) 'artist': [artist],
      'general': [
        ...item.tags,
        if (item.isRadio) 'radio',
        if (item.isPodcast) 'podcast',
        if (item.isStreaming) 'streaming',
        // §701: only a really-live item carries the live
        // tag into its synthetic detail; a finite
        // Streaming file (Nextcloud mp4) must not.
        if (item.isLive && !item.tags.contains('live')) 'live',
        if (item.sourceKind == PlaylistSourceKind.file) 'local_file',
        item.isVideo ? 'video' : 'music',
      ],
    },
    uploaderId: 0,
    uploaderName: artist.isNotEmpty
        ? artist
        : item.sourceHost.isNotEmpty
        ? item.sourceHost
        : null,
    createdAt: item.createdAt ?? DateTime.now(),
    updatedAt: null,
    score: 0,
    vote: null,
    isDeleted: false,
    rating: item.nsfw ? Rating.e : Rating.s,
    favCount: item.liked ? 1 : 0,
    isFavorited: item.liked,
    commentCount: 0,
    description: [
      // §436: opening the playing radio shows its live
      // song first; the detail card keeps it updated.
      if (nowPlaying != null && nowPlaying.isNotEmpty)
        'Now playing: $nowPlaying',
      // §1071: source synopsis/info when the source
      // page names it (HentaiDB series studio/year/
      // episodes + description), else title/artist/host.
      if (item.description.trim().isNotEmpty)
        item.description.trim()
      else ...[
        item.title,
        if (artist.isNotEmpty) artist,
        if (item.sourceHost.isNotEmpty) item.sourceHost,
      ],
    ].join('\n'),
    sources: [
      // §434 Copy URL/Browse/Share use the real item URL
      // (radio station/stream), never a synthetic page.
      if (item.url.isNotEmpty)
        item.url
      else if (playable.startsWith('http'))
        playable,
    ],
    pools: null,
    relationships: const Relationships(
      parentId: null,
      hasChildren: false,
      hasActiveChildren: false,
      children: [],
    ),
  );
}

/// §426: a saved radio station whose URL is still a
/// player *page* (Bronies Radio kept the OnlineRadioBox
/// player link because the resolver missed `StreamURL=`)
/// re-resolves to the real stream at play time and the
/// fix is persisted, so the station heals itself instead
/// of erroring forever. Direct streams pass through.
Future<PlaylistItem> resolveSavedRadioItem(
  BuildContext context,
  PlaylistItem item,
) async {
  if (!item.isRadio || item.url.isEmpty) return item;
  if (radioUrlLooksLikeDirectStream(item.url) ||
      radioUrlLooksLikePlaylist(item.url)) {
    return item;
  }
  final String? resolved = await resolveRadioStreamUrl(item.url);
  if (resolved == null || resolved == item.url) return item;
  final String host = Uri.tryParse(resolved)?.host ?? '';
  final PlaylistItem fixed = item.copyWith(
    url: resolved,
    sourceHost: host,
    artist: item.artist == item.sourceHost ? host : item.artist,
  );
  if (item.id != null && context.mounted) {
    try {
      await PlaylistRepository(
        database: context.read<AppStorage>().sqlite,
      ).updateItem(fixed);
    } on Object {
      // Playback uses the resolved URL either way.
    }
  }
  return fixed;
}

/// §406: the Creator Music/Video route, shared: resolve
/// the item's post link and open the full Gallery detail
/// (that route never grey-screens, unlike the separate
/// player page). Returns false when the link no longer
/// resolves, so callers fall back to the synthetic detail
/// — never the browser.
Future<bool> openPlaylistItemInGallery(
  BuildContext context,
  PlaylistItem item,
) async {
  if (item.url.isEmpty) return false;
  try {
    final String? cookie = isFurAffinityHost(Uri.tryParse(item.url)?.host ?? '')
        ? await furAffinitySessionCookie(context)
        : null;
    final PublicationLinkResolution result = await resolvePublicationLink(
      item.url,
      furAffinityCookie: cookie,
    );
    if (!context.mounted) return true;
    if (result is PublicationLinkResolved) {
      // §627: detail actions on the item's exact source
      // account, never the ambient/active one.
      final String host = item.sourceHost.isNotEmpty
          ? item.sourceHost
          : (Uri.tryParse(item.url)?.host ?? result.host);
      final Client? exact = host.isEmpty
          ? null
          : await exactSourceClient(context, host);
      if (!context.mounted) return true;
      await pushResolvedPostDetail(context, result.post, clientOverride: exact);
      return true;
    }
  } on Object {
    return false;
  }
  return false;
}

/// §405: opening a song/video in Multimedia reuses the
/// full Gallery viewer (artist, tags, player, everything)
/// for every kind: a Gallery item resolves its real post
/// internally, and local/radio/streaming/link items open
/// the same detail from [playlistItemPost]. Playback starts
/// under the shared bar either way, so queue controls keep
/// working while the detail is open.
Future<void> openPlaylistItem(
  BuildContext context,
  PlaylistItem item, {
  void Function()? markPlayed,
  List<PlaylistItem> queue = const [],
  int queueIndex = -1,

  /// §435: tapping the playback-bar title opens the
  /// detail of what is already playing without restarting
  /// it (no seek back to zero, queue untouched).
  bool startPlayback = true,

  /// §698: origin like sync for the bar heart (Streaming
  /// card like / Hentai Haven origin like), travelling
  /// with the session like the Gallery queue callback.
  Future<void> Function(PlaylistItem item, bool liked)? onToggleLike,

  /// §800: hide the bar heart (no local like).
  bool hideLike = false,

  /// §698: artist/channel profile of the origin source,
  /// travelling to the synthetic detail's artist row/tag.
  VoidCallback? onOpenArtist,
}) async {
  item = await resolveSavedRadioItem(context, item);
  if (!context.mounted) return;
  // §879 (Okami 2026-12-21 18:01 CST: «El boton de
  // like no esta dentro del video, solo en las
  // listas»): one origin-like state shared by list
  // card, playback bar and the detail heart inside
  // the video, for every Streaming source whose
  // like syncs (Bilibili/YouTube/TikTok/Hentai
  // Haven). No callback / hideLike = no heart
  // inside either (§800).
  final bool originLike = onToggleLike != null && !hideLike;
  final ValueNotifier<bool>? originLiked = originLike
      ? ValueNotifier<bool>(item.liked)
      : null;
  if (originLike) {
    final Future<void> Function(PlaylistItem, bool) originToggle = onToggleLike;
    onToggleLike = (target, liked) async {
      await originToggle(target, liked);
      if (target.playableUrl == item.playableUrl) {
        originLiked?.value = liked;
      }
    };
  }
  if (!playlistItemDirectlyPlayable(item)) markPlayed?.call();
  if (startPlayback && playlistItemDirectlyPlayable(item)) {
    playPlaylistQueueItem(
      context,
      item,
      queue: queue,
      queueIndex: queueIndex,
      onToggleLike: onToggleLike,
      hideLike: hideLike,
    );
  } else if (startPlayback && isEmbedPlayerUrl(item.playableUrl)) {
    // §698: an embed live/episode starts the bar session
    // (title, origin like/bookmark, play/pause/mute via
    // the WebView control) even though it never enters
    // the native player. The detail pushed below mounts
    // the EmbeddedPagePlayer that registers its control.
    final PlaylistPlayback session = PlaylistPlayback.of(context);
    if (session.playerKey != item.playableUrl ||
        session.item?.playableUrl != item.playableUrl) {
      session.start(
        item,
        item.playableUrl,
        queue: queue,
        queueIndex: queueIndex,
        onToggleLike: onToggleLike,
        hideLike: hideLike,
      );
    }
  }
  if (item.sourceKind == PlaylistSourceKind.gallery && item.url.isNotEmpty) {
    if (await openPlaylistItemInGallery(context, item)) return;
  }
  if (!context.mounted) return;
  final PlaylistPlayback session = PlaylistPlayback.of(context);
  if (originLiked != null &&
      session.item?.playableUrl == item.playableUrl &&
      session.item != null) {
    originLiked.value = session.item!.liked;
  }
  await pushResolvedPostDetail(
    context,
    playlistItemPost(
      item,
      nowPlaying:
          session.item?.id == item.id && session.playerKey == item.playableUrl
          ? session.nowPlaying
          : null,
    ),
    syntheticMultimedia: true,
    // §1123: origin is the item's own source host,
    // never the ambient Manga/Gallery client.
    originHost: item.sourceHost.isEmpty ? null : item.sourceHost,
    onOpenArtist: onOpenArtist,
    onToggleOriginLike: originLike
        ? (liked) async {
            await onToggleLike!(item, liked);
            session.setItemLikedFor(item, liked);
          }
        : null,
    originLiked: originLiked,
  );
}

/// §471/§620: system playback notification (Android
/// media session + foreground service). Dart sends the
/// playing item and the player's real position, duration,
/// speed and queue capabilities; Android extrapolates the
/// timestamp between updates, and controls (including
/// seek) come back as actions driving the same shared
/// player/queue as the bar. Every surface that registers
/// with [PlaylistPlayback] — Music, Video, Radio,
/// Podcasts, Streaming, Downloads and Creator/Gallery
/// detail — therefore reports the same honest state.
const MethodChannel _mediaNotificationChannel = MethodChannel(
  'fluffyhoof/media_notification',
);

/// §620: downloaders leave a video-site id in brackets at
/// the end of the file title (`Lethargy [8GVLGEJmCaQ]`).
/// The phone's media controls show the clean song title;
/// a bracketed phrase that is not an 11-character id is
/// part of the real title and stays.
String cleanMediaSessionTitle(String title) {
  final String clean = title
      .replaceAll(RegExp(r'\[/?[a-zA-Z][^\]]*\]'), '')
      .trim()
      .replaceFirst(RegExp(r'\s*\[[A-Za-z0-9_-]{11}\]\s*$'), '')
      .trim();
  return clean.isEmpty ? title.trim() : clean;
}

/// §620: the exact payload handed to Android's
/// MediaSession. Live radio/streaming is honest: no
/// duration, no seek, position unknown — never the short
/// buffered fragment mpv reports as a fake track length.
/// Finite media carries real position/duration/speed so
/// the phone shows timestamps instead of `--:--`.
Map<String, Object?> mediaSessionPayload({
  required PlaylistItem item,
  required bool playing,
  required bool buffering,
  required Duration position,
  required Duration duration,
  required double rate,
  required bool hasPrevious,
  required bool hasNext,
  String? nowPlaying,
}) {
  final bool live = item.isLive;
  String title = cleanMediaSessionTitle(item.title);
  String artist = item.artist.trim();
  String album = item.sourceHost.trim();
  final String? liveTitle = nowPlaying?.trim();
  if (liveTitle != null && liveTitle.isNotEmpty) {
    // ICY `Artist - Song`: split it so the phone shows
    // the song as title and the artist as artist, with
    // the station as the album. No separator: the whole
    // line is the title and the station is the artist.
    final int split = liveTitle.indexOf(' - ');
    album = title;
    if (split > 0) {
      artist = liveTitle.substring(0, split).trim();
      title = cleanMediaSessionTitle(liveTitle.substring(split + 3));
    } else {
      artist = title;
      title = cleanMediaSessionTitle(liveTitle);
    }
  }
  if (artist.isEmpty) artist = album;
  if (album.isEmpty || album == artist) {
    album = switch (item.sourceKind) {
      PlaylistSourceKind.radio => 'Radio',
      PlaylistSourceKind.podcast => 'Podcast',
      PlaylistSourceKind.streaming => 'Streaming',
      PlaylistSourceKind.file => 'Local file',
      PlaylistSourceKind.gallery => 'Gallery',
      PlaylistSourceKind.link => 'FluffyHoofs',
    };
  }
  final bool seekable = !live && duration > Duration.zero;
  final Duration clampedPosition = position < Duration.zero
      ? Duration.zero
      : seekable && position > duration
      ? duration
      : position;
  return {
    'title': title,
    'artist': artist,
    'album': album,
    'playing': playing,
    'buffering': buffering,
    'live': live,
    'seekable': seekable,
    'positionMs': live ? -1 : clampedPosition.inMilliseconds,
    'durationMs': seekable ? duration.inMilliseconds : -1,
    'rate': playing && rate > 0 ? rate : 0.0,
    'hasPrevious': hasPrevious,
    'hasNext': hasNext,
    'artwork': item.coverPath.isNotEmpty ? item.coverPath : item.thumbnailUrl,
  };
}

/// §620: always-mounted sync between the shared player
/// and Android's media controls. It lives outside the
/// bar's hidden states (menu/modal/fullscreen), so the
/// phone keeps receiving position/state while the bar is
/// stepped aside, and it owns the control actions
/// (play/pause/seek/next/previous/stop) for the same
/// reason. Updates are sent on metadata/state/duration/
/// rate changes and whenever the real position drifts
/// from what Android would extrapolate (a seek), never
/// on every position tick.
class _MediaNotificationSync extends StatefulWidget {
  const _MediaNotificationSync({
    required this.child,
    this.sender,
    this.playback,
  });

  /// §653: only the primary window/panel syncs the system
  /// media session; split/tab sessions stay in their bar.
  final PlaylistPlayback? playback;

  final Widget child;

  /// Test seam: captures payloads (null = clear) instead
  /// of invoking the Android channel.
  final void Function(Map<String, Object?>? payload)? sender;

  @override
  State<_MediaNotificationSync> createState() => _MediaNotificationSyncState();
}

class _MediaNotificationSyncState extends State<_MediaNotificationSync> {
  VideoPlayer? _player;
  String? _playerKey;
  final List<StreamSubscription<Object?>> _subscriptions = [];
  Timer? _correctionTimer;
  String _lastSignature = '';
  int _lastPositionMs = -1;
  DateTime? _lastSentAt;
  bool _lastPlaying = false;
  double _lastRate = 0;
  bool _cleared = true;

  @override
  void initState() {
    super.initState();
    (widget.playback ?? PlaylistPlayback.instance).addListener(_attach);
    _mediaNotificationChannel.setMethodCallHandler(_onAction);
    _correctionTimer = Timer.periodic(
      const Duration(seconds: 10),
      (_) => _sync(force: true),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _attach());
  }

  @override
  void dispose() {
    (widget.playback ?? PlaylistPlayback.instance).removeListener(_attach);
    _correctionTimer?.cancel();
    for (final StreamSubscription<Object?> sub in _subscriptions) {
      unawaited(sub.cancel());
    }
    super.dispose();
  }

  Future<Object?> _onAction(MethodCall call) async {
    if (call.method != 'action' || !mounted) return null;
    final PlaylistPlayback playback =
        widget.playback ?? PlaylistPlayback.instance;
    final PlaylistItem? current = playback.item;
    final String? currentKey = playback.playerKey;
    if (current == null || currentKey == null) return null;
    final Object? raw = call.arguments;
    final String action = raw is Map ? '${raw['action'] ?? ''}' : '$raw';
    final int positionMs = raw is Map
        ? (raw['positionMs'] as num?)?.toInt() ?? -1
        : -1;
    // §698: phone controls drive the embed WebView
    // through the session; never create a native player
    // for the embed URL here.
    if (playback.isEmbed) {
      switch (action) {
        case 'play':
          playback.setEmbedPaused(false);
        case 'pause':
          playback.setEmbedPaused(true);
        case 'playPause':
          playback.toggleEmbed();
        case 'next':
          _playlistStep(context, 1);
        case 'previous':
          _playlistStep(context, -1);
        case 'stop':
          playback.clear(userStopped: true);
      }
      _sync(force: true);
      return null;
    }
    final VideoPlayer player = context.read<VideoService>().getVideo(
      currentKey,
      live: current.isLive,
    );
    switch (action) {
      case 'play':
        await player.play();
      case 'pause':
        await player.pause();
      case 'playPause':
        if (player.state.playing) {
          await player.pause();
        } else {
          await player.play();
        }
      case 'seek':
        if (positionMs >= 0 && !current.isLive) {
          await player.seek(Duration(milliseconds: positionMs));
        }
      case 'fastForward':
        await player.seek(player.state.position + const Duration(seconds: 10));
      case 'rewind':
        final Duration target =
            player.state.position - const Duration(seconds: 10);
        await player.seek(target < Duration.zero ? Duration.zero : target);
      case 'next':
        _playlistStep(context, 1);
      case 'previous':
        _playlistStep(context, -1);
      case 'stop':
        await player.pause();
        playback.clear();
    }
    _sync(force: true);
    return null;
  }

  void _attach() {
    if (!mounted) return;
    final PlaylistPlayback playback =
        widget.playback ?? PlaylistPlayback.instance;
    final String? key = playback.playerKey;
    if (playback.item == null || key == null) {
      _detachPlayer();
      _clear();
      return;
    }
    // §698: an embed has no native player to attach;
    // sync its honest live payload from the session.
    if (playback.isEmbed) {
      _detachPlayer();
      _sync();
      return;
    }
    VideoPlayer? player = VideoService.playerForKey(key);
    if (player == null) {
      // The bar/detail creates the player in the same
      // frame; retry once it exists instead of loading a
      // second one here.
      WidgetsBinding.instance.addPostFrameCallback((_) => _attach());
      _sync();
      return;
    }
    if (!identical(player, _player) || key != _playerKey) {
      _detachPlayer();
      _player = player;
      _playerKey = key;
      _lastSignature = '';
      void onEvent(Object? _) => _sync();
      _subscriptions.addAll([
        player.stream.playing.listen(onEvent),
        player.stream.position.listen(onEvent),
        player.stream.duration.listen(onEvent),
        player.stream.rate.listen(onEvent),
        player.stream.buffering.listen(onEvent),
        player.stream.completed.listen(onEvent),
      ]);
    }
    _sync();
  }

  void _detachPlayer() {
    for (final StreamSubscription<Object?> sub in _subscriptions) {
      unawaited(sub.cancel());
    }
    _subscriptions.clear();
    _player = null;
    _playerKey = null;
  }

  void _send(Map<String, Object?>? payload) {
    if (widget.sender != null) {
      widget.sender!(payload);
      return;
    }
    if (!Platform.isAndroid) return;
    unawaited(() async {
      try {
        if (payload == null) {
          await _mediaNotificationChannel.invokeMethod('clear');
        } else {
          await _mediaNotificationChannel.invokeMethod('update', payload);
        }
      } on Object {
        // No notification (permission/plugin): playback
        // itself is unaffected.
      }
    }());
  }

  void _clear() {
    if (_cleared) return;
    _cleared = true;
    _lastSignature = '';
    _lastPositionMs = -1;
    _send(null);
  }

  void _sync({bool force = false}) {
    if (!mounted) return;
    final PlaylistPlayback playback =
        widget.playback ?? PlaylistPlayback.instance;
    final PlaylistItem? item = playback.item;
    final VideoPlayer? player = _player;
    if (item == null || playback.playerKey == null) {
      _clear();
      return;
    }
    if (player == null && !playback.isEmbed) return;
    final Map<String, Object?> payload = mediaSessionPayload(
      item: item,
      // §698: embed state is the session pause flag; no
      // position/duration is invented for a live embed.
      playing: playback.isEmbed ? !playback.embedPaused : player!.state.playing,
      buffering: playback.isEmbed ? false : player!.state.buffering,
      position: playback.isEmbed ? Duration.zero : player!.state.position,
      duration: playback.isEmbed ? Duration.zero : player!.state.duration,
      rate: playback.isEmbed ? 1 : player!.state.rate,
      // The bar wraps around the queue ends (§470), so a
      // real queue can always step both ways; a single
      // item honestly disables prev/next on the phone.
      hasPrevious: playback.queue.length > 1,
      hasNext: playback.hasNext,
      nowPlaying: playback.nowPlaying,
    );
    final int positionMs = payload['positionMs']! as int;
    final Map<String, Object?> signatureMap = {...payload}
      ..remove('positionMs');
    final String signature = signatureMap.toString();
    final DateTime now = DateTime.now();
    bool drifted = false;
    if (positionMs >= 0 && _lastPositionMs >= 0 && _lastSentAt != null) {
      final double elapsedMs = now
          .difference(_lastSentAt!)
          .inMilliseconds
          .toDouble();
      final double expected = _lastPlaying
          ? _lastPositionMs + elapsedMs * _lastRate
          : _lastPositionMs.toDouble();
      drifted = (positionMs - expected).abs() > 1500;
    }
    if (!force &&
        !_cleared &&
        signature == _lastSignature &&
        !drifted &&
        positionMs >= 0) {
      return;
    }
    if (!force && !_cleared && signature == _lastSignature && positionMs < 0) {
      return;
    }
    _cleared = false;
    _lastSignature = signature;
    _lastPositionMs = positionMs;
    _lastSentAt = now;
    _lastPlaying = payload['playing']! as bool;
    _lastRate = (payload['rate']! as num).toDouble();
    _send(payload);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// §635: visible feedback when next/back cannot step
/// (no queue, end of context, unresolved/error target) —
/// never a silent dead button.
void _queueStepFeedback(BuildContext context, String message) {
  if (!context.mounted) return;
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(content: Text(message), duration: const Duration(seconds: 3)),
  );
}

/// §635: play queue[index], resolving a list-partial
/// entry (no playable file yet) through the exact
/// account first. Returns false with feedback on error.
Future<bool> playQueueIndexAt(BuildContext context, int index) async {
  final PlaylistPlayback playback = PlaylistPlayback.of(context);
  if (index < 0 || index >= playback.queue.length) return false;
  PlaylistItem target = playback.queue[index];
  if (!playlistItemDirectlyPlayable(target) &&
      !isEmbedPlayerUrl(target.playableUrl)) {
    try {
      PlaylistItem? resolved = await playback.queueResolver?.call(target);
      if (resolved == null &&
          target.sourcePostId != null &&
          target.sourceHost.isNotEmpty &&
          context.mounted) {
        // Fallback: exact source host account (§627).
        final Client? client = await exactSourceClient(
          context,
          target.sourceHost,
        );
        if (client != null) {
          final Post post = await client.posts.get(id: target.sourcePostId!);
          resolved = playlistItemForPost(post, host: target.sourceHost);
        }
      }
      if (resolved == null || !playlistItemDirectlyPlayable(resolved)) {
        if (context.mounted) {
          _queueStepFeedback(
            context,
            'Could not load the next item from its source.',
          );
        }
        return false;
      }
      target = resolved;
      playback.queue = [...playback.queue]..[index] = target;
    } on Object {
      if (context.mounted) {
        _queueStepFeedback(
          context,
          'Could not load the next item from its source.',
        );
      }
      return false;
    }
  }
  if (!context.mounted) return false;
  // §698: stepping onto an embed starts its bar session
  // and opens its detail (the WebView surface); the
  // previous embed/native item is paused by start().
  if (isEmbedPlayerUrl(target.playableUrl)) {
    playback.start(
      target,
      target.playableUrl,
      queue: playback.queue,
      queueIndex: index,
      queueLoader: playback.queueLoader,
      onToggleLike: playback.onToggleLike,
      queueResolver: playback.queueResolver,
    );
    unawaited(openPlaylistItem(context, target, startPlayback: false));
    return true;
  }
  return playPlaylistQueueItem(
    context,
    target,
    queue: playback.queue,
    queueIndex: index,
    queueLoader: playback.queueLoader,
    onToggleLike: playback.onToggleLike,
    queueResolver: playback.queueResolver,
  );
}

/// §624/§635: step the queue context — next/back from
/// the bar and the phone's media controls. At the loaded
/// end the context pages first (where the source
/// allows); shuffle picks another track, repeat-all
/// wraps, and the loader/like/resolver callbacks travel
/// with the queue. Every dead end says so.
Future<void> playlistStep(
  BuildContext context,
  int delta, {
  // §1458: auto-advance at track end pages the context
  // but never wraps to the first track — wrapping is
  // the loop mode's job; manual next still wraps (§470).
  bool autoAdvance = false,
}) async {
  final PlaylistPlayback playback = PlaylistPlayback.of(context);
  if (playback.queueStepping) return;
  if (playback.queue.isEmpty || playback.queueIndex < 0) {
    _queueStepFeedback(
      context,
      'No queue here — open this from a Music or Video list to step through it.',
    );
    return;
  }
  playback.setQueueStepping(true);
  try {
    int next;
    if (delta > 0 && playback.shuffleOn && playback.queue.length > 1) {
      next = playback.completionIndex() ?? playback.queueIndex;
    } else if (delta > 0 &&
        playback.queueIndex + 1 >= playback.queue.length &&
        playback.queueLoader != null) {
      final int added = await playback.loadMoreQueue();
      if (!context.mounted) return;
      if (added > 0 && playback.queueIndex + 1 < playback.queue.length) {
        next = playback.queueIndex + 1;
      } else if (!autoAdvance && playback.queue.length > 1) {
        next = 0;
      } else {
        if (!autoAdvance) {
          _queueStepFeedback(context, 'No more items in this list.');
        }
        return;
      }
    } else {
      if (playback.queue.length < 2) {
        _queueStepFeedback(context, 'No more items in this list.');
        return;
      }
      next = (playback.queueIndex + delta) % playback.queue.length;
    }
    if (!context.mounted) return;
    await playQueueIndexAt(context, next);
  } finally {
    playback.setQueueStepping(false);
  }
}

void _playlistStep(BuildContext context, int delta) =>
    unawaited(playlistStep(context, delta));

/// Bottom playback bar for Playlist (§247): cover/icon,
/// title/artist, play/pause, seek (shared [VideoBar]),
/// volume and close (stops playback). Hidden when nothing
/// from Playlist is playing. Mounted once in the app shell
/// so it stays while navigating.
/// §585: big playback title that scrolls (marquee) when
/// longer than the bar, looping with a gap; short titles
/// sit still. Tap handling stays on the parent InkWell.
class _MarqueeTitle extends StatefulWidget {
  const _MarqueeTitle(this.text);

  final String text;

  @override
  State<_MarqueeTitle> createState() => _MarqueeTitleState();
}

class _MarqueeTitleState extends State<_MarqueeTitle>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 12),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // §725 (Okami 2026-12-19 20:04 CST): normal UI
    // title size, like Gallery/viewer titles — the
    // titleLarge marquee covered the video and the bar.
    final TextStyle style =
        Theme.of(context).textTheme.titleMedium ??
        const TextStyle(fontSize: 16);
    return LayoutBuilder(
      builder: (context, constraints) {
        final TextPainter painter = TextPainter(
          text: TextSpan(text: widget.text, style: style),
          maxLines: 1,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        if (!constraints.maxWidth.isFinite ||
            painter.width <= constraints.maxWidth) {
          return Text(
            widget.text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style,
          );
        }
        // §950 (Okami 2026-12-24 09:59 CST Android
        // AniPM bar): the looping second copy read as
        // two titles overlapping («Pursuit» tail beside
        // the title start, author underneath). One copy
        // only: scroll to reveal the tail, hold, return
        // — clipped to the title row, never over the
        // arrow/X or the author line.
        final double travel = painter.width - constraints.maxWidth;
        return ClipRect(
          child: SizedBox(
            height: painter.height,
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                final double t = _controller.value;
                final double phase = t < 0.15
                    ? 0
                    : t < 0.55
                    ? (t - 0.15) / 0.4
                    : t < 0.7
                    ? 1
                    : 1 - (t - 0.7) / 0.3;
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      left: -phase * travel,
                      child: Text(widget.text, maxLines: 1, style: style),
                    ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }
}

/// §626: true while the playing item is expanded to
/// fullscreen (from the bar or a detail fullscreen), so
/// the bar's title-row arrow points down (minimize)
/// instead of up (expand).
final ValueNotifier<bool> playbackExpanded = ValueNotifier<bool>(false)
  // §1057: mirror into the shell so the bar reserve
  // lifts while the stage lives (one blur, §951).
  ..addListener(() {
    playbackStageExpanded.value = playbackExpanded.value;
  });

/// §968: expanded surfaces alive (detail fullscreen
/// marker + expanded page). The §648 generation guard
/// stranded playbackExpanded=true when the detail
/// marker disposed after the page had incremented the
/// generation: bar stayed in expanded layout after
/// enrollar — no title/author, no arrow, no X, black
/// where the live video background belongs (Okami
/// 2026-12-24 12:42 CST). Count owners; last out
/// clears, a newer surface keeps it true.
///
/// §1058 (Okami 2026-12-25 22:25 CST Android, Hanime
/// detail): «Se perdio el boton de cerrar y el de
/// flechita» — the bar again sat in expanded layout
/// (controls + timeline, no title row) with neither
/// button anywhere. A bare count cannot tell WHO is
/// still alive, and the detail-fullscreen marker has
/// no Figma title bar (§935) carrying minimize + X,
/// so that surface stranded the bar without them.
/// Owners are tokens now: each surface registers and
/// unregisters only itself, the expanded page claims
/// its token synchronously on expand (§934), and the
/// bar itself paints flechita + X whenever no Figma
/// page is alive to carry them. A flag with no owner
/// left self-heals back to the collapsed bar.
class _ExpandedSurface {
  _ExpandedSurface(
    this.token, {
    required this.isPage,
    this.isDetailMarker = false,
  });

  final Object token;

  /// The §935 expanded page carries minimize + X in
  /// its title bar; the detail marker does not.
  final bool isPage;

  /// §1221: detail-fullscreen marker (not the §935
  /// expanded page itself), even when it carries a
  /// title bar and therefore counts as [isPage] for
  /// button ownership.
  final bool isDetailMarker;

  /// §1221: set when the expanded page enrolls over
  /// this marker — its didPopNext must not reclaim
  /// the expanded bar layout the user just closed
  /// (title/flechita/X gone, black controls-only bar
  /// over the detail, Anikoto 2026-12-30 14:09 CST).
  bool suppressedAfterEnroll = false;
  VoidCallback? minimize;

  /// §1124 (Okami 2026-12-28 00:59 CST phone,
  /// HentaiLa detail): «La barra de reproduccion
  /// sigue bugeandose al abrirla con la flecha y
  /// enrollarla con la flecha, desaparece los
  /// conttoles de la flecha, la x y el texto» —
  /// after expand -> enroll the bar stayed in its
  /// expanded layout (controls + timeline, black,
  /// no title/flechita/X) over the detail. A token
  /// whose route is no longer current (covered by
  /// a page pushed in another navigator, where
  /// §1103's didPushNext never fires, or already
  /// popping) must not keep the bar expanded or
  /// suppress its flechita/X trusting a title bar
  /// that is not on screen. Null only between the
  /// synchronous claim on expand and the page's
  /// first dependencies, when it is current.
  Route<dynamic>? route;

  /// §1130 (Okami 2026-12-28 11:08 CST PC, Hanimu
  /// detail, build §1120–§1124): «La barra de
  /// reproducción sigue bugeandose al cerrarse con
  /// la flecha en pc tambien, y ademas sale
  /// transparente, solo se muestran los controles
  /// flotando y sin la x ni la flecha». On PC each
  /// tab/panel owns its Navigator, session and bar
  /// (§653), but this owner list and flag are
  /// global: a surface expanded in one tab (its
  /// route isCurrent in THAT navigator, even while
  /// the tab sits inactive) kept every other tab's
  /// bar in the transparent expanded layout, no
  /// title/flecha/X. Owners carry their navigator;
  /// a bar only follows owners of its own.
  NavigatorState? navigator;

  /// §1221 (Okami 2026-12-30 14:09 CST PC, Anikoto):
  /// «El reproductor sigue bugeandose despues de
  /// cerrar la flechita, al momento de cerrarla
  /// desaparece el titulo, la flecha y la x, y deja
  /// de sincronizarse el video con la barra, el
  /// fallo siempre es al cerrar el reproductor con
  /// la flechita». Enrolling must be final for this
  /// owner: a minimized surface is dead and no
  /// didPopNext/post-frame re-register may resurrect
  /// it into the expanded layout (black bar, controls
  /// + timeline, no title/flechita/X) over the
  /// detail. A marker underneath that was only
  /// covered is not dead and still reclaims honestly.
  bool dead = false;

  bool get isCurrent => !dead && (route == null || route!.isCurrent);

  /// §1221: a bar with its own navigator follows
  /// only owners of that exact navigator — an owner
  /// with no navigator recorded (claimed in another
  /// tab/panel, or stranded before its dependencies
  /// ran) no longer counts for every PC bar. The
  /// claim on expand and both surfaces' dependencies
  /// record the navigator, so a live owner here
  /// always carries it.
  bool isCurrentIn(NavigatorState? barNavigator) =>
      isCurrent && (barNavigator == null || identical(navigator, barNavigator));
}

final List<_ExpandedSurface> _expandedSurfaces = [];

/// §1221: detail markers alive even while covered
/// (unregistered) under the expanded page, so enroll
/// can suppress their didPopNext reclaim.
final Set<_ExpandedSurface> _detailMarkerSurfaces = {};

/// §1221: the 14:09 log proved only the integrated
/// open (Anikoto stream, resolve/open ms) — no line
/// named expand/enroll or who owned the bar layout
/// after. Owner counts only, never titles/URLs.
void _logPlaybackExpand(String action, _ExpandedSurface? surface) {
  Logger('PlaybackExpand').info(
    'PlaybackExpand leg action=$action '
    'page=${surface?.isPage ?? false} '
    'marker=${surface?.isDetailMarker ?? false} '
    'owners=${_expandedSurfaces.length} '
    'current=${_expandedSurfaces.where((e) => e.isCurrent).length} '
    'flag=${playbackExpanded.value}',
  );
}

bool _expandedPageAliveIn(NavigatorState? navigator) => _expandedSurfaces.any(
  (surface) => surface.isPage && surface.isCurrentIn(navigator),
);

/// §1124: the expanded bar layout belongs only to
/// a surface whose route is on screen now.
/// §1130: and only in this bar's own tab/panel
/// navigator on PC.
bool _expandedLayoutActiveIn(NavigatorState? navigator) =>
    playbackExpanded.value &&
    _expandedSurfaces.any((surface) => surface.isCurrentIn(navigator));

bool get _expandedLayoutActive => _expandedLayoutActiveIn(null);

/// §1125 (Okami 2026-12-28 01:58 CST phone,
/// HentaiLa, after build §1120–§1124): «Sigue
/// bugeandose la barra de reproduccion, ahora al
/// cerrarse se pone transparente y desaparecio la
/// flecha y la cruz». §1124's pulse flipped the
/// flag false->true from register/unregister —
/// including the expanded page's initState, mid
/// build — so every bar/shell listener threw
/// markNeedsBuild during build and the repaint
/// that restores the collapsed bar (opaque fondo,
/// title, flecha, X) was lost on device. Owners
/// changing is its own version signal now, bumped
/// after the frame when called during build; the
/// flag itself only ever flips outside build.
final ValueNotifier<int> _expandedSurfacesVersion = ValueNotifier<int>(0);
bool _expandedVersionBumpQueued = false;

void _bumpExpandedSurfacesVersion() {
  if (SchedulerBinding.instance.schedulerPhase ==
      SchedulerPhase.persistentCallbacks) {
    if (_expandedVersionBumpQueued) return;
    _expandedVersionBumpQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _expandedVersionBumpQueued = false;
      _expandedSurfacesVersion.value++;
    });
  } else {
    _expandedSurfacesVersion.value++;
  }
}

void _setPlaybackExpanded(bool value) {
  if (playbackExpanded.value == value) return;
  if (SchedulerBinding.instance.schedulerPhase ==
      SchedulerPhase.persistentCallbacks) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Re-derive from the owners still alive then,
      // never a stale flip queued mid-build.
      playbackExpanded.value = _expandedSurfaces.any(
        (surface) => surface.isCurrent,
      );
    });
  } else {
    playbackExpanded.value = value;
  }
}

void _registerExpandedSurface(_ExpandedSurface surface) {
  // §1221: a minimized owner never comes back.
  if (surface.dead) return;
  if (!_expandedSurfaces.contains(surface)) {
    _expandedSurfaces.add(surface);
  }
  _bumpExpandedSurfacesVersion();
  _setPlaybackExpanded(true);
  _logPlaybackExpand('register', surface);
}

void _unregisterExpandedSurface(_ExpandedSurface surface) {
  _expandedSurfaces.remove(surface);
  _bumpExpandedSurfacesVersion();
  if (!_expandedSurfaces.any((surface) => surface.isCurrent)) {
    // §1058: dispose runs with the tree locked, so
    // flipping the notifier synchronously throws
    // markNeedsBuild; the token is already out, the
    // flag follows next frame (still mid-slide).
    // §1125: no CURRENT owner left is enough — a
    // covered/popping token must not keep the bar
    // in its transparent expanded layout.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_expandedSurfaces.any((surface) => surface.isCurrent)) {
        playbackExpanded.value = false;
      }
    });
  }
  _logPlaybackExpand('unregister', surface);
}

/// §1221: enroll is final — mark the owner dead,
/// unregister it, prune any other dead owner, and
/// restore the collapsed bar synchronously when no
/// current owner remains. Also pulse the integrated
/// player registry after the frame so the bar
/// re-resolves the sounding player the expanded
/// stage just released instead of keeping the
/// released instance's frozen clock (desync).
void _retireExpandedSurface(_ExpandedSurface surface) {
  surface.dead = true;
  _unregisterExpandedSurface(surface);
  _expandedSurfaces.removeWhere((owner) => owner.dead);
  if (!_expandedSurfaces.any((owner) => owner.isCurrent)) {
    playbackExpanded.value = false;
  }
  WidgetsBinding.instance.addPostFrameCallback((_) {
    notifyIntegratedPlayersChanged();
  });
  _logPlaybackExpand('retire', surface);
}

/// §1058: flechita in the bar while expanded — pop
/// the topmost expanded surface, or clear a stranded
/// flag (no owner) without popping the page below.
void minimizePlaybackExpanded() {
  if (_expandedSurfaces.isEmpty) {
    playbackExpanded.value = false;
    return;
  }
  final _ExpandedSurface surface = _expandedSurfaces.last;
  final VoidCallback? minimize = surface.minimize;
  if (minimize != null) {
    minimize();
  } else {
    _unregisterExpandedSurface(surface);
  }
}

/// §626: marker for detail/fullscreen routes.
class PlaybackExpandedMarker extends StatefulWidget {
  const PlaybackExpandedMarker({
    super.key,
    required this.child,
    this.carriesTitleBar = false,
  });

  final Widget child;

  /// §1079 (Okami 2026-12-26 11:40 CST PC, Anikoto
  /// fullscreen): «la barra de reproducción se bugeo,
  /// se encima en la pantalla completa… cuando se
  /// bugea se muestra con un blur separado y el
  /// titulo no sale arriba y no deja cerrarla». The
  /// detail fullscreen frame now carries the Figma
  /// title bar itself (title/author top, minimize +
  /// X beside it, §935), so like the expanded page
  /// it owns those buttons and the bar below is
  /// controls + timeline only over the one blur —
  /// no duplicate chevron/X stranded in the controls
  /// row (§1058 buttons stay for surfaces without
  /// a title bar).
  final bool carriesTitleBar;

  @override
  State<PlaybackExpandedMarker> createState() => _PlaybackExpandedMarkerState();
}

class _PlaybackExpandedMarkerState extends State<PlaybackExpandedMarker>
    with DefaultRouteAware<PlaybackExpandedMarker> {
  // §1058: own token — disposing unregisters only
  // this marker, never a newer expanded page, so no
  // post-frame deferral is needed anymore.
  // §1079: a frame carrying its own title bar counts
  // as the page for button ownership.
  late final _ExpandedSurface _surface = _ExpandedSurface(
    Object(),
    isPage: widget.carriesTitleBar,
    isDetailMarker: true,
  );

  // §1103 (Okami 2026-12-27 02:23 CST PC Hanimu:
  // «Los controles de la barra de reproducción se
  // quedaron flotando»): leaving fullscreen for the
  // grid left the bar in its expanded layout —
  // transparent controls only, no title, no artwork
  // background — floating over the cards. The token
  // stayed registered while this route sat covered
  // under the page on top, so playbackExpanded never
  // cleared (§1058 heal only fires with no owner).
  // Covered suspends the token (bar collapses back
  // to title + flechita + X over its artwork);
  // uncovered re-registers it. Same covered rule
  // the expanded page already had for the menu
  // hold (§910).
  bool _covered = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _surface.route = ModalRoute.of(context);
    _surface.navigator = _surface.route?.navigator;
  }

  @override
  void didPushNext() {
    _covered = true;
    _unregisterExpandedSurface(_surface);
  }

  @override
  void didPopNext() {
    _covered = false;
    // §1221: enroll already chose the collapsed bar;
    // uncovering must not reclaim expanded layout.
    if (mounted && !_surface.suppressedAfterEnroll) {
      _registerExpandedSurface(_surface);
    }
  }

  @override
  void initState() {
    super.initState();
    _detailMarkerSurfaces.add(_surface);
    _surface.minimize = () {
      // §1124/§1221: enroll is an event, not dispose —
      // restore the collapsed bar (title + flechita
      // + X) synchronously, never next frame, and
      // this owner never resurrects.
      _retireExpandedSurface(_surface);
      if (mounted) Navigator.of(context).maybePop();
    };
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_covered) _registerExpandedSurface(_surface);
    });
  }

  @override
  void dispose() {
    _detailMarkerSurfaces.remove(_surface);
    _unregisterExpandedSurface(_surface);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// §626: expand the playing video/song image to
/// fullscreen on the same player — position, queue and
/// the page underneath (scroll) are untouched; minimize
/// (arrow down beside the X, or drag up/down on the
/// media) pops back. Tap on the media pauses/resumes
/// and shows the controls; controls/progress taps never
/// reach these gestures (the bar overlays above).
void expandPlaybackFullscreen(
  BuildContext context, {
  NavigatorState? navigator,
  bool hasInlineMenu = false,
}) {
  final PlaylistPlayback playback = PlaylistPlayback.of(context);
  final PlaylistItem? item = playback.item;
  final String? key = playback.playerKey;
  if (item == null || key == null) return;
  // §648: the bar rides in MaterialApp.builder, above
  // the Navigator and outside MenuNavigatorScope, so
  // both lookups returned null on the phone and the
  // arrow did nothing. The shell passes its real
  // NavigatorState explicitly.
  navigator ??=
      MenuNavigatorScope.maybeOf(context) ?? Navigator.maybeOf(context);
  if (navigator == null) return;
  // §934: the arrow read ^ over the fullscreen stage
  // in Okami's captures — playbackExpanded only flipped
  // in a post-frame callback, so a second tap pushed
  // another fullscreen page instead of minimizing.
  // Flip it synchronously on expand and never stack a
  // second page while already expanded; the page's
  // generation guard still owns clearing it on exit.
  // §1124: a stranded flag whose surfaces are all
  // covered/popping must not block expanding again
  // (the bar flechita would do nothing forever).
  if (playbackExpanded.value && _expandedLayoutActive) return;
  if (playbackExpanded.value) {
    _expandedSurfaces.clear();
    playbackExpanded.value = false;
  }
  // §1058: claim the page token synchronously, so
  // the bar never sees expanded=true with no owner.
  final _ExpandedSurface surface = _ExpandedSurface(Object(), isPage: true)
    ..navigator = navigator;
  _registerExpandedSurface(surface);
  // §665: unroll upward from the bar to real
  // fullscreen instead of a plain page push.
  navigator.push(
    PageRouteBuilder<void>(
      // §968: content-only stage — the rail strip stays
      // the menu's own, never painted over by the route.
      opaque: false,
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 320),
      reverseTransitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (_, _, _) => PlaylistPlaybackScope(
        playback: playback,
        child: _PlaybackFullscreenPage(
          item: item,
          playerKey: key,
          hasInlineMenu: hasInlineMenu,
          surface: surface,
        ),
      ),
      transitionsBuilder: (_, animation, _, child) => SlideTransition(
        position: Tween<Offset>(begin: const Offset(0, 1), end: Offset.zero)
            .animate(
              CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
            ),
        child: child,
      ),
    ),
  );
}

class _PlaybackFullscreenPage extends StatefulWidget {
  const _PlaybackFullscreenPage({
    required this.item,
    required this.playerKey,
    this.hasInlineMenu = false,
    required this.surface,
  });

  final PlaylistItem item;
  final String playerKey;

  /// §1058: token claimed on expand; this page
  /// unregisters only itself on minimize/dispose.
  final _ExpandedSurface surface;

  /// §968: panel carries the inline collapsed rail;
  /// the expanded stage lives in the content area only.
  final bool hasInlineMenu;

  @override
  State<_PlaybackFullscreenPage> createState() =>
      _PlaybackFullscreenPageState();
}

class _PlaybackFullscreenPageState extends State<_PlaybackFullscreenPage>
    with DefaultRouteAware<_PlaybackFullscreenPage> {
  double _dragDy = 0;
  bool? _flashPlaying;
  // §799: this page's counted hold on the hidden menu.
  // Absolute writes (= 1 / = 0) clobbered the detail
  // frame's count and could leave the menu hidden on
  // Home with no hamburger to bring it back.
  final FullscreenMenuHide _menuHide = FullscreenMenuHide();
  Timer? _hideTimer;
  Timer? _flashTimer;
  // §910 (Okami 2026-12-22: «Aun se desaparece el menu
  // colapsado al usar pantalla completa»): this page
  // was the one fullscreen owner §880 left without
  // route awareness — the detail frame released its
  // hold when covered, this page kept (or took, via
  // its 3 s timer) the hold while another route sat
  // on top, so that route came up with no collapsed
  // menu and no bar to minimize back with. Covered
  // releases and cancels; uncovered reschedules.
  bool _covered = false;
  // §910: a fullscreen page in the split secondary
  // panel must not hide the primary panel's menu.
  bool _hideApplies = true;
  // §1129: when the inactivity hide last fired, so
  // a reveal synthesized by the layout shift itself
  // (video growing under a stationary cursor) can
  // be told apart from a real mouse move.
  DateTime? _interfaceHiddenAt;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    widget.surface.route = ModalRoute.of(context);
    widget.surface.navigator = widget.surface.route?.navigator;
    _hideApplies = fullscreenMenuHideApplies(context);
  }

  @override
  void didPushNext() {
    _covered = true;
    _hideTimer?.cancel();
    _menuHide.release();
    // §1103: covered, this page no longer owns the
    // expanded bar layout — suspend its token so
    // the bar over the page on top (grid) collapses
    // to title + flechita + X instead of floating
    // transparent controls over the cards.
    _unregisterExpandedSurface(widget.surface);
  }

  @override
  void didPopNext() {
    _covered = false;
    // §1103: uncovered again, reclaim the expanded
    // layout before rescheduling the hide timer.
    if (mounted) _registerExpandedSurface(widget.surface);
    _scheduleHide();
  }

  @override
  void didPop() {
    _menuHide.release();
  }

  @override
  void initState() {
    super.initState();
    // §1058: adopt the token claimed on expand and
    // let the bar flechita minimize this page.
    widget.surface.minimize = _minimize;
    _registerExpandedSurface(widget.surface);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduleHide();
    });
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _flashTimer?.cancel();
    // §880: release synchronously at dispose, not in a
    // post-frame callback — exiting fullscreen must
    // bring the collapsed menu back immediately, even
    // when a newer fullscreen generation took over
    // (the generation guard only owns playbackExpanded).
    _menuHide.release();
    // §1058: token unregister is exact — a newer
    // surface keeps expanded alive on its own token.
    _unregisterExpandedSurface(widget.surface);
    super.dispose();
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    // §698: an embed keeps the bar visible — its WebView
    // owns taps (its own controls), so a hidden bar could
    // not be brought back by tapping the media.
    // §1102 (Okami 2026-12-27 02:22 CST PC Hanimu: «Y
    // los controles no se esconden y el video no se
    // agranda despues de inactividad»): Hanimu is the
    // exception — its controls are the app's own row
    // below the video (§1097, nothing over the image),
    // mouse move/wheel/tap reveal through
    // FullscreenExitScope + onFillActivity, and the
    // §1101 title bar with minimize/X stays in flow
    // above the stage, never hidden. Only the bottom
    // interface (Hanimu row + playback bar) hides, and
    // the stage reserve lifts so the video grows into
    // the bar's space (§1079). Other embeds keep §698.
    final bool hanimu = isHanimuPlayerUrl(widget.playerKey);
    if (isEmbedPlayerUrl(widget.playerKey) && !hanimu) return;
    // §910: never hide while covered by another route,
    // and never from the split secondary panel.
    if (_covered || !_hideApplies) return;
    final PlaylistPlayback session =
        PlaylistPlayback.maybeOf(context) ?? PlaylistPlayback.instance;
    // §603: while playing, the interface (bar + menu)
    // auto-hides; tap on the media brings it back.
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted || _covered || !_hideApplies) return;
      final bool playing = hanimu
          ? !session.embedPaused
          : (_player()?.state.playing ?? false);
      if (playing) {
        _interfaceHiddenAt = DateTime.now();
        _menuHide.set(true);
      }
    });
  }

  /// §1129 (Okami 2026-12-28 10:43 CST PC Hanimu
  /// expandido: «Con inactividad el video si se
  /// agranda pero los controles no se esconden»):
  /// the §1102 hide fired and the reserve lifted
  /// (video grew), but the controls were back over
  /// it. Growing under a stationary PC cursor
  /// shifts the stage layout, and the hover that
  /// shift synthesizes revealed the interface again
  /// at once — hide, grow, reveal, shrink, loop.
  /// A reveal landing right after the hide is that
  /// echo, not the user: ignore it and stay hidden;
  /// the next real mouse move/wheel/tap reveals and
  /// reschedules as before. Pause still never hides
  /// (the timer checks playing when it fires), and
  /// the §1101 title/exit above never hides.
  void _revealInterface() {
    final DateTime? hiddenAt = _interfaceHiddenAt;
    if (hiddenAt != null &&
        fullscreenMenuHiddenCount.value > 0 &&
        DateTime.now().difference(hiddenAt) <
            const Duration(milliseconds: 800)) {
      return;
    }
    _interfaceHiddenAt = null;
    _menuHide.release();
    _scheduleHide();
  }

  VideoPlayer? _player() {
    // §698: never hand an embed URL to the native player.
    if (isEmbedPlayerUrl(widget.playerKey)) return null;
    try {
      return context.read<VideoService>().getVideo(
        widget.playerKey,
        live: widget.item.isLive,
      );
    } on Object {
      return null;
    }
  }

  void _minimize() {
    // §1058/§1124/§1221: retire first so the bar
    // restores title + flechita + X during the slide
    // back, synchronously; a marker still alive
    // underneath keeps expanded honestly, this page
    // never resurrects, and the bar re-resolves the
    // sounding player after the stage releases it.
    // §1221 log amendment: suppress detail markers in
    // this navigator before the pop uncovers them —
    // didPopNext reclaim stranded the black expanded
    // bar (no title/flechita/X) over the detail.
    for (final _ExpandedSurface marker in _detailMarkerSurfaces) {
      if (identical(marker.navigator, widget.surface.navigator) ||
          marker.navigator == null) {
        marker.suppressedAfterEnroll = true;
      }
    }
    _logPlaybackExpand('minimize', widget.surface);
    _retireExpandedSurface(widget.surface);
    _menuHide.release();
    // §626: this page was pushed by expand; pop it
    // directly (maybePop can be vetoed by scopes in
    // the shell and leave fullscreen stuck).
    Navigator.of(context).pop();
  }

  // §935: the X in the Figma title bar closes for
  // real, like the bar X (§731/§934): stop, clear the
  // session (no resurrection) and leave fullscreen.
  void _close() {
    final PlaylistPlayback session = PlaylistPlayback.of(context);
    _player()?.pause();
    session.clear(userStopped: true, pauseEmbed: true);
    _minimize();
  }

  // §935 (Okami Figma 2026-12-23 10:58 CST): expanded
  // layout — title/author in a translucent bar on
  // top with minimize arrow + X at the right, the
  // video large and contained in the middle over a
  // blurred fill of itself, and the playback bar
  // (controls + timeline) at the bottom. The bar
  // hides its own title row while expanded so the
  // title lives only here.
  Widget _titleBar(PlaylistItem item) {
    // §936 Android portrait: same Figma bar, tighter
    // padding/type so title + author + arrow + X fit
    // a narrow phone without ellipsizing the author
    // away; touch targets stay full size. SafeArea
    // already covers notch/status insets both ways.
    final bool narrow = MediaQuery.sizeOf(context).width < 600;
    // §951 (Okami 2026-12-24 10:08 CST Picarto KamBo:
    // «el titulo y la barra tienen otros fondos, cuando
    // todo deberia ser un solo fondo en blur… no deben
    // ser 3 fondos, solo uno general»): the title has
    // NO background of its own — it floats over the
    // one full-screen blurred background and only
    // appears/disappears with the interface. Shadow
    // keeps it legible over bright frames.
    return Container(
      key: const ValueKey('playback-expanded-titlebar'),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(narrow ? 12 : 16, 8, 4, 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      cleanMediaSessionTitle(item.title),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: narrow ? 15 : 16,
                        fontWeight: FontWeight.w600,
                        shadows: const [
                          Shadow(color: Colors.black54, blurRadius: 8),
                        ],
                      ),
                    ),
                    if (item.artist.isNotEmpty)
                      Text(
                        item.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 13,
                          shadows: [
                            Shadow(color: Colors.black54, blurRadius: 8),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(
                  Icons.keyboard_arrow_down,
                  color: Colors.white,
                ),
                tooltip: context.tr('Minimize'),
                onPressed: _minimize,
              ),
              IconButton(
                icon: const Icon(Icons.close, color: Colors.white),
                tooltip: context.tr('Close bar'),
                onPressed: _close,
              ),
            ],
          ),
        ),
      ),
    );
  }

  // §935: height the bottom playback bar occupies
  // while expanded (controls + timeline, no title
  // row); the stage reserves it so controls never
  // cover subtitles (§904).
  // §936 (Okami 2026-12-23 11:36 CST: «hay que adaptar
  // algo similar en android también»): the bar's own
  // SafeArea adds the Android gesture/navigation inset
  // below those 112dp, so the reserve must include it
  // or the taller bar rides over the stage/subtitles
  // in portrait and landscape alike.
  double _expandedBarHeight(BuildContext context) =>
      112 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.25) +
      MediaQuery.viewPaddingOf(context).bottom;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: drawerCollapsedSwitch,
    builder: (context, collapsed, _) => Padding(
      // §968: stage (blur, title, frame) only in the
      // content area; the collapsed rail keeps its
      // own strip and menu above (§933/§947).
      // §987: in the real shell this route already
      // lives inside the menu layout's content area
      // (PlaybackContentAreaScope), so insetting by
      // the rail again shifted the stage right and
      // cropped its left; only a stage pushed
      // outside that scope (split/test harness)
      // insets itself.
      padding: EdgeInsetsDirectional.only(
        start: PlaybackContentAreaScope.of(context)
            ? 0
            : playbackContentStartInset(
                context,
                hasInlineMenu: widget.hasInlineMenu,
                collapsed: collapsed,
              ),
      ),
      child: _buildStage(context),
    ),
  );

  Widget _buildStage(BuildContext context) {
    final PlaylistPlayback session = PlaylistPlayback.of(context);
    // §946: never title the expanded page from a
    // session holding a different item than the page
    // was opened for (Anikoto page, Picarto bar).
    final PlaylistItem item =
        session.playerKey == widget.playerKey && session.item != null
        ? session.item!
        : widget.item;
    // §698: expanding an embed unrolls its WebView to
    // fullscreen under the same bar session. Registering
    // this surface pauses the detail embed underneath
    // (no double audio); minimizing resumes it unless
    // the bar paused the stream. No tap/drag gesture
    // wraps it: the embed's own controls stay reachable
    // and the bar arrow minimizes.
    if (isEmbedPlayerUrl(widget.playerKey)) {
      // §912: Esc exits this page's own navigator
      // even for an embed (the bar arrow was the only
      // way out, and only while it stayed visible).
      // §1101 (Okami 2026-12-27 02:21 CST PC Hanimu:
      // «No aparece boton para regresar o salir de
      // pantalla completa»): the title bar floated as
      // an overlay over the embed stage and hid with
      // the fullscreen interface count, while the bar
      // below suppressed its own flechita/X trusting
      // this page to carry them (§1058) — on the
      // desktop inline WebView texture (Hanimu §1097)
      // no minimize/X ever painted, and mouse move
      // revealed nothing (no onReveal here). An embed
      // keeps its exit visible (§698: its WebView owns
      // taps, a hidden exit cannot be tapped back):
      // the title bar now sits in flow above the
      // stage, always painted, never over the video
      // rectangle (Hanimu's rule: nothing drawn over
      // the image), and mouse move/wheel releases any
      // stale interface hold like the native branch.
      return FullscreenExitScope(
        // §1102: reveal also reschedules the inactivity
        // hide (Hanimu bottom controls + bar; the title
        // bar above stays, §1101). §1129: through the
        // post-hide echo guard.
        onReveal: _revealInterface,
        onExit: _minimize,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Column(
            children: [
              _titleBar(item),
              Expanded(
                child: EmbeddedPagePlayer(
                  url: widget.playerKey,
                  controlScope: session,
                  embedShouldPlay: () =>
                      session.dismissedEmbedKey == widget.playerKey ||
                      (session.item != null && !session.embedPaused),
                  embedMuted: () => session.embedMuted,
                  fill: true,
                  // §1102: taps/hover on the stage or its
                  // controls row count as activity —
                  // reveal the bottom interface and push
                  // the inactivity hide out again.
                  // §1129: same echo guard as onReveal.
                  onFillActivity: _revealInterface,
                  fillBottomInset: _expandedBarHeight(context),
                  fillBackgroundUrl: item.thumbnailUrl,
                ),
              ),
            ],
          ),
        ),
      );
    }
    final VideoPlayer? player = _player();
    final bool isVideo =
        item.mediaKind == PlaylistMediaKind.video && player != null;
    // §912: mouse move / wheel reveal the bar (its
    // minimize arrow is the exit button) and Esc
    // minimizes through this page's own navigator —
    // desktop had neither (HentaiLa integrado,
    // Okami 2026-12-22 00:52 CST). Tap pause and
    // drag-minimize below are untouched.
    return FullscreenExitScope(
      onReveal: () {
        _menuHide.release();
        _scheduleHide();
      },
      onExit: _minimize,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: GestureDetector(
          behavior: HitTestBehavior.opaque,
          // §626: tap media = pause/resume + show controls.
          // §936 Android: with the interface auto-hidden,
          // the first tap only reveals it — pausing on
          // the reveal tap made checking the time or the
          // LIVE badge stop the stream on the phone.
          onTap: () {
            if (player == null) return;
            if (fullscreenMenuHiddenCount.value > 0) {
              _menuHide.release();
              _scheduleHide();
              return;
            }
            final bool playing = player.state.playing;
            if (playing) {
              player.pause();
            } else {
              player.play();
            }
            _menuHide.release();
            setState(() => _flashPlaying = !playing);
            _flashTimer?.cancel();
            _flashTimer = Timer(const Duration(milliseconds: 700), () {
              if (mounted) setState(() => _flashPlaying = null);
            });
            if (!playing) _scheduleHide();
          },
          // §626: drag up or down on the media minimizes.
          onVerticalDragStart: (_) => _dragDy = 0,
          onVerticalDragUpdate: (details) => _dragDy += details.delta.dy,
          onVerticalDragEnd: (details) {
            final double velocity = details.primaryVelocity ?? 0;
            if (_dragDy.abs() > 80 || velocity.abs() > 300) {
              _minimize();
            }
          },
          child: ValueListenableBuilder<int>(
            valueListenable: fullscreenMenuHiddenCount,
            // §951: ONE general blurred background fills
            // the whole screen behind title, video and
            // bar; title/bar paint no fondo of their own
            // and only appear/disappear (§603).
            builder: (context, hidden, _) => Stack(
              fit: StackFit.expand,
              children: [
                Positioned.fill(
                  child: IgnorePointer(
                    child: isVideo
                        ? _FullscreenBlurBackground(player: player)
                        : _FullscreenCover(
                            item: item,
                            blurred: true,
                            player: player,
                          ),
                  ),
                ),
                Column(
                  children: [
                    // §935: title bar on top; it hides with
                    // the rest of the interface (§603) and
                    // mouse/tap/Esc reveal or exit (§912).
                    if (hidden == 0) _titleBar(item),
                    Expanded(
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          // §653: expanding unrolls the player to the
                          // top of the screen: the media fills the main
                          // area above the integrated bar controls
                          // (full width, never the thumbnail's intrinsic
                          // size floating in a black void). When the
                          // interface auto-hides, the media takes the
                          // whole screen. §648: the surface must not
                          // absorb tap-pause / drag-minimize.
                          // §665: media fills the whole screen; the
                          // playback bar overlays its bottom as the
                          // integrated controls. Reserving bar height
                          // and centering an aspect box left the bar
                          // below, video above and black in between
                          // (Okami phone 2026-12-17).
                          Positioned.fill(
                            child: IgnorePointer(
                              child: isVideo
                                  ? _FullscreenVideo(player: player)
                                  : _FullscreenCover(
                                      item: item,
                                      player: player,
                                    ),
                            ),
                          ),
                          if (_flashPlaying != null)
                            Center(
                              child: DecoratedBox(
                                decoration: const BoxDecoration(
                                  color: Colors.black45,
                                  shape: BoxShape.circle,
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.all(18),
                                  child: Icon(
                                    _flashPlaying!
                                        ? Icons.play_arrow
                                        : Icons.pause,
                                    color: Colors.white,
                                    size: 56,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    // §935: reserve the bottom bar so its
                    // controls never cover subtitles.
                    if (hidden == 0)
                      SizedBox(height: _expandedBarHeight(context)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FullscreenVideo extends StatefulWidget {
  const _FullscreenVideo({required this.player});

  final VideoPlayer player;

  @override
  State<_FullscreenVideo> createState() => _FullscreenVideoState();
}

class _FullscreenVideoState extends State<_FullscreenVideo> {
  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: widget.player.stream.videoParams,
    builder: (context, snapshot) {
      // §934 (Okami 2026-12-23 10:45 CST: «Si se oprime
      // la flechita del reproductor el video sale
      // cortado»): supersedes §665's cover — filling the
      // fullscreen area cropped the integrated live's
      // edges. One app fullscreen is contained (§834):
      // the whole frame, centered on black, both
      // orientations, like the detail stage and the
      // embed stage. Song covers keep their cover crop
      // (artwork, not video).
      // §935: Figma layout — the frame large and
      // contained, side/top/bottom gaps filled with a
      // blurred, darkened copy of the video itself
      // instead of black bars or a cropped cover.
      // §936 Android: a full-screen sigma-28 blur over
      // a second video surface is the expensive part
      // on a phone GPU; narrow screens get a lighter
      // sigma that reads the same behind the frame.
      // §951: the blurred copy moved to the page's one
      // general background (_FullscreenBlurBackground,
      // full screen behind title/video/bar); here only
      // the contained frame, uncropped (§834).
      // §968 (Okami 2026-12-24 12:39 CST: «entre la
      // barra de reproducción y la parte inferior del
      // video hay un espacio grande vacio» + «el video
      // se reproduce detras del titulo»): the frame is
      // the largest box of the video's own aspect that
      // fits the stage BELOW the title and ABOVE the
      // bar reserve — it touches title/bar edges, never
      // floats small with a black gap, never uncropped
      // cover (§834).
      final params = snapshot.data ?? widget.player.state.videoParams;
      final double aspect = (params.dw ?? 0) > 0 && (params.dh ?? 0) > 0
          ? params.dw! / params.dh!
          : 16 / 9;
      return LayoutBuilder(
        builder: (context, constraints) {
          final double width = constraints.maxWidth;
          final double height = constraints.maxHeight;
          final double frameWidth = width < height * aspect
              ? width
              : height * aspect;
          return Center(
            child: SizedBox(
              width: frameWidth,
              height: frameWidth / aspect,
              child: LeasedVideo(
                key: const ValueKey('playback-fullscreen-video'),
                player: widget.player,
                controls: NoVideoControls,
                fit: BoxFit.contain,
              ),
            ),
          );
        },
      );
    },
  );
}

/// §951: the one general blurred background of the
/// expanded/fullscreen stage — the video itself,
/// blurred and darkened, filling the WHOLE screen
/// behind title, frame and bar (Okami 2026-12-24
/// 10:08 CST: «solo uno general»). §936: lighter
/// sigma on narrow phone screens.
class _FullscreenBlurBackground extends StatelessWidget {
  const _FullscreenBlurBackground({required this.player});

  final VideoPlayer player;

  @override
  Widget build(BuildContext context) {
    final double blurSigma = MediaQuery.sizeOf(context).shortestSide < 600
        ? 16
        : 28;
    // §968 (Okami 2026-12-24 12:39 CST: «el blur no
    // esta en toda la pantalla»): BoxFit.cover inside
    // LeasedVideo still letterboxed the texture (blur
    // columns, black top/bottom in the capture). Force
    // a video-aspect box through FittedBox cover so the
    // one general blur truly fills the whole content
    // stage behind title, frame and bar (§951).
    return StreamBuilder(
      stream: player.stream.videoParams,
      builder: (context, snapshot) {
        final params = snapshot.data ?? player.state.videoParams;
        final double aspect = (params.dw ?? 0) > 0 && (params.dh ?? 0) > 0
            ? params.dw! / params.dh!
            : 16 / 9;
        return Stack(
          fit: StackFit.expand,
          children: [
            ClipRect(
              child: FittedBox(
                fit: BoxFit.cover,
                child: SizedBox(
                  width: 1600,
                  height: 1600 / aspect,
                  child: Transform.scale(
                    scale: 1.25,
                    child: ImageFiltered(
                      imageFilter: ImageFilter.blur(
                        sigmaX: blurSigma,
                        sigmaY: blurSigma,
                      ),
                      child: LeasedVideo(
                        key: const ValueKey('playback-fullscreen-blurred-fill'),
                        player: player,
                        controls: NoVideoControls,
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const ColoredBox(color: Color(0x59000000)),
          ],
        );
      },
    );
  }
}

class _FullscreenCover extends StatelessWidget {
  const _FullscreenCover({
    required this.item,
    this.blurred = false,
    this.player,
  });

  final PlaylistItem item;

  /// §1432: a radio stream that carries a video track
  /// (or attached picture) shows it live here instead
  /// of a static cover; audio-only stations keep the
  /// song art, then the source icon.
  final VideoPlayer? player;

  /// §951: as the one general background the cover is
  /// blurred/darkened full-screen; as the foreground
  /// frame it stays sharp contained.
  final bool blurred;

  @override
  Widget build(BuildContext context) {
    // §653: explicit full-area size. A bare Image inside
    // Center kept the thumbnail's intrinsic size, so an
    // expanded song showed a small picture in a black
    // void instead of unrolling to fullscreen. The cover
    // fills the main area (cover crop, never deformed);
    // the fallback icon scales with the area too.
    return LayoutBuilder(
      builder: (context, constraints) {
        final double width = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        final double height = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : MediaQuery.sizeOf(context).height;
        // §1432: live video track wins over static art.
        if (item.isRadio && player != null) {
          return StreamBuilder(
            stream: player!.stream.videoParams,
            builder: (context, snapshot) {
              final params = snapshot.data ?? player!.state.videoParams;
              if ((params.dw ?? 0) > 0 && (params.dh ?? 0) > 0) {
                return SizedBox(
                  key: const ValueKey('playback-fullscreen-cover'),
                  width: width,
                  height: height,
                  child: LeasedVideo(
                    player: player!,
                    fill: Colors.transparent,
                    controls: null,
                    pauseUponEnteringBackgroundMode: false,
                    fit: BoxFit.cover,
                    alignment: Alignment.center,
                  ),
                );
              }
              return _coverImage(context, width, height);
            },
          );
        }
        return _coverImage(context, width, height);
      },
    );
  }

  Widget _coverImage(BuildContext context, double width, double height) {
    Widget image;
    if (item.coverPath.isNotEmpty) {
      image = Image.file(
        File(item.coverPath),
        fit: BoxFit.cover,
        width: width,
        height: height,
        errorBuilder: (_, _, _) => _icon(context, width, height),
      );
    } else if (item.thumbnailUrl.isNotEmpty) {
      image = Image.network(
        item.thumbnailUrl,
        fit: BoxFit.cover,
        width: width,
        height: height,
        errorBuilder: (_, _, _) => _icon(context, width, height),
      );
    } else {
      image = _icon(context, width, height);
    }
    final Widget sized = SizedBox(
      key: const ValueKey('playback-fullscreen-cover'),
      width: width,
      height: height,
      child: image,
    );
    if (!blurred) return sized;
    final double blurSigma = MediaQuery.sizeOf(context).shortestSide < 600
        ? 16
        : 28;
    return Stack(
      fit: StackFit.expand,
      children: [
        ClipRect(
          child: Transform.scale(
            scale: 1.25,
            child: ImageFiltered(
              imageFilter: ImageFilter.blur(
                sigmaX: blurSigma,
                sigmaY: blurSigma,
              ),
              child: sized,
            ),
          ),
        ),
        const ColoredBox(color: Color(0x59000000)),
      ],
    );
  }

  Widget _icon(BuildContext context, double width, double height) {
    // §1432: no song art — the source icon, large,
    // before any generic glyph.
    if (item.isRadio) {
      final String url = item.url.isNotEmpty ? item.url : item.playableUrl;
      if (url.startsWith('http')) {
        return Center(
          child: SiteFavicon(
            url: url,
            size: (width < height ? width : height) * 0.4,
            networkFallback: true,
          ),
        );
      }
    }
    return Center(
      child: Icon(
        item.isRadio
            ? Icons.radio
            : item.mediaKind == PlaylistMediaKind.video
            ? Icons.movie_outlined
            : Icons.music_note,
        color: Colors.white54,
        size: (width < height ? width : height) * 0.5,
      ),
    );
  }
}

/// §648: bar like on the exact origin account. No heart
/// (and no empty circle) when the source cannot like or
/// its exact account has no session; failure reverts
/// with a visible error instead of silence. Local items
/// keep the local Playlist favourite.
class _BarLikeButton extends StatefulWidget {
  const _BarLikeButton({super.key, required this.item, this.playback});
  final PlaylistItem item;

  /// §653: this panel/tab's own session.
  final PlaylistPlayback? playback;
  @override
  State<_BarLikeButton> createState() => _BarLikeButtonState();
}

class _BarLikeButtonState extends State<_BarLikeButton> {
  Client? _exact;
  bool _resolved = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    PostFavoriteState.instance.version.addListener(_syncShared);
    _resolve();
  }

  @override
  void dispose() {
    PostFavoriteState.instance.version.removeListener(_syncShared);
    super.dispose();
  }

  /// §650: tile/detail like fills the bar heart live.
  void _syncShared() {
    final Client? exact = _exact;
    final int? postId = widget.item.sourcePostId;
    if (exact == null || postId == null) return;
    final bool? liked = PostFavoriteState.instance.liked(
      host: exact.identity.host,
      username: exact.identity.username,
      postId: postId,
    );
    if (liked != null && liked != widget.item.liked) {
      // §653: only the playing post's heart moves.
      (widget.playback ?? PlaylistPlayback.instance).setItemLikedFor(
        widget.item,
        liked,
      );
    }
  }

  @override
  void didUpdateWidget(covariant _BarLikeButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.sourceHost != widget.item.sourceHost ||
        oldWidget.item.sourcePostId != widget.item.sourcePostId) {
      _resolved = false;
      _exact = null;
      _resolve();
    }
  }

  Future<void> _resolve() async {
    final PlaylistItem item = widget.item;
    if (item.sourcePostId == null || item.sourceHost.isEmpty) {
      if (mounted) setState(() => _resolved = true);
      return;
    }
    final Client? exact = await exactSourceClient(context, item.sourceHost);
    if (!mounted) return;
    setState(() {
      _exact = exact;
      _resolved = true;
    });
    _syncShared();
  }

  Future<void> _tap() async {
    if (_busy) return;
    final PlaylistItem item = widget.item;
    final PlaylistPlayback playback =
        widget.playback ?? PlaylistPlayback.instance;
    final bool liked = !item.liked;
    final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(
      context,
    );
    // §653: only the playing post can be liked from the
    // bar; a stale button for a previous item is inert.
    if (!playback.setItemLikedFor(item, liked)) return;
    setState(() => _busy = true);
    try {
      // §653: the queue callback captured the origin
      // account itself (several saved sessions stay
      // separate), so it goes first — but it refuses an
      // item from another host, and then the exact saved
      // session for the playing post's own source takes
      // over. Never the current mode/source account.
      bool done = false;
      if (playback.onToggleLike case final toggle?) {
        try {
          await toggle(item, liked);
          done = true;
        } on StateError catch (error) {
          if (error.message != 'wrong source') rethrow;
        }
      }
      if (!done && item.sourcePostId != null && item.sourceHost.isNotEmpty) {
        final Client? client =
            _exact ?? await exactSourceClient(context, item.sourceHost);
        if (client == null || !canShowTileFavorite(client)) {
          throw StateError('no session');
        }
        // §650: shared, idempotent state — tile/detail
        // update in real time; already-liked is success.
        await client.posts.setFavorite(item.sourcePostId!, liked: liked);
      }
      if (item.id != null && mounted) {
        try {
          await PlaylistRepository(
            database: context.read<AppStorage>().sqlite,
          ).setLiked(item.id!, liked);
        } on Object {
          // Bar/source state already updated.
        }
      }
    } on Object {
      // §653: revert only if this post is still playing.
      playback.setItemLikedFor(item, !liked);
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            item.sourceHost.isEmpty
                ? 'Could not update favourite.'
                : 'Could not like on ${item.sourceHost}. '
                      'Check that account session and try again.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final PlaylistItem item = widget.item;
    // §800: no local like for Streaming items without an
    // account-synced like.
    if ((widget.playback ?? PlaylistPlayback.instance).hideLike) {
      return const SizedBox.shrink();
    }
    final bool remote = item.sourcePostId != null && item.sourceHost.isNotEmpty;
    if (remote && !supportsPostFavorite(item.sourceHost)) {
      return const SizedBox.shrink();
    }
    if (remote &&
        _resolved &&
        (widget.playback ?? PlaylistPlayback.instance).onToggleLike == null &&
        (_exact == null || !canShowTileFavorite(_exact!))) {
      return const SizedBox.shrink();
    }
    if (remote &&
        _resolved &&
        _exact != null &&
        !canShowTileFavorite(_exact!)) {
      return const SizedBox.shrink();
    }
    return IconButton(
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 46, minHeight: 48),
      iconSize: 27,
      icon: Icon(
        item.liked ? Icons.favorite : Icons.favorite_border,
        color: item.liked ? Theme.of(context).colorScheme.primary : null,
      ),
      tooltip: item.liked ? 'Remove from favourites' : 'Add to favourites',
      onPressed: _busy ? null : _tap,
    );
  }
}

class PlaylistPlaybackBar extends StatelessWidget {
  const PlaylistPlaybackBar({
    super.key,
    this.mediaSessionSender,
    this.navigatorKey,
    this.playback,
    this.heightNotifier,
    this.mediaSession = true,
    this.hasInlineMenu = false,
  });

  /// §653: this panel/tab/window's own session; null uses
  /// the scope, then the primary instance.
  final PlaylistPlayback? playback;
  final ValueNotifier<double>? heightNotifier;

  /// §653: only the primary bar owns the system media
  /// session; split/tab bars keep theirs in-panel.
  final bool mediaSession;

  /// §968: forwarded to the expanded stage so it, like
  /// the bar §947, stays in the content area only.
  final bool hasInlineMenu;

  /// §648: shell Navigator (bar is above it in builder).
  final GlobalKey<NavigatorState>? navigatorKey;

  /// §620 test seam for the media-session payloads.
  final void Function(Map<String, Object?>? payload)? mediaSessionSender;

  @override
  Widget build(BuildContext context) {
    // §426: the bar rides in the app-shell Stack, outside
    // the Navigator, so it has no Overlay ancestor and
    // the Slider's OverlayPortal painted "No Overlay
    // widget found" under Bronies Radio. It brings its
    // own Overlay; empty areas pass taps through.
    // §648: same placement left the bar outside
    // MenuNavigatorScope too, so the expand arrow and
    // the title tap (open original post / Multimedia
    // element, exact origin, no restart) found no
    // Navigator and did nothing. Re-expose the shell
    // Navigator to every bar action.
    final PlaylistPlayback session = playback ?? PlaylistPlayback.of(context);
    final Widget inner = PlaylistPlaybackScope(
      playback: session,
      child: _BarOverlay(builder: _buildBar),
    );
    final Widget bar = mediaSession
        ? _MediaNotificationSync(
            sender: mediaSessionSender,
            playback: session,
            child: inner,
          )
        : inner;
    final GlobalKey<NavigatorState>? key = navigatorKey;
    return key == null
        ? bar
        : MenuNavigatorScope(navigatorKey: key, child: bar);
  }

  Widget _buildBar(BuildContext context) {
    // §386: the menu is ALWAYS above the player. The bar
    // rides over the Navigator, so while the drawer/menu
    // is open or unrolled it steps aside entirely (playback
    // continues) instead of covering the menu and its ☰.
    // §603: fullscreen interface hidden = bar hidden too
    // (like the menu, §453); tapping the fullscreen
    // content shows frame, menu and bar again.
    return ValueListenableBuilder<int>(
      valueListenable: fullscreenMenuHiddenCount,
      builder: (context, fullscreenHidden, _) {
        if (fullscreenHidden > 0) return const SizedBox.shrink();
        return ValueListenableBuilder<bool>(
          valueListenable: drawerExpandedSwitch,
          builder: (context, menuOpen, _) {
            if (menuOpen) return const SizedBox.shrink();
            // §633: an open options/modal menu keeps the
            // bar painted normally underneath it — hiding
            // it left a black strip where the bar was
            // (Linux screenshot). It only stops taking
            // taps while the modal is up; the menu itself
            // renders above the content as before.
            return ValueListenableBuilder<int>(
              valueListenable: modalMenuCount,
              // §731 (Okami 2026-12-19 20:10 CST: "no me
              // deja cerrar la barra"): any PopupRoute —
              // the Kick sign-in dialog included — put
              // the whole bar in IgnorePointer, so its X
              // painted but never took the tap. The bar
              // body still yields taps to the modal, but
              // the close X rides above that layer and
              // always works.
              builder: (context, modalMenus, _) {
                // §1077: a stale modal count (Navigator
                // disposed with a menu up) must not leave
                // every bar control dead — heal it after
                // this frame; a real modal stays counted.
                if (modalMenus > 0) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    ModalMenuObserver.pruneStale();
                  });
                }
                return ListenableBuilder(
                  // §1125: owners changing (covered,
                  // uncovered, enrolled) repaints who
                  // carries flecha/X even when the
                  // flag value itself does not flip.
                  listenable: Listenable.merge([
                    playbackExpanded,
                    _expandedSurfacesVersion,
                  ]),
                  builder: (context, _) {
                    final bool flag = playbackExpanded.value;
                    // §1124: layout follows a current
                    // surface, not the raw flag.
                    final bool expanded =
                        flag &&
                        _expandedLayoutActiveIn(navigatorKey?.currentState);
                    // §1058: expanded with no owner left
                    // is stranded — heal back to the
                    // collapsed bar (title + flechita + X)
                    // instead of painting controls only.
                    if (flag &&
                        !_expandedSurfaces.any(
                          (surface) => surface.isCurrent,
                        )) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (!_expandedSurfaces.any(
                          (surface) => surface.isCurrent,
                        )) {
                          playbackExpanded.value = false;
                        }
                      });
                    }
                    return Stack(
                      children: [
                        IgnorePointer(
                          ignoring: modalMenus > 0,
                          // §852 (Okami 2026-12-21 14:27 CST:
                          // «en la barra de reproducción el
                          // botón de cerrar sale asi» — an
                          // asterisk): the §731 overlay X
                          // painted over the bar's own X a few
                          // pixels off, doubling the glyph.
                          // With a modal menu up the bar hides
                          // its X (same-size placeholder, no
                          // layout jump) and the overlay X
                          // above is the only one painted.
                          child: _buildBarContent(
                            context,
                            hideClose: modalMenus > 0,
                            expanded: expanded,
                            // §1058: only the §935 page title
                            // bar carries minimize + X; every
                            // other expanded state (detail
                            // fullscreen marker, stranded flag)
                            // gets them in the bar itself.
                            expandedBarButtons:
                                expanded &&
                                !_expandedPageAliveIn(
                                  navigatorKey?.currentState,
                                ),
                          ),
                        ),
                        // §1076 (Okami 2026-12-26 11:23 CST
                        // PC, Bilibili detail): «No me esta
                        // dejando oprimir la flecha del
                        // reproductor, y esta descentrada,
                        // no esta a la misma altura que la
                        // X». With a modal menu counted the
                        // §731 overlay carried only the X
                        // (top: 0) while the flechita stayed
                        // inside the IgnorePointer bar,
                        // centered in the taller title row
                        // — lower than the X and dead to
                        // taps. The flechita rides the same
                        // overlay row now, same 40dp box,
                        // same top, always pressable; the
                        // bar hides its own copy behind a
                        // same-size placeholder (§852), so
                        // no doubled glyph. The §935 Figma
                        // page keeps its own minimize + X
                        // in its title bar (§1058), so the
                        // overlay flechita only stands in
                        // where the bar itself carries it.
                        if (modalMenus > 0)
                          Positioned(
                            right: 4,
                            top: 0,
                            // §1443 (Okami 2027-01-02
                            // 01:57 CST log): tapping
                            // this overlay flechita/X
                            // crashed Material.of in
                            // the InkResponse splash —
                            // the row is a sibling of
                            // the bar, outside its
                            // Material. It brings its
                            // own transparent one.
                            child: Material(
                              type: MaterialType.transparency,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  if (!expanded ||
                                      !_expandedPageAliveIn(
                                        navigatorKey?.currentState,
                                      ))
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      padding: EdgeInsets.zero,
                                      constraints: const BoxConstraints(
                                        minWidth: 40,
                                        minHeight: 40,
                                      ),
                                      iconSize: 26,
                                      icon: Icon(
                                        expanded
                                            ? Icons.keyboard_arrow_down
                                            : Icons.keyboard_arrow_up,
                                      ),
                                      tooltip: expanded
                                          ? context.tr('Minimize')
                                          : context.tr('Expand'),
                                      onPressed: () {
                                        if (expanded) {
                                          minimizePlaybackExpanded();
                                        } else {
                                          expandPlaybackFullscreen(
                                            context,
                                            navigator:
                                                navigatorKey?.currentState,
                                            hasInlineMenu: hasInlineMenu,
                                          );
                                        }
                                      },
                                    ),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(
                                      minWidth: 40,
                                      minHeight: 40,
                                    ),
                                    iconSize: 24,
                                    icon: const Icon(Icons.close),
                                    tooltip: context.tr('Close bar'),
                                    onPressed: () {
                                      if (expanded) {
                                        minimizePlaybackExpanded();
                                      }
                                      _closeBar(context);
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                );
              },
            );
          },
        );
      },
    );
  }

  /// §731: the X closes for real — native player and
  /// embed WebView both stop (no double audio left
  /// sounding under the next page), the session clears
  /// and a dismissed embed is not resurrected by
  /// adoption while navigating.
  void _closeBar(BuildContext context) {
    final PlaylistPlayback session = playback ?? PlaylistPlayback.of(context);
    if (!session.isEmbed && session.playerKey != null) {
      try {
        context
            .read<VideoService>()
            .getVideo(session.playerKey!, live: session.item?.isLive ?? false)
            .pause();
      } on Object {
        // Error bar path: clearing is still the close.
      }
    }
    session.clear(userStopped: true, pauseEmbed: true);
  }

  Widget _buildBarContent(
    BuildContext context, {
    bool hideClose = false,
    bool expanded = false,
    bool expandedBarButtons = false,
  }) {
    final PlaylistPlayback session = playback ?? PlaylistPlayback.of(context);
    final ValueNotifier<double> height = heightNotifier ?? playbackBarHeight;
    return ListenableBuilder(
      // §1078: also rebuild when an integrated player
      // is acquired/resolved/released, so the bar
      // re-resolves the sounding player after
      // fullscreen instead of freezing on the
      // released instance's clock.
      listenable: Listenable.merge([
        session,
        integratedPlayersVersion,
        // §1124: expanded layout follows the flag
        // and route currency, re-evaluated here on
        // every session/flag change — never a stale
        // parameter captured by the outer builder.
        // §1125: and on every owner change.
        playbackExpanded,
        _expandedSurfacesVersion,
      ]),
      builder: (context, _) {
        expanded = _expandedLayoutActiveIn(navigatorKey?.currentState);
        expandedBarButtons =
            expanded && !_expandedPageAliveIn(navigatorKey?.currentState);
        final PlaylistItem? item = session.item;
        final String? key = session.playerKey;
        // §620: media-session sync/actions live in
        // _MediaNotificationSync, mounted outside the
        // bar's hidden states.
        if (item == null || key == null) {
          // §496: nothing playing, no bottom inset.
          if (height.value != 0) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (session.item == null) height.value = 0;
            });
          }
          return const SizedBox.shrink();
        }
        // §474 corrected: Music uses the same playback
        // bar as radio, video, podcasts and streaming.
        // Okami reported the bar only activating for
        // radio/video as a bug, not as a request to hide
        // it for songs.
        // §698: an embed session has no native player —
        // the bar renders around the WebView surface in
        // the detail/fullscreen instead of handing the
        // embed URL to mpv (which never played, §683).
        final bool embed = session.isEmbed;
        VideoPlayer? player;
        try {
          if (!embed) {
            player = context.watch<VideoService>().getVideo(
              key,
              live: item.isLive,
            );
          } else {
            // §968 (Okami 2026-12-24 12:46 CST HentaiLa:
            // «no se esta reflejando la imagen en tiempo
            // real del video en la barra de
            // reproducción»): an integrated embed session
            // keeps the page URL as its key, so the bar
            // treated it as WebView-only and painted the
            // static thumbnail. The resolved native
            // player §963 is sounding — hand it to the
            // bar so its background is the live video
            // itself, every integrated source alike.
            // True WebView fallback has none and keeps
            // the thumbnail honestly.
            player = integratedPlayerForUrl(key);
          }
        } on Object {
          // §386 anti-grey: honest error bar with Stop,
          // never a full grey screen over the menu.
          // §496: it still overlays content, so it
          // reports its height like the normal bar.
          return PlaybackBarHeightReporter(
            heightNotifier: height,
            child: Material(
              elevation: 8,
              color: Theme.of(context).colorScheme.surfaceContainerHigh,
              child: SafeArea(
                top: false,
                child: ListTile(
                  leading: const Icon(Icons.error_outline),
                  title: Text(item.title, maxLines: 1),
                  subtitle: Text(context.tr('This item could not play.')),
                  // §852: same single-X rule on the
                  // error bar — the overlay X replaces it.
                  trailing: hideClose
                      ? const SizedBox(width: 40, height: 40)
                      : IconButton(
                          icon: const Icon(Icons.close),
                          tooltip: context.tr('Stop'),
                          onPressed: session.clear,
                        ),
                ),
              ),
            ),
          );
        }
        // §435 (Okami): the thick bar keeps its size
        // but its background is the playing item: the
        // song/radio/podcast image translucent at the
        // top, or the video itself when a video plays,
        // fading through a gradient into the grey of
        // the seek row at the bottom.
        final Color grey = Theme.of(context).colorScheme.surfaceContainerHigh;
        // §470: every bar control fits the existing row
        // height — compact 34dp buttons, bar never grows.
        Widget barButton({
          required IconData icon,
          required String tooltip,
          required VoidCallback? onPressed,
          Color? color,
          double iconSize = 27,
        }) => IconButton(
          // §625: the X left the controls row, so every
          // remaining control gets a bigger icon and a
          // bigger touch zone in the same bar height.
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 46, minHeight: 48),
          iconSize: iconSize,
          // §1077 (Okami 2026-12-26 11:32 CST PC):
          // «Tampoco les sale el circulito blanco
          // semitransprente al pasar el cursor encima
          // de los controles» — the bar sits over
          // artwork/blur, so the hover circle is the
          // translucent white one explicitly, never
          // the theme default lost on the dark bar
          // (and a stale modal count killed hover
          // with the taps, pruned above).
          hoverColor: Colors.white24,
          icon: Icon(icon, color: color),
          tooltip: tooltip,
          onPressed: onPressed,
        );
        final PlaylistPlayback playback = session;
        final bool hasQueue = playback.hasQueue;
        // §495: content slides underneath the floating
        // player bar (overlay, translucent) instead of the
        // bar pushing the page up. §496: the bar reports
        // its real height so scroll ends and floating
        // buttons rest just above it (Sources visible).
        return PlaybackBarHeightReporter(
          heightNotifier: height,
          child: Material(
            // §951: expanded, the bar paints NO fondo of
            // its own — controls float transparent over
            // the one general blurred background and only
            // appear/disappear (Okami 2026-12-24 10:08
            // CST). Collapsed keeps its §435 artwork bar.
            elevation: expanded ? 0 : 8,
            color: Colors.transparent,
            child: Stack(
              children: [
                // §1057 (Okami 2026-12-25 22:24 CST:
                // «sigue mostrando un blur diferente
                // que el del fondo en vez de usar el
                // mismo»): supersedes §987's blur copy
                // inside the bar — cropped to the bar
                // box at 0.6 opacity it never matched
                // the stage. Expanded, the bar paints
                // NOTHING: the reserve lifts
                // (playbackStageExpanded) and the
                // stage's one general blur (§951) runs
                // behind these transparent controls.
                if (!expanded) ...[
                  // §534: opaque grey base under the artwork —
                  // without it the page content showed through
                  // the translucent top of the bar.
                  Positioned.fill(child: ColoredBox(color: grey)),
                  Positioned.fill(
                    child: _PlaybackBarBackground(item: item, player: player),
                  ),
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          stops: const [0, 0.45, 1],
                          colors: [
                            grey.withValues(alpha: 0.45),
                            grey.withValues(alpha: 0.82),
                            grey,
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
                SafeArea(
                  top: false,
                  // §951: expanded controls read white over
                  // the blurred background.
                  child: IconTheme(
                    data: IconThemeData(color: expanded ? Colors.white : null),
                    child: DefaultTextStyle.merge(
                      style: TextStyle(
                        color: expanded ? Colors.white : null,
                        shadows: expanded
                            ? const [
                                Shadow(color: Colors.black54, blurRadius: 8),
                              ]
                            : null,
                      ),
                      // §587: fixed bar height (the height it
                      // already had on the phone) so the
                      // controls can sit in the middle of the
                      // height, between title and progress.
                      child: SizedBox(
                        // §935: expanded, the title lives in
                        // the fullscreen title bar on top;
                        // this bar is controls + timeline
                        // only, like Okami's Figma design.
                        height:
                            (expanded ? 112 : 160) *
                            MediaQuery.textScalerOf(
                              context,
                            ).scale(1).clamp(1.0, 1.25),
                        child: Column(
                          children: [
                            if (!expanded)
                              Row(
                                // §1076: flechita and X share
                                // one center line in the title
                                // row — same 40dp box, same
                                // height, never offset.
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  const SizedBox(width: 12),
                                  Expanded(
                                    // §435: tapping the song name
                                    // opens the detail of what is
                                    // playing. §558: pass the
                                    // bar's own context — it is
                                    // inside the app providers
                                    // (Client etc. live in the
                                    // MaterialApp builder, below
                                    // the Navigator), while the
                                    // Navigator's context is
                                    // outside them and reading
                                    // Client from it threw
                                    // silently, so the tap opened
                                    // nothing. The push itself
                                    // goes through the shell
                                    // Navigator (§558 in
                                    // pushResolvedPostDetail).
                                    child: InkWell(
                                      onTap: () => openPlaylistItem(
                                        context,
                                        item,
                                        startPlayback: false,
                                      ),
                                      // §469: full-height tap zone for
                                      // the name, not just the text line.
                                      child: Padding(
                                        // §602: no bottom padding —
                                        // it counted into the visual
                                        // gap under the artist and
                                        // pushed the controls off
                                        // the middle of the height.
                                        padding: const EdgeInsets.only(top: 10),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            // §585: marquee when it does
                                            // not fit — never cut with
                                            // ellipsis. §725: at normal
                                            // UI title size.
                                            _MarqueeTitle(
                                              cleanMediaSessionTitle(
                                                session.nowPlaying ??
                                                    item.title,
                                              ),
                                            ),
                                            if (session.error != null)
                                              Text(
                                                session.error!,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .bodySmall
                                                    ?.copyWith(
                                                      color: Theme.of(
                                                        context,
                                                      ).colorScheme.error,
                                                    ),
                                              )
                                            else if (session.nowPlaying != null)
                                              Text(
                                                item.title,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: Theme.of(
                                                  context,
                                                ).textTheme.bodySmall,
                                              )
                                            else if (item.artist.isNotEmpty)
                                              Text(
                                                item.artist,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: Theme.of(
                                                  context,
                                                ).textTheme.bodySmall,
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  // §625/§626: expand/minimize arrow
                                  // beside the close X, both in the
                                  // title row — never in the
                                  // controls row. §1076: while a
                                  // modal menu is counted the
                                  // overlay row carries the only
                                  // painted flechita + X (same
                                  // height, pressable); here a
                                  // same-size placeholder holds
                                  // the layout, no doubled glyph
                                  // (§852) and no dead arrow
                                  // under the IgnorePointer.
                                  if (hideClose)
                                    const SizedBox(width: 40, height: 40)
                                  else
                                    // §1125: the title row only
                                    // paints collapsed, so this
                                    // flecha always points up
                                    // and expands — never a
                                    // down arrow popping the
                                    // detail under a stranded
                                    // flag.
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      padding: EdgeInsets.zero,
                                      constraints: const BoxConstraints(
                                        minWidth: 40,
                                        minHeight: 40,
                                      ),
                                      iconSize: 26,
                                      icon: const Icon(Icons.keyboard_arrow_up),
                                      tooltip: context.tr('Expand'),
                                      onPressed: () => expandPlaybackFullscreen(
                                        context,
                                        navigator: navigatorKey?.currentState,
                                        hasInlineMenu: hasInlineMenu,
                                      ),
                                    ),
                                  // §852: placeholder while the
                                  // §731 overlay X is the one
                                  // painted (modal menu up) — two
                                  // offset X glyphs read as an
                                  // asterisk in Okami's capture.
                                  if (hideClose)
                                    const SizedBox(width: 40, height: 40)
                                  else
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      padding: EdgeInsets.zero,
                                      constraints: const BoxConstraints(
                                        minWidth: 40,
                                        minHeight: 40,
                                      ),
                                      iconSize: 24,
                                      icon: const Icon(Icons.close),
                                      tooltip: context.tr('Close bar'),
                                      // §731 supersedes §711's
                                      // dismiss-only embed X: closing
                                      // stops playback/embed/audio.
                                      onPressed: () => _closeBar(context),
                                    ),
                                  const SizedBox(width: 4),
                                ],
                              ),
                            // §522 (Okami): controls below the
                            // title, above the progress line —
                            // never beside the title.
                            // §587: "en medio" meant the middle
                            // of the height, not the width: the
                            // row spreads across the full width
                            // again (not a centered group) and
                            // sits vertically midway between
                            // the title and the progress line.
                            Expanded(
                              child: Center(
                                // §1077: every control in the
                                // row (like, bookmark, transport)
                                // gets the translucent white
                                // hover circle on PC.
                                child: IconButtonTheme(
                                  data: IconButtonThemeData(
                                    style: IconButton.styleFrom(
                                      hoverColor: Colors.white24,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceEvenly,
                                    children: [
                                      // §470: like (Playlist favourite) and
                                      // local bookmark of what is playing,
                                      // in the same row, bar unchanged.
                                      // §653: fresh exact-account
                                      // resolution per origin post;
                                      // never carry the previous
                                      // source's heart across a
                                      // mode/source switch.
                                      _BarLikeButton(
                                        key: ValueKey(
                                          'bar-like-${item.sourceHost}|'
                                          '${item.sourcePostId}|${item.id}|'
                                          '${item.playableUrl}',
                                        ),
                                        item: item,
                                        playback: session,
                                      ),
                                      LocalBookmarkButton(
                                        post: playlistItemPost(item),
                                        host: item.sourceHost.isNotEmpty
                                            ? item.sourceHost
                                            : (Uri.tryParse(
                                                    item.url,
                                                  )?.host.isNotEmpty ??
                                                  false)
                                            ? Uri.parse(item.url).host
                                            : 'fluffyhoofs',
                                        compact: true,
                                        size: 27,
                                      ),
                                      barButton(
                                        icon: Icons.skip_previous,
                                        tooltip: context.tr('Previous'),
                                        color: hasQueue
                                            ? null
                                            : Theme.of(context).disabledColor,
                                        // §635: always tappable;
                                        // a dead end explains itself
                                        // instead of looking enabled
                                        // and doing nothing.
                                        onPressed: () =>
                                            _playlistStep(context, -1),
                                      ),
                                      // §698: embed play/pause drives
                                      // the WebView surface through
                                      // the session; disabled honestly
                                      // when no surface is mounted
                                      // (desktop open-externally card).
                                      if (embed && player != null)
                                        // §1056: an integrated
                                        // embed sounds in the
                                        // native player — the bar
                                        // icon reads THAT player,
                                        // so pausing/seeking on
                                        // the detail surface and
                                        // this bar never disagree
                                        // (Hanime 10:13 vs 00:44).
                                        StreamBuilder<bool>(
                                          stream: player!.stream.playing,
                                          initialData: player.state.playing,
                                          builder: (context, snapshot) {
                                            final bool playing =
                                                snapshot.data ?? false;
                                            return barButton(
                                              icon: playing
                                                  ? Icons.pause
                                                  : Icons.play_arrow,
                                              iconSize: 34,
                                              tooltip: playing
                                                  ? 'Pause'
                                                  : 'Play',
                                              onPressed: () {
                                                // Drive the sounding
                                                // player directly and
                                                // mirror the session
                                                // flag (setEmbedPaused
                                                // alone early-returns
                                                // when the flag already
                                                // matches a stale
                                                // session state).
                                                session.embedPaused = playing;
                                                unawaited(
                                                  playing
                                                      ? player!.pause()
                                                      : player!.play(),
                                                );
                                              },
                                            );
                                          },
                                        )
                                      else if (embed)
                                        barButton(
                                          icon: session.embedPaused
                                              ? Icons.play_arrow
                                              : Icons.pause,
                                          iconSize: 34,
                                          tooltip: session.embedPaused
                                              ? 'Play'
                                              : 'Pause',
                                          color: session.hasEmbedControl
                                              ? null
                                              : Theme.of(context).disabledColor,
                                          onPressed: session.hasEmbedControl
                                              ? session.toggleEmbed
                                              : null,
                                        )
                                      else
                                        StreamBuilder<bool>(
                                          stream: player!.stream.playing,
                                          initialData: player.state.playing,
                                          builder: (context, snapshot) {
                                            final bool playing =
                                                snapshot.data ?? false;
                                            return barButton(
                                              icon: playing
                                                  ? Icons.pause
                                                  : Icons.play_arrow,
                                              iconSize: 34,
                                              tooltip: playing
                                                  ? 'Pause'
                                                  : 'Play',
                                              onPressed: () => playing
                                                  ? player!.pause()
                                                  : player!.play(),
                                            );
                                          },
                                        ),
                                      barButton(
                                        icon: Icons.skip_next,
                                        tooltip: context.tr('Next'),
                                        color: hasQueue
                                            ? null
                                            : Theme.of(context).disabledColor,
                                        onPressed: () =>
                                            _playlistStep(context, 1),
                                      ),
                                      // §698: repeat/shuffle has no
                                      // meaning for a live embed; the
                                      // slot is mute for its WebView.
                                      // §1077 (Okami 2026-12-26
                                      // 11:28 CST PC, Anikoto):
                                      // «tiene duplicado el boton de
                                      // mute, uno a lado de la linea
                                      // de reproducción y otro
                                      // arriba» — an integrated
                                      // embed already carries the
                                      // VideoBar volume beside the
                                      // timeline, so the controls
                                      // row keeps no second mute;
                                      // only a true WebView embed
                                      // (no timeline) keeps it here.
                                      if (embed && player == null)
                                        barButton(
                                          icon: session.embedMuted
                                              ? Icons.volume_off
                                              : Icons.volume_up,
                                          tooltip: session.embedMuted
                                              ? 'Unmute'
                                              : 'Mute',
                                          color: session.hasEmbedControl
                                              ? null
                                              : Theme.of(context).disabledColor,
                                          onPressed: session.hasEmbedControl
                                              ? session.toggleEmbedMuted
                                              : null,
                                        )
                                      else if (embed)
                                        // §1077: integrated embed —
                                        // mute lives beside the
                                        // timeline only; same-size
                                        // placeholder, no repeat
                                        // slot invented for embeds.
                                        const SizedBox(width: 46, height: 48)
                                      else ...[
                                        // §1459: random gets its own
                                        // button beside repeat.
                                        barButton(
                                          icon: Icons.shuffle,
                                          tooltip: playback.shuffleOn
                                              ? 'Random: on'
                                              : 'Random: off',
                                          color: playback.shuffleOn
                                              ? Theme.of(
                                                  context,
                                                ).colorScheme.primary
                                              : null,
                                          onPressed: playback.toggleShuffle,
                                        ),
                                        // §470: repeat cycles normal →
                                        // repeat queue → repeat one.
                                        barButton(
                                          icon: switch (playback.mode) {
                                            PlaylistPlaybackMode.off =>
                                              Icons.repeat,
                                            PlaylistPlaybackMode.repeatAll =>
                                              Icons.repeat,
                                            PlaylistPlaybackMode.repeatOne =>
                                              Icons.repeat_one,
                                            PlaylistPlaybackMode.shuffle =>
                                              Icons.repeat,
                                          },
                                          tooltip: switch (playback.mode) {
                                            PlaylistPlaybackMode.off =>
                                              'Mode: normal (tap for repeat)',
                                            PlaylistPlaybackMode.repeatAll =>
                                              'Mode: repeat queue',
                                            PlaylistPlaybackMode.repeatOne =>
                                              'Mode: repeat one',
                                            PlaylistPlaybackMode.shuffle =>
                                              'Mode: normal (tap for repeat)',
                                          },
                                          color:
                                              playback.mode ==
                                                  PlaylistPlaybackMode.off
                                              ? null
                                              : Theme.of(
                                                  context,
                                                ).colorScheme.primary,
                                          onPressed: playback.cycleMode,
                                        ),
                                      ],
                                      // §249/§470: a finished track advances
                                      // by mode (repeat one restarts it).
                                      // §698: embeds have no completion
                                      // event to advance on.
                                      if (!embed)
                                        StreamBuilder<bool>(
                                          stream: player!.stream.completed,
                                          builder: (context, snapshot) {
                                            if (snapshot.data == true) {
                                              WidgetsBinding.instance
                                                  .addPostFrameCallback((_) {
                                                    if (!context.mounted ||
                                                        !playback
                                                            .claimCompletion()) {
                                                      return;
                                                    }
                                                    if (playback.mode ==
                                                        PlaylistPlaybackMode
                                                            .repeatOne) {
                                                      unawaited(
                                                        player!
                                                            .seek(Duration.zero)
                                                            .then(
                                                              (_) => player!
                                                                  .play(),
                                                            ),
                                                      );
                                                      return;
                                                    }
                                                    final int? next = playback
                                                        .completionIndex();
                                                    Logger('Playback').info(
                                                      'Playback leg=completion '
                                                      'mode=${playback.mode.name} '
                                                      'shuffle=${playback.shuffleOn} '
                                                      'index=${playback.queueIndex} '
                                                      'queue=${playback.queue.length} '
                                                      'next=$next',
                                                    );
                                                    if (next != null &&
                                                        next <
                                                            playback
                                                                .queue
                                                                .length) {
                                                      unawaited(
                                                        playQueueIndexAt(
                                                          context,
                                                          next,
                                                        ),
                                                      );
                                                    } else if (playback
                                                            .queueLoader !=
                                                        null) {
                                                      // §624: page the
                                                      // context at the end.
                                                      unawaited(
                                                        playlistStep(
                                                          context,
                                                          1,
                                                          autoAdvance: true,
                                                        ),
                                                      );
                                                    }
                                                  });
                                            }
                                            return const SizedBox.shrink();
                                          },
                                        ),
                                      // §1058 (Okami 2026-12-25
                                      // 22:25 CST): «Se perdio el
                                      // boton de cerrar y el de
                                      // flechita» — expanded
                                      // without the §935 title
                                      // bar, the bar carries
                                      // both itself, compact so
                                      // the row still fits the
                                      // phone beside the rail.
                                      if (expandedBarButtons) ...[
                                        // §1076: modal counted —
                                        // the overlay row paints
                                        // the only flechita + X;
                                        // placeholder here, no
                                        // doubled/dead glyph.
                                        if (hideClose)
                                          const SizedBox(width: 40, height: 48)
                                        else
                                          IconButton(
                                            visualDensity:
                                                VisualDensity.compact,
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints(
                                              minWidth: 40,
                                              minHeight: 48,
                                            ),
                                            iconSize: 26,
                                            icon: const Icon(
                                              Icons.keyboard_arrow_down,
                                            ),
                                            tooltip: context.tr('Minimize'),
                                            onPressed: minimizePlaybackExpanded,
                                          ),
                                        if (hideClose)
                                          const SizedBox(width: 40, height: 48)
                                        else
                                          IconButton(
                                            visualDensity:
                                                VisualDensity.compact,
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints(
                                              minWidth: 40,
                                              minHeight: 48,
                                            ),
                                            iconSize: 24,
                                            icon: const Icon(Icons.close),
                                            tooltip: context.tr('Close bar'),
                                            onPressed: () {
                                              minimizePlaybackExpanded();
                                              _closeBar(context);
                                            },
                                          ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            // §602: the outer SafeArea already
                            // handles every inset. VideoBar's own
                            // SafeArea must see none of them:
                            // §587 removed only the bottom inset,
                            // so the status-bar (top) inset was
                            // added inside the bar above the
                            // progress row, shrinking the
                            // Expanded controls area and pinning
                            // the controls under the artist with
                            // a big empty gap down to the
                            // progress line (Okami's phone shot).
                            // §698: a live embed has no seekable
                            // position to show; its bottom row is
                            // the LIVE/host line instead of a
                            // fake progress bar.
                            // §963: an integrated episode
                            // session is embed-keyed but
                            // sounds in the native player —
                            // its bar row is the real
                            // time/timeline, not host only.
                            if (embed && integratedPlayerForUrl(key) != null)
                              MediaQuery.removePadding(
                                context: context,
                                removeLeft: true,
                                removeTop: true,
                                removeRight: true,
                                removeBottom: true,
                                child: VideoBar(
                                  // §1221: fresh state per
                                  // sounding player instance —
                                  // after enroll the bar never
                                  // keeps the released player's
                                  // frozen position/playing.
                                  key: ObjectKey(integratedPlayerForUrl(key)!),
                                  player: integratedPlayerForUrl(key)!,
                                  showFullscreen: false,
                                  foregroundColor: expanded
                                      ? Colors.white
                                      : null,
                                ),
                              )
                            else if (embed)
                              SizedBox(
                                height: 40,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                  ),
                                  child: Row(
                                    children: [
                                      // §726: same accent LiveBadge
                                      // as the cards, not red.
                                      if (playbackEmbedIsLive(item, key))
                                        const LiveBadge()
                                      else
                                        const Icon(
                                          Icons.ondemand_video_outlined,
                                          size: 20,
                                        ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(
                                          item.sourceHost.isNotEmpty
                                              ? item.sourceHost
                                              : (Uri.tryParse(key)?.host ?? ''),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(
                                            context,
                                          ).textTheme.bodySmall,
                                        ),
                                      ),
                                      if (session.embedPaused)
                                        Text(
                                          context.tr('Paused'),
                                          style: Theme.of(
                                            context,
                                          ).textTheme.bodySmall,
                                        ),
                                    ],
                                  ),
                                ),
                              )
                            else
                              MediaQuery.removePadding(
                                context: context,
                                removeLeft: true,
                                removeTop: true,
                                removeRight: true,
                                removeBottom: true,
                                child: VideoBar(
                                  key: ObjectKey(player),
                                  player: player!,
                                  showFullscreen: false,
                                  foregroundColor: expanded
                                      ? Colors.white
                                      : null,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// §435: translucent background of the playback bar: the
/// video itself while a video plays; otherwise the
/// song/radio/podcast cover (manual/embedded file first,
/// then the thumbnail image — never a media file painted
/// as an image). No cover = plain grey under the gradient.
class _PlaybackBarBackground extends StatelessWidget {
  const _PlaybackBarBackground({required this.item, required this.player});

  final PlaylistItem item;

  /// §698: null for an embed session — its thumbnail is
  /// the bar background, never a native video surface.
  final VideoPlayer? player;

  @override
  Widget build(BuildContext context) {
    final Widget? media;
    // §1432: a radio stream with a video track paints
    // the live video in the bar like a video item;
    // audio-only radio falls to song art/source icon.
    if ((item.isVideo ||
            (item.isRadio &&
                player != null &&
                ((player!.state.videoParams.dw ?? 0) > 0))) &&
        player != null) {
      media = StreamBuilder<bool>(
        stream: player!.initialized,
        initialData: player!.isInitialized,
        builder: (context, snapshot) {
          if (!(snapshot.data ?? false)) return const SizedBox.shrink();
          return LeasedVideo(
            player: player!,
            fill: Colors.transparent,
            controls: null,
            // §525: videos keep sounding in the
            // background when leaving the app, like
            // songs (media_kit pauses video surfaces
            // on background by default).
            pauseUponEnteringBackgroundMode: false,
            // §636: the bar background covers the whole
            // bar width/height like the song cover image
            // below — contain left a vertical strip in
            // the middle of the bar (phone screenshot).
            fit: BoxFit.cover,
            alignment: Alignment.topCenter,
          );
        },
      );
    } else if (item.coverPath.isNotEmpty) {
      media = Image.file(
        File(item.coverPath),
        fit: BoxFit.cover,
        alignment: Alignment.topCenter,
        errorBuilder: (context, error, stackTrace) => const SizedBox.shrink(),
      );
    } else if (item.thumbnailUrl.isNotEmpty &&
        !item.thumbnailUrl.startsWith('http') &&
        !manualThumbnailIsMediaFile(item.thumbnailUrl)) {
      // §524: local cover file recorded as thumbnail.
      media = Image.file(
        File(item.thumbnailUrl),
        fit: BoxFit.cover,
        alignment: Alignment.topCenter,
        errorBuilder: (context, error, stackTrace) => const SizedBox.shrink(),
      );
    } else if (item.thumbnailUrl.isNotEmpty &&
        !manualThumbnailIsMediaFile(item.thumbnailUrl)) {
      media = CachedNetworkImage(
        imageUrl: item.thumbnailUrl,
        fit: BoxFit.cover,
        alignment: Alignment.topCenter,
        errorWidget: (context, url, error) => const SizedBox.shrink(),
      );
    } else {
      media = null;
    }
    if (media == null) return const SizedBox.shrink();
    return IgnorePointer(child: Opacity(opacity: 0.6, child: media));
  }
}

/// §426: minimal Overlay host for the app-shell playback
/// bar (see [PlaylistPlaybackBar]).
class _BarOverlay extends StatefulWidget {
  const _BarOverlay({required this.builder});

  final WidgetBuilder builder;

  @override
  State<_BarOverlay> createState() => _BarOverlayState();
}

class _BarOverlayState extends State<_BarOverlay> {
  late final OverlayEntry _entry = OverlayEntry(
    canSizeOverlay: true,
    // §648: never size/absorb the whole screen — the
    // fullscreen tap-pause and drag-minimize under the
    // bar were swallowed by this overlay entry.
    builder: (context) => Align(
      alignment: Alignment.bottomCenter,
      heightFactor: 1,
      child: SizedBox(width: double.infinity, child: widget.builder(context)),
    ),
  );

  @override
  void didUpdateWidget(covariant _BarOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    _entry.markNeedsBuild();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _entry.markNeedsBuild();
  }

  @override
  Widget build(BuildContext context) => Overlay(initialEntries: [_entry]);
}

/// §320/§368 add selector: File / URL / Post / Radio,
/// one + in the Playlist app bar (root and folders).
class PlaylistAddMenuSheet extends StatelessWidget {
  const PlaylistAddMenuSheet({
    super.key,
    required this.onFile,
    required this.onUrl,
    required this.onPost,
    required this.onRadio,
    required this.onPodcast,
    required this.onStreaming,
    this.onManual,
    this.radioOnly = false,
  });

  final VoidCallback onFile;
  final VoidCallback onUrl;
  final VoidCallback onPost;
  final VoidCallback onRadio;
  final VoidCallback onPodcast;
  final VoidCallback onStreaming;

  /// §408: Add manually (Creator dialog reused, no Medio,
  /// Audio/Video/Radio/Streaming buttons). When set, it
  /// replaces the separate File/URL/Radio/Streaming rows.
  final VoidCallback? onManual;

  /// §400: in the Radio section the + offers only File/URL
  /// (URL = station stream or player page, resolved).
  final bool radioOnly;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (onManual != null)
            ListTile(
              leading: const Icon(Icons.add_circle_outline),
              title: Text(context.tr('Add manually')),
              subtitle: Text(
                context.tr(
                  'Audio, video, radio, podcast or streaming by URL or file',
                ),
              ),
              onTap: onManual,
            ),
          if (onManual == null)
            ListTile(
              leading: const Icon(Icons.audio_file_outlined),
              title: Text(context.tr('File')),
              subtitle: Text(
                context.tr(
                  'Audio or video file from this device, with its embedded cover',
                ),
              ),
              onTap: onFile,
            ),
          if (onManual == null)
            ListTile(
              leading: const Icon(Icons.link),
              title: const Text('URL'),
              subtitle: Text(
                radioOnly
                    ? 'Station stream URL or player page link'
                    : 'Direct audio/video link, YouTube or Vimeo',
              ),
              onTap: onUrl,
            ),
          if (!radioOnly)
            ListTile(
              leading: const Icon(Icons.queue_music),
              title: Text(context.tr('Post')),
              subtitle: Text(
                context.tr('Audio/video post from a Gallery source'),
              ),
              onTap: onPost,
            ),
          if (!radioOnly && onManual == null)
            ListTile(
              leading: const Icon(Icons.radio),
              title: const Text('Radio'),
              subtitle: Text(
                context.tr(
                  'Live stream URL with your own station name and logo',
                ),
              ),
              onTap: onRadio,
            ),
          if (!radioOnly && onManual == null)
            ListTile(
              leading: const Icon(Icons.podcasts_outlined),
              title: const Text('Podcast'),
              subtitle: Text(context.tr('Podcast episode by URL or file')),
              onTap: onPodcast,
            ),
          if (!radioOnly && onManual == null)
            ListTile(
              leading: const Icon(Icons.live_tv),
              title: const Text('Streaming'),
              subtitle: Text(
                context.tr('Video stream URL with your own name and logo'),
              ),
              onTap: onStreaming,
            ),
        ],
      ),
    );
  }
}

/// §367: Play / Shuffle for the section, folder and
/// filter currently on screen. Disabled when the visible
/// queue has nothing directly playable.
class PlaylistPlayShuffleButtons extends StatelessWidget {
  const PlaylistPlayShuffleButtons({
    super.key,
    required this.queue,
    required this.onPlay,
  });

  final List<PlaylistItem> queue;
  final void Function(bool shuffle) onPlay;

  @override
  Widget build(BuildContext context) {
    final bool enabled = queue.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
      child: Row(
        children: [
          Expanded(
            child: FilledButton.icon(
              key: const ValueKey('playlist-play-visible'),
              icon: const Icon(Icons.play_arrow),
              label: Text(context.tr('Play')),
              onPressed: enabled ? () => onPlay(false) : null,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: OutlinedButton.icon(
              key: const ValueKey('playlist-shuffle-visible'),
              icon: const Icon(Icons.shuffle),
              label: Text(context.tr('Shuffle')),
              onPressed: enabled ? () => onPlay(true) : null,
            ),
          ),
        ],
      ),
    );
  }
}

/// §368: root Playlist sections. Radio is its own
/// section, not folded into Audio.
/// §369: Multimedia categories. Music/Video/Radio/
/// Streaming are drawer categories in their own mode, not
/// segmented buttons; Favourites, History and Watch Later
/// sit beside them like Feeds.
enum PlaylistSection {
  audio,
  video,
  radio,
  podcast,
  streaming,
  favourites,
  history,
  watchLater,
}

extension PlaylistSectionLabel on PlaylistSection {
  String get label => switch (this) {
    PlaylistSection.audio => 'Music',
    PlaylistSection.video => 'Video',
    PlaylistSection.radio => 'Radio',
    PlaylistSection.podcast => 'Podcasts',
    PlaylistSection.streaming => 'Streaming',
    PlaylistSection.favourites => 'Favourites',
    PlaylistSection.history => 'History',
    PlaylistSection.watchLater => 'Watch Later',
  };
}

/// §383: recent items per Multimedia section for the
/// mode Home. Same section rules as the category pages:
/// Music excludes radio/streaming, Video excludes
/// streaming, marks span every folder, History orders by
/// last playback, the rest by newest added. NSFW items
/// hide with the switch off. Capped per section.
Map<PlaylistSection, List<PlaylistItem>> multimediaHomeSections(
  List<PlaylistItem> items, {
  required bool hideNsfw,
  int cap = 6,
  bool streamingMode = false,
}) {
  final List<PlaylistItem> visible = [
    for (final PlaylistItem item in items)
      if (!hideNsfw || !item.nsfw) item,
  ];
  List<PlaylistItem> recent(bool Function(PlaylistItem) test) {
    final List<PlaylistItem> list = visible.where(test).toList()
      ..sort((a, b) {
        final DateTime? da = a.createdAt;
        final DateTime? db = b.createdAt;
        if (da == null && db == null) return (b.id ?? 0).compareTo(a.id ?? 0);
        if (da == null) return 1;
        if (db == null) return -1;
        return db.compareTo(da);
      });
    return list.take(cap).toList();
  }

  bool inMode(PlaylistItem item) => item.isStreaming == streamingMode;
  final List<PlaylistItem> history =
      visible.where((i) => i.lastPlayedAt != null && inMode(i)).toList()
        ..sort((a, b) => b.lastPlayedAt!.compareTo(a.lastPlayedAt!));
  return {
    PlaylistSection.audio: recent(
      (i) => !i.isVideo && !i.isRadio && !i.isPodcast && !i.isStreaming,
    ),
    PlaylistSection.video: recent((i) => i.isVideo && !i.isStreaming),
    PlaylistSection.radio: recent((i) => i.isRadio),
    PlaylistSection.podcast: recent((i) => i.isPodcast),
    PlaylistSection.streaming: recent((i) => i.isStreaming),
    PlaylistSection.favourites: recent((i) => i.liked && inMode(i)),
    PlaylistSection.history: history.take(cap).toList(),
    PlaylistSection.watchLater: recent((i) => i.watchLater && inMode(i)),
  };
}

/// §383 Multimedia Home: like every mode home except
/// Gallery/Feeds, it shows the recent items of each of
/// its sections instead of opening on Music alone, and
/// the app bar carries the mode name plus Home. Local
/// sections show their recent grid (empty ones hide);
/// New Submissions, Timeline and Gallery Favourites are
/// Gallery-fed, so their recent entry opens the section
/// page that loads them with its session/NSFW rules.

/// §413 Multimedia Home "+" menu, same unified design as
/// Fiction/Creator: choosing a section opens it with its
/// add menu already open.
Future<void> showAddMultimediaMenu(
  BuildContext context, {
  bool streamingMode = false,
}) async {
  final String? choice = await showHomeAddMenu(
    context,
    title: context.tr(streamingMode ? 'Add to Streaming' : 'Add to Multimedia'),
    entries: streamingMode
        ? [
            HomeAddEntry(
              value: 'streaming',
              icon: Icons.live_tv,
              title: 'Streaming',
              subtitle: context.tr(
                'Add a live stream with your own name and logo',
              ),
            ),
          ]
        : [
            HomeAddEntry(
              value: 'audio',
              icon: Icons.music_note,
              title: context.tr('Music'),
              subtitle: context.tr(
                'Add a song manually, by file, link or post',
              ),
            ),
            HomeAddEntry(
              value: 'video',
              icon: Icons.play_circle_outline,
              title: 'Video',
              subtitle: context.tr(
                'Add a video manually, by file, link or post',
              ),
            ),
            HomeAddEntry(
              value: 'radio',
              icon: Icons.radio,
              title: 'Radio',
              subtitle: context.tr(
                'Add a radio station by stream or player URL',
              ),
            ),
            HomeAddEntry(
              value: 'podcast',
              icon: Icons.podcasts_outlined,
              title: 'Podcasts',
              subtitle: context.tr(
                'Add a podcast episode manually, by file or link',
              ),
            ),
          ],
  );
  if (choice == null || !context.mounted) return;
  final PlaylistSection section = PlaylistSection.values.firstWhere(
    (s) => s.name == choice,
  );
  await Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => PlaylistPage(
        title: section.label,
        initialSection: section,
        autoAdd: true,
        streamingMode: streamingMode,
      ),
    ),
  );
}

class MultimediaHomePage extends StatefulWidget {
  const MultimediaHomePage({
    super.key,
    this.streamingMode = false,
    this.onOpenNewSubmissions,
    this.onOpenTimeline,
    this.onOpenGalleryFavourites,
  });

  /// §707: Streaming variant of the Multimedia Home.
  final bool streamingMode;
  final VoidCallback? onOpenNewSubmissions;
  final VoidCallback? onOpenTimeline;
  final VoidCallback? onOpenGalleryFavourites;

  @override
  State<MultimediaHomePage> createState() => _MultimediaHomePageState();
}

class _MultimediaHomePageState extends State<MultimediaHomePage> {
  late final PlaylistRepository _repository = PlaylistRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late Future<List<PlaylistItem>> _future = _repository.allItems();

  // §671: Home is Personal, so its search is local —
  // title/artist/tag over the personal folder only,
  // never a Gallery account query.
  bool _searchOpen = false;
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    PlaylistRepository.version.addListener(_refresh);
    // §464: NSFW filter applies live in Multimedia.
    nsfwHiddenSwitch.addListener(_refresh);
  }

  @override
  void dispose() {
    PlaylistRepository.version.removeListener(_refresh);
    nsfwHiddenSwitch.removeListener(_refresh);
    _searchController.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) {
      setState(() {
        _future = _repository.allItems();
      });
    }
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() {
      _searchQuery = '';
      _searchOpen = false;
    });
  }

  void _openSection(PlaylistSection section) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PlaylistPage(
          title: section.label,
          initialSection: section,
          streamingMode: widget.streamingMode,
        ),
      ),
    );
  }

  void _play(PlaylistItem item, [List<PlaylistItem> sectionItems = const []]) {
    // §624: queue = this section's visible items, same
    // kind, in visible order.
    // §654: same queue rule as the Radio section —
    // live radio/streaming never enters a queue (Home
    // queued other stations, so Bronies Radio could
    // step/reconnect away into silence while the
    // section played it fine).
    final List<PlaylistItem> queue = [
      for (final PlaylistItem candidate in sectionItems)
        if (candidate.mediaKind == item.mediaKind &&
            !candidate.isRadio &&
            !candidate.isStreaming &&
            playlistItemDirectlyPlayable(candidate))
          candidate,
    ];
    unawaited(
      openPlaylistItem(
        context,
        item,
        queue: queue,
        queueIndex: queue.indexWhere(
          (candidate) =>
              candidate.id == item.id &&
              candidate.playableUrl == item.playableUrl,
        ),
        markPlayed: item.id == null
            ? null
            : () => unawaited(_repository.markPlayed(item.id!)),
      ),
    );
  }

  IconData _sectionIcon(PlaylistSection section) => switch (section) {
    PlaylistSection.audio => Icons.music_note,
    PlaylistSection.video => Icons.play_circle_outline,
    PlaylistSection.radio => Icons.radio,
    PlaylistSection.podcast => Icons.podcasts_outlined,
    PlaylistSection.streaming => Icons.live_tv,
    PlaylistSection.favourites => Icons.favorite,
    PlaylistSection.history => Icons.history,
    PlaylistSection.watchLater => Icons.watch_later,
  };

  Widget _header(
    BuildContext context,
    IconData icon,
    String title,
    VoidCallback? onSeeAll,
  ) => HomeSectionHeader(icon: icon, title: title, onSeeAll: onSeeAll);

  Widget _remoteEntry(
    BuildContext context,
    IconData icon,
    String title,
    String subtitle,
    VoidCallback? onTap,
  ) {
    return Card(
      child: ListTile(
        leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool hideNsfw = context.watch<Settings>().hideNsfwPublished.value;
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: Text(
            context.tr(
              widget.streamingMode ? 'Streaming Home' : 'Multimedia Home',
            ),
          ),
          // §428: sources button at the top of Multimedia
          // Home too, same bottom sheet as the sections
          // (§427) — it was only inside the sections.
          actions: [
            // §709: search bubble below, no top magnifier.
            MultimediaSourcesButton(
              personal: true,
              allowedCategories: widget.streamingMode
                  ? streamingModeCategories
                  : multimediaModeCategories,
            ),
          ],
        ),
      ),
      drawer: routerDrawerFor(context),
      // §413: Multimedia Home gets the same "+" as Fiction/
      // Creator Home, with the unified Home add menu.
      // §709: yellow search bubble above the "+" bubble.
      floatingActionButton: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          MultimediaSearchFab(
            active: _searchQuery.trim().isNotEmpty,
            onPressed: () => setState(() => _searchOpen = !_searchOpen),
          ),
          const SizedBox(height: 12),
          HomeAddFab(
            tooltip: context.tr(
              widget.streamingMode ? 'Add to Streaming' : 'Add to Multimedia',
            ),
            onPressed: () => showAddMultimediaMenu(
              context,
              streamingMode: widget.streamingMode,
            ),
          ),
        ],
      ),
      // §669: silent refresh, same as Fiction/Creator Home.
      body: KeepLastDataFutureBuilder<List<PlaylistItem>>(
        future: _future,
        builder: (context, allItems) {
          final List<PlaylistItem> items = _searchQuery.trim().isEmpty
              ? allItems
              : [
                  for (final PlaylistItem item in allItems)
                    if (playlistItemMatches(item, _searchQuery)) item,
                ];
          final Map<PlaylistSection, List<PlaylistItem>> sections =
              multimediaHomeSections(
                items,
                hideNsfw: hideNsfw,
                streamingMode: widget.streamingMode,
              );
          final List<PlaylistSection> order = widget.streamingMode
              ? const [PlaylistSection.streaming]
              : const [
                  PlaylistSection.audio,
                  PlaylistSection.video,
                  PlaylistSection.radio,
                  PlaylistSection.podcast,
                ];
          const List<PlaylistSection> marks = [
            PlaylistSection.favourites,
            PlaylistSection.history,
            PlaylistSection.watchLater,
          ];
          Widget sectionBlock(PlaylistSection section) {
            final List<PlaylistItem> items = sections[section]!;
            if (items.isEmpty) return const SizedBox.shrink();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _header(
                  context,
                  _sectionIcon(section),
                  section.label,
                  () => _openSection(section),
                ),
                const SizedBox(height: 8),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: customGridDelegate(
                    context,
                    aspectRatio: 0.78,
                    spacing: 10,
                  ),
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final PlaylistItem item = items[index];
                    return _PlaylistTile(
                      icon: item.isStreaming
                          ? Icons.live_tv
                          : item.isPodcast
                          ? Icons.podcasts_outlined
                          : item.isRadio
                          ? Icons.radio
                          : item.isVideo
                          ? Icons.play_circle_outline
                          : Icons.music_note,
                      title: item.title,
                      subtitle: [
                        if (item.artist.isNotEmpty) item.artist,
                        switch (item.sourceKind) {
                          PlaylistSourceKind.gallery => item.sourceHost,
                          PlaylistSourceKind.file => 'File',
                          PlaylistSourceKind.link => 'Link',
                          PlaylistSourceKind.radio => 'Radio',
                          PlaylistSourceKind.podcast => 'Podcast',
                          PlaylistSourceKind.streaming => 'Streaming',
                        },
                      ].where((part) => part.isNotEmpty).join(' • '),
                      thumbnailUrl: item.thumbnailUrl,
                      coverPath: item.coverPath,
                      liked: item.liked,
                      onLike: item.id == null
                          ? null
                          : () => _repository.setLiked(item.id!, !item.liked),
                      onTap: () => _play(item, items),
                      onMenu: () => _openSection(section),
                    );
                  },
                ),
                const SizedBox(height: 24),
              ],
            );
          }

          final bool anyLocal = [
            ...order,
            ...marks,
          ].any((section) => sections[section]!.isNotEmpty);
          return ListView(
            key: const PageStorageKey('multimedia-home'),
            padding: const EdgeInsets.all(12),
            children: [
              if (_searchOpen)
                MultimediaSearchBar(
                  controller: _searchController,
                  hint: widget.streamingMode
                      ? 'Search your Streaming'
                      : 'Search your Multimedia',
                  onSubmitted: (value) =>
                      setState(() => _searchQuery = value.trim()),
                  onClear: _clearSearch,
                ),
              if (_searchQuery.trim().isNotEmpty && items.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    context.tr('No results for this search.'),
                    textAlign: TextAlign.center,
                  ),
                ),
              // §472/§505: no Currently Playing on
              // Multimedia Home or Playlist; bar only.
              // §416: quantities use the shared At a glance
              // design (accent icon, count, selectable):
              // Music, Video, Radio, Streaming.
              HomeSectionHeader(
                icon: Icons.dashboard_outlined,
                title: context.tr('At a glance'),
              ),
              const SizedBox(height: 8),
              HomeCountGrid(
                // §429: five Multimedia sections in one
                // mobile row (Music/Video/Radio/Podcasts/
                // Streaming), like Creator's one row.
                mobileColumns: order.length,
                cards: [
                  for (final PlaylistSection section in order)
                    HomeCountCard(
                      icon: _sectionIcon(section),
                      label: section.label,
                      count: items
                          .where(
                            (item) =>
                                (!hideNsfw || !item.nsfw) &&
                                switch (section) {
                                  PlaylistSection.audio =>
                                    !item.isVideo &&
                                        !item.isRadio &&
                                        !item.isPodcast &&
                                        !item.isStreaming,
                                  PlaylistSection.video =>
                                    item.isVideo && !item.isStreaming,
                                  PlaylistSection.radio => item.isRadio,
                                  PlaylistSection.podcast => item.isPodcast,
                                  PlaylistSection.streaming => item.isStreaming,
                                  _ => false,
                                },
                          )
                          .length,
                      onTap: () => _openSection(section),
                    ),
                ],
              ),
              // §674: pinned sources shortcut cards.
              PinnedMultimediaSources(
                allowedCategories: widget.streamingMode
                    ? streamingModeCategories
                    : multimediaModeCategories,
              ),
              if (!anyLocal)
                PlaylistEmptyState(
                  icon: Icons.library_music_outlined,
                  title: 'No music or video yet',
                  body:
                      'Add a song or video from a file, a URL or a Gallery source post.',
                  buttonLabel: 'Add music',
                  onAdd: () => showAddMultimediaMenu(
                    context,
                    streamingMode: widget.streamingMode,
                  ),
                ),
              const SizedBox(height: 24),
              for (final PlaylistSection section in order)
                sectionBlock(section),
              if (!widget.streamingMode) ...[
                _header(context, Icons.fiber_new, 'New Submissions', null),
                const SizedBox(height: 8),
                _remoteEntry(
                  context,
                  Icons.fiber_new,
                  'Recent music & video',
                  'Newest from your Gallery subscriptions',
                  widget.onOpenNewSubmissions,
                ),
                const SizedBox(height: 12),
                _remoteEntry(
                  context,
                  Icons.feed,
                  'Timeline',
                  'Music & video from followed artists and tags',
                  widget.onOpenTimeline,
                ),
                const SizedBox(height: 12),
                _remoteEntry(
                  context,
                  Icons.favorite_border,
                  'Gallery Favourites & Bookmarks',
                  'Liked music & video from your Gallery sources',
                  widget.onOpenGalleryFavourites,
                ),
              ],
              const SizedBox(height: 24),
              for (final PlaylistSection section in marks)
                sectionBlock(section),
              if (!anyLocal)
                Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    context.tr(
                      'Nothing in Multimedia yet. Add music, video, radio, podcast or a stream from its section, and the recent items of every section appear here.',
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// §606/§607: shared local-file import for Playlist /
/// Multimedia — used by the file picker AND by external
/// drag & drop from the desktop. Any audio/video imports
/// (extension or magic bytes, FLAC included); each file is
/// copied in, embedded cover extracted, and a failure is
/// counted and reported, never a silent disappearance.
typedef PlaylistImportResult = ({
  int added,
  int skipped,
  int failed,
  Set<PlaylistMediaKind> kinds,
});

Future<PlaylistImportResult> importPlaylistFiles(
  PlaylistRepository repository,
  List<({String name, String? path, List<int>? bytes})> files, {
  int? folderId,
}) async {
  final Directory dir = Directory(
    p.join(
      (await getApplicationSupportDirectory()).path,
      'studio_playlist_files',
    ),
  );
  if (!dir.existsSync()) await dir.create(recursive: true);
  int added = 0;
  int skipped = 0;
  int failed = 0;
  final Set<PlaylistMediaKind> kinds = {};
  for (final file in files) {
    try {
      PlaylistMediaKind? kind = playlistMediaKindFor(file.name);
      if (kind == null && file.path != null) {
        kind = await playlistMediaKindForFile(file.path!);
      }
      if (kind == null && file.bytes != null && file.bytes!.length >= 4) {
        kind = playlistMediaKindForMagic(file.bytes!.take(16).toList());
      }
      if (kind == null) {
        skipped++;
        continue;
      }
      final String safe = file.name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
      final String stored = p.join(
        dir.path,
        '${DateTime.now().microsecondsSinceEpoch}_$safe',
      );
      if (file.bytes != null) {
        await File(stored).writeAsBytes(file.bytes!);
      } else if (file.path != null) {
        await File(file.path!).copy(stored);
      } else {
        failed++;
        continue;
      }
      final String cover =
          await saveEmbeddedMediaCover(
            stored,
            video: kind == PlaylistMediaKind.video,
          ) ??
          '';
      await repository.addItem(
        PlaylistItem(
          folderId: folderId,
          title: p.basenameWithoutExtension(file.name),
          mediaKind: kind,
          sourceKind: PlaylistSourceKind.file,
          filePath: stored,
          coverPath: cover,
        ),
      );
      added++;
      kinds.add(kind);
    } on Object {
      failed++;
    }
  }
  return (added: added, skipped: skipped, failed: failed, kinds: kinds);
}

String playlistImportMessage(PlaylistImportResult result) {
  final List<String> notes = [
    if (result.skipped > 0) '${result.skipped} skipped: not audio/video',
    if (result.failed > 0) '${result.failed} could not be imported',
  ];
  final String suffix = notes.isEmpty ? '' : ' (${notes.join('; ')})';
  return result.added > 0
      ? 'Added ${result.added} to Playlist$suffix'
      : 'No audio or video files were added$suffix.';
}

/// §606: external desktop drop entry point. Audio/video
/// files import into Playlist/Multimedia; anything else
/// is rejected honestly in the returned message.
Future<String> importExternalFiles(
  BuildContext context,
  List<String> paths,
) async {
  final PlaylistRepository repository = PlaylistRepository(
    database: context.read<AppStorage>().sqlite,
  );
  final PlaylistImportResult result = await importPlaylistFiles(repository, [
    for (final String path in paths)
      (name: p.basename(path), path: path, bytes: null),
  ]);
  return playlistImportMessage(result);
}

/// §610: Multimedia empty state, same design as Feeds
/// ("No feeds yet" + Add a feed): icon, title, body and a
/// filled add button opening the existing "+" menu —
/// Music had no button at all when empty (Heronite test).
class PlaylistEmptyState extends StatelessWidget {
  const PlaylistEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    this.buttonLabel,
    this.onAdd,
  });

  final IconData icon;
  final String title;
  final String body;
  final String? buttonLabel;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48),
            const SizedBox(height: 16),
            Text(
              context.tr(title),
              style: const TextStyle(fontSize: 20),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(context.tr(body), textAlign: TextAlign.center),
            if (buttonLabel != null && onAdd != null) ...[
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: onAdd,
                icon: const Icon(Icons.add),
                label: Text(context.tr(buttonLabel!)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// §610: per-section empty copy + add button. Favourites/
/// History/Watch Later keep guidance without a button
/// (nothing to add directly there).
({IconData icon, String title, String body, String? button})
playlistSectionEmpty(PlaylistSection section) => switch (section) {
  PlaylistSection.audio => (
    icon: Icons.library_music_outlined,
    title: 'No music yet',
    body: 'Add a song from a file, a URL or a Gallery source post.',
    button: 'Add music',
  ),
  PlaylistSection.video => (
    icon: Icons.video_library_outlined,
    title: 'No videos yet',
    body: 'Add a video from a file, a URL or a Gallery source post.',
    button: 'Add video',
  ),
  PlaylistSection.radio => (
    icon: Icons.radio_outlined,
    title: 'No radio stations yet',
    body: 'Add a station by its stream URL or player page link.',
    button: 'Add radio station',
  ),
  PlaylistSection.podcast => (
    icon: Icons.podcasts_outlined,
    title: 'No podcasts yet',
    body: 'Add a podcast episode by URL or file.',
    button: 'Add podcast',
  ),
  PlaylistSection.streaming => (
    icon: Icons.live_tv_outlined,
    title: 'No streaming yet',
    body: 'Add a video stream URL with your own name and logo.',
    button: 'Add streaming',
  ),
  PlaylistSection.favourites => (
    icon: Icons.favorite_border,
    title: 'No favourites yet',
    body: 'Tap the heart on a song, video, radio, podcast or stream.',
    button: null,
  ),
  PlaylistSection.history => (
    icon: Icons.history,
    title: 'Nothing played yet',
    body: 'What you play in Multimedia appears here.',
    button: null,
  ),
  PlaylistSection.watchLater => (
    icon: Icons.watch_later_outlined,
    title: 'Nothing in Watch Later',
    body: 'Use a tile menu to save it for later.',
    button: null,
  ),
};

class PlaylistPage extends StatefulWidget {
  const PlaylistPage({
    super.key,
    this.folderId,
    this.title = 'Playlist',
    this.folderKind = 'mixed',
    this.initialSection,
    this.autoAdd = false,
    this.streamingMode = false,
    this.initialSearchQuery = '',
  });

  /// §1080: query typed on the browser-style new tab;
  /// the search field arrives open with it applied.
  final String initialSearchQuery;

  /// §413: open this section's add menu on arrival
  /// (Multimedia Home "+" selector).
  final bool autoAdd;

  final int? folderId;
  final String title;
  final String folderKind;
  final PlaylistSection? initialSection;

  /// §707: marks/sources belong to Streaming mode only;
  /// false is the Multimedia variant.
  final bool streamingMode;

  @override
  State<PlaylistPage> createState() => _PlaylistPageState();
}

class _PlaylistPageState extends State<PlaylistPage> {
  late final PlaylistRepository _repository = PlaylistRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late Future<
    (
      List<PlaylistFolder>,
      List<PlaylistItem>,
      List<PlaylistFolder>,
      List<PlaylistItem>,
    )
  >
  _future = _load();

  // §249: search/sort/favorites state.
  // §709: search field opens from the yellow bubble.
  late bool _searchOpen = widget.initialSearchQuery.trim().isNotEmpty;
  late final TextEditingController _searchController = TextEditingController(
    text: widget.initialSearchQuery,
  );
  late String _query = widget.initialSearchQuery;
  PlaylistSort _sort = PlaylistSort.date;
  bool _ascending = true;
  bool _favoritesOnly = false;

  // §311/§368: Audio/Video/Radio are buttons like
  // Character/Timeline (§280), one full-width section at
  // a time. Audio is the opening section.
  late PlaylistSection _section =
      widget.initialSection ?? PlaylistSection.audio;

  PlaylistSection _sectionFor(PlaylistMediaKind kind) =>
      kind == PlaylistMediaKind.video
      ? PlaylistSection.video
      : PlaylistSection.audio;

  Future<
    (
      List<PlaylistFolder>,
      List<PlaylistItem>,
      List<PlaylistFolder>,
      List<PlaylistItem>,
    )
  >
  _load() async {
    // §401: downloaded music/video appears in Multimedia.
    try {
      await syncDownloadedMediaToMultimedia(
        playlist: _repository,
        downloads: await StudioRepository(
          database: context.read<AppStorage>().sqlite,
        ).allDownloads(),
      );
    } on Object {
      // Downloads sync must never block Multimedia.
    }
    final result = (
      await _repository.folders(parentId: widget.folderId),
      await _repository.items(folderId: widget.folderId),
      await _repository.allFolders(),
      await _repository.allItems(),
    );
    // §319: backfill embedded covers for audio files
    // imported before extraction existed (generic note
    // icon, no manual cover). Fire-and-forget, bounded,
    // never blocks the list.
    unawaited(_backfillEmbeddedCovers(result.$4));
    return result;
  }

  bool _backfillingCovers = false;
  final Set<int> _coverBackfillTried = {};

  Future<void> _backfillEmbeddedCovers(List<PlaylistItem> items) async {
    if (_backfillingCovers) return;
    final List<PlaylistItem> pending = [
      for (final PlaylistItem item in items)
        if (item.id != null &&
            true &&
            item.sourceKind == PlaylistSourceKind.file &&
            item.filePath.isNotEmpty &&
            item.coverPath.isEmpty &&
            item.thumbnailUrl.isEmpty &&
            !_coverBackfillTried.contains(item.id))
          item,
    ].take(20).toList();
    if (pending.isEmpty) return;
    _backfillingCovers = true;
    try {
      bool changed = false;
      for (final PlaylistItem item in pending) {
        _coverBackfillTried.add(item.id!);
        final String? cover = await saveEmbeddedMediaCover(
          item.filePath,
          video: item.mediaKind == PlaylistMediaKind.video,
        );
        if (cover == null) continue;
        // Manual cover wins: re-check the stored item is
        // still coverless before writing.
        final List<PlaylistItem> fresh = await _repository.allItems();
        final PlaylistItem? current = fresh
            .where((i) => i.id == item.id)
            .firstOrNull;
        if (current == null ||
            current.coverPath.isNotEmpty ||
            current.thumbnailUrl.isNotEmpty) {
          continue;
        }
        await _repository.updateItem(current.copyWith(coverPath: cover));
        changed = true;
      }
      if (changed && mounted) _refresh();
    } on Object {
      // Honest quiet failure: generic icon stays, import
      // and playback are unaffected.
    } finally {
      _backfillingCovers = false;
    }
  }

  @override
  void initState() {
    super.initState();
    PlaylistRepository.version.addListener(_refresh);
    // §464: NSFW filter applies live in Multimedia.
    nsfwHiddenSwitch.addListener(_refresh);
    if (widget.autoAdd) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showAddMenu();
      });
    }
  }

  @override
  void dispose() {
    PlaylistRepository.version.removeListener(_refresh);
    nsfwHiddenSwitch.removeListener(_refresh);
    _searchController.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) {
      setState(() {
        _future = _load();
      });
    }
  }

  Future<String?> _askText(String title, String label, [String initial = '']) {
    final TextEditingController controller = TextEditingController(
      text: initial,
    );
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(
            labelText: label,
            border: const OutlineInputBorder(),
          ),
          onSubmitted: (value) => Navigator.of(context).pop(value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: Text(context.tr('Save')),
          ),
        ],
      ),
    );
  }

  Future<void> _createFolder() async {
    // §417: inside a Multimedia section the folder is
    // created directly as that section's type, without
    // asking (Music→audio, Video→video, Radio→radio,
    // Streaming→streaming; inside a typed folder, its
    // kind). Only the mark sections (Favourites/History/
    // Watch Later) at root still ask the type.
    final String? directKind =
        widget.folderId != null && widget.folderKind != 'mixed'
        ? widget.folderKind
        : switch (_section) {
            PlaylistSection.audio => 'audio',
            PlaylistSection.video => 'video',
            PlaylistSection.radio => 'radio',
            PlaylistSection.podcast => 'podcast',
            PlaylistSection.streaming => 'streaming',
            _ => widget.streamingMode ? 'streaming' : null,
          };
    // §252/§311/§368: folders belong to Audio, Video or Radio.
    final String? kind =
        directKind ??
        await showModalBottomSheet<String>(
          context: context,
          builder: (context) => SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(Icons.music_note),
                  title: Text(context.tr('Audio folder')),
                  onTap: () => Navigator.of(context).pop('audio'),
                ),
                ListTile(
                  leading: const Icon(Icons.play_circle_outline),
                  title: Text(context.tr('Video folder')),
                  onTap: () => Navigator.of(context).pop('video'),
                ),
                ListTile(
                  leading: const Icon(Icons.radio),
                  title: Text(context.tr('Radio folder')),
                  onTap: () => Navigator.of(context).pop('radio'),
                ),
                ListTile(
                  leading: const Icon(Icons.podcasts_outlined),
                  title: Text(context.tr('Podcast folder')),
                  onTap: () => Navigator.of(context).pop('podcast'),
                ),
                if (widget.streamingMode)
                  ListTile(
                    leading: const Icon(Icons.live_tv),
                    title: Text(context.tr('Streaming folder')),
                    onTap: () => Navigator.of(context).pop('streaming'),
                  ),
              ],
            ),
          ),
        );
    if (kind == null || !mounted) return;
    final String? name = await _askText(
      context.tr('New playlist folder'),
      'Folder name',
    );
    if (name == null || name.isEmpty || !mounted) return;
    await _repository.createFolder(name, parentId: widget.folderId, kind: kind);
    if (mounted && widget.folderId == null) {
      setState(
        () => _section = switch (kind) {
          'video' => PlaylistSection.video,
          'radio' => PlaylistSection.radio,
          'podcast' => PlaylistSection.podcast,
          'streaming' => PlaylistSection.streaming,
          _ => PlaylistSection.audio,
        },
      );
    }
  }

  /// §408: Multimedia manual add reuses Creator's Add
  /// manually dialog without Medio, with
  /// Audio/Video/Radio/Streaming buttons; the collected
  /// source saves as the matching Playlist item.
  Future<void> _addManual() async {
    final StudioRepository studio = StudioRepository(
      database: context.read<AppStorage>().sqlite,
    );
    final ManualWorkPendingSource? source =
        await showDialog<ManualWorkPendingSource>(
          context: context,
          builder: (context) => AddManualDialog(
            initialKind: PublishedWorkKind.musicVideo,
            repository: studio,
            resolvePost: (host, postId) async => null,
            multimedia: true,
            streamingMode: widget.streamingMode,
            initialContentType: switch (_section) {
              PlaylistSection.video => 'video',
              PlaylistSection.radio => 'radio',
              PlaylistSection.podcast => 'podcast',
              PlaylistSection.streaming => 'streaming',
              _ => widget.streamingMode ? 'streaming' : 'music',
            },
          ),
        );
    if (source == null || !mounted) return;
    final bool radio = source.contentType == 'radio';
    final bool podcast = source.contentType == 'podcast';
    final bool streaming = source.contentType == 'streaming';
    final PlaylistMediaKind kind = source.contentType == 'video' || streaming
        ? PlaylistMediaKind.video
        : PlaylistMediaKind.audio;
    void snack(String message) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
      }
    }

    if (source.isLocalFile) {
      final File? file = await studio.localManualFile(source.localFile!);
      if (file == null) {
        snack('That file could not be read.');
        return;
      }
      final String cover =
          await saveEmbeddedMediaCover(
            file.path,
            video: kind == PlaylistMediaKind.video,
          ) ??
          '';
      await _repository.addItem(
        PlaylistItem(
          folderId: widget.folderId,
          title: source.titleSuggestion.isEmpty
              ? p.basenameWithoutExtension(file.path)
              : source.titleSuggestion,
          mediaKind: kind,
          sourceKind: radio
              ? PlaylistSourceKind.radio
              : podcast
              ? PlaylistSourceKind.podcast
              : streaming
              ? PlaylistSourceKind.streaming
              : PlaylistSourceKind.file,
          filePath: file.path,
          coverPath: cover,
          nsfw: source.nsfw,
          tags: [
            if (radio) 'radio',
            if (podcast) 'podcast',
            if (streaming) 'streaming',
          ],
        ),
      );
    } else if (radio || podcast || streaming) {
      String url = source.url.trim();
      if (radio) {
        final String? resolved = await resolveRadioStreamUrl(url);
        if (!mounted) return;
        if (resolved == null) {
          snack(
            'Could not find a playable stream on that page. '
            'Paste the direct stream URL instead.',
          );
          return;
        }
        url = resolved;
      } else {
        url = streamingResolvedUrl(url);
      }
      final String host = Uri.tryParse(url)?.host ?? '';
      await _repository.addItem(
        PlaylistItem(
          folderId: widget.folderId,
          title: source.titleSuggestion.isNotEmpty
              ? source.titleSuggestion
              : host,
          mediaKind: kind,
          sourceKind: streaming
              ? PlaylistSourceKind.streaming
              : podcast
              ? PlaylistSourceKind.podcast
              : PlaylistSourceKind.radio,
          artist: host,
          sourceHost: host,
          url: url,
          thumbnailUrl: source.thumbnailUrl ?? '',
          nsfw: source.nsfw || (streaming && streamingUrlIsNsfwService(url)),
          tags: [
            streaming
                ? 'streaming'
                : podcast
                ? 'podcast'
                : 'radio',
          ],
        ),
      );
    } else if (source.postId != null) {
      // Gallery post: resolve the real file/artist/cover,
      // like Add Post; a failed resolve still saves the
      // link so opening it can retry in Gallery.
      PlaylistItem item = PlaylistItem(
        folderId: widget.folderId,
        title: source.titleSuggestion,
        mediaKind: kind,
        sourceKind: PlaylistSourceKind.gallery,
        sourceHost: source.host,
        sourcePostId: source.postId,
        url: source.url,
        thumbnailUrl: source.thumbnailUrl ?? '',
        nsfw: source.nsfw,
      );
      try {
        final PublicationLinkResolution resolution =
            await resolvePublicationLink(source.url);
        if (resolution is PublicationLinkResolved) {
          final post = resolution.post;
          item = PlaylistItem(
            folderId: widget.folderId,
            title: item.title,
            mediaKind: post.type == PostType.video
                ? PlaylistMediaKind.video
                : PlaylistMediaKind.audio,
            sourceKind: PlaylistSourceKind.gallery,
            artist: (post.tags['artist'] ?? const <String>[]).firstOrNull ?? '',
            sourceHost: resolution.host,
            sourcePostId: post.id,
            url: source.url,
            filePath: post.file ?? '',
            thumbnailUrl: manualPostThumbnailUrl(post) ?? '',
            nsfw: source.nsfw || post.rating != Rating.s,
          );
        }
      } on Object {
        // Keep the link item above.
      }
      await _repository.addItem(item);
    } else {
      final String host = Uri.tryParse(source.url)?.host ?? '';
      final String resolved = externalMediaResolvedUrl(source.url);
      await _repository.addItem(
        PlaylistItem(
          folderId: widget.folderId,
          title: source.titleSuggestion.isNotEmpty
              ? source.titleSuggestion
              : host.isEmpty
              ? 'Link'
              : host,
          mediaKind: kind,
          sourceKind: PlaylistSourceKind.link,
          artist: host,
          sourceHost: host,
          url: source.url,
          filePath:
              isDirectAudioUrl(source.url) ||
                  isDirectVideoUrl(source.url) ||
                  resolved != source.url
              ? resolved
              : '',
          thumbnailUrl: source.thumbnailUrl ?? '',
          nsfw: source.nsfw || externalMediaUrlIsNsfw(source.url),
        ),
      );
    }
    if (mounted && widget.folderId == null) {
      setState(
        () => _section = radio
            ? PlaylistSection.radio
            : podcast
            ? PlaylistSection.podcast
            : streaming
            ? PlaylistSection.streaming
            : _sectionFor(kind),
      );
    }
    snack('Added to Playlist');
  }

  Future<void> _addFiles() async {
    // §283/§607: no extension filter, and on desktop the
    // picker returns paths (withData loads whole songs —
    // a large FLAC — into memory and can fail silently).
    // Any audio/video imports; failures are reported.
    final FilePickerResult? result;
    try {
      result = await FilePicker.platform.pickFiles(
        dialogTitle: 'Add audio or video files',
        type: FileType.any,
        allowMultiple: true,
        withData: Platform.isAndroid || Platform.isIOS,
      );
    } on Object catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not pick a file: $e')));
      }
      return;
    }
    if (result == null || !mounted) return;
    final PlaylistImportResult imported =
        await importPlaylistFiles(_repository, [
          for (final PlatformFile file in result.files)
            (name: file.name, path: file.path, bytes: file.bytes),
        ], folderId: widget.folderId);
    if (mounted && widget.folderId == null && imported.kinds.length == 1) {
      setState(() => _section = _sectionFor(imported.kinds.single));
    }
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(playlistImportMessage(imported))));
    }
  }

  /// §320: one + for every way in — file, URL or Gallery
  /// post — instead of separate file/link buttons.
  Future<void> _showAddMenu() async {
    final String? choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => PlaylistAddMenuSheet(
        radioOnly: _section == PlaylistSection.radio,
        onFile: () => Navigator.of(sheetContext).pop('file'),
        // §400: Radio URL adds a station (name/logo/resolver).
        onUrl: () => Navigator.of(
          sheetContext,
        ).pop(_section == PlaylistSection.radio ? 'radio' : 'url'),
        onPost: () => Navigator.of(sheetContext).pop('post'),
        onRadio: () => Navigator.of(sheetContext).pop('radio'),
        onPodcast: () => Navigator.of(sheetContext).pop('podcast'),
        onStreaming: () => Navigator.of(sheetContext).pop('streaming'),
        onManual: () => Navigator.of(sheetContext).pop('manual'),
      ),
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'manual':
        await _addManual();
      case 'file':
        await _addFiles();
      case 'url':
        await _addLink();
      case 'post':
        await _addPost();
      case 'radio':
        await _addRadio();
      case 'podcast':
        await _addManual();
      case 'streaming':
        await _addRadio(streaming: true);
    }
  }

  /// §320 Post: paste a Gallery post link, resolve it
  /// through the shared publication-link helper and file
  /// it like the post detail's Add to Playlist (§189),
  /// keeping source, metadata and cover. Only audio/video
  /// posts enter Playlist.
  Future<void> _addPost() async {
    final TextEditingController urlController = TextEditingController();
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('Add post to Playlist')),
        content: TextField(
          controller: urlController,
          autofocus: true,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            labelText: 'Post URL (Gallery source)',
            hintText: 'https://e621.net/posts/…',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(context.tr('Add')),
          ),
        ],
      ),
    );
    final String url = urlController.text.trim();
    if (ok != true || url.isEmpty || !mounted) return;
    void snack(String message, {bool offerBrowser = false}) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          offerBrowser
              ? postFailureSnackBar(context, url: url, message: message)
              : SnackBar(content: Text(message)),
        );
      }
    }

    final PublicationLinkResolution resolution;
    try {
      String? cookie;
      try {
        cookie = await furAffinitySessionCookie(context);
      } on Object {
        cookie = null;
      }
      resolution = await resolvePublicationLink(url, furAffinityCookie: cookie);
    } on Object catch (e) {
      snack('Could not load that post: $e', offerBrowser: true);
      return;
    }
    if (!mounted) return;
    switch (resolution) {
      case PublicationLinkUnsupported():
        snack(
          'That link is not a supported Gallery post. '
          'Use URL for a direct audio/video link.',
        );
      case PublicationLinkFailed(:final message):
        snack(message, offerBrowser: true);
      case PublicationLinkResolved(:final post, :final host):
        if (post.type != PostType.audio && post.type != PostType.video) {
          snack(
            'That post is not audio or video, so it cannot '
            'enter Playlist.',
          );
          return;
        }
        final String firstLine = post.description.split('\n').first.trim();
        final PlaylistMediaKind kind = post.type == PostType.video
            ? PlaylistMediaKind.video
            : PlaylistMediaKind.audio;
        await _repository.addItem(
          PlaylistItem(
            folderId: widget.folderId,
            title: firstLine.isEmpty ? 'Post ${post.id} · $host' : firstLine,
            mediaKind: kind,
            sourceKind: PlaylistSourceKind.gallery,
            artist: (post.tags['artist'] ?? const <String>[]).firstOrNull ?? '',
            sourceHost: host,
            sourcePostId: post.id,
            url: url,
            filePath: post.file ?? '',
            thumbnailUrl: post.preview ?? post.sample ?? '',
            nsfw: post.rating != Rating.s,
          ),
        );
        if (mounted && widget.folderId == null) {
          setState(() => _section = _sectionFor(kind));
        }
        snack('Added to Playlist');
    }
  }

  Future<void> _addLink() async {
    final TextEditingController urlController = TextEditingController();
    final TextEditingController titleController = TextEditingController();
    PlaylistMediaKind kind = PlaylistMediaKind.video;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(context.tr('Import from link')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: urlController,
                autofocus: true,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'Link (song or video)',
                  border: OutlineInputBorder(),
                ),
                onChanged: (value) {
                  final PlaylistMediaKind? detected = playlistMediaKindFor(
                    value,
                  );
                  if (detected != null) {
                    setDialogState(() => kind = detected);
                  }
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: titleController,
                decoration: const InputDecoration(
                  labelText: 'Title (optional)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              SegmentedButton<PlaylistMediaKind>(
                segments: [
                  ButtonSegment(
                    value: PlaylistMediaKind.audio,
                    label: Text(context.tr('Song')),
                    icon: Icon(Icons.music_note),
                  ),
                  ButtonSegment(
                    value: PlaylistMediaKind.video,
                    label: Text('Video'),
                    icon: Icon(Icons.play_circle_outline),
                  ),
                ],
                selected: {kind},
                onSelectionChanged: (s) =>
                    setDialogState(() => kind = s.single),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(context.tr('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(context.tr('Add')),
            ),
          ],
        ),
      ),
    );
    final String url = urlController.text.trim();
    if (ok != true || url.isEmpty || !mounted) return;
    // §442: a YouTube/YouTube Music playlist imports as a
    // folder named after the playlist, with a picker for
    // which videos/songs to keep. The official playlist
    // RSS carries the latest 15; no scraping beyond it.
    if (youTubePlaylistFeedUrl(url) != null) {
      try {
        final ExternalPlaylist? playlist = await fetchYouTubePlaylist(url);
        if (!mounted) return;
        if (playlist != null && playlist.entries.isNotEmpty) {
          final Set<int> selected = {
            for (int i = 0; i < playlist.entries.length; i++) i,
          };
          final bool? import = await showDialog<bool>(
            context: context,
            builder: (context) => StatefulBuilder(
              builder: (context, setDialogState) => AlertDialog(
                title: Text(playlist.title),
                content: SizedBox(
                  width: double.maxFinite,
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (int i = 0; i < playlist.entries.length; i++)
                        CheckboxListTile(
                          value: selected.contains(i),
                          title: Text(playlist.entries[i].title),
                          subtitle: Text(playlist.entries[i].artist),
                          onChanged: (value) => setDialogState(() {
                            if (value == true) {
                              selected.add(i);
                            } else {
                              selected.remove(i);
                            }
                          }),
                        ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    child: Text(context.tr('Cancel')),
                  ),
                  FilledButton(
                    onPressed: selected.isEmpty
                        ? null
                        : () => Navigator.of(context).pop(true),
                    child: Text(context.tr('Import selected')),
                  ),
                ],
              ),
            ),
          );
          if (import != true || !mounted) return;
          final int folderId = await _repository.createFolder(
            playlist.title,
            parentId: widget.folderId,
            kind: kind == PlaylistMediaKind.audio ? 'audio' : 'video',
          );
          for (final int i in selected.toList()..sort()) {
            final ExternalPlaylistEntry entry = playlist.entries[i];
            await _repository.addItem(
              PlaylistItem(
                folderId: folderId,
                title: entry.title,
                mediaKind: kind,
                sourceKind: PlaylistSourceKind.link,
                artist: entry.artist,
                sourceHost: Uri.tryParse(entry.url)?.host ?? '',
                url: entry.url,
                filePath: externalMediaResolvedUrl(entry.url),
                thumbnailUrl: entry.thumbnailUrl,
              ),
            );
          }
          if (mounted && widget.folderId == null) {
            setState(() => _section = _sectionFor(kind));
          }
          return;
        }
      } on Object {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                context.tr(
                  'Could not read that playlist feed; importing the link itself instead.',
                ),
              ),
            ),
          );
        }
      }
    }
    final Uri? uri = Uri.tryParse(url);
    String title = titleController.text.trim();
    String artist = '';
    String thumbnail = '';
    // §252: video title/image from oEmbed (YouTube/Vimeo)
    // when the user did not type a title.
    final ({String title, String author, String thumbnail})? meta =
        await _oEmbed(url);
    if (meta != null) {
      if (title.isEmpty) title = meta.title;
      artist = meta.author;
      thumbnail = meta.thumbnail;
    }
    if (title.isEmpty) {
      title = uri == null || uri.host.isEmpty ? url : uri.host;
    }
    final String resolved = externalMediaResolvedUrl(url);
    await _repository.addItem(
      PlaylistItem(
        folderId: widget.folderId,
        title: title,
        mediaKind: kind,
        sourceKind: PlaylistSourceKind.link,
        artist: artist,
        sourceHost: uri?.host ?? '',
        url: url,
        filePath: resolved != url ? resolved : '',
        thumbnailUrl: thumbnail,
        nsfw: externalMediaUrlIsNsfw(url),
      ),
    );
    if (mounted && widget.folderId == null) {
      setState(() => _section = _sectionFor(kind));
    }
  }

  /// §368: add a live radio station by stream URL, with a
  /// manual station name and logo (URL or file copied into
  /// the app). It files in Audio/current folder, likes and
  /// folders work like any item, and playback needs internet:
  /// offline failure is shown, never faked.
  Future<void> _addRadio({bool streaming = false}) async {
    final TextEditingController stream = TextEditingController();
    final TextEditingController name = TextEditingController();
    final TextEditingController logoUrl = TextEditingController();
    String logoPath = '';
    String? error;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(streaming ? 'Add streaming source' : 'Add radio station'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: stream,
                  autofocus: true,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: 'Stream URL',
                    hintText: 'https://…/stream',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: name,
                  decoration: InputDecoration(
                    labelText: streaming
                        ? 'Source name (optional)'
                        : 'Station name (optional)',
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: logoUrl,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: 'Logo URL (optional)',
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        logoPath.isEmpty
                            ? 'No logo file'
                            : 'Logo file: ${p.basename(logoPath)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.image_outlined),
                      label: Text(context.tr('Logo file')),
                      onPressed: () async {
                        try {
                          final FilePickerResult? result = await FilePicker
                              .platform
                              .pickFiles(
                                type: FileType.custom,
                                allowedExtensions: studioImagePickerExtensions,
                                withData: true,
                              );
                          final PlatformFile? file = result?.files.firstOrNull;
                          if (file == null) return;
                          final Directory dir = Directory(
                            p.join(
                              (await getApplicationSupportDirectory()).path,
                              'studio_playlist_covers',
                            ),
                          );
                          if (!dir.existsSync()) {
                            await dir.create(recursive: true);
                          }
                          final String safe = file.name.replaceAll(
                            RegExp(r'[^A-Za-z0-9._-]'),
                            '_',
                          );
                          final String stored = p.join(
                            dir.path,
                            '${streaming ? 'streaming' : 'radio'}_${DateTime.now().microsecondsSinceEpoch}_$safe',
                          );
                          if (file.bytes != null) {
                            await File(stored).writeAsBytes(file.bytes!);
                          } else if (file.path != null) {
                            await File(file.path!).copy(stored);
                          } else {
                            throw StateError('No logo file data');
                          }
                          setDialogState(() {
                            logoPath = stored;
                            error = null;
                          });
                        } on Object catch (e) {
                          setDialogState(
                            () => error = 'Could not use that logo: $e',
                          );
                        }
                      },
                    ),
                    if (logoPath.isNotEmpty)
                      IconButton(
                        icon: const Icon(Icons.close),
                        tooltip: context.tr('Remove logo file'),
                        onPressed: () => setDialogState(() => logoPath = ''),
                      ),
                  ],
                ),
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(context.tr('Cancel')),
            ),
            FilledButton(
              onPressed: () {
                if (!playlistRadioStreamUrlValid(stream.text)) {
                  setDialogState(
                    () => error = 'Enter a valid http(s) stream URL.',
                  );
                  return;
                }
                if (logoUrl.text.trim().isNotEmpty &&
                    !playlistRadioStreamUrlValid(logoUrl.text)) {
                  setDialogState(
                    () => error = 'Logo URL must be http(s), or empty.',
                  );
                  return;
                }
                Navigator.of(context).pop(true);
              },
              child: Text(streaming ? 'Add streaming' : 'Add radio'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    // Radio page URLs (e.g. an OnlineRadioBox player link)
    // resolve generically to the real stream; a page with
    // no stream found is an honest error, never a broken
    // station saved silently.
    String? resolvedRadio;
    if (!streaming) {
      resolvedRadio = await resolveRadioStreamUrl(stream.text.trim());
      if (!mounted) return;
      if (resolvedRadio == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            duration: Duration(seconds: 6),
            content: Text(
              context.tr(
                'Could not find a playable stream on that page. Paste the direct stream URL instead.',
              ),
            ),
          ),
        );
        return;
      }
    }
    final String url = streaming
        ? streamingResolvedUrl(stream.text.trim())
        : resolvedRadio!;
    final String host = Uri.parse(url).host;
    await _repository.addItem(
      PlaylistItem(
        folderId: widget.folderId,
        title: name.text.trim().isEmpty ? host : name.text.trim(),
        mediaKind: streaming
            ? PlaylistMediaKind.video
            : PlaylistMediaKind.audio,
        sourceKind: streaming
            ? PlaylistSourceKind.streaming
            : PlaylistSourceKind.radio,
        artist: host,
        sourceHost: host,
        url: url,
        thumbnailUrl: logoUrl.text.trim(),
        coverPath: logoPath,
        nsfw: streaming && streamingUrlIsNsfwService(url),
        tags: [streaming ? 'streaming' : 'radio'],
      ),
    );
    if (!mounted) return;
    if (widget.folderId == null) {
      setState(
        () => _section = streaming
            ? PlaylistSection.streaming
            : PlaylistSection.radio,
      );
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          streaming
              ? 'Streaming added. It needs internet to play.'
              : 'Radio added. It needs internet to play.',
        ),
      ),
    );
  }

  Future<({String title, String author, String thumbnail})?> _oEmbed(
    String url,
  ) async {
    final String? endpoint = youTubeVideoId(url) != null
        ? 'https://www.youtube.com/oembed'
        : (Uri.tryParse(url)?.host.contains('vimeo.com') ?? false)
        ? 'https://vimeo.com/api/oembed.json'
        : null;
    if (endpoint == null) return null;
    try {
      final Response<dynamic> response = await Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 10),
        ),
      ).get<dynamic>(endpoint, queryParameters: {'url': url, 'format': 'json'});
      final Object? data = response.data;
      if (data is Map) {
        return (
          title: data['title']?.toString() ?? '',
          author: data['author_name']?.toString() ?? '',
          thumbnail: data['thumbnail_url']?.toString() ?? '',
        );
      }
    } on Object {
      // Honest fallback: host title, no image.
    }
    return null;
  }

  Future<void> _folderMenu(PlaylistFolder folder) async {
    final String? action = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.play_arrow),
              title: Text(context.tr('Play All')),
              onTap: () => Navigator.of(context).pop('playAll'),
            ),
            ListTile(
              leading: const Icon(Icons.shuffle),
              title: Text(context.tr('Shuffle')),
              onTap: () => Navigator.of(context).pop('shuffle'),
            ),
            ListTile(
              leading: const Icon(Icons.drive_file_rename_outline),
              title: Text(context.tr('Rename folder')),
              onTap: () => Navigator.of(context).pop('rename'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: Text(context.tr('Delete folder')),
              subtitle: Text(
                context.tr('Deletes its subfolders and items; your files stay'),
              ),
              onTap: () => Navigator.of(context).pop('delete'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || folder.id == null) return;
    if (action == 'playAll' || action == 'shuffle') {
      await _playFolder(folder, shuffle: action == 'shuffle');
    } else if (action == 'rename') {
      final String? name = await _askText(
        context.tr('Rename folder'),
        'Folder name',
        folder.name,
      );
      if (name != null && name.isNotEmpty) {
        await _repository.renameFolder(folder.id!, name);
      }
    } else if (action == 'delete') {
      await _repository.deleteFolder(folder.id!);
    }
  }

  Future<void> _itemMenu(PlaylistItem item) async {
    final String? action = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.play_arrow),
              title: Text(context.tr('Play')),
              onTap: () => Navigator.of(context).pop('play'),
            ),
            ListTile(
              leading: Icon(
                item.liked ? Icons.favorite : Icons.favorite_border,
              ),
              title: Text(item.liked ? 'Remove from favorites' : 'Like'),
              onTap: () => Navigator.of(context).pop('like'),
            ),
            ListTile(
              leading: Icon(
                item.watchLater
                    ? Icons.watch_later
                    : Icons.watch_later_outlined,
              ),
              title: Text(
                item.watchLater ? 'Remove from Watch Later' : 'Watch Later',
              ),
              onTap: () => Navigator.of(context).pop('watchLater'),
            ),
            ListTile(
              leading: const Icon(Icons.lyrics_outlined),
              title: Text(context.tr('Lyrics / subtitles')),
              onTap: () => Navigator.of(context).pop('lyrics'),
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: Text(context.tr('Edit info / metadata / tags')),
              onTap: () => Navigator.of(context).pop('edit'),
            ),
            ListTile(
              leading: const Icon(Icons.drive_file_move_outline),
              title: Text(context.tr('Move to folder…')),
              onTap: () => Navigator.of(context).pop('move'),
            ),
            if (item.url.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.open_in_new),
                title: Text(context.tr('Open in Gallery')),
                onTap: () => Navigator.of(context).pop('open'),
              ),
            ListTile(
              leading: const Icon(Icons.share_outlined),
              title: Text(context.tr('Share')),
              onTap: () => Navigator.of(context).pop('share'),
            ),
            ListTile(
              leading: const Icon(Icons.file_download_outlined),
              title: Text(context.tr('Export')),
              onTap: () => Navigator.of(context).pop('export'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: Text(context.tr('Remove from Playlist')),
              onTap: () => Navigator.of(context).pop('delete'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || item.id == null) return;
    switch (action) {
      case 'play':
        _play(item);
      case 'like':
        await _repository.setLiked(item.id!, !item.liked);
      case 'watchLater':
        await _repository.setWatchLater(item.id!, !item.watchLater);
      case 'lyrics':
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (context) => LyricsSubtitlesPage(item: item),
          ),
        );
      case 'edit':
        await _editItem(item);
      case 'share':
      case 'export':
        await Share.chooseDocument(
          context,
          export: action == 'export',
          title: item.title,
          subtitle: item.artist.isEmpty ? null : item.artist,
          url: item.url.isEmpty ? null : item.url,
          // §495: body + tags too — the item exported as a
          // bare title before.
          body: item.exportBody,
          tags: item.tags,
          imageUrls: {
            if (item.thumbnailUrl.isNotEmpty) item.thumbnailUrl,
            if (item.coverPath.isNotEmpty) item.coverPath,
          }.toList(),
          // §495: the real audio/video file exports
          // as-is; radio/streaming URLs are live
          // streams, never offered as a file.
          filePath: item.filePath.isNotEmpty
              ? item.filePath
              : (!item.isRadio &&
                        !item.isStreaming &&
                        Share.isDirectMediaFileUrl(item.url)
                    ? item.url
                    : null),
        );
      case 'open':
        // §404/§406: Creator route — Gallery detail
        // internally, synthetic detail as fallback, never
        // the browser.
        if (!await openPlaylistItemInGallery(context, item) &&
            context.mounted) {
          await pushResolvedPostDetail(
            context,
            playlistItemPost(item),
            syntheticMultimedia: true,
          );
        }
      case 'delete':
        await _repository.deleteItem(item.id!);
      case 'move':
        final (bool, int?) target = await _pickFolder(context, _repository);
        if (target.$1) await _repository.moveItem(item.id!, target.$2);
    }
  }

  /// §367: start the visible queue in order, or shuffled.
  /// The queue was already filtered/deduped when built.
  void _playVisibleQueue(List<PlaylistItem> visibleQueue, bool shuffle) {
    if (visibleQueue.isEmpty) return;
    final List<PlaylistItem> queue = [...visibleQueue];
    if (shuffle) queue.shuffle(Random());
    playPlaylistQueueItem(context, queue.first, queue: queue, queueIndex: 0);
  }

  Future<void> _playFolder(
    PlaylistFolder folder, {
    required bool shuffle,
  }) async {
    final List<PlaylistItem> items = await _repository.itemsRecursive(
      folder.id,
    );
    if (!mounted) return;
    final List<PlaylistItem> queue = playlistVisibleQueue(
      visibleItems: items,
      visibleFolders: const [],
      everyItem: items,
      everyFolder: const [],
      expandFolders: false,
      hideNsfw: context.read<Settings>().hideNsfwPublished.value,
      sort: _sort,
      ascending: _ascending,
    );
    if (queue.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tr('Nothing directly playable in this folder')),
        ),
      );
      return;
    }
    _playVisibleQueue(queue, shuffle);
  }

  /// §249: edit metadata — title, artist, tags, NSFW and a
  /// manual cover by file or URL.
  Future<void> _editItem(PlaylistItem item) async {
    final TextEditingController title = TextEditingController(text: item.title);
    final TextEditingController artist = TextEditingController(
      text: item.artist,
    );
    final TextEditingController tags = TextEditingController(
      text: item.tags.join(', '),
    );
    final TextEditingController coverUrl = TextEditingController(
      text: item.thumbnailUrl,
    );
    final TextEditingController streamUrl = TextEditingController(
      text: item.url,
    );
    final bool isRadio = item.isRadio || item.isPodcast || item.isStreaming;
    String? editError;
    String coverPath = item.coverPath;
    bool nsfw = item.nsfw;
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(
            item.isStreaming
                ? 'Edit streaming source'
                : isRadio
                ? 'Edit radio station'
                : 'Edit info',
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: title,
                  decoration: InputDecoration(
                    labelText: item.isStreaming
                        ? 'Source name'
                        : isRadio
                        ? 'Station name'
                        : 'Title',
                    border: const OutlineInputBorder(),
                  ),
                ),
                if (isRadio) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: streamUrl,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      labelText: 'Stream URL',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                TextField(
                  controller: artist,
                  decoration: const InputDecoration(
                    labelText: 'Artist',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: tags,
                  decoration: const InputDecoration(
                    labelText: 'Tags (comma separated)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: coverUrl,
                  keyboardType: TextInputType.url,
                  decoration: InputDecoration(
                    labelText: isRadio ? 'Logo URL' : 'Cover URL',
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        coverPath.isEmpty
                            ? isRadio
                                  ? 'No logo file'
                                  : 'No cover file'
                            : '${isRadio ? 'Logo' : 'Cover'} file: '
                                  '${p.basename(coverPath)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.image_outlined),
                      label: Text(isRadio ? 'Logo file' : 'Cover file'),
                      onPressed: () async {
                        final FilePickerResult? result = await FilePicker
                            .platform
                            .pickFiles(
                              type: FileType.custom,
                              allowedExtensions: studioImagePickerExtensions,
                            );
                        final String? path = result?.files.first.path;
                        if (path != null) {
                          setDialogState(() => coverPath = path);
                        }
                      },
                    ),
                    if (coverPath.isNotEmpty)
                      IconButton(
                        icon: const Icon(Icons.close),
                        tooltip: context.tr('Remove cover file'),
                        onPressed: () => setDialogState(() => coverPath = ''),
                      ),
                  ],
                ),
                if (item.sourceKind == PlaylistSourceKind.file &&
                    item.filePath.isNotEmpty)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      icon: const Icon(Icons.refresh),
                      label: Text(
                        item.isVideo
                            ? 'Refresh embedded cover / frame'
                            : 'Refresh embedded cover',
                      ),
                      onPressed: () async {
                        final String? cover = await saveEmbeddedMediaCover(
                          item.filePath,
                          video: item.isVideo,
                        );
                        if (!context.mounted) return;
                        if (cover == null) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                context.tr(
                                  'No embedded cover found in this file.',
                                ),
                              ),
                            ),
                          );
                        } else {
                          setDialogState(() => coverPath = cover);
                        }
                      },
                    ),
                  ),
                if (editError != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      editError!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('NSFW'),
                  value: nsfw,
                  onChanged: (value) => setDialogState(() => nsfw = value),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(context.tr('Cancel')),
            ),
            FilledButton(
              onPressed: () {
                if (isRadio && !playlistRadioStreamUrlValid(streamUrl.text)) {
                  setDialogState(
                    () => editError = 'Enter a valid http(s) stream URL.',
                  );
                  return;
                }
                if (isRadio &&
                    coverUrl.text.trim().isNotEmpty &&
                    !playlistRadioStreamUrlValid(coverUrl.text)) {
                  setDialogState(
                    () => editError = 'Logo URL must be http(s), or empty.',
                  );
                  return;
                }
                Navigator.of(context).pop(true);
              },
              child: Text(context.tr('Save')),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    // §426: editing a station to a player page resolves
    // to the real stream, same as adding it.
    String editedUrl = streamUrl.text.trim();
    if (item.isRadio) {
      final String? resolved = await resolveRadioStreamUrl(editedUrl);
      if (!mounted) return;
      if (resolved == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            duration: Duration(seconds: 6),
            content: Text(
              context.tr(
                'Could not find a playable stream on that page. Paste the direct stream URL instead.',
              ),
            ),
          ),
        );
        return;
      }
      editedUrl = resolved;
    }
    await _repository.updateItem(
      item.copyWith(
        title: title.text.trim().isEmpty ? item.title : title.text.trim(),
        artist: artist.text.trim(),
        tags: tags.text
            .split(',')
            .map((tag) => tag.trim())
            .where((tag) => tag.isNotEmpty)
            .toList(),
        url: isRadio ? editedUrl : item.url,
        sourceHost: item.isRadio
            ? (Uri.tryParse(editedUrl)?.host ?? item.sourceHost)
            : item.sourceHost,
        thumbnailUrl: coverUrl.text.trim(),
        coverPath: coverPath,
        nsfw: nsfw,
      ),
    );
  }

  void _play(PlaylistItem item, [List<PlaylistItem> visible = const []]) {
    // §624: queue = the folder/search/filter visible
    // list in its current sort order, same kind only.
    final List<PlaylistItem> queue = [
      for (final PlaylistItem candidate in visible)
        if (candidate.mediaKind == item.mediaKind &&
            !candidate.isRadio &&
            !candidate.isStreaming &&
            playlistItemDirectlyPlayable(candidate))
          candidate,
    ];
    unawaited(
      openPlaylistItem(
        context,
        item,
        queue: queue,
        queueIndex: queue.indexWhere(
          (candidate) =>
              candidate.id == item.id &&
              candidate.playableUrl == item.playableUrl,
        ),
        markPlayed: item.id == null
            ? null
            : () => unawaited(_repository.markPlayed(item.id!)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool hideNsfw = context.watch<Settings>().hideNsfwPublished.value;
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: Text(widget.title),
          actions: [
            // §400/§427/§428/§431: shared Sources button
            // at the top in every Multimedia section and
            // Home, opening the bottom sheet like
            // Feeds/Gallery (Add/Manage inside). Inside a
            // section it only lists that section's sources;
            // Home lists every compatible source.
            MultimediaSourcesButton(
              // §724: Personal is Multimedia-only;
              // Streaming marks belong to the mode's
              // sources, not a Personal folder.
              personal: !widget.streamingMode,
              category: switch (_section) {
                PlaylistSection.audio => MultimediaSourceCategory.music,
                PlaylistSection.video => MultimediaSourceCategory.video,
                PlaylistSection.radio => MultimediaSourceCategory.radio,
                PlaylistSection.podcast => MultimediaSourceCategory.podcast,
                PlaylistSection.streaming => MultimediaSourceCategory.streaming,
                _ => null,
              },
              allowedCategories: widget.streamingMode
                  ? streamingModeCategories
                  : multimediaModeCategories,
            ),
            IconButton(
              icon: const Icon(Icons.create_new_folder_outlined),
              tooltip: context.tr('New playlist folder'),
              onPressed: _createFolder,
            ),
            IconButton(
              icon: const Icon(Icons.add),
              tooltip: context.tr('Add to Playlist'),
              onPressed: _showAddMenu,
            ),
          ],
        ),
      ),
      floatingActionButton: MultimediaSearchFab(
        active: _query.trim().isNotEmpty,
        onPressed: () => setState(() => _searchOpen = !_searchOpen),
      ),
      drawer: routerDrawerFor(context),
      body: Column(
        children: [
          // §505: no Currently Playing section anywhere;
          // the playback bar is the only now-playing surface.
          // §249: search (name/tag/folder), sort, favorites.
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: Column(
              children: [
                if (_searchOpen) ...[
                  TextField(
                    controller: _searchController,
                    autofocus: true,
                    decoration: const InputDecoration(
                      // §250: also by artist.
                      labelText: 'Search name, artist, tag or folder',
                      prefixIcon: Icon(Icons.search),
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: (value) => setState(() => _query = value),
                  ),
                  const SizedBox(height: 8),
                ],
                // §311: wrap instead of overflowing on narrow
                // phones; sort and Favorites stay reachable.
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ChoiceChip(
                          label: Text(context.tr('Date')),
                          selected: _sort == PlaylistSort.date,
                          onSelected: (_) =>
                              setState(() => _sort = PlaylistSort.date),
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          label: Text(context.tr('Name')),
                          selected: _sort == PlaylistSort.name,
                          onSelected: (_) =>
                              setState(() => _sort = PlaylistSort.name),
                        ),
                        IconButton(
                          icon: Icon(
                            _ascending
                                ? Icons.arrow_upward
                                : Icons.arrow_downward,
                          ),
                          tooltip: _ascending ? 'Ascending' : 'Descending',
                          onPressed: () =>
                              setState(() => _ascending = !_ascending),
                        ),
                      ],
                    ),
                    FilterChip(
                      avatar: const Icon(Icons.favorite, size: 18),
                      label: Text(context.tr('Favorites')),
                      selected: _favoritesOnly,
                      onSelected: (value) =>
                          setState(() => _favoritesOnly = value),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: PinnedMultimediaSources(
              category: switch (_section) {
                PlaylistSection.audio => MultimediaSourceCategory.music,
                PlaylistSection.video => MultimediaSourceCategory.video,
                PlaylistSection.radio => MultimediaSourceCategory.radio,
                PlaylistSection.podcast => MultimediaSourceCategory.podcast,
                PlaylistSection.streaming => MultimediaSourceCategory.streaming,
                _ => null,
              },
              allowedCategories: widget.streamingMode
                  ? streamingModeCategories
                  : multimediaModeCategories,
            ),
          ),
          Expanded(
            child:
                FutureBuilder<
                  (
                    List<PlaylistFolder>,
                    List<PlaylistItem>,
                    List<PlaylistFolder>,
                    List<PlaylistItem>,
                  )
                >(
                  future: _future,
                  builder: (context, snapshot) {
                    if (!snapshot.hasData) {
                      return const Center(child: HexagonalLoadingIndicator());
                    }
                    final (
                      List<PlaylistFolder> currentFolders,
                      List<PlaylistItem> currentItems,
                      List<PlaylistFolder> everyFolder,
                      List<PlaylistItem> everyItem,
                    ) = snapshot.data!;
                    final Map<int?, String> folderNames = {
                      for (final PlaylistFolder folder in everyFolder)
                        folder.id: folder.name,
                    };
                    final bool searching =
                        _query.trim().isNotEmpty || _favoritesOnly;
                    final List<PlaylistFolder> folders = searching
                        ? everyFolder
                              .where(
                                (folder) =>
                                    (widget.folderId != null ||
                                        folder.isStreaming ==
                                            widget.streamingMode) &&
                                    !_favoritesOnly &&
                                    folder.name.toLowerCase().contains(
                                      _query.trim().toLowerCase(),
                                    ),
                              )
                              .toList()
                        : currentFolders;
                    List<PlaylistItem> items = searching
                        ? everyItem
                              .where(
                                (item) =>
                                    (!_favoritesOnly || item.liked) &&
                                    playlistItemMatches(
                                      item,
                                      _query,
                                      folderName:
                                          folderNames[item.folderId] ?? '',
                                    ),
                              )
                              .toList()
                        : currentItems;
                    if (hideNsfw) {
                      items = items.where((item) => !item.nsfw).toList();
                    }
                    items = sortPlaylistItems(
                      items,
                      _sort,
                      ascending: _ascending,
                    );
                    Widget folderTile(PlaylistFolder folder) => _PlaylistTile(
                      icon: Icons.folder,
                      title: folder.name,
                      subtitle:
                          '${folder.itemCount} item'
                          '${folder.itemCount == 1 ? '' : 's'}'
                          '${folder.folderCount == 0 ? '' : ' • ${folder.folderCount} folders'}',
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => PlaylistPage(
                            folderId: folder.id,
                            title: folder.name,
                            folderKind: folder.kind,
                            streamingMode: widget.streamingMode,
                          ),
                        ),
                      ),
                      onMenu: () => _folderMenu(folder),
                    );
                    Widget itemTile(
                      PlaylistItem item,
                      List<PlaylistItem> visible,
                    ) => ListenableBuilder(
                      listenable: PlaylistPlayback.of(context),
                      builder: (context, _) => _PlaylistTile(
                        // §250: playing indicator on the track.
                        playing:
                            PlaylistPlayback.of(context).item?.id != null &&
                            PlaylistPlayback.of(context).item?.id == item.id,
                        icon: item.isStreaming
                            ? Icons.live_tv
                            : item.isPodcast
                            ? Icons.podcasts_outlined
                            : item.isRadio
                            ? Icons.radio
                            : item.isVideo
                            ? Icons.play_circle_outline
                            : Icons.music_note,
                        title: item.title,
                        subtitle: [
                          if (item.artist.isNotEmpty) item.artist,
                          if (searching &&
                              (folderNames[item.folderId] ?? '').isNotEmpty)
                            folderNames[item.folderId]!,
                          if (item.tags.isNotEmpty) item.tags.join(', '),
                          switch (item.sourceKind) {
                            PlaylistSourceKind.gallery => item.sourceHost,
                            PlaylistSourceKind.file => 'File',
                            PlaylistSourceKind.link => 'Link',
                            PlaylistSourceKind.radio => 'Radio',
                            PlaylistSourceKind.podcast => 'Podcast',
                            PlaylistSourceKind.streaming => 'Streaming',
                          },
                        ].where((part) => part.isNotEmpty).join(' • '),
                        thumbnailUrl: item.thumbnailUrl,
                        coverPath: item.coverPath,
                        liked: item.liked,
                        onLike: item.id == null
                            ? null
                            : () => _repository.setLiked(item.id!, !item.liked),
                        onTap: () => _play(item, visible),
                        onMenu: () => _itemMenu(item),
                      ),
                    );
                    Widget grid(
                      List<PlaylistFolder> gridFolders,
                      List<PlaylistItem> gridItems,
                    ) => GridView.builder(
                      padding: const EdgeInsets.all(12),
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 190,
                            childAspectRatio: 0.78,
                            crossAxisSpacing: 10,
                            mainAxisSpacing: 10,
                          ),
                      itemCount: gridFolders.length + gridItems.length,
                      itemBuilder: (context, index) =>
                          index < gridFolders.length
                          ? folderTile(gridFolders[index])
                          : itemTile(
                              gridItems[index - gridFolders.length],
                              gridItems,
                            ),
                    );
                    // §369: Multimedia categories live in
                    // the mode drawer, not segmented buttons.
                    // This page is one category (Music by
                    // default for legacy Playlist links), over
                    // the same folders/items/covers. Play and
                    // Shuffle stay Music/Video; Radio and
                    // Streaming play directly from their tile.
                    if (widget.folderId == null) {
                      Set<int> folderIdsFor(bool Function(PlaylistItem) test) {
                        final Set<int> ids = {
                          for (final PlaylistItem item in everyItem)
                            if (test(item) && item.folderId != null)
                              item.folderId!,
                        };
                        for (int i = 0; i < ids.length; i++) {
                          for (final PlaylistFolder folder in everyFolder) {
                            if (folder.id != null &&
                                ids.contains(folder.id) &&
                                folder.parentId != null) {
                              ids.add(folder.parentId!);
                            }
                          }
                        }
                        return ids;
                      }

                      final Set<int> radioFolderIds = folderIdsFor(
                        (item) => item.isRadio,
                      );
                      final Set<int> podcastFolderIds = folderIdsFor(
                        (item) => item.isPodcast,
                      );
                      final Set<int> streamingFolderIds = folderIdsFor(
                        (item) => item.isStreaming,
                      );
                      // Favourites/History/Watch Later span
                      // every folder, like Feeds marks.
                      final List<PlaylistItem> markedItems = everyItem
                          .where(
                            (item) =>
                                item.isStreaming == widget.streamingMode &&
                                (!hideNsfw || !item.nsfw) &&
                                playlistItemMatches(
                                  item,
                                  _query,
                                  folderName: folderNames[item.folderId] ?? '',
                                ),
                          )
                          .toList();
                      final List<PlaylistItem> historyItems =
                          markedItems
                              .where((item) => item.lastPlayedAt != null)
                              .toList()
                            ..sort(
                              (a, b) =>
                                  b.lastPlayedAt!.compareTo(a.lastPlayedAt!),
                            );
                      final (
                        selectedFolders,
                        selectedItems,
                      ) = switch (_section) {
                        PlaylistSection.audio => (
                          folders.where((f) => f.isAudio).toList(),
                          items
                              .where(
                                (i) =>
                                    !i.isVideo &&
                                    !i.isRadio &&
                                    !i.isPodcast &&
                                    !i.isStreaming,
                              )
                              .toList(),
                        ),
                        PlaylistSection.video => (
                          folders.where((f) => f.isVideo).toList(),
                          items
                              .where((i) => i.isVideo && !i.isStreaming)
                              .toList(),
                        ),
                        PlaylistSection.radio => (
                          folders
                              .where(
                                (f) =>
                                    f.isRadio || radioFolderIds.contains(f.id),
                              )
                              .toList(),
                          items.where((i) => i.isRadio).toList(),
                        ),
                        PlaylistSection.podcast => (
                          folders
                              .where(
                                (f) =>
                                    f.isPodcast ||
                                    podcastFolderIds.contains(f.id),
                              )
                              .toList(),
                          items.where((i) => i.isPodcast).toList(),
                        ),
                        PlaylistSection.streaming => (
                          folders
                              .where(
                                (f) =>
                                    f.isStreaming ||
                                    streamingFolderIds.contains(f.id),
                              )
                              .toList(),
                          items.where((i) => i.isStreaming).toList(),
                        ),
                        PlaylistSection.favourites => (
                          const <PlaylistFolder>[],
                          sortPlaylistItems(
                            markedItems.where((i) => i.liked).toList(),
                            _sort,
                            ascending: _ascending,
                          ),
                        ),
                        PlaylistSection.history => (
                          const <PlaylistFolder>[],
                          historyItems,
                        ),
                        PlaylistSection.watchLater => (
                          const <PlaylistFolder>[],
                          sortPlaylistItems(
                            markedItems.where((i) => i.watchLater).toList(),
                            _sort,
                            ascending: _ascending,
                          ),
                        ),
                      };
                      final bool queueSection =
                          _section == PlaylistSection.audio ||
                          _section == PlaylistSection.video ||
                          _section == PlaylistSection.podcast;
                      final List<PlaylistItem> visibleQueue = !queueSection
                          ? const []
                          : playlistVisibleQueue(
                              visibleItems: selectedItems,
                              visibleFolders: selectedFolders,
                              everyItem: everyItem,
                              everyFolder: everyFolder,
                              expandFolders: !searching,
                              hideNsfw: hideNsfw,
                              sort: _sort,
                              ascending: _ascending,
                              mediaKind: _section == PlaylistSection.video
                                  ? PlaylistMediaKind.video
                                  : PlaylistMediaKind.audio,
                            );
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (queueSection) ...[
                            const SizedBox(height: 8),
                            PlaylistPlayShuffleButtons(
                              queue: visibleQueue,
                              onPlay: (shuffle) =>
                                  _playVisibleQueue(visibleQueue, shuffle),
                            ),
                          ],
                          const Divider(height: 1),
                          Expanded(
                            child:
                                selectedFolders.isEmpty && selectedItems.isEmpty
                                ? searching
                                      ? Center(
                                          child: Text(
                                            'No ${_section.label} matches '
                                            'this search.',
                                            textAlign: TextAlign.center,
                                          ),
                                        )
                                      : Builder(
                                          builder: (context) {
                                            final empty = playlistSectionEmpty(
                                              _section,
                                            );
                                            return PlaylistEmptyState(
                                              icon: empty.icon,
                                              title: empty.title,
                                              body: empty.body,
                                              buttonLabel: empty.button,
                                              onAdd: empty.button == null
                                                  ? null
                                                  : _showAddMenu,
                                            );
                                          },
                                        )
                                : grid(selectedFolders, selectedItems),
                          ),
                        ],
                      );
                    }
                    final List<PlaylistItem> folderQueue = playlistVisibleQueue(
                      visibleItems: items,
                      visibleFolders: folders,
                      everyItem: everyItem,
                      everyFolder: everyFolder,
                      expandFolders: !searching,
                      hideNsfw: hideNsfw,
                      sort: _sort,
                      ascending: _ascending,
                    );
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (widget.folderKind != 'radio' &&
                            widget.folderKind != 'streaming' &&
                            !(folderQueue.isEmpty &&
                                items.isNotEmpty &&
                                items.every(
                                  (item) => item.isRadio || item.isStreaming,
                                ))) ...[
                          const SizedBox(height: 8),
                          PlaylistPlayShuffleButtons(
                            queue: folderQueue,
                            onPlay: (shuffle) =>
                                _playVisibleQueue(folderQueue, shuffle),
                          ),
                        ],
                        const Divider(height: 1),
                        Expanded(
                          child: folders.isEmpty && items.isEmpty
                              ? PlaylistEmptyState(
                                  icon: Icons.folder_open_outlined,
                                  title: 'This folder is empty',
                                  body:
                                      'Add an audio/video file, a link, a Gallery post or a radio station.',
                                  buttonLabel: 'Add to folder',
                                  onAdd: _showAddMenu,
                                )
                              : grid(folders, items),
                        ),
                      ],
                    );
                  },
                ),
          ),
        ],
      ),
    );
  }
}

class _PlaylistTile extends StatelessWidget {
  const _PlaylistTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    required this.onMenu,
    this.thumbnailUrl = '',
    this.coverPath = '',
    this.liked = false,
    this.onLike,
    this.playing = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String thumbnailUrl;
  final String coverPath;
  final bool liked;
  final bool playing;
  final VoidCallback? onLike;
  final VoidCallback onTap;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) {
    final Color accent = Theme.of(context).colorScheme.primary;
    // §414 unified Creator-style element tile: translucent
    // strip, like top-left, section icon top-right.
    // §421: no play icon on Multimedia tiles — the section
    // icon at the top is enough (Okami).
    return ElementTile(
      cover: coverPath.isEmpty && thumbnailUrl.isEmpty
          ? ColoredBox(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: Center(child: Icon(icon, size: 56, color: accent)),
            )
          : coverPath.isNotEmpty
          ? Image.file(
              File(coverPath),
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) =>
                  Center(child: Icon(icon, size: 56)),
            )
          : CachedNetworkImage(
              imageUrl: thumbnailUrl,
              fit: BoxFit.cover,
              errorWidget: (context, url, error) =>
                  Center(child: Icon(icon, size: 56)),
            ),
      title: title,
      subtitle: playing ? 'Playing · $subtitle' : subtitle,
      sectionIcon: icon,
      liked: liked,
      onLike: onLike,
      onTap: onTap,
      onLongPress: onMenu,
      onMenu: onMenu,
    );
  }
}

/// Picks a playlist folder (or the root). Returns
/// (picked, folderId); picked false = cancelled.
Future<(bool, int?)> _pickFolder(
  BuildContext context,
  PlaylistRepository repository,
) async {
  final List<PlaylistFolder> folders = await repository.allFolders();
  if (!context.mounted) return (false, null);
  final Object? picked = await showDialog<Object>(
    context: context,
    builder: (context) => SimpleDialog(
      title: Text(context.tr('Playlist folder')),
      children: [
        SimpleDialogOption(
          onPressed: () => Navigator.of(context).pop<Object>('root'),
          child: ListTile(
            leading: Icon(Icons.queue_music),
            title: Text(context.tr('Playlist (no folder)')),
          ),
        ),
        for (final PlaylistFolder folder in folders)
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop<Object>(folder.id),
            child: ListTile(
              leading: const Icon(Icons.folder_outlined),
              title: Text(folder.name),
            ),
          ),
        SimpleDialogOption(
          onPressed: () => Navigator.of(context).pop<Object>('new'),
          child: ListTile(
            leading: Icon(Icons.create_new_folder_outlined),
            title: Text(context.tr('New folder…')),
          ),
        ),
      ],
    ),
  );
  if (picked == null || !context.mounted) return (false, null);
  if (picked == 'root') return (true, null);
  if (picked is int) return (true, picked);
  // New folder, created on the spot.
  final TextEditingController controller = TextEditingController();
  final String? name = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(context.tr('New playlist folder')),
      content: TextField(
        controller: controller,
        autofocus: true,
        decoration: const InputDecoration(
          labelText: 'Folder name',
          border: OutlineInputBorder(),
        ),
        onSubmitted: (value) => Navigator.of(context).pop(value.trim()),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.tr('Cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(controller.text.trim()),
          child: Text(context.tr('Create')),
        ),
      ],
    ),
  );
  if (name == null || name.isEmpty) return (false, null);
  return (true, await repository.createFolder(name));
}

/// Send a Gallery song/video to Playlist (§189), choosing
/// the folder (or creating one). True when filed.
Future<bool> showAddToPlaylist(
  BuildContext context, {
  required PlaylistItem item,
}) async {
  final PlaylistRepository repository = PlaylistRepository(
    database: context.read<AppStorage>().sqlite,
  );
  final (bool picked, int? folderId) = await _pickFolder(context, repository);
  if (!picked) return false;
  await repository.addItem(
    folderId == null
        ? item.copyWith(clearFolder: true)
        : item.copyWith(folderId: folderId),
  );
  return true;
}

/// §663: lyrics (LRCLIB plain+synced, no key), local
/// .lrc/.srt/.vtt sidecars, and OpenSubtitles search with
/// the user's own API key (stored locally, never bundled).
class LyricsSubtitlesPage extends StatefulWidget {
  const LyricsSubtitlesPage({super.key, required this.item});

  final PlaylistItem item;

  @override
  State<LyricsSubtitlesPage> createState() => _LyricsSubtitlesPageState();
}

class _LyricsSubtitlesPageState extends State<LyricsSubtitlesPage> {
  late final Future<LyricsResult?> _lyrics = _loadLyrics();
  late final Future<List<File>> _sidecars = localTimedTextSidecars(
    widget.item.filePath,
  );
  final TextEditingController _keyController = TextEditingController();
  List<OpenSubtitleResult> _openResults = const [];
  String? _openError;
  bool _searchingOpen = false;

  Future<LyricsResult?> _loadLyrics() async {
    try {
      return await fetchLrclibLyrics(
        trackName: widget.item.title,
        artistName: widget.item.artist,
      );
    } on Object {
      return null;
    }
  }

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((prefs) {
      if (!mounted) return;
      _keyController.text = prefs.getString('openSubtitlesApiKey') ?? '';
    });
  }

  @override
  void dispose() {
    _keyController.dispose();
    super.dispose();
  }

  String _stamp(Duration d) {
    final String m = d.inMinutes.toString().padLeft(2, '0');
    final String sec = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$sec';
  }

  Future<void> _searchOpen() async {
    setState(() {
      _searchingOpen = true;
      _openError = null;
    });
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString('openSubtitlesApiKey', _keyController.text.trim());
      final List<OpenSubtitleResult> results = await searchOpenSubtitles(
        apiKey: _keyController.text,
        query: [
          widget.item.artist,
          widget.item.title,
        ].where((part) => part.trim().isNotEmpty).join(' '),
      );
      if (!mounted) return;
      setState(() => _openResults = results);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _openError = '$e');
    } finally {
      if (mounted) setState(() => _searchingOpen = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(title: Text(context.tr('Lyrics / subtitles'))),
      ),
      body: ListView(
        padding: defaultActionListPadding,
        children: [
          Text(
            widget.item.title,
            // §725: normal UI title size, max two lines.
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (widget.item.artist.isNotEmpty) Text(widget.item.artist),
          const SizedBox(height: 16),
          Text('LRCLIB', style: Theme.of(context).textTheme.titleMedium),
          FutureBuilder<LyricsResult?>(
            future: _lyrics,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: HexagonalLoadingIndicator()),
                );
              }
              final LyricsResult? result = snapshot.data;
              if (result == null) {
                return ListTile(
                  leading: const Icon(Icons.lyrics_outlined),
                  title: Text(context.tr('No lyrics found')),
                  subtitle: Text(
                    context.tr(
                      'LRCLIB needs the track and artist names; edit the item info if they are missing.',
                    ),
                  ),
                );
              }
              if (result.instrumental) {
                return ListTile(
                  leading: const Icon(Icons.music_note),
                  title: Text(context.tr('Instrumental')),
                );
              }
              final List<TimedTextLine> synced = result.syncedLines;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (synced.isNotEmpty) ...[
                    Text(context.tr('Synced lyrics')),
                    for (final TimedTextLine line in synced)
                      ListTile(
                        dense: true,
                        leading: Text(_stamp(line.start)),
                        title: Text(line.text),
                      ),
                  ],
                  if (result.plainLyrics.trim().isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(context.tr('Plain lyrics')),
                    const SizedBox(height: 8),
                    SelectableText(result.plainLyrics),
                  ],
                ],
              );
            },
          ),
          const SizedBox(height: 24),
          Text(
            context.tr('Local subtitle files'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          FutureBuilder<List<File>>(
            future: _sidecars,
            builder: (context, snapshot) {
              final List<File> files = snapshot.data ?? const [];
              if (files.isEmpty) {
                return ListTile(
                  leading: const Icon(Icons.subtitles_outlined),
                  title: Text(
                    context.tr('No .lrc, .srt or .vtt beside this file'),
                  ),
                );
              }
              return Column(
                children: [
                  for (final File file in files)
                    ExpansionTile(
                      leading: const Icon(Icons.subtitles_outlined),
                      title: Text(p.basename(file.path)),
                      children: [
                        FutureBuilder<List<TimedTextLine>>(
                          future: readTimedTextFile(file),
                          builder: (context, linesSnapshot) {
                            final List<TimedTextLine> lines =
                                linesSnapshot.data ?? const [];
                            if (lines.isEmpty) {
                              return ListTile(
                                title: Text(
                                  context.tr('No timed lines parsed'),
                                ),
                              );
                            }
                            return Column(
                              children: [
                                for (final TimedTextLine line in lines)
                                  ListTile(
                                    dense: true,
                                    leading: Text(_stamp(line.start)),
                                    title: Text(line.text),
                                  ),
                              ],
                            );
                          },
                        ),
                      ],
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 24),
          Text('OpenSubtitles', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(
            context.tr(
              'Search only with your own API key. Downloading also needs your OpenSubtitles account, so it stays on their site for now.',
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _keyController,
            obscureText: true,
            decoration: InputDecoration(
              labelText: context.tr('Your OpenSubtitles API key'),
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _searchingOpen ? null : _searchOpen,
            icon: const Icon(Icons.search),
            label: Text(context.tr('Search subtitles')),
          ),
          if (_openError != null)
            ListTile(
              leading: const Icon(Icons.warning_amber),
              title: Text(_openError!),
            ),
          for (final OpenSubtitleResult result in _openResults)
            ListTile(
              leading: const Icon(Icons.subtitles_outlined),
              title: Text(
                result.fileName.isEmpty ? result.release : result.fileName,
              ),
              subtitle: Text(
                [
                  result.language,
                  result.release,
                ].where((part) => part.isNotEmpty).join(' • '),
              ),
            ),
        ],
      ),
    );
  }
}
