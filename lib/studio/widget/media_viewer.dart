import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/links.dart';
import 'package:e1547/studio/widget/inline_links.dart';
import 'package:e1547/studio/widget/pdf_viewer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:open_filex/open_filex.dart';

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
    // §677: HLS live streams (Picarto) are direct media
    // for the player, not an embed page.
    '.m3u8',
  }.any(path.endsWith);
}

/// Whether [url] points directly at a playable audio file.
bool isDirectAudioUrl(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null || uri.host.isEmpty) return false;
  final String path = uri.path.toLowerCase();
  return const {
    '.mp3',
    '.ogg',
    '.oga',
    '.opus',
    '.wav',
    '.flac',
    '.m4a',
    '.aac',
  }.any(path.endsWith);
}

bool _isAudioFile(File file) {
  final String path = file.path.toLowerCase();
  return const {
    '.mp3',
    '.ogg',
    '.oga',
    '.opus',
    '.wav',
    '.flac',
    '.m4a',
    '.aac',
  }.any(path.endsWith);
}

/// Whether [url] is a complex file (Flash, 3D…) that must open
/// in an external viewer/browser, never render as an image or
/// in the internal viewer. PDF is not here anymore: it opens
/// in the basic in-app viewer (§298, pdf_viewer.dart).
bool isExternalOnlyUrl(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null) return false;
  final String path = uri.path.toLowerCase();
  return const {
    '.swf',
    '.glb',
    '.gltf',
    '.obj',
    '.stl',
    '.fbx',
    '.blend',
    '.usdz',
  }.any(path.endsWith);
}

bool _isExternalOnlyFile(File file) {
  final String path = file.path.toLowerCase();
  return const {
    '.pdf',
    '.swf',
    '.glb',
    '.gltf',
    '.obj',
    '.stl',
    '.fbx',
    '.blend',
    '.usdz',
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
  String? audioUrl,
  String? posterUrl,
  String? caption,
  String? referer,
  String? sourceUrl,
  String title = 'Media',
}) {
  return Navigator.of(context).push(
    MaterialPageRoute(
      builder: (context) => MediaViewerPage(
        imageUrl: imageUrl,
        file: file,
        videoUrl: videoUrl,
        audioUrl: audioUrl,
        posterUrl: posterUrl,
        caption: caption,
        referer: referer,
        sourceUrl: sourceUrl,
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
    this.audioUrl,
    this.posterUrl,
    this.caption,
    this.referer,
    this.sourceUrl,
    this.title = 'Media',
  });

  final String? imageUrl;
  final File? file;
  final String? videoUrl;
  final String? audioUrl;
  final String? posterUrl;
  final String? caption;
  final String? referer;

  /// §404: the Gallery post page this media came from; the
  /// top open button opens it in the internal Gallery
  /// detail instead of sending the file to the browser.
  final String? sourceUrl;
  final String title;

  @override
  Widget build(BuildContext context) {
    final String? externalUrl = videoUrl ?? audioUrl ?? imageUrl;
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          // §725: normal UI title size, one line.
          title: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          actions: [
            if (sourceUrl != null && sourceUrl!.isNotEmpty)
              IconButton(
                icon: const Icon(Icons.open_in_new),
                tooltip: context.tr('Open in Gallery'),
                onPressed: () => openInlineLink(context, sourceUrl!),
              )
            else if (externalUrl != null && externalUrl.isNotEmpty)
              IconButton(
                icon: const Icon(Icons.open_in_new),
                tooltip: context.tr('Open original'),
                onPressed: () => launch(externalUrl),
              ),
          ],
        ),
      ),
      drawer: routerDrawerFor(context),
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
      if (isPdfPath(localFile.path)) {
        return PdfViewerBody(file: localFile);
      }
      if (_isExternalOnlyFile(localFile)) {
        return _ExternalOnlyCard(
          label: context.tr('External file'),
          onOpen: () => OpenFilex.open(localFile.path),
        );
      }
      if (_isAudioFile(localFile)) {
        // Imported audio with no assigned thumbnail: app icon.
        return Center(
          child: MediaAudioPlayer(
            url: localFile.path,
            fallback: Image.asset(
              'assets/icon/app/icon.png',
              width: 120,
              height: 120,
            ),
          ),
        );
      }
      return _ZoomableImage(
        child: Image.file(
          localFile,
          fit: BoxFit.contain,
          errorBuilder: (context, error, stackTrace) =>
              const Icon(Icons.image_not_supported, size: 56),
        ),
      );
    }
    final String? audio = audioUrl?.trim();
    if (audio != null && audio.isNotEmpty) {
      return Center(
        child: MediaAudioPlayer(
          url: audio,
          cover: posterUrl == null
              ? null
              : CachedNetworkImage(
                  imageUrl: posterUrl!,
                  httpHeaders: mediaHttpHeaders(posterUrl!),
                  cacheManager: context.read<BaseCacheManager>(),
                  fit: BoxFit.cover,
                  errorWidget: (context, url, error) =>
                      SiteFavicon(url: audio, size: 96),
                ),
          fallback: SiteFavicon(url: audio, size: 96),
        ),
      );
    }
    final String? video = videoUrl?.trim();
    if (video != null && video.isNotEmpty) {
      if (isDirectVideoUrl(video)) return _DirectVideoPlayer(url: video);
      // §685: episode pages (Hanime/HentaiLa/Hentai
      // Haven/Anikoto) load embedded, page and player.
      if (isEpisodePageUrl(video) || isWatchRoomUrl(video)) {
        return Center(child: _EmbedVideoPlayer(url: video));
      }
      final String? embed = _embedUrl(video);
      // §852: desktop plays embeds in the native
      // player window through the same shared player;
      // no more open-externally fallback there.
      if (embed != null) {
        return _EmbedVideoPlayer(url: embed);
      }
      return _EmbedFallback(url: video, posterUrl: posterUrl, referer: referer);
    }
    final String? image = imageUrl?.trim();
    if (image == null || image.isEmpty) {
      return const Center(child: Icon(Icons.image_not_supported, size: 56));
    }
    if (isDirectVideoUrl(image)) return _DirectVideoPlayer(url: image);
    if (isPdfUrl(image)) {
      return PdfViewerBody(
        url: image,
        headers: mediaHttpHeaders(image, referer: referer),
      );
    }
    if (isExternalOnlyUrl(image)) {
      return _ExternalOnlyCard(
        label: context.tr('Web-only content'),
        onOpen: () => launch(image),
      );
    }
    if (isDirectAudioUrl(image)) {
      return Center(
        child: MediaAudioPlayer(
          url: image,
          fallback: SiteFavicon(url: image, size: 96),
        ),
      );
    }
    return _ZoomableImage(
      child: CachedNetworkImage(
        imageUrl: image,
        httpHeaders: mediaHttpHeaders(image, referer: referer),
        cacheManager: context.read<BaseCacheManager>(),
        fit: BoxFit.contain,
        placeholder: (context, url) => const HexagonalLoadingIndicator(),
        errorWidget: (context, url, error) =>
            const Icon(Icons.image_not_supported, size: 56),
      ),
    );
  }
}

