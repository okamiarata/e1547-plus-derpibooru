import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// One cover image: a URL image, a local file from the notes
/// folder (`studio_notes/`), or a post link resolved to the
/// post's real image through the shared post-link resolver — an
/// HTML post page can never render as an image. A post that
/// fails to load renders as an icon + host tile that opens in
/// the browser; the raw URL is never shown.
///
/// Shared by journal cards, story cards and chapter rows: one
/// rendering, so a cover fix lands once.
///
/// [interactive] is false when the image is a card's cover: the
/// cover must never swallow the tap — the card itself opens its
/// detail, so a post-link cover must not open the gallery
/// instead (a tap on the cover opens the journal or story).
/// True anywhere the image itself is the content (the editor's
/// image grid), where tapping a post image still opens the post.
class CoverImage extends StatefulWidget {
  const CoverImage({
    super.key,
    required this.image,
    this.linkResolver,
    this.interactive = true,
    this.fit = BoxFit.cover,
  });

  final NoteImage image;

  final PublicationLinkResolver? linkResolver;

  final bool interactive;

  /// §601: icons (Resources, Useful Pages) contain instead
  /// of cropping; covers keep the default fill.
  final BoxFit fit;

  @override
  State<CoverImage> createState() => _CoverImageState();
}

class _CoverImageState extends State<CoverImage> {
  late final PublicationLinkResolver _ownResolver = PublicationLinkResolver();

  PublicationLinkResolver get _resolver => widget.linkResolver ?? _ownResolver;

  /// The resolution when the image is a post link — a post-kind
  /// image, or a URL that is not a direct image URL but parses
  /// as a publication link (a post link stored as a plain URL,
  /// e.g. a hero image picked from a post).
  Future<PublicationLinkResolution>? _resolution;

  /// The local file when the image is one. Both futures are
  /// started ONCE in state, never in `build`: a rebuild must
  /// never restart the load. The file branch used to create
  /// its `localNotesFile` future inside `build`, so every
  /// rebuild — and opening the card's "+" menu rebuilds the
  /// whole page through the Overlay — showed the loading
  /// spinner for a frame while the file was re-read: the cover
  /// flashed black on every "+" tap (build 2, item 10).
  Future<File?>? _localFile;

  @override
  void initState() {
    super.initState();
    _startLoads();
  }

  @override
  void didUpdateWidget(CoverImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A new image starts new loads; the same image keeps the
    // futures it already has, so a rebuild never restarts them.
    if (widget.image != oldWidget.image) _startLoads();
  }

  void _startLoads() {
    _resolution = _needsResolution
        ? resolvePostLinkForTile(context, widget.image.value, _resolver)
        : null;
    _localFile = widget.image.isFile
        ? StudioRepository(
            database: context.read<AppStorage>().sqlite,
          ).localBlockImageFile(widget.image.value)
        : null;
  }

  bool get _needsResolution =>
      widget.image.isPost ||
      (!widget.image.isFile &&
          !isDirectImageUrl(widget.image.value) &&
          parseCharacterPublicationLink(widget.image.value) != null);

