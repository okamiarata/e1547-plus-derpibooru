import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

/// The add/edit dialog for a contact: name, image (picked from
/// the device, an image URL, or a post link — see
/// [templateImageUrlForPaste]), the list of ways to reach them
/// (added, edited and removed one by one), their linked
/// characters from the gallery, and the category.
/// Returns true when the contact was saved.
///
/// [imageDio] is only for tests: a fake Dio for the post-link
/// resolution, so no live read happens.
Future<bool?> showContactEditDialog(
  BuildContext context,
  ContactRepository repository, [
  Contact? contact,
  Dio? imageDio,
  bool asSelf = false,
]) {
  return showDialog<bool>(
    context: context,
    builder: (context) => ContactEditDialog(
      repository: repository,
      contact: contact,
      imageDio: imageDio,
      asSelf: asSelf,
    ),
  );
}

/// The add/edit dialog as a widget, so its [TextEditingController]s
/// live in [State] and are disposed in [State.dispose] — when the
/// dialog route is unmounted, after its exit animation. Disposing
/// them when the `showDialog` future completes (at pop) is too
/// early: the fields can still rebuild during the exit animation
/// (losing focus marks them dirty), and a rebuild re-subscribes
/// the field's merged focus/controller listenable to a disposed
/// controller.
class ContactEditDialog extends StatefulWidget {
  const ContactEditDialog({
    super.key,
    required this.repository,
    this.contact,
    this.imageDio,
    this.asSelf = false,
  });

  final ContactRepository repository;

  final Contact? contact;

  final Dio? imageDio;

  /// When true, the new contact is saved as the user's own
  /// contact ("My Contact" — see [Contact.isSelf]).
  final bool asSelf;

  @override
  State<ContactEditDialog> createState() => _ContactEditDialogState();
}

class _ContactEditDialogState extends State<ContactEditDialog> {
  late final TextEditingController _nameController = TextEditingController(
    text: widget.contact?.name,
  );
  late final TextEditingController _customLabelController =
      TextEditingController(text: widget.contact?.customLabel);
  late final TextEditingController _imageUrlController = TextEditingController(
    text: widget.contact?.image != null && !widget.contact!.image!.isLocal
        ? widget.contact!.image!.path
        : null,
  );
  late final TextEditingController _artistPageController =
      TextEditingController();
  late final TextEditingController _providerPageController =
      TextEditingController(text: widget.contact?.providerPage);

  late ContactCategory _category =
      widget.contact?.category ?? ContactCategory.friend;
  late bool _isArtist = widget.contact?.isArtist ?? false;
  late List<String> _artistPages = List.of(
    widget.contact?.artistPages ?? const [],
  );
  late final List<ContactMethodEntry> _methods = List.of(
    widget.contact?.methods ?? const [],
  );
  late List<int> _characterIds = List.of(
    widget.contact?.characterIds ?? const [],
  );
  late CharacterImage? _image = widget.contact?.image;

  /// The name shown under the image tile: the picked file's own
  /// name, the stored file's name without its timestamp prefix,
  /// or the last URL segment for a remote image. The stored
  /// local name alone would show the store's
  /// `<timestamp>_<original>` prefix.
  late String? _imageDisplayName = widget.contact?.image == null
      ? null
      : _displayNameForImage(widget.contact!.image!);
  late final CharacterRepository _characterRepository = CharacterRepository(
    database: widget.repository.database,
  );

  bool _showImageUrlField = false;
  bool _busy = false;
  late bool _nsfw =
      widget.contact?.id != null &&
      ContentMarks.instance.isElementNsfw('contact:${widget.contact!.id}');
  String? _error;

  @override
  void dispose() {
    _nameController.dispose();
    _customLabelController.dispose();
    _imageUrlController.dispose();
    _artistPageController.dispose();
    _providerPageController.dispose();
    super.dispose();
  }

  /// Whether the artist fields are on: the category is artist,
  /// or the "Artist" checkbox is checked (friend/partner only —
  /// see below).
  bool get _artistFieldsEnabled =>
      _category == ContactCategory.artist || _isArtist;

