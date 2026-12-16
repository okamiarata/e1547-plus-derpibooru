import 'dart:io';
import 'dart:typed_data';

import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/tag/tag.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// The add/edit dialog for one outgoing request to an artist
/// (a row of the separate `artist_requests` table — never a
/// [StudioWork], so incoming requests can never mix with these).
/// Returns true when the request was saved.
///
/// Description, tags, references (post URLs) and characters from
/// the request, the agreed delivery date and the status. When the
/// status is delivered, the delivered link and/or file travel on
/// the request — the detail page shows them in a grid.
Future<bool?> showArtistRequestEditor(
  BuildContext context, {
  required StudioRepository repository,
  required int artistContactId,
  ArtistRequest? request,
}) {
  return showDialog<bool>(
    context: context,
    builder: (context) => _ArtistRequestDialog(
      repository: repository,
      artistContactId: artistContactId,
      request: request,
    ),
  );
}

class _ArtistRequestDialog extends StatefulWidget {
  const _ArtistRequestDialog({
    required this.repository,
    required this.artistContactId,
    this.request,
  });

  final StudioRepository repository;

  final int artistContactId;

  final ArtistRequest? request;

  @override
  State<_ArtistRequestDialog> createState() => _ArtistRequestDialogState();
}

class _ArtistRequestDialogState extends State<_ArtistRequestDialog> {
  late final TextEditingController _descriptionController =
      TextEditingController(text: widget.request?.description ?? '');
  late final TextEditingController _tagsController = TextEditingController(
    text: (widget.request?.tags ?? []).join(' '),
  );
  late final TextEditingController _referenceController =
      TextEditingController();
  late final TextEditingController _deliveredLinkController =
      TextEditingController(text: widget.request?.deliveredLink ?? '');

  late List<String> _references = List.of(widget.request?.references ?? []);
  late List<int> _characterIds = List.of(widget.request?.characterIds ?? []);
  late DateTime? _agreedDate = widget.request?.agreedDate;
  late ArtistRequestStatus _status =
      widget.request?.status ?? ArtistRequestStatus.pending;
  late String? _deliveredFile = widget.request?.deliveredFile;

  late final CharacterRepository _characterRepository = CharacterRepository(
    database: widget.repository.database,
  );

  bool _busy = false;
  late bool _nsfw =
      widget.request?.id != null &&
      ContentMarks.instance.isElementNsfw('request:${widget.request!.id}');
  String? _error;

  @override
  void dispose() {
    _descriptionController.dispose();
    _tagsController.dispose();
    _referenceController.dispose();
    _deliveredLinkController.dispose();
    super.dispose();
  }

  List<String> _parseTags(String text) {
    final List<String> tags = [];
    final Set<String> seen = {};
    for (final String tag in text.split(RegExp(r'\s+'))) {
      final String trimmed = tag.trim();
      if (trimmed.isNotEmpty && seen.add(trimmed)) tags.add(trimmed);
    }
    return tags;
  }

