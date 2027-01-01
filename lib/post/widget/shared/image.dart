import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:saf_stream/saf_stream.dart';

/// §409: a Creator/Multimedia synthetic post can carry a
/// local file path (or file:// URI) as its image; the
/// Gallery viewer paints it from disk instead of treating
/// the path as a network URL.
File? postImageLocalFile(String? value) {
  if (value == null || value.isEmpty) return null;
  if (value.startsWith('file://')) {
    try {
      return File(Uri.parse(value).toFilePath());
    } on Object {
      return null;
    }
  }
  if (value.startsWith('/') || RegExp(r'^[A-Za-z]:[\\/]').hasMatch(value)) {
    return File(value);
  }
  return null;
}

/// §653: Android SAF downloads carry a content:// URI, not
/// a filesystem path. Paint the complete downloaded image
/// from SAF bytes offline instead of sending the URI to the
/// network loader (broken triangle, then remote thumbnail).
bool postImageIsSafContent(String? value) =>
    value?.startsWith('content://') ?? false;

final Map<String, Future<Uint8List>> _safImageBytesCache = {};
final Map<String, Uint8List> _safImageBytesResolved = {};

Future<Uint8List> postSafImageBytes(String uri) {
  final Future<Uint8List>? cached = _safImageBytesCache[uri];
  if (cached != null) return cached;
  if (_safImageBytesCache.length >= 8) {
    _safImageBytesCache.remove(_safImageBytesCache.keys.first);
  }
  // §668: a transient SAF read failure must not paint
  // the error triangle over a file that exists: retry
  // the read before surfacing an error.
  final Future<Uint8List> future = () async {
    Object? last;
    for (int attempt = 0; attempt < 3; attempt++) {
      try {
        final Uint8List bytes = await SafStream().readFileBytes(uri);
        _safImageBytesResolved[uri] = bytes;
        return bytes;
      } on Object catch (error) {
        last = error;
        if (attempt < 2) {
          await Future<void>.delayed(
            Duration(milliseconds: 250 * (attempt + 1)),
          );
        }
      }
    }
    throw last ?? StateError('SAF read failed');
  }();
  _safImageBytesCache[uri] = future;
  future.then(
    (_) {},
    onError: (Object _) {
      if (_safImageBytesCache[uri] == future) {
        _safImageBytesCache.remove(uri);
      }
    },
  );
  return future;
}

class _SafContentImage extends StatelessWidget {
  const _SafContentImage({
    required this.uri,
    required this.fit,
    required this.load,
    required this.width,
    required this.height,
  });

  final String uri;
  final BoxFit? fit;
  final ImageLoadController? load;

  /// §1023: finite display size always — infinity made
  /// ImageSizeInfo compute Infinity/NaN toInt (306 log
  /// repeats, Okami 2026-12-25) and the viewer black.
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List>(
      future: postSafImageBytes(uri),
      initialData: _safImageBytesResolved[uri],
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          load?.report(uri, ImageFailed(snapshot.error!));
          return defaultErrorBuilder(context, uri, snapshot.error!);
        }
        final Uint8List? bytes = snapshot.data;
        if (bytes == null) {
          load?.report(uri, const ImageLoading(null));
          return const Center(child: HexagonalLoadingIndicator(size: 30));
        }
        load?.report(uri, const ImageLoaded());
        return Image.memory(
          bytes,
          fit: fit,
          width: width,
          height: height,
          gaplessPlayback: true,
          frameBuilder: (context, child, frame, wasSync) =>
              frame == null && !wasSync
              ? const Center(child: HexagonalLoadingIndicator(size: 30))
              : child,
          errorBuilder: (context, error, stackTrace) =>
              defaultErrorBuilder(context, uri, error),
        );
      },
    );
  }
}

class PostImageWidget extends StatelessWidget {
  /// Displays the image of a post.
  ///
  /// Provides various preview options while loading.
  const PostImageWidget({
    super.key,
    required this.post,
    required this.size,
    this.showProgress = true,
    this.withLowRes = true,
    this.fit = BoxFit.contain,
    this.cacheSize,
    this.lowResCacheSize,
    this.load,
  });

  /// The post which provides the image.
  final PostSummary post;

  /// How the image should be fit.
  final BoxFit fit;

  /// The image size to be selected from that post (preview, sample, file).
  final PostImageSize size;

  /// Whether to display progress while the the image is loading.
  final bool showProgress;

  /// Whether an already loaded lower resolution image should be displayed while the image is loading.
  final bool withLowRes;

  /// The cache size for this image.
  final int? cacheSize;

  /// The cache size of a previously loaded lower resolution image.
  /// Used to bridge the gap between loading a downsized image and the full sized one.
  final int? lowResCacheSize;

