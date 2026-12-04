import 'dart:io';

import 'package:e1547/app/app.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/tag/tag.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

/// Adds a new character or edits an existing one.
///
/// All profile fields from the approved design: name, type (OC /
/// fursona / ponysona), species, pronouns, description, stories,
/// lore, wishes, values, skills, gender identity and sexuality.
/// Images come from the device (copied into the app on save) or
/// from a URL; the first image is the main image. Tags are typed
/// with autocomplete, or synced from a publication link.
class CharacterEditorPage extends StatefulWidget {
  const CharacterEditorPage({super.key, this.character});

  final StudioCharacter? character;

  @override
  State<CharacterEditorPage> createState() => _CharacterEditorPageState();
}

class _CharacterEditorPageState extends State<CharacterEditorPage> {
  late final CharacterRepository _repository = CharacterRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late final TextEditingController _nameController = TextEditingController(
    text: widget.character?.name ?? '',
  );
  late final TextEditingController _speciesController = TextEditingController(
    text: widget.character?.species ?? '',
  );
  late final TextEditingController _pronounsController = TextEditingController(
    text: widget.character?.pronouns ?? '',
  );
  late final TextEditingController _descriptionController =
      TextEditingController(text: widget.character?.description ?? '');
  late final TextEditingController _storiesController = TextEditingController(
    text: widget.character?.stories ?? '',
  );
  late final TextEditingController _loreController = TextEditingController(
    text: widget.character?.lore ?? '',
  );
  late final TextEditingController _wishesController = TextEditingController(
    text: widget.character?.wishes ?? '',
  );
  late final TextEditingController _valuesController = TextEditingController(
    text: widget.character?.values ?? '',
  );
  late final TextEditingController _skillsController = TextEditingController(
    text: widget.character?.skills ?? '',
  );
  late final TextEditingController _genderIdentityController =
      TextEditingController(text: widget.character?.genderIdentity ?? '');
  late final TextEditingController _sexualityController = TextEditingController(
    text: widget.character?.sexuality ?? '',
  );
  late final TextEditingController _tagsController = TextEditingController(
    text: (widget.character?.tags ?? []).join(' '),
  );
  late final TextEditingController _linkController = TextEditingController(
    text: widget.character?.tagLink ?? '',
  );
  final TextEditingController _imageUrlController = TextEditingController();

  /// The roleplay system, free text (see [kRoleplaySystems] for
  /// the suggestions). Only shown — and only saved — for
  /// [CharacterType.roleplay] characters; switching the type away
  /// clears it on save.
  late final TextEditingController _roleplaySystemController =
      TextEditingController(text: widget.character?.roleplaySystem ?? '');

  late CharacterType _type = widget.character?.type ?? CharacterType.oc;
  late final List<CharacterImage> _images = List.of(
    widget.character?.images ?? [],
  );

  /// Files picked from the device in this session, not stored yet —
  /// they are copied into the app only when the character is saved,
  /// so cancelling the editor leaves no orphan files behind.
  final List<PlatformFile> _pendingImages = [];

  /// Stored local images removed in this session — their files are
  /// deleted only when the character is saved, so cancelling keeps
  /// them.
  final List<String> _removedLocalImages = [];

  late String _tagSource = widget.character?.tagSource ?? 'manual';

  /// Where this character's profile came from, when it was
  /// applied from a roleplay site (`'f-list.net'` /
  /// `'wolfery.com'`); null for a hand-created character. Kept
  /// from the edited character so re-saving never loses it, and
  /// set by [_syncProfile] when a profile is applied.
  late String? _profileSource = widget.character?.profileSource;

  bool _saving = false;

  bool _syncing = false;

  bool _syncingProfile = false;

  String? _syncMessage;

  String? _profileSyncMessage;

  /// When the tags were last synced in this session, if they were.
  DateTime? _syncedAt;

  String? _formError;