  bool _looksLikeUrl(String value) {
    final Uri? uri = Uri.tryParse(value.trim());
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

  Future<void> _pickDeliveredFile() async {
    final FilePickerResult? result = await FilePicker.platform.pickFiles(
      dialogTitle: 'Pick the delivered file',
      // Same lesson as the contact image pick: on Android the
      // picker can return a content URI with no path, and then
      // the bytes are the only copy of the file.
      withData: true,
    );
    final List<PlatformFile> picked = result?.files ?? [];
    if (picked.isEmpty || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final PlatformFile file = picked.first;
      final String stored;
      if (file.path != null) {
        stored = await storeArtistRequestFile(File(file.path!), file.name);
      } else if (file.bytes != null) {
        stored = await storeArtistRequestFileBytes(file.bytes!, file.name);
      } else {
        throw Exception('the picked file has no readable data');
      }
      if (!mounted) return;
      setState(() {
        _busy = false;
        _deliveredFile = stored;
      });
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Could not save that file ($e). Try another file.';
      });
    }
  }

  Future<void> _save() async {
    final String description = _descriptionController.text.trim();
    if (description.isEmpty) {
      setState(() => _error = 'Describe the request.');
      return;
    }
    for (final String reference in _references) {
      if (!_looksLikeUrl(reference)) {
        setState(() => _error = 'That reference does not look like a link.');
        return;
      }
    }
    final String deliveredLink = _deliveredLinkController.text.trim();
    if (deliveredLink.isNotEmpty && !_looksLikeUrl(deliveredLink)) {
      setState(() => _error = 'That delivered link does not look valid.');
      return;
    }
    final ArtistRequest saved = ArtistRequest(
      id: widget.request?.id,
      artistContactId: widget.artistContactId,
      description: description,
      tags: _parseTags(_tagsController.text),
      references: _references,
      characterIds: _characterIds,
      agreedDate: _agreedDate,
      status: _status,
      deliveredLink: deliveredLink.isEmpty ? null : deliveredLink,
      deliveredFile: _deliveredFile,
      createdAt: widget.request?.createdAt,
      updatedAt: widget.request?.updatedAt,
    );
    if (widget.request == null) {
      final int newId = await widget.repository.insertArtistRequest(saved);
      await ContentMarks.instance.setElementNsfw('request:$newId', _nsfw);
    } else {
      await widget.repository.updateArtistRequest(saved);
      if (saved.id != null)
        await ContentMarks.instance.setElementNsfw(
          'request:${saved.id}',
          _nsfw,
        );
    }
    if (mounted) {
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        widget.request == null ? 'New artist request' : 'Edit artist request',
      ),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _descriptionController,
                decoration: InputDecoration(
                  labelText: 'Description *',
                  hintText: context.tr('What did you ask the artist for?'),
                  border: OutlineInputBorder(),
                ),
                maxLines: 3,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<ArtistRequestStatus>(
                initialValue: _status,
                decoration: const InputDecoration(
                  labelText: 'Status',
                  border: OutlineInputBorder(),
                ),
                items: ArtistRequestStatus.values
                    .map(
                      (value) => DropdownMenuItem(
                        value: value,
                        child: Text(value.label),
                      ),
                    )
                    .toList(),
                onChanged: (value) {
                  if (value != null) setState(() => _status = value);
                },
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _agreedDate == null
                          ? 'No agreed delivery date'
                          : 'Agreed: ${DateFormatting.named(_agreedDate!)}',
                    ),
                  ),
                  TextButton(
                    onPressed: () async {
                      final DateTime now = DateTime.now();
                      final DateTime? picked = await showDatePicker(
                        context: context,
                        initialDate: _agreedDate ?? now,
                        firstDate: DateTime(now.year - 5),
                        lastDate: DateTime(now.year + 5),
                      );
                      if (picked != null) {
                        setState(
                          () => _agreedDate = DateTime(
                            picked.year,
                            picked.month,
                            picked.day,
                          ),
                        );
                      }
                    },
                    child: Text(context.tr('Pick a date')),
                  ),
                  if (_agreedDate != null)
                    IconButton(
                      icon: const Icon(Icons.close),
                      tooltip: context.tr('Clear the agreed date'),
                      onPressed: () => setState(() => _agreedDate = null),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TagInput(controller: _tagsController, labelText: 'Tags'),
              const SizedBox(height: 16),
              Text(context.tr('References'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              Text(context.tr('Post links you sent with the request.')),
              const SizedBox(height: 8),
              for (final String reference in _references)
                Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    dense: true,
                    leading: const Icon(Icons.link),
                    title: Text(reference, maxLines: 1),
                    trailing: IconButton(
                      icon: const Icon(Icons.close),
                      tooltip: context.tr('Remove reference'),
                      onPressed: () =>
                          setState(() => _references.remove(reference)),
                    ),
                  ),
                ),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _referenceController,
                      decoration: const InputDecoration(
                        labelText: 'Post link',
                        hintText: 'https://…',
                        border: OutlineInputBorder(),
                      ),
                      keyboardType: TextInputType.url,
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonal(
                    onPressed: () {
                      final String reference = _referenceController.text.trim();
                      if (reference.isEmpty) return;
                      if (!_looksLikeUrl(reference)) {
                        setState(
                          () => _error =
                              'That reference does not look like a link.',
                        );
                        return;
                      }
                      setState(() {
                        _references = [..._references, reference];
                        _referenceController.clear();
                        _error = null;
                      });
                    },
                    child: Text(context.tr('Add')),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(context.tr('Characters'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              Text(context.tr('Characters from your request to the artist.')),
              const SizedBox(height: 8),
              for (final int id in _characterIds)
                FutureBuilder<StudioCharacter?>(
                  future: _characterRepository.get(id),
                  builder: (context, snapshot) {
                    final StudioCharacter? character = snapshot.data;
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        dense: true,
                        leading: character == null
                            ? const Icon(Icons.person_off_outlined)
                            : CharacterAvatar(
                                character: character,
                                repository: _characterRepository,
                              ),
                        title: Text(
                          character?.name ?? 'Character no longer exists',
                        ),
                        subtitle: character == null
                            ? null
                            : Text(characterPickerSubtitle(character)),
                        trailing: IconButton(
                          icon: const Icon(Icons.close),
                          tooltip: context.tr('Remove character'),
                          onPressed: () =>
                              setState(() => _characterIds.remove(id)),
                        ),
                      ),
                    );
                  },
                ),
              OutlinedButton.icon(
                onPressed: () async {
                  final List<int>? picked =
                      await _showRequestCharacterPickerDialog(
                        context,
                        _characterRepository,
                        _characterIds,
                      );
                  if (picked != null) {
                    setState(() => _characterIds = picked);
                  }
                },
                icon: const Icon(Icons.add),
                label: Text(context.tr('Add characters')),
              ),
              if (_status == ArtistRequestStatus.delivered) ...[
                const SizedBox(height: 16),
                Text(context.tr('Delivered work'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _deliveredLinkController,
                  decoration: const InputDecoration(
                    labelText: 'Delivered link',
                    hintText: 'https://…',
                    border: OutlineInputBorder(),
                  ),
                  keyboardType: TextInputType.url,
                ),
                const SizedBox(height: 8),
                // The attached file in a grid, never a list row:
                // the image itself (or a file icon for a
                // non-image), a delete button on top, and the
                // file name below — the same tile the saved
                // request shows in its delivered grid.
                if (_deliveredFile != null)
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          mainAxisSpacing: 8,
                          crossAxisSpacing: 8,
                          childAspectRatio: 0.8,
                        ),
                    itemCount: 1,
                    itemBuilder: (context, index) => FutureBuilder<File?>(
                      future: artistRequestFile(_deliveredFile!),
                      builder: (context, snapshot) {
                        final File? file = snapshot.data;
                        final bool isImage = _isImageFileName(_deliveredFile!);
                        return StudioEditorImageTile(
                          image: file != null && isImage
                              ? Image.file(file, fit: BoxFit.cover)
                              : ColoredBox(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.surfaceContainerHighest,
                                  child: const Icon(
                                    Icons.attach_file,
                                    size: 32,
                                  ),
                                ),
                          fileName: studioStoredFileDisplayName(
                            _deliveredFile!,
                          ),
                          onDelete: () => setState(() => _deliveredFile = null),
                          onTap: () =>
                              openDeliveredFile(context, file, _deliveredFile!),
                        );
                      },
                    ),
                  ),
                if (_deliveredFile != null) const SizedBox(height: 8),
                FilledButton.tonalIcon(
                  onPressed: _busy ? null : _pickDeliveredFile,
                  icon: const Icon(Icons.file_open),
                  label: Text(context.tr('Pick delivered file')),
                ),
              ],
              if (_busy) ...[
                const SizedBox(height: 12),
                const LinearProgressIndicator(),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Checkbox(
              value: _nsfw,
              onChanged: (v) => setState(() => _nsfw = v ?? false),
            ),
            const Text('NSFW'),
          ],
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(context.tr('Cancel')),
        ),
        FilledButton(onPressed: _save, child: Text(context.tr('Save'))),
      ],
    );
  }
}