  final ImageLoadController? load;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Builder(
        builder: (context) {
          double aspectRatio = post.safeAspectRatio;

          switch (size) {
            case PostImageSize.preview:
              return RawPostImageWidget(
                post: post,
                size: PostImageSize.preview,
                showProgress: showProgress,
                fit: fit,
                cacheSize: cacheSize,
              );
            case PostImageSize.sample:
              return RawPostImageWidget(
                stacked: withLowRes,
                post: post,
                size: PostImageSize.sample,
                showProgress: showProgress,
                fit: fit,
                cacheSize: cacheSize,
                load: load,
                progressIndicatorBuilder: withLowRes
                    ? (context, url, progress) => ImageProgressWrapper(
                        aspectRatio: aspectRatio,
                        progress: load == null ? progress.progress : null,
                        child: lowResCacheSize != null
                            ? RawPostImageWidget(
                                post: post,
                                size: PostImageSize.sample,
                                fit: fit,
                                cacheSize: lowResCacheSize,
                              )
                            : RawPostImageWidget(
                                post: post,
                                size: PostImageSize.preview,
                                fit: fit,
                              ),
                      )
                    : null,
              );
            case PostImageSize.file:
              return RawPostImageWidget(
                stacked: true,
                post: post,
                size: PostImageSize.file,
                showProgress: showProgress,
                fit: fit,
                cacheSize: cacheSize,
                load: load,
                progressIndicatorBuilder: (context, url, progress) =>
                    ImageProgressWrapper(
                      progress: load == null ? progress.progress : null,
                      aspectRatio: aspectRatio,
                      child: RawPostImageWidget(
                        post: post,
                        size: PostImageSize.sample,
                        showProgress: showProgress,
                        fit: fit,
                        cacheSize: lowResCacheSize,
                      ),
                    ),
              );
          }
        },
      ),
    );
  }
}

class RawPostImageWidget extends StatefulWidget {
  const RawPostImageWidget({
    super.key,
    required this.post,
    required this.size,
    this.fit,
    this.progressIndicatorBuilder,
    this.stacked = false,
    this.showProgress = true,
    this.cacheSize,
    this.load,
  });

  final PostSummary post;
  final PostImageSize size;
  final BoxFit? fit;
  final ProgressIndicatorBuilder? progressIndicatorBuilder;
  final bool stacked;
  final bool showProgress;
  final int? cacheSize;
  final ImageLoadController? load;

  @override
  State<RawPostImageWidget> createState() => _RawPostImageWidgetState();
}

class _RawPostImageWidgetState extends State<RawPostImageWidget> {
  ImageProvider? _held;
  ImageStream? _stream;
  late final ImageStreamListener _listener = ImageStreamListener(
    (image, synchronousCall) => image.dispose(),
    // A failed load must not stay held: the listener keeps the
    // errored completer alive in the image cache, so every
    // rebuild of this tile replays the same failure and the
    // tile stays black until a different URL (the detail
    // preview) replaces it. Evict and retry instead.
    onError: (error, stackTrace) => _scheduleRetry(),
  );

  int _attempt = 0;
  String? _retryUrl;
  Timer? _retryTimer;
  Timer? _timeoutTimer;
  bool _loaded = false;
  bool _timedOut = false;

  /// The other size's URL, once the requested one has failed
  /// for good: the same image is served under more than one
  /// URL, and either can fail while the other serves.
  String? _overrideUrl;

  /// Fallback URLs already tried for this post/size.
  final Set<String> _fallbackTried = {};

  // §503 Inkbunny private media: sid requested once when
  // missing, force-refreshed once after a failed load.
  bool _inkbunnySidRequested = false;
  bool _inkbunnySidForceRetried = false;

  void _requestInkbunnySid(String url) {
    if (_inkbunnySidRequested || !inkbunnyMediaSidMissing(url)) return;
    _inkbunnySidRequested = true;
    ensureInkbunnyMediaRefresher();
    unawaited(
      refreshInkbunnyMediaSid().then((_) {
        if (!mounted || _url != url) return;
        _stream?.removeListener(_listener);
        _stream = null;
        _held = null;
        setState(() => _attempt++);
        _armTimeout();
      }),
    );
  }

  /// A tile must never wait forever: if the CDN has not
  /// delivered in time, show the error and retry (evicting
  /// the hung cache entry) instead of a black tile.
  void _armTimeout() {
    _timeoutTimer?.cancel();
    _loaded = false;
    _timedOut = false;
    // §759: an E-Hentai sprite thumb shares one sheet with
    // the whole pool window; the grid arms a timeout per
    // tile, and 15s was not enough for the sheet on a slow
    // CDN — most tiles warned while reader modes (full
    // page resolve) loaded. Give the shared sheet longer.
    final bool sprite = mediaSpriteCrop(_url) != null;
    // §821: Newgrounds medium_views renditions are ~1 MB
    // each; a grid burst on mobile data needs longer
    // than 15s before the tile warns and evicts the
    // partial download.
    final bool ngfiles = (_url ?? '').contains('.ngfiles.com/');
    // §1133 (Okami 2026-12-28 11:18 CST, PC e926 grid
    // all hexagon: «E621 sigue fallando a veces»): a
    // challenged static*.e926.net request hangs instead
    // of erroring, so the 15s timeout burned per attempt
    // before the §1110 mirror was ever tried. Six
    // seconds is plenty for a preview tier; the mirror
    // then gets its own full timeout.
    final bool e926Static = _url != null && _isE621FamilyStaticUrl(_url!);
    _timeoutTimer = Timer(
      Duration(
        seconds: sprite || ngfiles
            ? 60
            : e926Static
            ? 10
            : 15,
      ),
      () {
        if (!mounted || _loaded) return;
        setState(() => _timedOut = true);
        _scheduleRetry();
      },
    );
  }