  @override
  Widget build(BuildContext context) {
    if (widget.image.isFile) {
      return FutureBuilder<File?>(
        future: _localFile,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: HexagonalLoadingIndicator());
          }
          final File? file = snapshot.data;
          if (file == null) {
            return const Icon(Icons.image_not_supported, size: 48);
          }
          final Widget image = Image.file(
            file,
            fit: widget.fit,
            // Gapless: a rebuild (or a new file resolving) keeps
            // the old image up instead of blanking for a frame.
            gaplessPlayback: true,
            errorBuilder: (context, error, stackTrace) =>
                const Icon(Icons.image_not_supported, size: 48),
          );
          if (!widget.interactive) return image;
          return InkWell(
            onTap: () => openMediaViewer(
              context,
              file: file,
              title: context.tr('Image'),
            ),
            child: image,
          );
        },
      );
    }
    if (_resolution != null) {
      return FutureBuilder<PublicationLinkResolution>(
        future: _resolution,
        builder: (context, snapshot) {
          final PublicationLinkResolution? resolution = snapshot.data;
          return switch (resolution) {
            PublicationLinkResolved(:final post) =>
              publicationPostCoverUrl(post) == null
                  ? _unresolvedTile(context)
                  : widget.interactive
                  ? InkWell(
                      onTap: () => pushResolvedPostDetail(context, post),
                      child: CachedNetworkImage(
                        imageUrl: publicationPostCoverUrl(post)!,
                        httpHeaders: mediaHttpHeaders(
                          publicationPostCoverUrl(post)!,
                        ),
                        cacheManager: context.read<BaseCacheManager>(),
                        fit: widget.fit,
                        // Gapless: keep the old image up across
                        // rebuilds instead of flashing the
                        // placeholder for a frame (item 10).
                        useOldImageOnUrlChange: true,
                        placeholder: (context, url) =>
                            const Center(child: HexagonalLoadingIndicator()),
                        errorWidget: (context, url, error) =>
                            const Icon(Icons.image_not_supported, size: 48),
                      ),
                    )
                  : CachedNetworkImage(
                      imageUrl: publicationPostCoverUrl(post)!,
                      httpHeaders: mediaHttpHeaders(
                        publicationPostCoverUrl(post)!,
                      ),
                      cacheManager: context.read<BaseCacheManager>(),
                      fit: widget.fit,
                      useOldImageOnUrlChange: true,
                      placeholder: (context, url) =>
                          const Center(child: HexagonalLoadingIndicator()),
                      errorWidget: (context, url, error) =>
                          const Icon(Icons.image_not_supported, size: 48),
                    ),
            PublicationLinkFailed() => _unresolvedTile(context),
            PublicationLinkUnsupported() => _unresolvedTile(context),
            null => const Center(child: HexagonalLoadingIndicator()),
          };
        },
      );
    }
    final Widget image = CachedNetworkImage(
      imageUrl: widget.image.value,
      httpHeaders: mediaHttpHeaders(widget.image.value),
      cacheManager: context.read<BaseCacheManager>(),
      fit: widget.fit,
      // Gapless: keep the old image up across rebuilds instead
      // of flashing the placeholder for a frame (item 10).
      useOldImageOnUrlChange: true,
      placeholder: (context, url) =>
          const Center(child: HexagonalLoadingIndicator()),
      errorWidget: (context, url, error) =>
          const Icon(Icons.image_not_supported, size: 48),
    );
    if (!widget.interactive) return image;
    return InkWell(
      onTap: () => openMediaViewer(
        context,
        imageUrl: widget.image.value,
        title: context.tr('Image'),
      ),
      child: image,
    );
  }

  /// A post that cannot show its image: an icon + the host,
  /// tap opens the link in the browser — never the raw URL.
  /// Non-interactive (a card cover) the tile has no tap: the
  /// card itself handles it.
  Widget _unresolvedTile(BuildContext context) {
    final String host = linkHost(widget.image.value);
    final Widget tile = ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.photo, size: 48, color: dimTextColor(context)),
            if (host.isNotEmpty) ...[
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  host,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ],
        ),
      ),
    );
    if (!widget.interactive) return tile;
    return InkWell(onTap: () => launch(widget.image.value), child: tile);
  }
}

/// Picks a cover image: a local file (stored in the notes
/// folder), a direct image URL, or a post link — the same three
/// sources a journal hero has. Returns the picked image, or
/// null when the user cancels.
Future<NoteImage?> showCoverImageDialog(BuildContext context) {
  return showDialog<NoteImage>(
    context: context,
    builder: (context) => const _CoverImageDialog(),
  );
}

/// The cover picker dialog, owning its own controllers (a
/// dialog owns its controllers: disposing right after
/// `showDialog` returns throws while the route animates out —
/// same as the block editor's image dialog).
class _CoverImageDialog extends StatefulWidget {
  const _CoverImageDialog();

  @override
  State<_CoverImageDialog> createState() => _CoverImageDialogState();
}

class _CoverImageDialogState extends State<_CoverImageDialog> {
  final TextEditingController _urlController = TextEditingController();

  String _kind = 'url';

  String? _error;