/// Picks which gallery characters go with an artist request: a
/// list of every character with a checkbox per character, checked
/// = included. Returns the new list of ids, or null when
/// cancelled.
Future<List<int>?> _showRequestCharacterPickerDialog(
  BuildContext context,
  CharacterRepository repository,
  List<int> linked,
) {
  final Set<int> selected = linked.toSet();
  return showDialog<List<int>>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setDialogState) => AlertDialog(
        title: Text(context.tr('Characters for the request')),
        content: FutureBuilder<List<StudioCharacter>>(
          future: repository.all(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const SizedBox(
                width: 280,
                height: 120,
                child: Center(child: CircularProgressIndicator()),
              );
            }
            final List<StudioCharacter> characters = snapshot.data ?? const [];
            if (characters.isEmpty) {
              return SizedBox(
                width: 280,
                child: Text(context.tr('No characters in the gallery yet. Add one in Characters first.'),
                ),
              );
            }
            return SizedBox(
              width: 320,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final StudioCharacter character in characters)
                      if (character.id != null)
                        CheckboxListTile(
                          value: selected.contains(character.id),
                          onChanged: (value) => setDialogState(() {
                            if (value ?? false) {
                              selected.add(character.id!);
                            } else {
                              selected.remove(character.id!);
                            }
                          }),
                          secondary: CharacterAvatar(
                            character: character,
                            repository: repository,
                          ),
                          title: Text(character.name),
                          subtitle: Text(characterPickerSubtitle(character)),
                        ),
                  ],
                ),
              ),
            );
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(selected.toList()),
            child: Text(context.tr('Done')),
          ),
        ],
      ),
    ),
  );
}