  @override
  void dispose() {
    _nameController.dispose();
    _speciesController.dispose();
    _pronounsController.dispose();
    _descriptionController.dispose();
    _storiesController.dispose();
    _loreController.dispose();
    _wishesController.dispose();
    _valuesController.dispose();
    _skillsController.dispose();
    _genderIdentityController.dispose();
    _sexualityController.dispose();
    _tagsController.dispose();
    _linkController.dispose();
    _imageUrlController.dispose();
    _roleplaySystemController.dispose();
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

  Future<void> _pickImages() async {
    final FilePickerResult? result = await FilePicker.platform.pickFiles(
      dialogTitle: 'Pick images for this character',
      type: FileType.image,
      allowMultiple: true,
      // On Android the picker can return a content URI it cannot
      // resolve to a path (PlatformFile.path == null, e.g. picking
      // from Google Photos): withData keeps the bytes so the file
      // still saves instead of being silently dropped.
      withData: true,
    );
    final List<PlatformFile> picked = result?.files ?? [];
    if (picked.isEmpty || !mounted) return;
    setState(() => _pendingImages.addAll(picked));
  }

  void _addImageUrl() {
    final String url = _imageUrlController.text.trim();
    if (url.isEmpty) return;
    final Uri? uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      setState(() => _formError = 'That is not a valid image URL.');
      return;
    }
    setState(() {
      _images.add(CharacterImage.url(url));
      _imageUrlController.clear();
      _formError = null;
    });
  }

  void _removeImage(int index, {bool pending = false}) {
    setState(() {
      if (pending) {
        _pendingImages.removeAt(index);
      } else {
        final CharacterImage removed = _images.removeAt(index);
        if (removed.isLocal) {
          _removedLocalImages.add(removed.path);
        }
      }
    });
  }

  void _makeMain(int index, {bool pending = false}) {
    if (index == 0 && !pending) return;
    setState(() {
      if (pending) {
        final PlatformFile file = _pendingImages.removeAt(index);
        _pendingImages.insert(0, file);
      } else {
        final CharacterImage image = _images.removeAt(index);
        _images.insert(0, image);
      }
    });
  }

