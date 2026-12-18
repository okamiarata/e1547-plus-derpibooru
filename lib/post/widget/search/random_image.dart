import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/studio_repository.dart';
import 'package:e1547/studio/data/task5.dart';
import 'package:e1547/studio/widget/media_viewer.dart';
import 'package:e1547/studio/widget/task5.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// The FurryAPI random fursuit photo, inside the Fursuit
/// Database source: one random 4K photo per request, a refresh
/// for another one, and the generic credit with the creators
/// link always visible (the API cannot name the photographer
/// of a single photo).
///
/// Not a Gallery source and not a grid: there is exactly one
/// photo, shown large; tapping it opens the shared Gallery
/// media viewer ([openMediaViewer]), like every other content
/// image in the app. The drawer entry only exists while the
/// Fursuit Database identity is active (see navigation.dart).
class RandomImagePage extends StatelessWidget {
  const RandomImagePage({super.key, this.service});

  /// Injectable for tests; the real page builds the default
  /// service talking to api.furry.ist.
  final FurryIstRandomImageService? service;

  @override
  Widget build(BuildContext context) {
    return RouterDrawerEntry<RandomImagePage>(
      child: AdaptiveScaffold(
        appBar: DefaultAppBar(
          title: Text(context.tr('Random Fursuit')),
          actions: [ContextDrawerButton()],
        ),
        drawer: routerDrawerFor(context),
        body: RandomImageBody(service: service),
      ),
    );
  }
}

/// The page body, split out so widget tests can drive it with a
/// fake service (and fake tap/link handlers) without the whole
/// drawer/app-bar provider stack.
class RandomImageBody extends StatefulWidget {
  const RandomImageBody({
    super.key,
    this.service,
    this.onTapImage,
    this.onOpenCredit,
    this.onDownload,
  });

  final FurryIstRandomImageService? service;

  /// What tapping the photo does; defaults to the shared
  /// Gallery media viewer.
  final void Function(BuildContext context, FurryIstRandomImage image)?
  onTapImage;

  /// What tapping the credit link does; defaults to opening
  /// [furryIstThankUrl] in the browser.
  final void Function(BuildContext context)? onOpenCredit;

  /// §550: what tapping Download does; defaults to saving the
  /// current photo to the chosen download folder and recording
  /// it in Downloads (Posts) with the FurryAPI credit.
  final Future<void> Function(BuildContext context, FurryIstRandomImage image)?
  onDownload;

  @override
  State<RandomImageBody> createState() => _RandomImageBodyState();
}

class _RandomImageBodyState extends State<RandomImageBody> {
  late final FurryIstRandomImageService _service =
      widget.service ?? FurryIstRandomImageService();