  static const int _maxRetries = 3;

  static bool _isE621FamilyStaticUrl(String url) => RegExp(
    r'^static\d+\.(e621|e926)\.net$',
  ).hasMatch(Uri.tryParse(url)?.host ?? '');

  void _scheduleRetry() {
    final String? url = _url;
    if (url == null) return;
    // §1153 enmienda: upstream no espeja ni cae de tier al
    // primer fallo; pide la URL propia y espera. El espejo
    // §658/§1110/§1133 y la caída §1153 nunca se probaron en
    // dispositivo y solo agregaban churn de caché/timeout.
    // Queda el reintento misma-URL disperso de abajo y, tras
    // agotarlo, el fallback a otro tier propio.
    if (_attempt >= _maxRetries) {
      // Retrying the same URL is done; the post carries the
      // same image under another size's URL (the detail
      // preview and the real file are different URLs), so
      // try that one before leaving a dead warning tile.
      _scheduleFallback();
      return;
    }
    if (_retryUrl == url && _retryTimer != null) return;
    _retryUrl = url;
    _retryTimer?.cancel();
    // §503: a failed Inkbunny private image may just carry
    // an expired sid — force one fresh login before retrying
    // the same URL with the dead sid.
    final bool refreshSid =
        isInkbunnyPrivateMediaUrl(url) && !_inkbunnySidForceRetried;
    if (refreshSid) _inkbunnySidForceRetried = true;
    // §529 itch.io 429: a whole grid retrying at 0.9s steps
    // re-trips the limit. itch.zone covers back off longer
    // and spread by URL hash so tiles do not retry in sync.
    final bool itchMedia = url.contains('.itch.zone/');
    // §1133: same spread for the e621 family CDN — a
    // whole grid retrying in sync re-trips the throttle
    // that failed it («sigue fallando a veces»).
    final bool e621Family = _isE621FamilyStaticUrl(url);
    final int retryMs = itchMedia
        ? 4000 * (_attempt + 1) + (url.hashCode.abs() % 2000)
        : e621Family
        ? 1500 * (_attempt + 1) + (url.hashCode.abs() % 1500)
        : 900 * (_attempt + 1);
    _retryTimer = Timer(Duration(milliseconds: retryMs), () async {
      if (refreshSid) {
        ensureInkbunnyMediaRefresher();
        await refreshInkbunnyMediaSid(force: true);
        if (!mounted || _url != url) return;
      }
      _retryTimer = null;
      if (!mounted || _url != url) return;
      // Drop the failed entry from both caches so the retry
      // really goes back to the network. §759: never evict
      // a shared E-Hentai sprite sheet — one grid tile
      // timing out evicted it for every other tile in the
      // pool window, cascading the warning icons.
      final BaseCacheManager cacheManager = context.read<BaseCacheManager>();
      if (mediaSpriteCrop(url) == null)
        PaintingBinding.instance.imageCache.evict(
          CachedNetworkImageProvider(
            resolveMediaUrl(mediaUrlWithoutSpriteCrop(url)),
            cacheKey: mediaCacheKeyForUrl(mediaUrlWithoutSpriteCrop(url)),
            headers: _headers(url),
            cacheManager: cacheManager,
          ),
        );
      if (mediaSpriteCrop(url) == null) {
        // §903: await the eviction. Fire-and-forget let the
        // retry re-read the same poisoned cached file
        // before the delete landed, burn all attempts on
        // it, and warn again on every visit (Newgrounds
        // tiles unchanged across §901).
        try {
          await cacheManager.removeFile(
            mediaCacheKeyForUrl(mediaUrlWithoutSpriteCrop(url)),
          );
        } on Object {
          // A cache that cannot evict still gets the retry.
        }
        if (!mounted || _url != url) return;
      }
      _stream?.removeListener(_listener);
      _stream = null;
      _held = null;
      setState(() => _attempt++);
      _armTimeout();
    });
  }

  /// Switches to the post's other size URL once the requested
  /// one has failed for good. The detail preview (`@600` on
  /// FurAffinity) and the real file are different URLs for the
  /// same image, and either can fail while the other serves
  /// (phone evidence 2026-12-11: FurAffinity detail #67176439
  /// showed the warning while the same image's thumb served
  /// in the pool cover, and the browser showed the file).
  void _scheduleFallback() {
    final String? fallback = _fallbackUrl;
    final String? url = _url;
    if (fallback == null || url == null) return;
    if (_retryUrl == fallback && _retryTimer != null) return;
    _fallbackTried.addAll([url, fallback]);
    _retryUrl = fallback;
    _retryTimer?.cancel();
    _retryTimer = Timer(const Duration(milliseconds: 300), () async {
      _retryTimer = null;
      if (!mounted || _url == fallback) return;
      // Drop the failed entry from both caches so the fallback
      // load is not served the same failure (§759: never a
      // shared sprite sheet).
      final BaseCacheManager cacheManager = context.read<BaseCacheManager>();
      if (mediaSpriteCrop(url) == null)
        PaintingBinding.instance.imageCache.evict(
          CachedNetworkImageProvider(
            resolveMediaUrl(mediaUrlWithoutSpriteCrop(url)),
            cacheKey: mediaCacheKeyForUrl(mediaUrlWithoutSpriteCrop(url)),
            headers: _headers(url),
            cacheManager: cacheManager,
          ),
        );
      if (mediaSpriteCrop(url) == null) {
        // §903: await the eviction, as in _scheduleRetry.
        try {
          await cacheManager.removeFile(
            mediaCacheKeyForUrl(mediaUrlWithoutSpriteCrop(url)),
          );
        } on Object {
          // A cache that cannot evict still gets the fallback.
        }
        if (!mounted || _url != url) return;
      }
      _stream?.removeListener(_listener);
      _stream = null;
      _held = null;
      _overrideUrl = fallback;
      setState(() => _attempt = 0);
      _armTimeout();
    });
  }