  Future<void> _syncTags() async {
    final String link = _linkController.text.trim();
    if (link.isEmpty) {
      setState(() => _syncMessage = 'Paste a publication link first.');
      return;
    }
    setState(() {
      _syncing = true;
      _syncMessage = null;
    });
    try {
      final CharacterTagSyncResult result = await syncCharacterTagsFromLink(
        link,
        furAffinityCookie: await furAffinitySessionCookie(context),
      );
      if (!mounted) return;
      setState(() {
        _tagsController.text = result.tags.join(' ');
        _tagSource = result.source;
        _syncedAt = DateTime.now();
        _syncMessage =
            'Synced ${result.tags.length} tags from ${result.source}.';
      });
    } on CharacterTagSyncException catch (e) {
      if (!mounted) return;
      setState(() => _syncMessage = e.message);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _syncMessage = e.toString());
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _syncProfile() async {
    setState(() {
      _syncingProfile = true;
      _profileSyncMessage = null;
    });
    try {
      final CharacterProfileSyncResult? result =
          await showCharacterProfileSyncDialog(context);
      if (!mounted || result == null) return;
      setState(() {
        // The dialog already showed a preview and the user
        // confirmed it: fill the fields, to be reviewed once
        // more and saved with the character.
        if (result.name.isNotEmpty) _nameController.text = result.name;
        if (result.species.isNotEmpty) {
          _speciesController.text = result.species;
        }
        if (result.genderIdentity.isNotEmpty) {
          _genderIdentityController.text = result.genderIdentity;
        }
        if (result.sexuality.isNotEmpty) {
          _sexualityController.text = result.sexuality;
        }
        if (result.pronouns.isNotEmpty) {
          _pronounsController.text = result.pronouns;
        }
        if (result.description.isNotEmpty) {
          _descriptionController.text = result.description;
        }
        if (result.lore.isNotEmpty) _loreController.text = result.lore;
        for (final CharacterImage image in result.images) {
          if (!_images.contains(image)) _images.add(image);
        }
        // Record where the profile came from, so the gallery's
        // source filter can show this character under F-List or
        // Wolfery (see `CharacterSource.of`). The tags are
        // untouched: this is the profile origin, not the tag
        // origin.
        _profileSource = result.source;
        _profileSyncMessage =
            'Profile synced from ${result.source} — review the fields '
            'before saving.';
      });
    } finally {
      if (mounted) setState(() => _syncingProfile = false);
    }
  }

  Future<void> _save() async {
    final String name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _formError = 'Give the character a name.');
      return;
    }
    setState(() {
      _saving = true;
      _formError = null;
    });
    try {
      final List<CharacterImage> images = List.of(_images);
      for (final PlatformFile file in _pendingImages) {
        final String stored;
        if (file.path != null) {
          stored = await _repository.storeLocalImage(
            File(file.path!),
            file.name,
          );
        } else if (file.bytes != null) {
          stored = await _repository.storeLocalImageBytes(
            file.bytes!,
            file.name,
          );
        } else {
          throw Exception('the picked file has no readable data');
        }
        images.add(CharacterImage.local(stored));
      }
      for (final String fileName in _removedLocalImages) {
        await _repository.deleteLocalImage(fileName);
      }
      final String link = _linkController.text.trim();
      // Built directly (not copyWith) so clearing the link really
      // clears it — copyWith cannot set a nullable field to null.
      final StudioCharacter character = StudioCharacter(
        id: widget.character?.id,
        name: name,
        type: _type,
        species: _speciesController.text.trim(),
        description: _descriptionController.text.trim(),
        stories: _storiesController.text.trim(),
        lore: _loreController.text.trim(),
        wishes: _wishesController.text.trim(),
        values: _valuesController.text.trim(),
        skills: _skillsController.text.trim(),
        genderIdentity: _genderIdentityController.text.trim(),
        sexuality: _sexualityController.text.trim(),
        pronouns: _pronounsController.text.trim(),
        images: images,
        tags: _parseTags(_tagsController.text),
        tagSource: _tagSource,
        tagLink: link.isEmpty ? null : link,
        tagUpdated: link.isEmpty
            ? null
            : (_syncedAt ?? widget.character?.tagUpdated),
        profileSource: _profileSource,
        roleplaySystem: _type == CharacterType.roleplay
            ? _roleplaySystemController.text.trim()
            : '',
        createdAt: widget.character?.createdAt,
        updatedAt: widget.character?.updatedAt,
      );
      if (character.id == null) {
        await _repository.insert(character);
      } else {
        await _repository.update(character);
      }
      if (mounted) Navigator.of(context).pop(true);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _formError = 'Could not save the character: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isNew = widget.character == null;
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: Text(isNew ? 'New character' : 'Edit character'),
          actions: [
            IconButton(
              icon: const Icon(Icons.check),
              tooltip: 'Save character',
              onPressed: _saving ? null : _save,
            ),
          ],
        ),
      ),
      body: LimitedWidthLayout.builder(
        builder: (context) => ListView(
          padding: LimitedWidthLayout.of(
            context,
          ).padding.add(defaultActionListPadding),
          children: [
            TextField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: 'Name *',
                border: OutlineInputBorder(),
              ),
              enabled: !_saving,
            ),
            const SizedBox(height: 16),
            const Text('Type', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            SegmentedButton<CharacterType>(
              segments: [
                for (final CharacterType type in CharacterType.values)
                  ButtonSegment(value: type, label: Text(type.label)),
              ],
              selected: {_type},
              onSelectionChanged: _saving
                  ? null
                  : (Set<CharacterType> value) =>
                        setState(() => _type = value.single),
            ),
            if (_type == CharacterType.roleplay) ...[
              const SizedBox(height: 16),
              TextField(
                controller: _roleplaySystemController,
                decoration: const InputDecoration(
                  labelText: 'Roleplay system',
                  hintText: 'D&D 5e, Pathfinder 2e…',
                  border: OutlineInputBorder(),
                ),
                enabled: !_saving,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final String system in kRoleplaySystems)
                    ActionChip(
                      label: Text(system),
                      onPressed: _saving
                          ? null
                          : () => setState(
                              () => _roleplaySystemController.text = system,
                            ),
                    ),
                ],
              ),
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'Leave it empty for no system; Freeform is for '
                  'system-less or custom play.',
                ),
              ),
            ],
            const SizedBox(height: 16),
            TextField(
              controller: _speciesController,
              decoration: const InputDecoration(
                labelText: 'Species',
                hintText: 'Wolf, coyote, dragon…',
                border: OutlineInputBorder(),
              ),
              enabled: !_saving,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _pronounsController,
              decoration: const InputDecoration(
                labelText: 'Pronouns',
                hintText: 'they/them, she/her…',
                border: OutlineInputBorder(),
              ),
              enabled: !_saving,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _descriptionController,
              decoration: const InputDecoration(
                labelText: 'Description',
                border: OutlineInputBorder(),
              ),
              maxLines: 3,
              enabled: !_saving,
            ),
            const SizedBox(height: 16),
            _multilineField(controller: _storiesController, label: 'Stories'),
            const SizedBox(height: 16),
            _multilineField(controller: _loreController, label: 'Lore'),
            const SizedBox(height: 16),
            _multilineField(controller: _wishesController, label: 'Wishes'),
            const SizedBox(height: 16),
            _multilineField(controller: _valuesController, label: 'Values'),
            const SizedBox(height: 16),
            _multilineField(controller: _skillsController, label: 'Skills'),
            const SizedBox(height: 16),
            _multilineField(
              controller: _genderIdentityController,
              label: 'Gender identity',
            ),
            const SizedBox(height: 16),
            _multilineField(
              controller: _sexualityController,
              label: 'Sexuality',
            ),
            const SizedBox(height: 16),
            const Divider(),
            const Text('Images', style: TextStyle(fontWeight: FontWeight.bold)),
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text(
                'The first image is the main image. Tap the star on '
                'an image to make it the main one.',
              ),
            ),
            const SizedBox(height: 8),
            if (_images.isEmpty && _pendingImages.isEmpty)
              const Card(
                child: ListTile(
                  leading: Icon(Icons.image_outlined),
                  title: Text('No images yet'),
                ),
              )
            else
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                ),
                itemCount: _images.length + _pendingImages.length,
                itemBuilder: (context, index) {
                  final bool pending = index >= _images.length;
                  final int localIndex = pending
                      ? index - _images.length
                      : index;
                  return _imageTile(localIndex, pending: pending);
                },
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                FilledButton.tonalIcon(
                  onPressed: _saving ? null : _pickImages,
                  icon: const Icon(Icons.attach_file),
                  label: const Text('Add from device'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _imageUrlController,
                    decoration: const InputDecoration(
                      labelText: 'Add image from URL',
                      hintText: 'https://…',
                      border: OutlineInputBorder(),
                    ),
                    enabled: !_saving,
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  icon: const Icon(Icons.add),
                  tooltip: 'Add image URL',
                  onPressed: _saving ? null : _addImageUrl,
                ),
              ],
            ),
            const SizedBox(height: 16),
            const Divider(),
            const Text('Tags', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: _tagSource,
              decoration: const InputDecoration(
                labelText: 'Tag source',
                border: OutlineInputBorder(),
              ),
              items: [
                const DropdownMenuItem(value: 'manual', child: Text('Manual')),
                // Values are bare hosts (derpibooru.org, …): the tag
                // sync reports its source the same way.
                for (final SourcePreset preset in sourcePresets)
                  DropdownMenuItem(
                    value: Uri.parse(preset.host).host,
                    child: Text(preset.name),
                  ),
              ],
              onChanged: _saving
                  ? null
                  : (String? value) =>
                        setState(() => _tagSource = value ?? 'manual'),
            ),
            const SizedBox(height: 16),
            TagInput(controller: _tagsController, labelText: 'Tags'),
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text(
                'Separate tags with spaces; use _ inside a tag name '
                '(pinkie_pie). Tag suggestions follow your current '
                'source.',
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _linkController,
              decoration: const InputDecoration(
                labelText: 'Publication link (optional)',
                hintText:
                    'https://derpibooru.org/images/… or furaffinity.net/view/…',
                border: OutlineInputBorder(),
              ),
              enabled: !_saving,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                FilledButton.tonalIcon(
                  onPressed: _syncing || _saving ? null : _syncTags,
                  icon: const Icon(Icons.sync),
                  label: Text(_syncing ? 'Syncing…' : 'Sync tags from link'),
                ),
              ],
            ),
            if (_syncMessage != null) ...[
              const SizedBox(height: 8),
              Text(_syncMessage!),
            ],
            const SizedBox(height: 16),
            const Divider(),
            const Text(
              'Profile sync',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text(
                'Import safe profile fields (name, species, gender, '
                'description, avatar) from an F-List profile link or '
                'from your own Wolfery characters. You get a preview '
                'first — nothing is applied until you confirm it.',
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                FilledButton.tonalIcon(
                  onPressed: _syncingProfile || _saving ? null : _syncProfile,
                  icon: const Icon(Icons.sync),
                  label: Text(
                    _syncingProfile ? 'Syncing…' : 'Sync from f-list / Wolfery',
                  ),
                ),
              ],
            ),
            if (_profileSyncMessage != null) ...[
              const SizedBox(height: 8),
              Text(_profileSyncMessage!),
            ],
            if (_formError != null) ...[
              const SizedBox(height: 16),
              Card(
                color: Theme.of(context).colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text('• $_formError'),
                ),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: const Icon(Icons.check),
              label: Text(_saving ? 'Saving…' : 'Save character'),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  Widget _multilineField({
    required TextEditingController controller,
    required String label,
  }) => TextField(
    controller: controller,
    decoration: InputDecoration(
      labelText: label,
      border: const OutlineInputBorder(),
    ),
    maxLines: 4,
    enabled: !_saving,
  );

  Widget _imageTile(int index, {required bool pending}) {
    final Widget preview;
    if (pending) {
      final PlatformFile file = _pendingImages[index];
      preview = file.path != null
          ? Image.file(File(file.path!), fit: BoxFit.cover)
          : file.bytes != null
          ? Image.memory(file.bytes!, fit: BoxFit.cover)
          : ColoredBox(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: const Icon(Icons.image_outlined),
            );
    } else {
      preview = CharacterImageView(
        repository: _repository,
        image: _images[index],
      );
    }
    final bool isMain = !pending && index == 0;
    // A pending image can only become the main image when there are
    // no stored images yet (pending images are appended after the
    // stored ones on save) — otherwise the star would do nothing
    // visible, so it is hidden.
    final bool canStar = !pending || _images.isEmpty;
    return Stack(
      fit: StackFit.expand,
      children: [
        ClipRRect(borderRadius: BorderRadius.circular(8), child: preview),
        Positioned(
          top: 2,
          right: 2,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (canStar)
                if (!isMain)
                  InkWell(
                    onTap: () => _makeMain(index, pending: pending),
                    child: const CircleAvatar(
                      radius: 14,
                      child: Icon(Icons.star_border, size: 16),
                    ),
                  )
                else
                  const CircleAvatar(
                    radius: 14,
                    child: Icon(Icons.star, size: 16),
                  ),
              const SizedBox(width: 4),
              InkWell(
                onTap: () => _removeImage(index, pending: pending),
                child: const CircleAvatar(
                  radius: 14,
                  child: Icon(Icons.close, size: 16),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