  @override
  Widget build(BuildContext context) {
    final Contact? contact = widget.contact;
    final ContactRepository repository = widget.repository;
    return AlertDialog(
      title: Text(contact == null ? 'Add a contact' : 'Edit contact'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // The image: the avatar preview, then pick from the
            // device, paste an image URL or a post link, use one
            // of the linked characters' images, or remove it.
            Row(
              children: [
                ContactAvatar(
                  contact: Contact(
                    name: _nameController.text.trim().isEmpty
                        ? '?'
                        : _nameController.text.trim(),
                    image: _image,
                  ),
                  repository: repository,
                  radius: 32,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.tonalIcon(
                        onPressed: _busy
                            ? null
                            : () async {
                                setState(() {
                                  _busy = true;
                                  _error = null;
                                });
                                final ({CharacterImage image, String fileName})?
                                picked = await _pickImage(
                                  repository,
                                  (message) => setState(() => _error = message),
                                );
                                if (!mounted) return;
                                setState(() {
                                  _busy = false;
                                  if (picked != null) {
                                    _image = picked.image;
                                    _imageDisplayName = picked.fileName;
                                    _showImageUrlField = false;
                                  }
                                });
                              },
                        icon: const Icon(Icons.attach_file),
                        label: Text(context.tr('Pick from device')),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _busy
                            ? null
                            : () => setState(
                                () => _showImageUrlField = !_showImageUrlField,
                              ),
                        icon: const Icon(Icons.link),
                        label: Text(context.tr('Image or post link')),
                      ),
                      if (_characterIds.isNotEmpty)
                        FilledButton.tonalIcon(
                          onPressed: _busy
                              ? null
                              : () async {
                                  final CharacterImage? chosen =
                                      await _showCharacterImageDialog(
                                        context,
                                        repository,
                                        _characterIds,
                                      );
                                  if (chosen != null) {
                                    setState(() {
                                      _image = chosen;
                                      _imageDisplayName = _displayNameForImage(
                                        chosen,
                                      );
                                      _showImageUrlField = false;
                                    });
                                  }
                                },
                          icon: const Icon(Icons.person),
                          label: Text(context.tr('Character image')),
                        ),
                      if (_image != null)
                        FilledButton.tonalIcon(
                          onPressed: _busy
                              ? null
                              : () => setState(() {
                                  _image = null;
                                  _imageDisplayName = null;
                                  _imageUrlController.clear();
                                }),
                          icon: const Icon(Icons.close),
                          label: Text(context.tr('Remove')),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            // The attached image as a tile — the image itself,
            // with a delete icon and its file name below — not
            // just the circular avatar above, where a picked
            // file that failed to render would be invisible.
            // Rendered directly at a fixed height, not in a
            // shrink-wrapped GridView: the dialog measures its
            // content intrinsically (through IntrinsicWidth),
            // and neither a shrink-wrapping viewport nor a
            // LayoutBuilder can report intrinsic dimensions —
            // both throw here as soon as an image is attached.
            // The fixed height keeps the tile's banner shape
            // (about 2:1 on a phone-width dialog).
            if (_image != null) ...[
              const SizedBox(height: 12),
              SizedBox(
                height: 200,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: ContactImageView(
                              contact: Contact(
                                name: _nameController.text.trim().isEmpty
                                    ? '?'
                                    : _nameController.text.trim(),
                                image: _image,
                              ),
                              repository: repository,
                            ),
                          ),
                          Positioned(
                            top: 2,
                            right: 2,
                            child: Tooltip(
                              message: context.tr('Remove image'),
                              child: InkWell(
                                onTap: _busy
                                    ? null
                                    : () => setState(() {
                                        _image = null;
                                        _imageDisplayName = null;
                                        _imageUrlController.clear();
                                      }),
                                child: const CircleAvatar(
                                  radius: 14,
                                  child: Icon(Icons.close, size: 16),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _imageDisplayName ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
            if (_showImageUrlField) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _imageUrlController,
                      decoration: InputDecoration(
                        labelText: 'Image URL or post link',
                        hintText:
                            context.tr('https://…/avatar.png or a Derpibooru / e621 / FurAffinity / Twitter post link'),
                        border: OutlineInputBorder(),
                      ),
                      keyboardType: TextInputType.url,
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    icon: const Icon(Icons.check),
                    tooltip: context.tr('Use this image'),
                    onPressed: () async {
                      String url = _imageUrlController.text.trim();
                      if (url.isEmpty || _busy) return;
                      if (!url.startsWith('http://') &&
                          !url.startsWith('https://')) {
                        url = 'https://$url';
                      }
                      if (Uri.tryParse(url) == null) {
                        setState(
                          () => _error = 'That link does not look valid.',
                        );
                        return;
                      }
                      // One shared helper for both: a direct image
                      // URL is stored as-is, a post link resolves
                      // to the post's image first — an HTML post
                      // page can never render as an image (same
                      // as the template editor).
                      setState(() {
                        _busy = true;
                        _error = null;
                      });
                      try {
                        final String stored = await templateImageUrlForPaste(
                          url,
                          dio: widget.imageDio,
                          furAffinityCookie: await _faCookie(context),
                        );
                        if (!mounted) return;
                        setState(() {
                          _busy = false;
                          _image = CharacterImage.url(stored);
                          _imageDisplayName = _displayNameForImage(
                            CharacterImage.url(stored),
                          );
                          _showImageUrlField = false;
                          _error = null;
                        });
                      } on TemplateImageUrlException catch (e) {
                        if (!mounted) return;
                        setState(() {
                          _busy = false;
                          _error = e.message;
                        });
                      } on Object catch (e) {
                        if (!mounted) return;
                        setState(() {
                          _busy = false;
                          _error = 'Could not use that link ($e).';
                        });
                      }
                    },
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: 'Name',
                hintText: 'Juno',
                border: OutlineInputBorder(),
              ),
              autofocus: contact == null,
              textCapitalization: TextCapitalization.words,
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<ContactCategory>(
              initialValue: _category,
              decoration: const InputDecoration(
                labelText: 'Category',
                border: OutlineInputBorder(),
              ),
              items: ContactCategory.values
                  .map(
                    (value) => DropdownMenuItem(
                      value: value,
                      child: Text(value.label),
                    ),
                  )
                  .toList(),
              onChanged: (value) {
                if (value != null) {
                  setState(() => _category = value);
                }
              },
            ),
            if (_category == ContactCategory.custom) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _customLabelController,
                decoration: InputDecoration(
                  labelText: 'Custom category',
                  hintText: context.tr('e.g. Roommate, Mod, Beta reader'),
                  border: OutlineInputBorder(),
                ),
                textCapitalization: TextCapitalization.words,
              ),
            ],
            // The "Artist" checkbox: ONLY for friend/partner
            // contacts. When checked, the contact counts in BOTH
            // its own category AND artist (see
            // [isArtistContact]), and all the artist fields below
            // are enabled. When the category itself is artist,
            // the fields are on by default and no checkbox is
            // offered.
            if (_category == ContactCategory.friend ||
                _category == ContactCategory.partner) ...[
              CheckboxListTile(
                title: Text(context.tr('Artist')),
                subtitle: Text(context.tr('They make art — show their art pages and let me send them requests.'),
                ),
                value: _isArtist,
                onChanged: (value) =>
                    setState(() => _isArtist = value ?? false),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
              ),
            ],
            if (_artistFieldsEnabled) ...[
              const SizedBox(height: 16),
              Text(context.tr('Art pages'), style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(context.tr('Where the artist can be found — required for artist contacts. Pages on Derpibooru, e621, blep or FurAffinity can also be opened in the gallery.'),
              ),
              const SizedBox(height: 8),
              for (final String page in _artistPages)
                Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    dense: true,
                    leading: const Icon(Icons.brush),
                    title: Text(page, maxLines: 1),
                    trailing: IconButton(
                      icon: const Icon(Icons.close),
                      tooltip: context.tr('Remove art page'),
                      onPressed: () =>
                          setState(() => _artistPages.remove(page)),
                    ),
                  ),
                ),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _artistPageController,
                      decoration: const InputDecoration(
                        labelText: 'Art page link',
                        hintText: 'https://…',
                        border: OutlineInputBorder(),
                      ),
                      keyboardType: TextInputType.url,
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonal(
                    onPressed: () {
                      final String page = _artistPageController.text.trim();
                      if (page.isEmpty) return;
                      final Uri? uri = Uri.tryParse(page);
                      if (uri == null ||
                          (uri.scheme != 'http' && uri.scheme != 'https') ||
                          uri.host.isEmpty) {
                        setState(
                          () => _error =
                              'That art page does not look like a link.',
                        );
                        return;
                      }
                      setState(() {
                        _artistPages = [..._artistPages, page];
                        _artistPageController.clear();
                        _error = null;
                      });
                    },
                    child: Text(context.tr('Add')),
                  ),
                ],
              ),
            ],
            if (_category == ContactCategory.provider) ...[
              const SizedBox(height: 16),
              Text(context.tr('Provider page'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _providerPageController,
                decoration: InputDecoration(
                  labelText: 'Provider page (optional)',
                  hintText: context.tr('https://… the store’s website'),
                  border: OutlineInputBorder(),
                ),
                keyboardType: TextInputType.url,
              ),
            ],
            const SizedBox(height: 16),
            Text(context.tr('Characters'), style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(context.tr('Their fursonas and OCs from the Characters gallery — pick one of these when this contact requests a work.'),
            ),
            const SizedBox(height: 8),
            for (final int id in _characterIds)
              FutureBuilder<StudioCharacter?>(
                future: _characterRepository.get(id),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return Card(
                      margin: EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        dense: true,
                        leading: SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        title: Text(context.tr('Loading…')),
                      ),
                    );
                  }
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
                          ? Text(context.tr('It was deleted from the gallery.'))
                          : Text(characterPickerSubtitle(character)),
                      trailing: IconButton(
                        icon: const Icon(Icons.close),
                        tooltip: context.tr('Unlink character'),
                        onPressed: () =>
                            setState(() => _characterIds.remove(id)),
                      ),
                    ),
                  );
                },
              ),
            OutlinedButton.icon(
              onPressed: _busy
                  ? null
                  : () async {
                      final List<int>? picked =
                          await _showCharacterPickerDialog(
                            context,
                            _characterRepository,
                            _characterIds,
                          );
                      if (picked != null) {
                        setState(() => _characterIds = picked);
                      }
                    },
              icon: const Icon(Icons.add),
              label: Text(context.tr('Link a character')),
            ),
            const SizedBox(height: 16),
            Text(context.tr('Ways to reach them'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            if (_methods.isEmpty)
              Text(context.tr('No methods yet — add at least one.')),
            for (int i = 0; i < _methods.length; i++)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  dense: true,
                  leading: contactMethodIcon(_methods[i]),
                  title: Text(_methods[i].displayWithNetwork),
                  subtitle: Text(_methods[i].type.label),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.edit),
                        tooltip: context.tr('Edit method'),
                        onPressed: () async {
                          final ContactMethodEntry? edited =
                              await _showMethodDialog(context, _methods[i]);
                          if (edited != null) {
                            setState(() => _methods[i] = edited);
                          }
                        },
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        tooltip: context.tr('Remove method'),
                        onPressed: () => setState(() => _methods.removeAt(i)),
                      ),
                    ],
                  ),
                ),
              ),
            OutlinedButton.icon(
              onPressed: () async {
                final ContactMethodEntry? added = await _showMethodDialog(
                  context,
                  null,
                );
                if (added != null) {
                  setState(() => _methods.add(added));
                }
              },
              icon: const Icon(Icons.add),
              label: Text(context.tr('Add method')),
            ),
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
        FilledButton(
          onPressed: () async {
            final String name = _nameController.text.trim();
            final String? customLabel = _category == ContactCategory.custom
                ? _customLabelController.text.trim()
                : null;
            if (name.isEmpty) {
              setState(() => _error = 'A name is needed.');
              return;
            }
            if (_methods.isEmpty) {
              setState(() => _error = 'Add at least one way to reach them.');
              return;
            }
            if (_category == ContactCategory.custom &&
                (customLabel == null || customLabel.isEmpty)) {
              setState(() => _error = 'Name the custom category.');
              return;
            }
            // Artist contacts need at least one art page where
            // they can be found — the editor refuses to save
            // without one.
            final List<String> artistPages = _artistPages
                .map((page) => page.trim())
                .where((page) => page.isNotEmpty)
                .toList();
            if (_artistFieldsEnabled && artistPages.isEmpty) {
              setState(
                () => _error =
                    'Add at least one art page where the artist can be found.',
              );
              return;
            }
            final String providerPage = _providerPageController.text.trim();
            if (_category == ContactCategory.provider &&
                providerPage.isNotEmpty) {
              final Uri? uri = Uri.tryParse(providerPage);
              if (uri == null ||
                  (uri.scheme != 'http' && uri.scheme != 'https') ||
                  uri.host.isEmpty) {
                setState(
                  () =>
                      _error = 'That provider page does not look like a link.',
                );
                return;
              }
            }
            // Built fresh, not copyWith: switching the method
            // list, the linked characters or the image must
            // replace the old values, and copyWith cannot
            // express an explicit null.
            final Contact saved = Contact(
              id: contact?.id,
              name: name,
              methods: _methods,
              image: _image,
              characterIds: _characterIds,
              category: _category,
              customLabel: customLabel,
              isArtist: _isArtist,
              artistPages: artistPages,
              providerPage: _category == ContactCategory.provider
                  ? (providerPage.isEmpty ? null : providerPage)
                  : contact?.providerPage,
              isSelf: contact?.isSelf ?? widget.asSelf,
              artistTag: contact?.artistTag,
              artistTagSource: contact?.artistTagSource,
              artistTagLink: contact?.artistTagLink,
              characterTags: contact?.characterTags ?? const [],
              createdAt: contact?.createdAt,
            );
            if (contact == null) {
              final int newId = await repository.insert(saved);
              await ContentMarks.instance.setElementNsfw(
                'contact:$newId',
                _nsfw,
              );
              if (!widget.asSelf && context.mounted) {
                await chooseImportFolder(
                  context,
                  section: 'contacts',
                  label: context.tr('Contact List'),
                  itemId: '$newId',
                );
              }
            } else {
              await repository.update(saved);
              if (saved.id != null)
                await ContentMarks.instance.setElementNsfw(
                  'contact:${saved.id}',
                  _nsfw,
                );
            }
            if (context.mounted) {
              Navigator.of(context).pop(true);
            }
          },
          child: Text(context.tr('Save')),
        ),
      ],
    );
  }
}