  static String? _baseUrlFor(PostSummary post, PostImageSize size) =>
      postImageDisplayUrl(post, size);

  /// §530: E-Hentai/ExHentai media shares the ehgt/hath
  /// CDNs; the post's own gallery source says which side
  /// hotlinked it, including after an app restart when no
  /// referer was registered this run. Referer only — the
  /// website session never travels to the CDN.
  Map<String, String>? _headers(String url) {
    final PostSummary post = widget.post;
    String? referer;
    if (post is Post) {
      for (final String source in post.sources) {
        if (isEhentaiFamilyHost(source)) {
          referer = source;
          break;
        }
      }
    }
    return mediaHttpHeaders(url, referer: referer);
  }

  String? get _baseUrl => _baseUrlFor(widget.post, widget.size);

  String? get _url => _overrideUrl ?? _baseUrl;

  /// The other size URL to try when the requested one will
  /// not load, or null when there is no different one.
  String? get _fallbackUrl {
    final String? current = _url;
    if (current == null) return null;
    // §658: walk every tier, not only one other size.
    // Sample -> preview used to dead-end there: when the
    // preview also failed (Flatpak e926 grid), the file
    // was never tried and the tile stayed a hexagon /
    // warning although the post itself had loaded.
    final List<String?> candidates = [
      // §1110 (Okami 2026-12-27 02:45 CST, new-tab
      // search «beastars» on e926: «Salio asi al usar
      // la barra de busqueda del new tab» — every tile
      // hexagon/warning): the §658 e621 mirror sat
      // LAST, behind the e926 sample and the huge e926
      // file, each burning its retries/timeout against
      // the same Cloudflare challenge before the mirror
      // was ever tried, so the grid never recovered.
      // The mirror of the same tier is the first
      // fallback now; the e926 tiers stay after it.
      ...switch (widget.size) {
        PostImageSize.preview => [widget.post.sample, widget.post.file],
        // §526: a failed sample falls back to the tile-sized
        // preview before the huge original, which left e621
        // Home tiles black while it downloaded/failed.
        PostImageSize.sample => [widget.post.preview, widget.post.file],
        PostImageSize.file => [widget.post.sample, widget.post.preview],
      },
      // A FurAffinity list post carries the same thumb as
      // sample and preview and no file, so there is no other
      // size URL: the same thumb at another served size
      // (@600 is the detail preview, @200/@300/@400 the list
      // sizes) is a different URL the CDN may serve while
      // the grid size is 403/429ing (phone evidence
      // 2026-12-11: Favorites warning tiles that loaded on
      // open, where the detail @600 replaced the thumb).
      ..._furAffinityThumbSizes(current),
      // §1153 enmienda: espejo solo tras agotar tiers propios.
      ..._e926MirrorUrls(widget.post, widget.size),
    ];
    for (final String? candidate in candidates) {
      // §712: never fall back to a media file the image
      // widget cannot paint (a video post's mp4 sample):
      // retrying it downloads the whole video per tile.
      if (candidate == null ||
          candidate == current ||
          _fallbackTried.contains(candidate) ||
          !mediaUrlIsPaintableImage(candidate)) {
        continue;
      }
      return candidate;
    }
    return null;
  }

  /// §658: only e926 thumbs fail in the Flatpak grid
  /// while e621 and blep load (Okami, 2026-12-17):
  /// static1.e926.net sits behind a Cloudflare
  /// challenge for app requests, static1.e621.net
  /// serves the same md5 layout directly. Mirror the
  /// same tier path to the e621 CDN; the post itself
  /// stays e926. §1110: requested tier first, so a
  /// grid preview mirrors to the preview, never
  /// straight to the huge file.
  static Iterable<String> _e926MirrorUrls(
    PostSummary post,
    PostImageSize size,
  ) sync* {
    // §1153 enmienda: último recurso tras tiers propios;
    // preview primero por ser el tier ligero.
    for (final String? url in [post.preview, post.sample, post.file]) {
      if (url == null) continue;
      final Uri? uri = Uri.tryParse(url);
      if (uri == null ||
          !RegExp(r'^static\d+\.e926\.net$').hasMatch(uri.host)) {
        continue;
      }
      yield uri.replace(host: 'static1.e621.net').toString();
    }
  }