// ------------------------------------------------------- delivered files

/// The folder delivered artist-request files live in (app support
/// directory, same pattern as the contacts folder).
Future<Directory> artistRequestFilesDirectory() async {
  final Directory dir = Directory(
    p.join(
      (await getApplicationSupportDirectory()).path,
      'studio_artist_requests',
    ),
  );
  if (!dir.existsSync()) {
    await dir.create(recursive: true);
  }
  return dir;
}

/// Stores a picked delivered file and returns the stored file
/// name (what [ArtistRequest.deliveredFile] holds).
Future<String> storeArtistRequestFile(File source, String fileName) async {
  final Directory dir = await artistRequestFilesDirectory();
  final String safe = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
  final String name = '${DateTime.now().microsecondsSinceEpoch}_$safe';
  await source.copy(p.join(dir.path, name));
  return name;
}

/// Stores raw bytes as a delivered file and returns the stored
/// file name — the picker's bytes fallback (see the delivered-file
/// pick in the editor dialog).
Future<String> storeArtistRequestFileBytes(
  Uint8List bytes,
  String fileName,
) async {
  final Directory dir = await artistRequestFilesDirectory();
  final String safe = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
  final String name = '${DateTime.now().microsecondsSinceEpoch}_$safe';
  await File(p.join(dir.path, name)).writeAsBytes(bytes);
  return name;
}

/// The delivered file for [fileName], if it still exists.
Future<File?> artistRequestFile(String fileName) async {
  final File file = File(
    p.join((await artistRequestFilesDirectory()).path, fileName),
  );
  return file.existsSync() ? file : null;
}

/// Deletes a delivered file; never throws (a missing file is
/// already gone).
Future<void> deleteArtistRequestFile(String fileName) async {
  try {
    final File? file = await artistRequestFile(fileName);
    await file?.delete();
  } on FileSystemException {
    return;
  }
}

bool _isImageFileName(String fileName) {
  final String lower = fileName.toLowerCase();
  return const {
    '.png',
    '.jpg',
    '.jpeg',
    '.gif',
    '.webp',
    '.bmp',
  }.any(lower.endsWith);
}

/// Opens a delivered file: image files preview in a dialog,
/// anything else (or a file that is no longer saved) answers
/// with a snackbar. Shared by the request card and the editor
/// dialog, so tapping the attached file previews it in both
/// places.
Future<void> openDeliveredFile(
  BuildContext context,
  File? file,
  String fileName,
) async {
  if (file == null || !_isImageFileName(fileName)) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          file == null ? 'That file is no longer saved.' : fileName,
        ),
      ),
    );
    return;
  }
  await showDialog<void>(
    context: context,
    builder: (context) => Dialog(
      child: Padding(padding: const EdgeInsets.all(8), child: Image.file(file)),
    ),
  );
}

// ------------------------------------------------------------- request card

/// One outgoing artist request on the artist contact detail:
/// description, status, agreed date (with the OVERDUE chip when
/// the agreed date passed and it is still pending — the shared
/// [ArtistRequest.isOverdue] rule), tags, characters, references
/// and the delivered link/file — the delivered items in a GRID,
/// never a list.
///
/// Edit and delete live in the card's menu; the parent page
/// refreshes through [StudioRepository.version].
class ArtistRequestCard extends StatelessWidget {
  const ArtistRequestCard({
    super.key,
    required this.request,
    required this.repository,
    required this.characterRepository,
  });

  final ArtistRequest request;

  final StudioRepository repository;

  final CharacterRepository characterRepository;