/// Shared Gallery image viewer surface: pinch zoom, pan and
/// double-tap zoom over the whole photo area.
class _ZoomableImage extends StatefulWidget {
  const _ZoomableImage({required this.child});

  final Widget child;

  @override
  State<_ZoomableImage> createState() => _ZoomableImageState();
}

class _ZoomableImageState extends State<_ZoomableImage> {
  final TransformationController _controller = TransformationController();
  TapDownDetails? _doubleTapDetails;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _toggleZoom() {
    final double scale = _controller.value.getMaxScaleOnAxis();
    if (scale > 1.01) {
      _controller.value = Matrix4.identity();
      return;
    }
    final Offset tap = _doubleTapDetails?.localPosition ?? Offset.zero;
    const double zoom = 2.5;
    _controller.value = Matrix4.identity()
      ..translateByDouble(-tap.dx * (zoom - 1), -tap.dy * (zoom - 1), 0, 1)
      ..scaleByDouble(zoom, zoom, zoom, 1);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onDoubleTapDown: (details) => _doubleTapDetails = details,
      onDoubleTap: _toggleZoom,
      child: InteractiveViewer(
        transformationController: _controller,
        minScale: 1,
        maxScale: 5,
        child: SizedBox.expand(child: Center(child: widget.child)),
      ),
    );
  }
}

class _ExternalOnlyCard extends StatelessWidget {
  const _ExternalOnlyCard({required this.label, required this.onOpen});