  static Iterable<String> _furAffinityThumbSizes(String url) sync* {
    final RegExpMatch? match = RegExp(
      r'^(https://t\.furaffinity\.net/\d+)@\d+(-\d+\.[a-zA-Z]+(?:\?.*)?)$',
    ).firstMatch(url);
    if (match == null) return;
    for (final int size in const [600, 400, 200]) {
      yield '${match.group(1)}@$size${match.group(2)}';
    }
  }

  bool get _wide => widget.post.width > widget.post.height;

  void _hold() {
    final String? url = _url;
    if (postImageLocalFile(url) != null ||
        postImageIsSafContent(url) ||
        // §1355: inline data paints from memory, no hold.
        mediaUrlIsInlineData(url)) {
      _loaded = true;
      _timeoutTimer?.cancel();
      return;
    }
    if (url == null) {
      _stream?.removeListener(_listener);
      _stream = null;
      _held = null;
      return;
    }
    _requestInkbunnySid(url);
    // §759: hold the sprite sheet exactly as
    // MediaSpriteCropImage paints it (unresized, same
    // provider/cache key). A ResizeImage hold decoded the
    // huge sheet a second time per grid tile and competed
    // with the crop paint; reader modes resolve the full
    // page instead, which is why only grid broke.
    final bool sprite = mediaSpriteCrop(url) != null;
    final ImageProvider image = ResizeImage.resizeIfNeeded(
      sprite || _wide ? null : widget.cacheSize,
      sprite || !_wide ? null : widget.cacheSize,
      CachedNetworkImageProvider(
        resolveMediaUrl(mediaUrlWithoutSpriteCrop(url)),
        cacheKey: mediaCacheKeyForUrl(mediaUrlWithoutSpriteCrop(url)),
        headers: _headers(url),
        cacheManager: context.read<BaseCacheManager>(),
      ),
    );
    if (image == _held) return;
    _held = image;
    _stream?.removeListener(_listener);
    _stream = image.resolve(createLocalImageConfiguration(context))
      ..addListener(_listener);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _hold();
    if (_timeoutTimer == null) _armTimeout();
  }