  @override
  Widget build(BuildContext context) {
    final bool overdue = request.isOverdue;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    request.description.isEmpty
                        ? 'Request to artist'
                        : request.description,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: context.tr('Artist request actions'),
                  onSelected: (String action) async {
                    switch (action) {
                      case 'edit':
                        await showArtistRequestEditor(
                          context,
                          repository: repository,
                          artistContactId: request.artistContactId,
                          request: request,
                        );
                      case 'delete':
                        await _confirmDelete(context);
                    }
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem(value: 'edit', child: Text(context.tr('Edit'))),
                    PopupMenuItem(value: 'delete', child: Text(context.tr('Delete'))),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                Chip(label: Text(request.status.label)),
                if (overdue)
                  Chip(
                    label: Text(context.tr('Overdue')),
                    backgroundColor: Theme.of(
                      context,
                    ).colorScheme.errorContainer,
                    labelStyle: TextStyle(
                      color: Theme.of(context).colorScheme.onErrorContainer,
                    ),
                  ),
                if (request.agreedDate != null)
                  Chip(
                    label: Text(
                      'Agreed ${DateFormatting.named(request.agreedDate!)}',
                    ),
                  ),
              ],
            ),
            if (request.tags.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final String tag in request.tags) Chip(label: Text(tag)),
                ],
              ),
            ],
            if (request.characterIds.isNotEmpty) ...[
              const SizedBox(height: 8),
              _charactersGrid(context),
            ],
            if (request.references.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(context.tr('References'), style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 4),
              _referencesGrid(context),
            ],
            if (request.status == ArtistRequestStatus.delivered &&
                (request.deliveredLink != null ||
                    request.deliveredFile != null)) ...[
              const SizedBox(height: 8),
              Text(context.tr('Delivered'), style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 4),
              _deliveredGrid(context),
            ],
          ],
        ),
      ),
    );
  }

  Widget _charactersGrid(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 4,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 0.75,
      ),
      itemCount: request.characterIds.length,
      itemBuilder: (context, index) {
        final int id = request.characterIds[index];
        return FutureBuilder<StudioCharacter?>(
          future: characterRepository.get(id),
          builder: (context, snapshot) {
            final StudioCharacter? character = snapshot.data;
            if (character == null) return const SizedBox.shrink();
            return InkWell(
              onTap: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) =>
                        CharacterDetailPage(characterId: character.id!),
                  ),
                );
              },
              child: Column(
                children: [
                  Expanded(
                    child: character.images.isEmpty
                        ? const Icon(Icons.person)
                        : ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: CharacterImageView(
                              repository: characterRepository,
                              image: character.images.first,
                            ),
                          ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    character.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _referencesGrid(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
      ),
      itemCount: request.references.length,
      itemBuilder: (context, index) {
        final String reference = request.references[index];
        final Uri? uri = Uri.tryParse(reference);
        return Card(
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => _openReference(context, reference),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.link),
                const SizedBox(height: 4),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    uri?.host ?? reference,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _deliveredGrid(BuildContext context) {
    final List<({String label, bool isFile, String value})> items = [
      if (request.deliveredLink != null)
        (label: context.tr('Link'), isFile: false, value: request.deliveredLink!),
      if (request.deliveredFile != null)
        (label: context.tr('File'), isFile: true, value: request.deliveredFile!),
    ];
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
      ),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final ({String label, bool isFile, String value}) item = items[index];
        if (!item.isFile) {
          final Uri? uri = Uri.tryParse(item.value);
          return Card(
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => _openReference(context, item.value),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.open_in_new),
                  const SizedBox(height: 4),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      uri?.host ?? item.value,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
          );
        }
        return FutureBuilder<File?>(
          future: artistRequestFile(item.value),
          builder: (context, snapshot) {
            final File? file = snapshot.data;
            final bool isImage = file != null && _isImageFileName(item.value);
            return Card(
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => openDeliveredFile(context, file, item.value),
                child: isImage
                    ? Image.file(file, fit: BoxFit.cover)
                    : Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.attach_file),
                          const SizedBox(height: 4),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Text(
                              item.value,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                        ],
                      ),
              ),
            );
          },
        );
      },
    );
  }

  /// Opens a reference / delivered link: the gallery post detail
  /// when it resolves to a post (the shared resolver), the
  /// browser otherwise.
  Future<void> _openReference(BuildContext context, String url) async {
    final PublicationLinkResolution resolution = await resolvePublicationLink(
      url,
    );
    if (!context.mounted) return;
    if (resolution is PublicationLinkResolved) {
      pushResolvedPostDetail(context, resolution.post);
      return;
    }
    try {
      await launch(url);
    } on Object catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tr('Could not open that link.'))),
      );
    }
  }

  Future<void> _confirmDelete(BuildContext context) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('Delete this request?')),
        content: Text(context.tr('This deletes the outgoing request to the artist. It never touched the main Requests list.'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(context.tr('Delete')),
          ),
        ],
      ),
    );
    if (confirmed ?? false) {
      if (request.deliveredFile != null) {
        await deleteArtistRequestFile(request.deliveredFile!);
      }
      await repository.deleteArtistRequest(request.id!);
    }
  }
}