/// Picks an image from the device and stores it as a local
/// contact image. On Android the picker can return a content
/// URI it cannot resolve to a path (`PlatformFile.path ==
/// null`, e.g. picking from Google Photos): `withData` keeps
/// the bytes so the file still saves instead of being silently
/// dropped (same lesson as the template Pick-a-file fix).
/// Returns null when the user cancels or the file cannot be
/// read; in the second case the reason is reported through
/// [onError] so the dialog can show it. The returned file name
/// is the picked file's own name, for the tile below the image
/// — the stored name carries the store's timestamp prefix.
Future<({CharacterImage image, String fileName})?> _pickImage(
  ContactRepository repository,
  void Function(String message) onError,
) async {
  final FilePickerResult? result;
  try {
    result = await FilePicker.platform.pickFiles(
      dialogTitle: 'Pick a picture for this contact',
      type: FileType.custom,
      allowedExtensions: studioImagePickerExtensions,
      withData: true,
    );
  } on Object catch (e) {
    onError('Could not pick a file: $e');
    return null;
  }
  final List<PlatformFile> picked = result?.files ?? [];
  if (picked.isEmpty) return null;
  try {
    final PlatformFile file = picked.first;
    final String stored;
    // The bytes are the reliable copy: a path from the picker
    // can point at a file that is already gone (Android content
    // URIs resolve through a cache the system may clean).
    if (file.bytes != null) {
      stored = await repository.storeLocalImageBytes(file.bytes!, file.name);
    } else if (file.path != null) {
      stored = await repository.storeLocalImageFile(
        File(file.path!),
        file.name,
      );
    } else {
      throw Exception('the picked file has no readable data');
    }
    return (image: CharacterImage.local(stored), fileName: file.name);
  } on Exception catch (e) {
    onError('Could not save that image ($e). Try another file.');
    return null;
  }
}

