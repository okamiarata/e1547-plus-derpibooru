import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/links.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Whether [url] points directly at a playable video file.
bool isDirectVideoUrl(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null || uri.host.isEmpty) return false;
  final String path = uri.path.toLowerCase();
  return const {
    '.mp4',
    '.webm',
    '.mov',
    '.m4v',
    '.mkv',
    '.avi',
  }.any(path.endsWith);
}

bool _isVideoFile(File file) {
  final String path = file.path.toLowerCase();
  return const {
    '.mp4',
    '.webm',
    '.mov',
    '.m4v',
    '.mkv',
    '.avi',
  }.any(path.endsWith);
}

/// Opens the shared Gallery-style media viewer. Every content
/// image/video surface should route through here (or through a
/// resolved Gallery post detail) instead of leaving media dead
/// inline or sending it to the browser.
Future<void> openMediaViewer(
  BuildContext context, {
  String? imageUrl,
  File? file,
  String? videoUrl,
  String? posterUrl,
  String? caption,
  String? referer,
  String title = 'Media',
}) {
  return Navigator.of(context).push(
    MaterialPageRoute(
      builder: (context) => MediaViewerPage(
        imageUrl: imageUrl,
        file: file,
        videoUrl: videoUrl,
        posterUrl: posterUrl,
        caption: caption,
        referer: referer,
        title: title,
      ),
    ),
  );
}

class MediaViewerPage extends StatelessWidget {
  const MediaViewerPage({
    super.key,
    this.imageUrl,
    this.file,
    this.videoUrl,
    this.posterUrl,
    this.caption,
    this.referer,
    this.title = 'Media',
  });

  final String? imageUrl;
  final File? file;
  final String? videoUrl;
  final String? posterUrl;
  final String? caption;
  final String? referer;
  final String title;

  @override
  Widget build(BuildContext context) {
    final String? externalUrl = videoUrl ?? imageUrl;
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: Text(title),
          actions: [
            if (externalUrl != null && externalUrl.isNotEmpty)
              IconButton(
                icon: const Icon(Icons.open_in_new),
                tooltip: 'Open original',
                onPressed: () => launch(externalUrl),
              ),
          ],
        ),
      ),
      drawer: const RouterDrawer(),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: _media(context)),
          if (caption != null && caption!.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(caption!.trim()),
            ),
        ],
      ),
    );
  }

  Widget _media(BuildContext context) {
    final File? localFile = file;
    if (localFile != null) {
      if (_isVideoFile(localFile)) {
        return _DirectVideoPlayer(url: localFile.path);
      }
      return InteractiveViewer(
        child: Center(
          child: Image.file(
            localFile,
            fit: BoxFit.contain,
            errorBuilder: (context, error, stackTrace) =>
                const Icon(Icons.image_not_supported, size: 56),
          ),
        ),
      );
    }
    final String? video = videoUrl?.trim();
    if (video != null && video.isNotEmpty) {
      if (isDirectVideoUrl(video)) return _DirectVideoPlayer(url: video);
      final String? embed = _embedUrl(video);
      if (embed != null && !philomenaDesktopWebView) {
        return _EmbedVideoPlayer(url: embed);
      }
      return _EmbedFallback(url: video, posterUrl: posterUrl, referer: referer);
    }
    final String? image = imageUrl?.trim();
    if (image == null || image.isEmpty) {
      return const Center(child: Icon(Icons.image_not_supported, size: 56));
    }
    if (isDirectVideoUrl(image)) return _DirectVideoPlayer(url: image);
    return InteractiveViewer(
      child: Center(
        child: CachedNetworkImage(
          imageUrl: image,
          httpHeaders: mediaHttpHeaders(image, referer: referer),
          cacheManager: context.read<BaseCacheManager>(),
          fit: BoxFit.contain,
          placeholder: (context, url) => const HexagonalLoadingIndicator(),
          errorWidget: (context, url, error) =>
              const Icon(Icons.image_not_supported, size: 56),
        ),
      ),
    );
  }
}

String? _embedUrl(String url) {
  final String? youtubeId = youTubeVideoId(url);
  if (youtubeId != null) return 'https://www.youtube.com/embed/$youtubeId';
  final Uri? uri = Uri.tryParse(url);
  if (uri == null) return null;
  if (uri.host.contains('youtube.com') && uri.path.contains('/embed/')) {
    return url;
  }
  if (uri.host.contains('vimeo.com')) {
    if (uri.path.contains('/video/')) return url;
    final String? id = uri.pathSegments
        .where((segment) => int.tryParse(segment) != null)
        .firstOrNull;
    if (id != null) return 'https://player.vimeo.com/video/$id';
  }
  if (uri.path.contains('/embed')) return url;
  return null;
}

class _DirectVideoPlayer extends StatelessWidget {
  const _DirectVideoPlayer({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    final VideoPlayer player = context.watch<VideoService>().getVideo(url);
    return Center(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => player.state.playing ? player.pause() : player.play(),
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: Stack(
            alignment: Alignment.center,
            fit: StackFit.expand,
            children: [
              Video(
                controller: player.controller,
                fill: Colors.transparent,
                controls: null,
              ),
              VideoButton(player: player),
              const Positioned(
                right: 8,
                bottom: 8,
                child: VideoServiceVolumeControl(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmbedVideoPlayer extends StatefulWidget {
  const _EmbedVideoPlayer({required this.url});

  final String url;

  @override
  State<_EmbedVideoPlayer> createState() => _EmbedVideoPlayerState();
}

class _EmbedVideoPlayerState extends State<_EmbedVideoPlayer> {
  late final WebViewController _controller = WebViewController()
    ..setJavaScriptMode(JavaScriptMode.unrestricted)
    ..setBackgroundColor(Colors.transparent)
    ..loadRequest(Uri.parse(widget.url));

  @override
  Widget build(BuildContext context) {
    return Center(
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: WebViewWidget(controller: _controller),
      ),
    );
  }
}

class _EmbedFallback extends StatelessWidget {
  const _EmbedFallback({required this.url, this.posterUrl, this.referer});

  final String url;
  final String? posterUrl;
  final String? referer;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        if (posterUrl != null && posterUrl!.isNotEmpty)
          CachedNetworkImage(
            imageUrl: posterUrl!,
            httpHeaders: mediaHttpHeaders(posterUrl!, referer: referer),
            cacheManager: context.read<BaseCacheManager>(),
            fit: BoxFit.contain,
            errorWidget: (context, url, error) =>
                const Icon(Icons.video_library, size: 64),
          )
        else
          const Center(child: Icon(Icons.video_library, size: 64)),
        Center(
          child: FilledButton.icon(
            onPressed: () => launch(url),
            icon: const Icon(Icons.play_arrow),
            label: const Text('Open video'),
          ),
        ),
      ],
    );
  }
}