  @override
  void didUpdateWidget(RawPostImageWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_baseUrlFor(oldWidget.post, oldWidget.size) != _baseUrl) {
      // A different post (or size): the fallback belonged to
      // the old URL and must not leak into this one.
      _overrideUrl = null;
      _fallbackTried.clear();
      _inkbunnySidRequested = false;
      _inkbunnySidForceRetried = false;
      _attempt = 0;
      _retryUrl = null;
      _retryTimer?.cancel();
      _retryTimer = null;
      _armTimeout();
    }
    // §709: an unrelated rebuild (grid strip, selection,
    // paging) must not re-arm the load timeout. It did,
    // and _armTimeout cleared _loaded: a sprite thumb
    // (§554 crop, whose onLoaded fires only on the sheet
    // stream event, unlike CachedNetworkImage's
    // imageBuilder) turned into the warning icon 15s
    // after any rebuild and evicted the shared sheet —
    // EH pool thumbs broken in the grid (Okami
    // 2026-12-18). Only a real URL change re-arms above.
    _hold();
  }

  @override
  void dispose() {
    _retryTimer?.cancel();
    _timeoutTimer?.cancel();
    _stream?.removeListener(_listener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ImageLoadController? load = widget.load;
    final String? url = _url;
    if (url == null) {
      // Text posts never show a warning: book fallback when
      // no cover/profile/source image exists.
      // §499: an image post with no URL at all (e621 hidden
      // file saved in a bookmark) showed a silent black/
      // white tile; an honest icon instead, while the
      // bookmark repair refetches it from its source.
      return Center(
        child: Icon(
          widget.post.ext == 'txt'
              ? Icons.menu_book
              : Icons.image_not_supported_outlined,
        ),
      );
    }
    // §1355: inline data:image paints from memory; it
    // must never reach the network image cache (the
    // identity Dio glued its baseUrl onto it).
    final Uint8List? inlineBytes = mediaDataUriBytes(url);
    if (inlineBytes != null) {
      load?.report(url, const ImageLoaded());
      return Image.memory(
        inlineBytes,
        fit: widget.fit,
        gaplessPlayback: true,
        errorBuilder: (context, error, stackTrace) =>
            defaultErrorBuilder(context, url, error),
      );
    }
    if (mediaUrlIsInlineData(url)) {
      return Center(
        child: Icon(
          widget.post.ext == 'txt'
              ? Icons.menu_book
              : Icons.image_not_supported_outlined,
        ),
      );
    }
    final File? localFile = postImageLocalFile(url);
    if (localFile != null || postImageIsSafContent(url)) {
      // §668: complete local file, full box from the
      // first paint; placeholder only while decoding,
      // never a transient error/thumbnail blink.
      // §1023: in the detail list the height is
      // unbounded, and an infinity-sized local/SAF image
      // collapsed to a black screen (Downloads Posts,
      // Okami 2026-12-25) while the bounded grid tile
      // painted — ImageSizeInfo Infinity/NaN toInt, 306
      // log repeats. Finite display size always, like
      // the audio cover §603: bounded tiles fill theirs,
      // the unbounded detail gets the post's aspect box.
      return LayoutBuilder(
        builder: (context, constraints) {
          final double width = constraints.hasBoundedWidth
              ? constraints.maxWidth
              : 400;
          final double height = constraints.hasBoundedHeight
              ? constraints.maxHeight
              : width / widget.post.safeAspectRatio;
          final Widget image = localFile != null
              ? Image.file(
                  localFile,
                  fit: widget.fit,
                  width: width,
                  height: height,
                  gaplessPlayback: true,
                  frameBuilder: (context, child, frame, wasSync) =>
                      frame == null && !wasSync
                      ? const Center(child: HexagonalLoadingIndicator(size: 30))
                      : child,
                  errorBuilder: (context, error, stackTrace) =>
                      defaultErrorBuilder(context, url, error),
                )
              : _SafContentImage(
                  uri: url,
                  fit: widget.fit,
                  load: load,
                  width: width,
                  height: height,
                );
          return SizedBox(width: width, height: height, child: image);
        },
      );
    }
    if (_timedOut && !_loaded) {
      return Center(
        child: Icon(
          widget.post.ext == 'txt'
              ? Icons.menu_book
              : Icons.warning_amber_outlined,
        ),
      );
    }
    // §712: tile thumbnails (preview tier) paint at once
    // with no fade — a 500ms fade per tile repainting
    // during scroll stuttered the video grid, same
    // lesson as the §701 Pawchive placeholder.
    final Duration fades =
        widget.stacked || widget.size == PostImageSize.preview
        ? Duration.zero
        : const Duration(milliseconds: 500);

    Widget progressIndicator(
      BuildContext context,
      String url,
      DownloadProgress progress,
    ) {
      return Center(
        child: switch (progress.progress) {
          final double value => HexagonalLoadingIndicator(
            state: HexagonState.tracing,
            progress: value,
            size: 30,
          ),
          null => const HexagonalLoadingIndicator(size: 30),
        },
      );
    }

    // §554 E-Hentai sprite thumb: paint this page's crop
    // rect of the shared sheet (bare sheet URL/cache key,
    // so the whole pool window downloads it once).
    final ({int x, int y, int w, int h})? crop = mediaSpriteCrop(url);
    if (crop != null) {
      return MediaSpriteCropImage(
        key: ValueKey<String>('$url#$_attempt'),
        url: mediaUrlWithoutSpriteCrop(url),
        crop: crop,
        fit: widget.fit ?? BoxFit.contain,
        headers: _headers(url),
        cacheManager: context.read<BaseCacheManager>(),
        onLoaded: () {
          _loaded = true;
          _timeoutTimer?.cancel();
          load?.report(url, const ImageLoaded());
        },
        onError: (error) {
          load?.report(url, ImageFailed(error));
          _scheduleRetry();
        },
      );
    }
    // §701 Pawchive tiles flickered until loaded: the
    // 500ms fade ran over transparency with no stable
    // placeholder. Pawchive gets a fixed surface +
    // hexagon placeholder and no fade, so the tile is
    // stable from first paint to loaded image.
    final bool pawchive = isPawchiveHost(url);
    return CachedNetworkImage(
      // A new key per attempt: the failed widget state must not
      // be reused for the retry.
      key: ValueKey<String>('$url#$_attempt'),
      fit: widget.fit,
      fadeInDuration: pawchive ? Duration.zero : fades,
      fadeOutDuration: pawchive ? Duration.zero : fades,
      placeholder: pawchive
          ? (context, url) => ColoredBox(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: const Center(child: HexagonalLoadingIndicator(size: 30)),
            )
          : null,
      imageUrl: resolveMediaUrl(mediaUrlWithoutSpriteCrop(url)),
      cacheKey: mediaCacheKeyForUrl(mediaUrlWithoutSpriteCrop(url)),
      httpHeaders: _headers(url),
      cacheManager: context.read<BaseCacheManager>(),
      errorWidget: (context, url, error) {
        load?.report(url, ImageFailed(error));
        _scheduleRetry();
        // Never a silent black tile: show the failure while the
        // retry above runs, and keep showing it if retries run
        // out.
        return widget.post.ext == 'txt'
            ? const Center(child: Icon(Icons.menu_book))
            : defaultErrorBuilder(context, url, error);
      },
      progressIndicatorBuilder: widget.showProgress || widget.stacked
          ? (context, url, progress) {
              load?.report(url, ImageLoading(progress.progress));
              if (pawchive) {
                return ColoredBox(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: const Center(
                    child: HexagonalLoadingIndicator(size: 30),
                  ),
                );
              }
              return (widget.progressIndicatorBuilder ?? progressIndicator)(
                context,
                url,
                progress,
              );
            }
          : null,
      imageBuilder: (context, image) {
        _loaded = true;
        _timeoutTimer?.cancel();
        load?.report(url, const ImageLoaded());
        return Image(image: image, fit: widget.fit);
      },
      memCacheWidth: _wide ? null : widget.cacheSize,
      memCacheHeight: _wide ? widget.cacheSize : null,
    );
  }
}