  bool _picking = false;

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  /// Picks a local image file, stores it in the notes folder
  /// and returns it — same bytes fallback as the block editor's
  /// image dialog (Android content URIs can come back with no
  /// path, only bytes).
  Future<void> _pickFile() async {
    final FilePickerResult? result;
    try {
      result = await FilePicker.platform.pickFiles(
        dialogTitle: 'Pick a cover image',
        type: FileType.custom,
        allowedExtensions: studioImagePickerExtensions,
        withData: true,
      );
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Could not pick a file: $e');
      return;
    }
    final List<PlatformFile> picked = result?.files ?? [];
    if (picked.isEmpty || !mounted) return;
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final PlatformFile file = picked.first;
      final StudioRepository repository = StudioRepository(
        database: context.read<AppStorage>().sqlite,
      );
      final String stored;
      // The bytes are the reliable copy: a path from the picker
      // can point at a file that is already gone (Android
      // content URIs resolve through a cache the system may
      // clean).
      if (file.bytes != null) {
        stored = await repository.storeLocalNotesFileBytes(
          file.bytes!,
          file.name,
        );
      } else if (file.path != null) {
        stored = await repository.storeLocalNotesFile(
          File(file.path!),
          file.name,
        );
      } else {
        throw Exception('the picked file has no readable data');
      }
      if (!mounted) return;
      Navigator.of(context).pop(NoteImage.file(stored));
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() {
        _picking = false;
        _error = 'Could not pick a file: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.tr('Cover image')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SegmentedButton<String>(
            segments: [
              ButtonSegment(value: 'url', label: Text(context.tr('Image URL'))),
              ButtonSegment(
                value: 'post',
                label: Text(context.tr('Post link')),
              ),
              ButtonSegment(value: 'file', label: Text(context.tr('File'))),
            ],
            selected: {_kind},
            onSelectionChanged: (selection) =>
                setState(() => _kind = selection.single),
          ),
          const SizedBox(height: 16),
          if (_kind == 'file') ...[
            FilledButton.icon(
              onPressed: _picking ? null : _pickFile,
              icon: const Icon(Icons.upload_file),
              label: Text(_picking ? 'Storing…' : 'Pick a file'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: Theme.of(context).textTheme.bodySmall),
            ],
          ] else
            TextField(
              controller: _urlController,
              decoration: InputDecoration(
                labelText: _kind == 'post' ? 'Post link *' : 'Image URL *',
                border: const OutlineInputBorder(),
                errorText: _error,
              ),
              keyboardType: TextInputType.url,
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.tr('Cancel')),
        ),
        if (_kind != 'file')
          FilledButton(
            onPressed: () {
              final String value = _urlController.text.trim();
              if (value.isEmpty) {
                setState(
                  () => _error = _kind == 'post'
                      ? 'Paste the post link.'
                      : 'Paste the image URL.',
                );
                return;
              }
              Navigator.of(context).pop(
                _kind == 'post' ? NoteImage.post(value) : NoteImage.url(value),
              );
            },
            child: Text(context.tr('Add')),
          ),
      ],
    );
  }
}

/// A cover image field for the story and chapter editors: the
/// current cover large, with Pick/Change and Remove — or a
/// single Pick button when there is none. [onChanged] fires
/// with the new cover (null when removed).
class CoverImageField extends StatelessWidget {
  const CoverImageField({
    super.key,
    required this.cover,
    required this.onChanged,
    this.enabled = true,
    this.label = 'Cover image',
    this.fit = BoxFit.cover,
  });

  final NoteImage? cover;

  final ValueChanged<NoteImage?> onChanged;

  final bool enabled;

  /// Field heading; tasks/events call it the hover image.
  final String label;

  /// §640: Submit thumbnail previews whole (contain, real
  /// aspect, never cropped); covers keep the fill default.
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final NoteImage? cover = this.cover;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Icon(Icons.image),
            const SizedBox(width: 8),
            Expanded(
              child: Text(label, style: Theme.of(context).textTheme.titleSmall),
            ),
            if (cover != null)
              TextButton(
                onPressed: enabled ? () => onChanged(null) : null,
                child: Text(context.tr('Remove')),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (cover != null)
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Card(
              clipBehavior: Clip.antiAlias,
              margin: EdgeInsets.zero,
              child: CoverImage(image: cover, fit: fit),
            ),
          )
        else
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text('No ${label.toLowerCase()} yet.'),
            ),
          ),
        const SizedBox(height: 8),
        FilledButton.tonalIcon(
          onPressed: enabled
              ? () async {
                  final NoteImage? picked = await showCoverImageDialog(context);
                  if (picked != null) onChanged(picked);
                }
              : null,
          icon: const Icon(Icons.upload_file),
          label: Text(
            cover == null ? 'Pick a ${label.toLowerCase()}' : 'Change $label',
          ),
        ),
      ],
    );
  }
}
