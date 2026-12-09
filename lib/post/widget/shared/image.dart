import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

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
          double aspectRatio = post.width / post.height;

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

  /// A tile must never wait forever: if the CDN has not
  /// delivered in time, show the error and retry (evicting
  /// the hung cache entry) instead of a black tile.
  void _armTimeout() {
    _timeoutTimer?.cancel();
    _loaded = false;
    _timedOut = false;
    _timeoutTimer = Timer(const Duration(seconds: 15), () {
      if (!mounted || _loaded) return;
      setState(() => _timedOut = true);
      _scheduleRetry();
    });
  }

  static const int _maxRetries = 3;

  void _scheduleRetry() {
    final String? url = _url;
    if (url == null || _attempt >= _maxRetries) return;
    if (_retryUrl == url && _retryTimer != null) return;
    _retryUrl = url;
    _retryTimer?.cancel();
    _retryTimer = Timer(Duration(milliseconds: 900 * (_attempt + 1)), () {
      _retryTimer = null;
      if (!mounted || _url != url) return;
      // Drop the failed entry from both caches so the retry
      // really goes back to the network.
      final BaseCacheManager cacheManager = context.read<BaseCacheManager>();
      PaintingBinding.instance.imageCache.evict(
        CachedNetworkImageProvider(
          url,
          headers: mediaHttpHeaders(url),
          cacheManager: cacheManager,
        ),
      );
      unawaited(
        Future<void>(() async {
          try {
            await cacheManager.removeFile(url);
          } on Object {
            // A cache that cannot evict still gets the retry.
          }
        }),
      );
      _stream?.removeListener(_listener);
      _stream = null;
      _held = null;
      setState(() => _attempt++);
      _armTimeout();
    });
  }

  String? get _url =>
      switch (widget.size) {
        PostImageSize.preview => widget.post.preview,
        PostImageSize.sample => widget.post.sample,
        PostImageSize.file => widget.post.file,
      } ??
      widget.post.file;

  bool get _wide => widget.post.width > widget.post.height;

  void _hold() {
    final String? url = _url;
    if (url == null) {
      _stream?.removeListener(_listener);
      _stream = null;
      _held = null;
      return;
    }
    final ImageProvider image = ResizeImage.resizeIfNeeded(
      _wide ? null : widget.cacheSize,
      _wide ? widget.cacheSize : null,
      CachedNetworkImageProvider(
        url,
        headers: mediaHttpHeaders(url),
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
    if (_url != _retryUrl) {
      _attempt = 0;
      _retryUrl = null;
      _retryTimer?.cancel();
      _retryTimer = null;
      _armTimeout();
    }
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
      return widget.post.ext == 'txt'
          ? const Center(child: Icon(Icons.menu_book))
          : const SizedBox.shrink();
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
    final Duration fades = widget.stacked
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

    return CachedNetworkImage(
      // A new key per attempt: the failed widget state must not
      // be reused for the retry.
      key: ValueKey<String>('$url#$_attempt'),
      fit: widget.fit,
      fadeInDuration: fades,
      fadeOutDuration: fades,
      imageUrl: url,
      httpHeaders: mediaHttpHeaders(url),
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