/// The name shown under a contact image tile: a stored local
/// file's name without the timestamp prefix the store adds
/// (`<timestamp>_<original>`), or the last URL segment for a
/// remote image.
String _displayNameForImage(CharacterImage image) {
  if (image.isLocal) {
    return image.path.replaceFirst(RegExp(r'^\d+_'), '');
  }
  return Uri.tryParse(image.path)?.pathSegments.lastOrNull ?? image.path;
}

/// The stored FurAffinity session cookies, for the post-link
/// resolutions that need them (see [furAffinitySessionCookie]).
Future<String?> _faCookie(BuildContext context) async {
  try {
    return await furAffinitySessionCookie(context);
  } on Object {
    return null;
  }
}

/// Picks which gallery characters link to this contact: a list
/// of every character with a checkbox per character, checked =
/// linked. Returns the new list of ids, or null when cancelled.
Future<List<int>?> _showCharacterPickerDialog(
  BuildContext context,
  CharacterRepository repository,
  List<int> linked,
) {
  final Set<int> selected = linked.toSet();
  return showDialog<List<int>>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setDialogState) => AlertDialog(
        title: Text(context.tr('Link characters')),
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

/// Picks one of the linked characters' images as the contact's
/// avatar. Returns the chosen image, or null when cancelled (or
/// when none of the linked characters has an image).
Future<CharacterImage?> _showCharacterImageDialog(
  BuildContext context,
  ContactRepository repository,
  List<int> characterIds,
) {
  final CharacterRepository characterRepository = CharacterRepository(
    database: repository.database,
  );
  return showDialog<CharacterImage>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(context.tr('Use a character image')),
      content: FutureBuilder<List<StudioCharacter>>(
        future: repository.linkedCharacters(
          Contact(name: '', characterIds: characterIds),
        ),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const SizedBox(
              width: 280,
              height: 120,
              child: Center(child: CircularProgressIndicator()),
            );
          }
          final List<StudioCharacter> withImages = (snapshot.data ?? const [])
              .where((character) => character.images.isNotEmpty)
              .toList();
          if (withImages.isEmpty) {
            return SizedBox(
              width: 280,
              child: Text(context.tr('None of the linked characters has an image yet.')),
            );
          }
          return SizedBox(
            width: 320,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final StudioCharacter character in withImages)
                    ListTile(
                      leading: CharacterAvatar(
                        character: character,
                        repository: characterRepository,
                      ),
                      title: Text(character.name),
                      subtitle: Text(characterPickerSubtitle(character)),
                      onTap: () =>
                          Navigator.of(context).pop(character.images.first),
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
      ],
    ),
  );
}