/// §709: one thumb URL painted correctly on every
/// surface — an E-Hentai sprite thumb (#ehcrop fragment)
/// paints its crop rect of the shared sheet, any other
/// URL paints as a cached network image with its media
/// headers. Direct Image.network/CachedNetworkImage
/// paints of a stored preview (pool cover, history,
/// follow tile, local pool, studio cover) squeezed the
/// whole sheet into the tile or broke on the fragment;
/// they all go through here now.
class MediaThumbImage extends StatelessWidget {
  const MediaThumbImage({
    super.key,
    required this.url,
    this.fit = BoxFit.cover,
    this.errorIcon = Icons.image_not_supported_outlined,
  });

  final String url;
  final BoxFit fit;
  final IconData errorIcon;

  @override
  Widget build(BuildContext context) {
    // §1355: inline data paints from memory here too.
    final Uint8List? inlineBytes = mediaDataUriBytes(url);
    if (inlineBytes != null) {
      return Image.memory(
        inlineBytes,
        fit: fit,
        width: double.infinity,
        height: double.infinity,
        gaplessPlayback: true,
        errorBuilder: (context, error, stackTrace) =>
            Center(child: Icon(errorIcon)),
      );
    }
    if (mediaUrlIsInlineData(url)) {
      return Center(child: Icon(errorIcon));
    }
    final ({int x, int y, int w, int h})? crop = mediaSpriteCrop(url);
    final BaseCacheManager cacheManager = context.read<BaseCacheManager>();
    if (crop != null) {
      return MediaSpriteCropImage(
        url: mediaUrlWithoutSpriteCrop(url),
        crop: crop,
        fit: fit,
        headers: mediaHttpHeaders(url),
        cacheManager: cacheManager,
        errorWidget: Center(child: Icon(errorIcon)),
      );
    }
    return CachedNetworkImage(
      imageUrl: resolveMediaUrl(url),
      cacheKey: mediaCacheKeyForUrl(url),
      httpHeaders: mediaHttpHeaders(url),
      cacheManager: cacheManager,
      fit: fit,
      width: double.infinity,
      height: double.infinity,
      errorWidget: (context, url, error) => Center(child: Icon(errorIcon)),
    );
  }
}

/// §554 paints one crop rect of a shared thumbnail sheet
/// (E-Hentai sprite thumbs). The sheet provider is the
/// same cached one every page uses, so a pool window
/// downloads the sheet once and each page paints its rect.
class MediaSpriteCropImage extends StatefulWidget {
  const MediaSpriteCropImage({
    super.key,
    required this.url,
    required this.crop,
    required this.fit,
    required this.headers,
    required this.cacheManager,
    this.onLoaded,
    this.onError,
    this.errorWidget,
  });

  final String url;
  final ({int x, int y, int w, int h}) crop;
  final BoxFit fit;
  final Map<String, String>? headers;
  final BaseCacheManager cacheManager;
  final VoidCallback? onLoaded;
  final ValueChanged<Object>? onError;

  /// §709: shown when the sheet fails, instead of the
  /// loading hexagon forever on surfaces with no retry.
  final Widget? errorWidget;

  @override
  State<MediaSpriteCropImage> createState() => _MediaSpriteCropImageState();
}

class _MediaSpriteCropImageState extends State<MediaSpriteCropImage> {
  ui.Image? _image;
  bool _failed = false;
  ImageStream? _stream;
  late final ImageStreamListener _listener = ImageStreamListener(
    (info, _) {
      if (!mounted) return;
      setState(() {
        _image = info.image;
        _failed = false;
      });
      widget.onLoaded?.call();
    },
    onError: (error, _) {
      if (!mounted) return;
      setState(() => _failed = true);
      widget.onError?.call(error);
    },
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _stream?.removeListener(_listener);
    _stream = CachedNetworkImageProvider(
      resolveMediaUrl(widget.url),
      cacheKey: mediaCacheKeyForUrl(widget.url),
      headers: widget.headers,
      cacheManager: widget.cacheManager,
    ).resolve(createLocalImageConfiguration(context))..addListener(_listener);
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ui.Image? image = _image;
    if (image == null) {
      if (_failed && widget.errorWidget != null) {
        return widget.errorWidget!;
      }
      return const Center(child: HexagonalLoadingIndicator(size: 30));
    }
    return ClipRect(
      child: CustomPaint(
        size: Size.infinite,
        painter: _SpriteCropPainter(image, widget.crop, widget.fit),
      ),
    );
  }
}

class _SpriteCropPainter extends CustomPainter {
  const _SpriteCropPainter(this.image, this.crop, this.fit);

  final ui.Image image;
  final ({int x, int y, int w, int h}) crop;
  final BoxFit fit;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final Rect src = Rect.fromLTWH(
      crop.x.toDouble(),
      crop.y.toDouble(),
      crop.w.toDouble(),
      crop.h.toDouble(),
    );
    final FittedSizes fitted = applyBoxFit(fit, src.size, size);
    final Rect dst = Alignment.center.inscribe(
      fitted.destination,
      Offset.zero & size,
    );
    canvas.drawImageRect(
      image,
      src,
      dst,
      Paint()..filterQuality = FilterQuality.medium,
    );
  }

  @override
  bool shouldRepaint(_SpriteCropPainter old) =>
      old.image != image || old.crop != crop || old.fit != fit;
}

