import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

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
  PlaylistPlayback._();
  static final PlaylistPlayback instance = PlaylistPlayback._();

  PlaylistItem? item;
  String? playerKey;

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

  /// §249: Play All / Shuffle queue.
  List<PlaylistItem> queue = const [];
  int queueIndex = -1;

  bool get hasNext => queueIndex >= 0 && queueIndex + 1 < queue.length;
  bool get hasPrevious => queueIndex > 0;

  /// §470: current playback mode (bar button cycles it).
  PlaylistPlaybackMode mode = PlaylistPlaybackMode.off;

  void cycleMode() {
    mode = PlaylistPlaybackMode
        .values[(mode.index + 1) % PlaylistPlaybackMode.values.length];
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
    switch (mode) {
      case PlaylistPlaybackMode.off:
        return hasNext ? queueIndex + 1 : null;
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

  /// §470: like toggle from the bar updates the playing
  /// item (and its queue entry) in place.
  void setItemLiked(bool liked) {
    final PlaylistItem? current = item;
    if (current == null) return;
    item = current.copyWith(liked: liked);
    if (queueIndex >= 0 && queueIndex < queue.length) {
      queue = [...queue]..[queueIndex] = item!;
    }
    notifyListeners();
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
  }) {
    this.item = item;
    this.playerKey = playerKey;
    this.queue = queue;
    this.queueIndex = queueIndex;
    error = null;
    nowPlaying = null;
    _leasePlayer(player ?? VideoService.playerForKey(playerKey));
    notifyListeners();
  }

  void clear() {
    _leasePlayer(null);
    item = null;
    playerKey = null;
    queue = const [];
    queueIndex = -1;
    error = null;
    nowPlaying = null;
    unawaited(_errorSubscription?.cancel());
    _errorSubscription = null;
    unawaited(_titleSubscription?.cancel());
    _titleSubscription = null;
    notifyListeners();
  }

  /// §386 honest playback failure, shown in the bar.
  void reportError(PlaylistItem playing) {
    if (item?.id != playing.id || playerKey != playing.playableUrl) return;
    error = playing.isRadio || playing.isStreaming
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
      if (item?.id != playing.id || playerKey != playing.playableUrl) {
        return;
      }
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
      (item.sourceKind == PlaylistSourceKind.file ||
          // §368: radio streams often have no extension.
          ((item.isRadio || item.isStreaming) && web) ||
          isDirectAudioUrl(key) ||
          isDirectVideoUrl(key));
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

/// §249: play [item] as part of [queue] (Play All /
/// Shuffle / next / previous). Direct media only; returns
/// false when the item has no direct file to control.
bool playPlaylistQueueItem(
  BuildContext context,
  PlaylistItem item, {
  List<PlaylistItem> queue = const [],
  int queueIndex = -1,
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
  PlaylistPlayback.instance.start(
    item,
    key,
    queue: queue,
    queueIndex: queueIndex,
  );
  try {
    final VideoPlayer player = context.read<VideoService>().getVideo(
      key,
      live: item.isRadio || item.isStreaming,
    );
    // §506: background lease (start ran before the
    // player existed, so it could not lease it yet).
    PlaylistPlayback.instance.adoptPlayer(player);
    PlaylistPlayback.instance.watchErrors(player, item);
    unawaited(
      player.play().catchError((Object _) {
        PlaylistPlayback.instance.reportError(item);
      }),
    );
  } on Object {
    // §386: honest error in the bar, never a grey screen.
    PlaylistPlayback.instance.reportError(item);
    return false;
  }
  return true;
}

/// §505/§506: a Gallery song OR video playing in its
/// detail adopts the shared playback bar (Music never
/// activated it: only Playlist items called start, and
/// §505 adopted audio only, so a video still stopped on
/// leaving). Same player key, so the bar controls the
/// very player already sounding and leases it (§506),
/// keeping it playing in the background after leaving
/// the detail; opening it from the bar resolves the
/// real post again. A player already in the bar (a
/// Playlist queue item opened in its detail) keeps its
/// item and queue untouched.
void registerGalleryMediaPlayback(
  Post post, {
  required String playerKey,
  required String host,
}) {
  if (PlaylistPlayback.instance.playerKey == playerKey &&
      PlaylistPlayback.instance.item != null) {
    return;
  }
  PlaylistPlayback.instance.start(
    PlaylistItem(
      title: manualTitleFromDescription(
        post.description,
        host: host,
        postId: post.id,
      ),
      mediaKind: post.type == PostType.video
          ? PlaylistMediaKind.video
          : PlaylistMediaKind.audio,
      sourceKind: PlaylistSourceKind.gallery,
      artist: (post.tags['artist'] ?? const <String>[]).firstOrNull ?? '',
      sourceHost: host,
      sourcePostId: post.id,
      url: postPageUrl(post: post, host: host),
      filePath: playerKey,
      // §524: a downloaded song's cover can be a local
      // file (embedded art); the bar paints coverPath
      // from disk and thumbnailUrl from the network.
      thumbnailUrl: (post.preview ?? post.sample ?? '').startsWith('http')
          ? (post.preview ?? post.sample ?? '')
          : '',
      coverPath: (post.preview ?? post.sample ?? '').startsWith('http')
          ? ''
          : (post.preview ?? post.sample ?? ''),
      nsfw: post.rating != Rating.s,
      liked: post.isFavorited,
    ),
    playerKey,
  );
}

/// §405: the full Gallery detail post for a Multimedia
/// item with no resolvable Gallery post (local file, radio,
/// streaming, direct link): same viewer, artist, tags,
/// player, file and source sections as Gallery, built from
/// what Multimedia knows about the item.
Post playlistItemPost(PlaylistItem item) {
  final String playable = item.playableUrl;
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
    id: -(item.id ?? playable.hashCode.abs() + 1),
    file: playable.isEmpty ? null : playable,
    sample: cover.isEmpty ? null : cover,
    preview: cover.isEmpty ? null : cover,
    width: 400,
    height: 400,
    ext: ext,
    size: 0,
    variants: null,
    tags: {
      if (item.artist.trim().isNotEmpty) 'artist': [item.artist.trim()],
      'general': [
        ...item.tags,
        if (item.isRadio) 'radio',
        if (item.isPodcast) 'podcast',
        if (item.isStreaming) 'streaming',
        if (item.sourceKind == PlaylistSourceKind.file) 'local_file',
        item.isVideo ? 'video' : 'music',
      ],
    },
    uploaderId: 0,
    uploaderName: item.artist.trim().isNotEmpty
        ? item.artist.trim()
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
      if (PlaylistPlayback.instance.item?.id == item.id &&
          PlaylistPlayback.instance.nowPlaying != null)
        'Now playing: ${PlaylistPlayback.instance.nowPlaying}',
      item.title,
      if (item.artist.isNotEmpty) item.artist,
      if (item.sourceHost.isNotEmpty) item.sourceHost,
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
      await pushResolvedPostDetail(context, result.post);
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

  /// §435: tapping the playback-bar title opens the
  /// detail of what is already playing without restarting
  /// it (no seek back to zero, queue untouched).
  bool startPlayback = true,
}) async {
  item = await resolveSavedRadioItem(context, item);
  if (!context.mounted) return;
  if (!playlistItemDirectlyPlayable(item)) markPlayed?.call();
  if (startPlayback && playlistItemDirectlyPlayable(item)) {
    playPlaylistQueueItem(context, item);
  }
  if (item.sourceKind == PlaylistSourceKind.gallery && item.url.isNotEmpty) {
    if (await openPlaylistItemInGallery(context, item)) return;
  }
  if (!context.mounted) return;
  await pushResolvedPostDetail(
    context,
    playlistItemPost(item),
    syntheticMultimedia: true,
  );
}

/// §471: system playback notification (Android media
/// session + foreground service). Dart sends the playing
/// item/state; the notification controls come back as
/// actions and drive the same player/queue as the bar.
const MethodChannel _mediaNotificationChannel = MethodChannel(
  'fluffyhoof/media_notification',
);

String _lastMediaNotificationPayload = '';

void _syncMediaNotification({
  required PlaylistItem? item,
  required bool playing,
  required bool hasQueue,
  String? nowPlaying,
}) {
  if (!Platform.isAndroid) return;
  final String payload = item == null
      ? ''
      : '${nowPlaying ?? item.title}|${item.artist}|$playing|$hasQueue';
  if (payload == _lastMediaNotificationPayload) return;
  _lastMediaNotificationPayload = payload;
  unawaited(() async {
    try {
      if (item == null) {
        await _mediaNotificationChannel.invokeMethod('clear');
      } else {
        await _mediaNotificationChannel.invokeMethod('update', {
          'title': nowPlaying ?? item.title,
          'artist': nowPlaying != null ? item.title : item.artist,
          'playing': playing,
          'hasQueue': hasQueue,
          'artwork': item.coverPath.isNotEmpty
              ? item.coverPath
              : item.thumbnailUrl,
        });
      }
    } on Object {
      // No notification (permission/plugin): playback
      // itself is unaffected.
    }
  }());
}

void _playlistStep(BuildContext context, int delta) {
  final PlaylistPlayback playback = PlaylistPlayback.instance;
  if (playback.queue.length < 2 || playback.queueIndex < 0) return;
  // §470: previous/next always work with a queue, wrapping
  // around the ends.
  final int next = (playback.queueIndex + delta) % playback.queue.length;
  playPlaylistQueueItem(
    context,
    playback.queue[next],
    queue: playback.queue,
    queueIndex: next,
  );
}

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
    final TextStyle style =
        Theme.of(context).textTheme.titleLarge ?? const TextStyle(fontSize: 22);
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
        const double gap = 48;
        final double span = painter.width + gap;
        return ClipRect(
          child: SizedBox(
            height: painter.height,
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                final double offset = -_controller.value * span;
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      left: offset,
                      child: Text(widget.text, maxLines: 1, style: style),
                    ),
                    Positioned(
                      left: offset + span,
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

class PlaylistPlaybackBar extends StatelessWidget {
  const PlaylistPlaybackBar({super.key});

  @override
  Widget build(BuildContext context) =>
      // §426: the bar rides in the app-shell Stack, outside
      // the Navigator, so it has no Overlay ancestor and
      // the Slider's OverlayPortal painted "No Overlay
      // widget found" under Bronies Radio. It brings its
      // own Overlay; empty areas pass taps through.
      _BarOverlay(builder: _buildBar);

  Widget _buildBar(BuildContext context) {
    // §386: the menu is ALWAYS above the player. The bar
    // rides over the Navigator, so while the drawer/menu
    // is open or unrolled it steps aside entirely (playback
    // continues) instead of covering the menu and its ☰.
    return ValueListenableBuilder<bool>(
      valueListenable: drawerExpandedSwitch,
      builder: (context, menuOpen, _) {
        if (menuOpen) return const SizedBox.shrink();
        // §441: menus always above content/player — any
        // open modal menu (sources sheet, dialog, popup)
        // hides the bar until it closes.
        return ValueListenableBuilder<int>(
          valueListenable: modalMenuCount,
          builder: (context, modalMenus, _) {
            if (modalMenus > 0) return const SizedBox.shrink();
            return _buildBarContent(context);
          },
        );
      },
    );
  }

  Widget _buildBarContent(BuildContext context) {
    return ListenableBuilder(
      listenable: PlaylistPlayback.instance,
      builder: (context, _) {
        final PlaylistItem? item = PlaylistPlayback.instance.item;
        final String? key = PlaylistPlayback.instance.playerKey;
        // §471: notification controls drive this player.
        _mediaNotificationChannel.setMethodCallHandler((call) async {
          if (call.method != 'action' || !context.mounted) return;
          final PlaylistItem? current = PlaylistPlayback.instance.item;
          final String? currentKey = PlaylistPlayback.instance.playerKey;
          switch (call.arguments) {
            case 'playPause':
              if (current == null || currentKey == null) return;
              final VideoPlayer player = context.read<VideoService>().getVideo(
                currentKey,
                live: current.isRadio || current.isStreaming,
              );
              if (player.state.playing) {
                await player.pause();
              } else {
                await player.play();
              }
            case 'next':
              _playlistStep(context, 1);
            case 'previous':
              _playlistStep(context, -1);
            case 'stop':
              if (current != null && currentKey != null) {
                await context
                    .read<VideoService>()
                    .getVideo(
                      currentKey,
                      live: current.isRadio || current.isStreaming,
                    )
                    .pause();
              }
              PlaylistPlayback.instance.clear();
          }
        });
        if (item == null || key == null) {
          _syncMediaNotification(item: null, playing: false, hasQueue: false);
          // §496: nothing playing, no bottom inset.
          if (playbackBarHeight.value != 0) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (PlaylistPlayback.instance.item == null) {
                playbackBarHeight.value = 0;
              }
            });
          }
          return const SizedBox.shrink();
        }
        // §474 corrected: Music uses the same playback
        // bar as radio, video, podcasts and streaming.
        // Okami reported the bar only activating for
        // radio/video as a bug, not as a request to hide
        // it for songs.
        final VideoPlayer player;
        try {
          player = context.watch<VideoService>().getVideo(
            key,
            live: item.isRadio || item.isStreaming,
          );
        } on Object {
          // §386 anti-grey: honest error bar with Stop,
          // never a full grey screen over the menu.
          // §496: it still overlays content, so it
          // reports its height like the normal bar.
          return PlaybackBarHeightReporter(
            child: Material(
              elevation: 8,
              color: Theme.of(context).colorScheme.surfaceContainerHigh,
              child: SafeArea(
                top: false,
                child: ListTile(
                  leading: const Icon(Icons.error_outline),
                  title: Text(item.title, maxLines: 1),
                  subtitle: Text(context.tr('This item could not play.')),
                  trailing: IconButton(
                    icon: const Icon(Icons.close),
                    tooltip: context.tr('Stop'),
                    onPressed: PlaylistPlayback.instance.clear,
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
        }) => IconButton(
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 34, minHeight: 40),
          iconSize: 20,
          icon: Icon(icon, color: color),
          tooltip: tooltip,
          onPressed: onPressed,
        );
        final PlaylistPlayback playback = PlaylistPlayback.instance;
        final bool hasQueue = playback.queue.length > 1;
        // §495: content slides underneath the floating
        // player bar (overlay, translucent) instead of the
        // bar pushing the page up. §496: the bar reports
        // its real height so scroll ends and floating
        // buttons rest just above it (Sources visible).
        return PlaybackBarHeightReporter(
          child: Material(
            elevation: 8,
            color: Colors.transparent,
            child: Stack(
              children: [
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
                SafeArea(
                  top: false,
                  // §587: fixed bar height (the height it
                  // already had on the phone) so the
                  // controls can sit in the middle of the
                  // height, between title and progress.
                  child: SizedBox(
                    height:
                        160 *
                        MediaQuery.textScalerOf(
                          context,
                        ).scale(1).clamp(1.0, 1.25),
                    child: Column(
                      children: [
                        Row(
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
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 10,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      // §585: big title, marquee
                                      // when it does not fit —
                                      // never cut with ellipsis.
                                      _MarqueeTitle(
                                        PlaylistPlayback.instance.nowPlaying ??
                                            item.title,
                                      ),
                                      if (PlaylistPlayback.instance.error !=
                                          null)
                                        Text(
                                          PlaylistPlayback.instance.error!,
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
                                      else if (PlaylistPlayback
                                              .instance
                                              .nowPlaying !=
                                          null)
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
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: [
                                // §470: like (Playlist favourite) and
                                // local bookmark of what is playing,
                                // in the same row, bar unchanged.
                                barButton(
                                  icon: item.liked
                                      ? Icons.favorite
                                      : Icons.favorite_border,
                                  tooltip: item.liked
                                      ? 'Remove from favourites'
                                      : 'Add to favourites',
                                  color: item.liked
                                      ? Theme.of(context).colorScheme.primary
                                      : null,
                                  onPressed: () {
                                    final bool liked = !item.liked;
                                    playback.setItemLiked(liked);
                                    if (item.id != null) {
                                      try {
                                        unawaited(
                                          PlaylistRepository(
                                            database: context
                                                .read<AppStorage>()
                                                .sqlite,
                                          ).setLiked(item.id!, liked),
                                        );
                                      } on Object {
                                        // Bar state already updated.
                                      }
                                    }
                                  },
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
                                ),
                                barButton(
                                  icon: Icons.skip_previous,
                                  tooltip: context.tr('Previous'),
                                  onPressed: hasQueue
                                      ? () => _playlistStep(context, -1)
                                      : null,
                                ),
                                StreamBuilder<bool>(
                                  stream: player.stream.playing,
                                  initialData: player.state.playing,
                                  builder: (context, snapshot) {
                                    final bool playing = snapshot.data ?? false;
                                    // §471 keep the system notification
                                    // in step with play/pause + title.
                                    _syncMediaNotification(
                                      item: item,
                                      playing: playing,
                                      hasQueue: hasQueue,
                                      nowPlaying: playback.nowPlaying,
                                    );
                                    return barButton(
                                      icon: playing
                                          ? Icons.pause
                                          : Icons.play_arrow,
                                      tooltip: playing ? 'Pause' : 'Play',
                                      onPressed: () => playing
                                          ? player.pause()
                                          : player.play(),
                                    );
                                  },
                                ),
                                barButton(
                                  icon: Icons.skip_next,
                                  tooltip: context.tr('Next'),
                                  onPressed: hasQueue
                                      ? () => _playlistStep(context, 1)
                                      : null,
                                ),
                                // §470: playback mode cycles normal →
                                // repeat queue → repeat one → shuffle.
                                barButton(
                                  icon: switch (playback.mode) {
                                    PlaylistPlaybackMode.off => Icons.repeat,
                                    PlaylistPlaybackMode.repeatAll =>
                                      Icons.repeat,
                                    PlaylistPlaybackMode.repeatOne =>
                                      Icons.repeat_one,
                                    PlaylistPlaybackMode.shuffle =>
                                      Icons.shuffle,
                                  },
                                  tooltip: switch (playback.mode) {
                                    PlaylistPlaybackMode.off =>
                                      'Mode: normal (tap for repeat)',
                                    PlaylistPlaybackMode.repeatAll =>
                                      'Mode: repeat queue',
                                    PlaylistPlaybackMode.repeatOne =>
                                      'Mode: repeat one',
                                    PlaylistPlaybackMode.shuffle =>
                                      'Mode: shuffle',
                                  },
                                  color:
                                      playback.mode == PlaylistPlaybackMode.off
                                      ? null
                                      : Theme.of(context).colorScheme.primary,
                                  onPressed: playback.cycleMode,
                                ),
                                // §249/§470: a finished track advances
                                // by mode (repeat one restarts it).
                                StreamBuilder<bool>(
                                  stream: player.stream.completed,
                                  builder: (context, snapshot) {
                                    if (snapshot.data == true) {
                                      WidgetsBinding.instance
                                          .addPostFrameCallback((_) {
                                            if (!context.mounted) return;
                                            if (playback.mode ==
                                                PlaylistPlaybackMode
                                                    .repeatOne) {
                                              unawaited(
                                                player
                                                    .seek(Duration.zero)
                                                    .then((_) => player.play()),
                                              );
                                              return;
                                            }
                                            final int? next = playback
                                                .completionIndex();
                                            if (next != null &&
                                                next < playback.queue.length) {
                                              playPlaylistQueueItem(
                                                context,
                                                playback.queue[next],
                                                queue: playback.queue,
                                                queueIndex: next,
                                              );
                                            }
                                          });
                                    }
                                    return const SizedBox.shrink();
                                  },
                                ),
                                barButton(
                                  icon: Icons.close,
                                  tooltip: context.tr('Stop'),
                                  onPressed: () {
                                    player.pause();
                                    PlaylistPlayback.instance.clear();
                                  },
                                ),
                              ],
                            ),
                          ),
                        ),
                        // §587: the outer SafeArea already
                        // keeps the progress line above the
                        // gesture bar; VideoBar's own
                        // SafeArea added the inset a second
                        // time and pushed the controls off
                        // the middle of the height.
                        MediaQuery.removePadding(
                          context: context,
                          removeBottom: true,
                          child: VideoBar(
                            player: player,
                            showFullscreen: false,
                            frameBound: false,
                          ),
                        ),
                      ],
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
  final VideoPlayer player;

  @override
  Widget build(BuildContext context) {
    final Widget? media;
    if (item.isVideo) {
      media = StreamBuilder<bool>(
        stream: player.initialized,
        initialData: player.isInitialized,
        builder: (context, snapshot) {
          if (!(snapshot.data ?? false)) return const SizedBox.shrink();
          return Video(
            controller: player.controller,
            fill: Colors.transparent,
            controls: null,
            // §525: videos keep sounding in the
            // background when leaving the app, like
            // songs (media_kit pauses video surfaces
            // on background by default).
            pauseUponEnteringBackgroundMode: false,
            fit: BoxFit.cover,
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
    builder: (context) => widget.builder(context),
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

  final List<PlaylistItem> history =
      visible.where((i) => i.lastPlayedAt != null).toList()
        ..sort((a, b) => b.lastPlayedAt!.compareTo(a.lastPlayedAt!));
  return {
    PlaylistSection.audio: recent(
      (i) => !i.isVideo && !i.isRadio && !i.isPodcast && !i.isStreaming,
    ),
    PlaylistSection.video: recent((i) => i.isVideo && !i.isStreaming),
    PlaylistSection.radio: recent((i) => i.isRadio),
    PlaylistSection.podcast: recent((i) => i.isPodcast),
    PlaylistSection.streaming: recent((i) => i.isStreaming),
    PlaylistSection.favourites: recent((i) => i.liked),
    PlaylistSection.history: history.take(cap).toList(),
    PlaylistSection.watchLater: recent((i) => i.watchLater),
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
Future<void> showAddMultimediaMenu(BuildContext context) async {
  final String? choice = await showHomeAddMenu(
    context,
    title: context.tr('Add to Multimedia'),
    entries: [
      HomeAddEntry(
        value: 'audio',
        icon: Icons.music_note,
        title: context.tr('Music'),
        subtitle: context.tr('Add a song manually, by file, link or post'),
      ),
      HomeAddEntry(
        value: 'video',
        icon: Icons.play_circle_outline,
        title: 'Video',
        subtitle: context.tr('Add a video manually, by file, link or post'),
      ),
      HomeAddEntry(
        value: 'radio',
        icon: Icons.radio,
        title: 'Radio',
        subtitle: context.tr('Add a radio station by stream or player URL'),
      ),
      HomeAddEntry(
        value: 'podcast',
        icon: Icons.podcasts_outlined,
        title: 'Podcasts',
        subtitle: context.tr('Add a podcast episode manually, by file or link'),
      ),
      HomeAddEntry(
        value: 'streaming',
        icon: Icons.live_tv,
        title: 'Streaming',
        subtitle: context.tr('Add a live stream with your own name and logo'),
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
      ),
    ),
  );
}

class MultimediaHomePage extends StatefulWidget {
  const MultimediaHomePage({
    super.key,
    this.onOpenNewSubmissions,
    this.onOpenTimeline,
    this.onOpenGalleryFavourites,
  });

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
    super.dispose();
  }

  void _refresh() {
    if (mounted) {
      setState(() {
        _future = _repository.allItems();
      });
    }
  }

  void _openSection(PlaylistSection section) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            PlaylistPage(title: section.label, initialSection: section),
      ),
    );
  }

  void _play(PlaylistItem item) {
    unawaited(
      openPlaylistItem(
        context,
        item,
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
          title: Text(context.tr('Multimedia Home')),
          // §428: sources button at the top of Multimedia
          // Home too, same bottom sheet as the sections
          // (§427) — it was only inside the sections.
          actions: [MultimediaSourcesButton()],
        ),
      ),
      drawer: routerDrawerFor(context),
      // §413: Multimedia Home gets the same "+" as Fiction/
      // Creator Home, with the unified Home add menu.
      floatingActionButton: HomeAddFab(
        tooltip: context.tr('Add to Multimedia'),
        onPressed: () => showAddMultimediaMenu(context),
      ),
      body: FutureBuilder<List<PlaylistItem>>(
        future: _future,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: HexagonalLoadingIndicator());
          }
          final Map<PlaylistSection, List<PlaylistItem>> sections =
              multimediaHomeSections(snapshot.data!, hideNsfw: hideNsfw);
          const List<PlaylistSection> order = [
            PlaylistSection.audio,
            PlaylistSection.video,
            PlaylistSection.radio,
            PlaylistSection.podcast,
            PlaylistSection.streaming,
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
                      onTap: () => _play(item),
                      onMenu: () => _openSection(section),
                    );
                  },
                ),
                const SizedBox(height: 24),
              ],
            );
          }

          final bool anyLocal = sections.values.any((l) => l.isNotEmpty);
          return ListView(
            padding: const EdgeInsets.all(12),
            children: [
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
                      count: snapshot.data!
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
              const SizedBox(height: 24),
              for (final PlaylistSection section in order)
                sectionBlock(section),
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

class PlaylistPage extends StatefulWidget {
  const PlaylistPage({
    super.key,
    this.folderId,
    this.title = 'Playlist',
    this.folderKind = 'mixed',
    this.initialSection,
    this.autoAdd = false,
  });

  /// §413: open this section's add menu on arrival
  /// (Multimedia Home "+" selector).
  final bool autoAdd;

  final int? folderId;
  final String title;
  final String folderKind;
  final PlaylistSection? initialSection;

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
  String _query = '';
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
            _ => null,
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
            initialContentType: switch (_section) {
              PlaylistSection.video => 'video',
              PlaylistSection.radio => 'radio',
              PlaylistSection.podcast => 'podcast',
              PlaylistSection.streaming => 'streaming',
              _ => 'music',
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
    // §283 (Okami 2026-12-13): no extension filter — the
    // Android picker greys out files whose MIME it cannot map
    // (e.g. .opus in Lost & Found), so any file can be picked
    // and the audio/video check happens here instead.
    final FilePickerResult? result;
    try {
      result = await FilePicker.platform.pickFiles(
        dialogTitle: 'Add audio or video files',
        type: FileType.any,
        allowMultiple: true,
        withData: true,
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
    final Directory dir = Directory(
      p.join(
        (await getApplicationSupportDirectory()).path,
        'studio_playlist_files',
      ),
    );
    if (!dir.existsSync()) await dir.create(recursive: true);
    int added = 0;
    int skipped = 0;
    final Set<PlaylistMediaKind> addedKinds = {};
    for (final PlatformFile file in result.files) {
      final PlaylistMediaKind? kind = playlistMediaKindFor(file.name);
      if (kind == null) {
        skipped++;
        continue;
      }
      // Copy into the app (Android picker paths are content
      // URIs that do not survive), like Attach File.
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
        skipped++;
        continue;
      }
      // §319: embedded album art at import (isolate parse,
      // quiet null on failure — the file still imports).
      final String cover =
          await saveEmbeddedMediaCover(
            stored,
            video: kind == PlaylistMediaKind.video,
          ) ??
          '';
      await _repository.addItem(
        PlaylistItem(
          folderId: widget.folderId,
          title: p.basenameWithoutExtension(file.name),
          mediaKind: kind,
          sourceKind: PlaylistSourceKind.file,
          filePath: stored,
          coverPath: cover,
        ),
      );
      added++;
      addedKinds.add(kind);
    }
    if (mounted && widget.folderId == null && addedKinds.length == 1) {
      setState(() => _section = _sectionFor(addedKinds.single));
    }
    if (mounted && (added > 0 || skipped > 0)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            added > 0
                ? 'Added $added to Playlist'
                      '${skipped > 0 ? ' ($skipped skipped: not audio/video)' : ''}'
                : 'No audio or video files were added '
                      '($skipped skipped).',
          ),
        ),
      );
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

  void _play(PlaylistItem item) {
    unawaited(
      openPlaylistItem(
        context,
        item,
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
              category: switch (_section) {
                PlaylistSection.audio => MultimediaSourceCategory.music,
                PlaylistSection.video => MultimediaSourceCategory.video,
                PlaylistSection.radio => MultimediaSourceCategory.radio,
                PlaylistSection.podcast => MultimediaSourceCategory.podcast,
                PlaylistSection.streaming => MultimediaSourceCategory.streaming,
                _ => null,
              },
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
                TextField(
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
                          ),
                        ),
                      ),
                      onMenu: () => _folderMenu(folder),
                    );
                    Widget itemTile(PlaylistItem item) => ListenableBuilder(
                      listenable: PlaylistPlayback.instance,
                      builder: (context, _) => _PlaylistTile(
                        // §250: playing indicator on the track.
                        playing:
                            PlaylistPlayback.instance.item?.id != null &&
                            PlaylistPlayback.instance.item?.id == item.id,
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
                        onTap: () => _play(item),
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
                          : itemTile(gridItems[index - gridFolders.length]),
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
                                ? Center(
                                    child: Padding(
                                      padding: const EdgeInsets.all(24),
                                      child: Text(
                                        searching
                                            ? 'No ${_section.label} matches '
                                                  'this search.'
                                            : switch (_section) {
                                                PlaylistSection.favourites =>
                                                  'No favourites yet. Tap '
                                                      'the heart on a song, '
                                                      'video, radio, podcast or stream.',
                                                PlaylistSection.history =>
                                                  'Nothing played yet. '
                                                      'What you play in '
                                                      'Multimedia appears here.',
                                                PlaylistSection.watchLater =>
                                                  'Nothing in Watch Later. '
                                                      'Use a tile menu to '
                                                      'save it for later.',
                                                _ =>
                                                  'No ${_section.label} '
                                                      'folders or items yet. '
                                                      'Add one with the "+" '
                                                      'menu.',
                                              },
                                        textAlign: TextAlign.center,
                                      ),
                                    ),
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
                              ? Center(
                                  child: Padding(
                                    padding: EdgeInsets.all(24),
                                    child: Text(
                                      context.tr(
                                        'This folder is empty. Add an audio/video file, a link, a Gallery post or a radio station with the "+" menu.',
                                      ),
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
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