  FurryIstRandomImage? _image;
  Object? _error;
  bool _loading = false;
  bool _started = false;
  bool _downloading = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The first fetch waits for dependencies so the mode can
    // follow the real orientation; later orientation changes
    // never refetch on their own (rotating must not swap the
    // photo) — the next refresh picks the new mode.
    if (!_started) {
      _started = true;
      _load();
    }
  }

  Future<void> _load() async {
    if (_loading) return;
    final Size size = MediaQuery.sizeOf(context);
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final FurryIstRandomImage image = await _service.randomImage(
        furryIstModeForSize(size.width, size.height),
      );
      if (!mounted) return;
      setState(() => _image = image);
    } on Object catch (error) {
      if (!mounted) return;
      // The exact failure, never a generic one.
      setState(() => _error = error);
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  void _tapImage(FurryIstRandomImage image) {
    final void Function(BuildContext, FurryIstRandomImage)? handler =
        widget.onTapImage;
    if (handler != null) {
      handler(context, image);
    } else {
      openMediaViewer(
        context,
        imageUrl: image.url,
        caption: '$furryIstCredit — $furryIstThankUrl',
        title: context.tr('Random Fursuit'),
      );
    }
  }

  Future<void> _download(FurryIstRandomImage image) async {
    if (_downloading) return;
    setState(() => _downloading = true);
    try {
      final handler = widget.onDownload;
      if (handler != null) {
        await handler(context, image);
      } else {
        await _downloadToDevice(image);
      }
    } on Object catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Download failed: $error')));
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  /// §550: the photo file itself (not just its URL) lands in
  /// the same download folder post downloads use, and the
  /// Downloads row keeps the credit/thank link as its info.
  Future<void> _downloadToDevice(FurryIstRandomImage image) async {
    final Settings settings = context.read<Settings>();
    final BaseCacheManager cache = context.read<BaseCacheManager>();
    final file = await cache.getSingleFile(image.url);
    final String fileName = 'furryapi-${image.type}-${image.filename}';
    final String? location = await FileDownloader.downloadImage(
      file: file,
      directory: settings.downloadPath.value,
      folderName: AppInfo.instance.appName,
      fileName: fileName,
      onDirectoryChanged: (dir) => settings.downloadPath.value = dir,
    );
    if (!mounted) return;
    int? downloadId;
    try {
      final bool saf = location?.startsWith('content://') ?? false;
      final String? safChild = saf
          ? await resolveDownloadLocalFile(
              StudioDownload(
                category: DownloadCategory.posts,
                title: fileName,
                filePath: fileName,
                metadata: {'file_dir': location, 'file_name': fileName},
              ),
            )
          : null;
      downloadId =
          await StudioRepository(
            database: context.read<AppStorage>().sqlite,
          ).recordDownload(
            StudioDownload(
              category: DownloadCategory.posts,
              title: fileName,
              source: 'api.furry.ist',
              url: image.url,
              filePath: safChild ?? (saf ? fileName : (location ?? fileName)),
              metadata: {
                'status': 'downloaded',
                'file_name': fileName,
                'image_url': image.url,
                'sample_url': image.url,
                'direct_url': image.url,
                'ext': image.filename.split('.').last.toLowerCase(),
                'description': '$furryIstCredit — $furryIstThankUrl',
                'sources': [furryIstThankUrl],
                if (saf) 'file_dir': location,
                if (location != null) 'own_file': true,
              },
            ),
          );
    } on Object catch (_) {
      // The file is saved even if bookkeeping is unavailable
      // in this tree; never report a saved photo as failed.
    }
    if (!mounted) return;
    showDownloadRecordedSnackBar(
      context,
      message: 'Downloaded $fileName',
      category: DownloadCategory.posts,
      downloadId: downloadId,
    );
  }

  void _openCredit() {
    final void Function(BuildContext)? handler = widget.onOpenCredit;
    if (handler != null) {
      handler(context);
    } else {
      launch(furryIstThankUrl);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: _content(context)),
        Padding(
          padding: defaultActionListPadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _loading || _downloading ? null : _load,
                      icon: const Icon(Icons.refresh),
                      label: Text(context.tr('Another photo')),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      // §550: download the photo on screen; no
                      // photo (loading/error) means no download.
                      onPressed: _image == null || _loading || _downloading
                          ? null
                          : () => _download(_image!),
                      icon: _downloading
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.download),
                      label: Text(context.tr('Download')),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              // The credit and its link stay visible in every
              // state — loading, photo and error alike.
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('$furryIstCredit — '),
                  InkWell(
                    onTap: _openCredit,
                    child: Text(
                      furryIstThankUrl,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _content(BuildContext context) {
    final Object? error = _error;
    if (error != null) {
      return IconMessage(
        title: Text(
          'Failed to load a random photo: $error',
          textAlign: TextAlign.center,
        ),
        icon: const Icon(Icons.warning_amber),
        action: FilledButton(
          onPressed: _loading ? null : _load,
          child: Text(context.tr('Try again')),
        ),
      );
    }
    final FurryIstRandomImage? image = _image;
    if (image == null) {
      return const Center(child: HexagonalLoadingIndicator());
    }
    return GestureDetector(
      // Opaque: the whole photo area (letterbox included)
      // opens the Gallery viewer; deferToChild left taps on
      // the contained image dead on device.
      behavior: HitTestBehavior.opaque,
      onTap: () => _tapImage(image),
      child: CachedNetworkImage(
        imageUrl: image.url,
        cacheManager: context.read<BaseCacheManager>(),
        fit: BoxFit.contain,
        placeholder: (context, url) =>
            const Center(child: HexagonalLoadingIndicator()),
        errorWidget: (context, url, error) => IconMessage(
          title: Text(
            'Failed to load the photo: $error',
            textAlign: TextAlign.center,
          ),
          icon: const Icon(Icons.image_not_supported),
          action: FilledButton(
            onPressed: _loading ? null : _load,
            child: Text(context.tr('Try again')),
          ),
        ),
      ),
    );
  }
}