/// The add/edit form for a single way to reach a contact:
/// its type, the network (social only), and the value — a
/// profile URL, an @handle, a username or a gamertag. Returns
/// the method, or null when cancelled.
Future<ContactMethodEntry?> _showMethodDialog(
  BuildContext context,
  ContactMethodEntry? method,
) {
  return showDialog<ContactMethodEntry>(
    context: context,
    builder: (context) => _MethodDialog(method: method),
  );
}

/// The method form as a widget, so its [TextEditingController]s
/// live in [State] and are disposed in [State.dispose] — see
/// [ContactEditDialog] for why disposing them when the
/// `showDialog` future completes is too early.
class _MethodDialog extends StatefulWidget {
  const _MethodDialog({this.method});

  final ContactMethodEntry? method;

  @override
  State<_MethodDialog> createState() => _MethodDialogState();
}

class _MethodDialogState extends State<_MethodDialog> {
  late final TextEditingController _valueController = TextEditingController(
    text: widget.method?.value,
  );
  late final TextEditingController _networkController = TextEditingController();

  late ContactMethod _type = widget.method?.type ?? ContactMethod.social;

  // The network picker: a suggestion, or 'Other…' with a
  // free-text field. A saved network that is not a suggestion
  // opens as 'Other…' with its text filled in.
  late String? _networkChoice = widget.method?.network;