  final String label;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.public, size: 64),
              const SizedBox(height: 12),
              Text(label, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: onOpen,
                icon: const Icon(Icons.open_in_new),
                label: Text(context.tr('Open externally')),
              ),
            ],
          ),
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
  // §833: Twitch live/VOD/clip via the shared official
  // forms (clips on clips.twitch.tv/embed with parent,
  // VOD id with v prefix) — before the generic /embed
  // pass-through, which kept a parent-less clips embed
  // and the invalid player.twitch.tv/?clip= form.
  final String? twitchEmbed = twitchOfficialEmbedUrl(url);
  if (twitchEmbed != null) return twitchEmbed;
  if (uri.path.contains('/embed')) return url;
  // §677: Kick channel page → official embed player.
  if (uri.host == 'player.kick.com') return url;
  if (uri.host.contains('kick.com')) {
    final List<String> segments = uri.pathSegments
        .where((part) => part.isNotEmpty)
        .toList();
    if (segments.isNotEmpty &&
        !const {
          'categories',
          'following',
          'settings',
          'login',
          'signup',
          'search',
          'browse',
          // §956: clips/videos are pages, not channels.
          'clips',
          'videos',
        }.contains(segments.first)) {
      return 'https://player.kick.com/'
          '${Uri.encodeComponent(segments.first)}';
    }
  }
  // §677: Picarto channel page → its official popout
  // player embed, embedded in the app; the channel page
  // itself is never handed to the media player.
  if (uri.host.contains('picarto.tv')) {
    final List<String> segments = uri.pathSegments
        .where((part) => part.isNotEmpty)
        .toList();
    if (segments.length >= 2 && segments.first == 'streampopout') {
      return url;
    }
    if (segments.isNotEmpty &&
        !const {
          'explore',
          'videopopout',
          'settings',
          'login',
        }.contains(segments.first)) {
      return 'https://picarto.tv/streampopout/'
          '${Uri.encodeComponent(segments.first)}/public';
    }
  }
  return null;
}

class _DirectVideoPlayer extends StatelessWidget {
  const _DirectVideoPlayer({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    final VideoPlayer player = context.watch<VideoService>().getVideo(url);
    // §495/§551: fit the available width with the video's
    // own aspect ratio once known (reactively: reading the
    // size once left vertical/square videos in the initial
    // 16/9 box), not a fixed 16/9 box.
    return Align(
      alignment: Alignment.center,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => player.state.playing ? player.pause() : player.play(),
        child: StreamBuilder(
          stream: player.stream.videoParams,
          builder: (context, params) {
            final videoParams = params.data ?? player.state.videoParams;
            return VideoFitWidthBox(
              aspectRatio: videoDisplayAspectRatio(
                fallback: 16 / 9,
                width: player.state.width,
                height: player.state.height,
                displayWidth: videoParams.dw,
                displayHeight: videoParams.dh,
                aspect: videoParams.aspect,
              ),
              child: Stack(
                alignment: Alignment.center,
                fit: StackFit.expand,
                children: [
                  LeasedVideo(
                    player: player,
                    fill: Colors.transparent,
                    controls: null,
                    // §525: videos keep sounding in the
                    // background when leaving the app, like
                    // songs (media_kit pauses video surfaces
                    // on background by default).
                    pauseUponEnteringBackgroundMode: false,
                  ),
                  VideoButton(player: player),
                  const Positioned(
                    right: 8,
                    bottom: 8,
                    child: VideoServiceVolumeControl(),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// §251/§297: HTML page hosting the embed in an iframe.
/// Loading a YouTube embed URL directly answers Error 153
/// (no referrer); §251's youtube.com base URL then answered
/// Error 152-4 (page claiming to be youtube.com). The page
/// loads under the app-id origin instead — see
/// [embedPlayerBaseUrl].
String embedPlayerHtml(String embedUrl) => embeddedIframePlayerHtml(embedUrl);

/// §834 (Okami 2026-12-20 22:22 CST: two fullscreen
/// buttons, app's and player's, each a different
/// result): this viewer uses the shared embedded player
/// (player fullscreen locked out) plus the one app
/// fullscreen button, opening the same centered
/// contained stage as the detail/fullscreen surfaces.
/// Registering the fullscreen surface pauses this one
/// underneath (EmbedPlayerControls), so no double audio.
class _EmbedVideoPlayer extends StatelessWidget {
  const _EmbedVideoPlayer({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Stack(
        children: [
          EmbeddedPagePlayer(url: url),
          Positioned(
            right: 8,
            // Above the «Open externally» row under the
            // 16:9 stage.
            bottom: 52,
            child: Card(
              elevation: 0,
              color: Colors.black12,
              child: InkWell(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    // §912: this bare fullscreen carried
                    // no frame, no bar and no exit at
                    // all — only Esc/back could leave,
                    // and Esc never reached it. The
                    // shared scope paints the exit
                    // button and handles Esc on this
                    // page's own navigator.
                    builder: (_) => FullscreenExitScope(
                      showExitButton: true,
                      child: Scaffold(
                        backgroundColor: Colors.black,
                        body: EmbeddedPagePlayer(url: url, fill: true),
                      ),
                    ),
                  ),
                ),
                child: const Padding(
                  padding: EdgeInsets.all(4),
                  child: Icon(Icons.fullscreen, size: 24, color: Colors.white),
                ),
              ),
            ),
          ),
        ],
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
            label: Text(context.tr('Open video')),
          ),
        ),
      ],
    );
  }
}