class ImageProgressWrapper extends StatefulWidget {
  const ImageProgressWrapper({
    super.key,
    required this.child,
    required this.aspectRatio,
    required this.progress,
  });

  /// The widget below this one in the tree.
  final Widget child;

  /// The aspect ratio of the image.
  final double aspectRatio;

  /// The download progress.
  final double? progress;

  @override
  State<ImageProgressWrapper> createState() => _ImageProgressWrapperState();
}

class _ImageProgressWrapperState extends State<ImageProgressWrapper> {
  bool visible = false;

  @override
  void initState() {
    super.initState();
    Timer(const Duration(milliseconds: 1000), () {
      if (mounted) {
        setState(() => visible = true);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: widget.aspectRatio,
      child: Stack(
        fit: StackFit.passthrough,
        alignment: Alignment.center,
        children: [
          Positioned.fill(child: widget.child),
          if (widget.progress != null)
            Positioned(
              top: 0,
              right: 0,
              left: 0,
              child: AnimatedOpacity(
                opacity: visible ? 1 : 0,
                duration: defaultAnimationDuration,
                child: LinearProgressIndicator(
                  value: widget.progress,
                  backgroundColor: Colors.transparent,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A default error builder for cached network image.
/// Shows a centered icon.
Widget defaultErrorBuilder(BuildContext context, String url, dynamic error) =>
    const Center(child: Icon(Icons.warning_amber_outlined));

class ImageCacheSize {
  /// Configures the cache size for images.
  const ImageCacheSize(this.size);

  /// The cache size of the image.
  final int? size;
}

class ImageCacheSizeProvider extends SubProvider0<ImageCacheSize> {
  /// Provides the cache size for images to a subtree.
  ImageCacheSizeProvider({required int? size, super.child, super.builder})
    : super(
        create: (context) => ImageCacheSize(size),
        keys: (context) => [size],
      );

  /// Removes the cache size for images for a subtree.
  ImageCacheSizeProvider.none({super.child, super.builder})
    : super(create: (context) => const ImageCacheSize(null));
}

/// §813: aspect a masonry tile should take once its image
/// decoded, or null to keep the list aspect. List partials
/// from FurAffinity/SoFurry carry layout-box or placeholder
/// dimensions (400x400), so tiles cropped the picture until
/// the detail enriched real dimensions (Okami, 2026-12-20).
double? learnedTileAspect(double listAspect, int width, int height) {
  if (width <= 0 || height <= 0) return null;
  final double real = (width / height).clamp(0.45, 2.2);
  if ((real - listAspect).abs() / listAspect < 0.02) return null;
  return real;
}

final Map<String, double> _learnedTileAspects = {};

/// §813: masonry (tiles) wrapper that learns the real
/// aspect from the decoded sample — the same provider and
/// cache key the tile paints, so no extra download — and
/// resizes the tile instead of cropping with cover. Sprite
/// crops and non-image covers keep the list aspect.
class PostMasonryAspect extends StatefulWidget {
  const PostMasonryAspect({super.key, required this.post, required this.child});

  final Post post;
  final Widget child;

  @override
  State<PostMasonryAspect> createState() => _PostMasonryAspectState();
}

class _PostMasonryAspectState extends State<PostMasonryAspect> {
  ImageStream? _stream;
  late final ImageStreamListener _listener = ImageStreamListener((info, _) {
    final String? url = _url;
    if (url == null) return;
    final double? learned = learnedTileAspect(
      widget.post.gridAspectRatio,
      info.image.width,
      info.image.height,
    );
    if (learned == null) return;
    _learnedTileAspects[url] = learned;
    if (mounted) setState(() {});
  }, onError: (_, _) {});

  String? get _url {
    final Post post = widget.post;
    if (post.type == PostType.audio || post.ext == 'txt') return null;
    final String? url = post.sample ?? post.preview;
    if (url == null || url.isEmpty) return null;
    if (mediaSpriteCrop(url) != null) return null;
    if (postImageLocalFile(url) != null || postImageIsSafContent(url)) {
      return null;
    }
    return url;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(PostMasonryAspect oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.post.sample != widget.post.sample ||
        oldWidget.post.preview != widget.post.preview) {
      _resolve();
    }
  }

  void _resolve() {
    final String? url = _url;
    _stream?.removeListener(_listener);
    _stream = null;
    if (url == null || _learnedTileAspects.containsKey(url)) return;
    String? referer;
    for (final String source in widget.post.sources) {
      if (isEhentaiFamilyHost(source)) {
        referer = source;
        break;
      }
    }
    _stream = CachedNetworkImageProvider(
      resolveMediaUrl(mediaUrlWithoutSpriteCrop(url)),
      cacheKey: mediaCacheKeyForUrl(mediaUrlWithoutSpriteCrop(url)),
      headers: mediaHttpHeaders(url, referer: referer),
      cacheManager: context.read<BaseCacheManager>(),
    ).resolve(createLocalImageConfiguration(context))..addListener(_listener);
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final String? url = _url;
    return AspectRatio(
      aspectRatio:
          (url == null ? null : _learnedTileAspects[url]) ??
          widget.post.gridAspectRatio,
      child: widget.child,
    );
  }
}