  String? _error;

  @override
  void initState() {
    super.initState();
    if (_networkChoice != null &&
        !suggestedSocialNetworks.contains(_networkChoice)) {
      _networkController.text = _networkChoice!;
      _networkChoice = _otherNetwork;
    }
  }

  @override
  void dispose() {
    _valueController.dispose();
    _networkController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.method == null ? 'Add method' : 'Edit method'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<ContactMethod>(
            initialValue: _type,
            decoration: const InputDecoration(
              labelText: 'Contact method',
              border: OutlineInputBorder(),
            ),
            items: ContactMethod.values
                .map(
                  (value) =>
                      DropdownMenuItem(value: value, child: Text(value.label)),
                )
                .toList(),
            onChanged: (value) {
              if (value != null) {
                setState(() => _type = value);
              }
            },
          ),
          if (_type == ContactMethod.social) ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _networkChoice,
              decoration: const InputDecoration(
                labelText: 'Network',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final String network in suggestedSocialNetworks)
                  DropdownMenuItem(
                    value: network,
                    child: Row(
                      children: [
                        networkIcon(network, size: 18),
                        const SizedBox(width: 8),
                        Text(network),
                      ],
                    ),
                  ),
                DropdownMenuItem(
                  value: _otherNetwork,
                  child: Text(context.tr('Other…')),
                ),
              ],
              onChanged: (value) {
                setState(() => _networkChoice = value);
              },
            ),
            if (_networkChoice == _otherNetwork) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _networkController,
                decoration: InputDecoration(
                  labelText: 'Network name',
                  hintText: context.tr('My network'),
                  border: OutlineInputBorder(),
                ),
                textCapitalization: TextCapitalization.words,
              ),
            ],
          ],
          const SizedBox(height: 12),
          TextField(
            controller: _valueController,
            decoration: InputDecoration(
              labelText: _valueLabel(_type),
              hintText: _valueHint(_type),
              border: const OutlineInputBorder(),
            ),
            keyboardType: _valueKeyboardType(_type),
            autofocus: widget.method == null,
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.tr('Cancel')),
        ),
        FilledButton(
          onPressed: () {
            final String value = _valueController.text.trim();
            final String? network = _type == ContactMethod.social
                ? (_networkChoice == _otherNetwork
                      ? _networkController.text.trim()
                      : _networkChoice)
                : null;
            if (value.isEmpty) {
              setState(
                () => _error =
                    'A username, link, address or number '
                    'is needed.',
              );
              return;
            }
            if (_type == ContactMethod.email && !value.contains('@')) {
              setState(
                () => _error = 'That email address does not look valid.',
              );
              return;
            }
            Navigator.of(context).pop(
              ContactMethodEntry(type: _type, network: network, value: value),
            );
          },
          child: Text(context.tr('Save')),
        ),
      ],
    );
  }
}

const String _otherNetwork = 'other';

String _valueLabel(ContactMethod method) => switch (method) {
  ContactMethod.social => 'Username or link',
  ContactMethod.email => 'Email address',
  ContactMethod.phone => 'Phone number',
};

String _valueHint(ContactMethod method) => switch (method) {
  ContactMethod.social => '@handle or https://…',
  ContactMethod.email => 'someone@example.com',
  ContactMethod.phone => '+52 55 1234 5678',
};

TextInputType _valueKeyboardType(ContactMethod method) => switch (method) {
  ContactMethod.social => TextInputType.text,
  ContactMethod.email => TextInputType.emailAddress,
  ContactMethod.phone => TextInputType.phone,
};
