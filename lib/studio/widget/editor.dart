import 'dart:io';

import 'package:e1547/app/app.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/tag/tag.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

/// Source-kind suggestions for a mainstream character (see
/// [StudioCharacter.sourceKind]): a picker with a free-text
/// fallback, so anything else can be typed in.
const List<String> kMainstreamSourceKinds = [
  'franchise',
  'comic',
  'movie',
  'series',
  'anime',
  'book',
  'game',
];

/// Adds a new character or edits an existing one.
///
/// All profile fields from the approved design: name, type (OC /
/// fursona / ponysona), species, pronouns, description, stories,
/// lore, wishes, values, skills, gender identity and sexuality.
/// Images come from the device (copied into the app on save) or
/// from a URL; the first image is the main image. Tags are typed
/// with autocomplete, or synced from a publication link.
///
/// Mainstream characters (round 25) also carry a franchise
/// (free text) and a source kind (franchise / comic / movie /
/// series / anime / … — a picker with free-text fallback), and
/// relationships to other characters. On save the page pops the
/// saved [StudioCharacter] (with its id), so a caller — e.g. the
/// work editor's inline create — can select it right away.
///
/// [imageUrlResolver] is the seam for the image-URL field: a
/// pasted URL resolves through [templateImageUrlForPaste] by
/// default (a post link resolves to the post's image; a
/// non-image, non-post URL is refused with a visible error).
/// Tests inject a fake here instead of hitting the network.
class CharacterEditorPage extends StatefulWidget {
  const CharacterEditorPage({
    super.key,
    this.character,
    this.imageUrlResolver,
    this.initialDescription = '',
    this.initialType,
  });

  /// Type a new character starts as (section default).
  final CharacterType? initialType;

  final StudioCharacter? character;

  final Future<String> Function(String url)? imageUrlResolver;

  /// Prefilled description (a shared source link).
  final String initialDescription;

  @override
  State<CharacterEditorPage> createState() => _CharacterEditorPageState();
}

class _CharacterEditorPageState extends State<CharacterEditorPage>
    with WidgetsBindingObserver, EditorDraftMixin<CharacterEditorPage> {
  Map<String, TextEditingController> get _draftControllers => {
    '_nameController': _nameController,
    '_speciesController': _speciesController,
    '_pronounsController': _pronounsController,
    '_descriptionController': _descriptionController,
    '_storiesController': _storiesController,
    '_loreController': _loreController,
    '_wishesController': _wishesController,
    '_valuesController': _valuesController,
    '_skillsController': _skillsController,
    '_genderIdentityController': _genderIdentityController,
    '_sexualityController': _sexualityController,
    '_tagsController': _tagsController,
    '_linkController': _linkController,
    '_roleplaySystemController': _roleplaySystemController,
    '_franchiseController': _franchiseController,
    '_sourceKindController': _sourceKindController,
    '_nicknamesController': _nicknamesController,
    '_creatorArtistController': _creatorArtistController,
    '_creatorArtistUrlController': _creatorArtistUrlController,
    '_speciesUrlController': _speciesUrlController,
    '_adoptTermsController': _adoptTermsController,
    '_roleplayCurrencyController': _roleplayCurrencyController,
    '_roleplayEnemiesController': _roleplayEnemiesController,
    '_roleplayAlliesController': _roleplayAlliesController,
    '_roleplayMissionsController': _roleplayMissionsController,
    '_appearanceController': _appearanceController,
    '_historyTimelineController': _historyTimelineController,
    '_personalityController': _personalityController,
    '_likesDislikesController': _likesDislikesController,
    '_inventoryController': _inventoryController,
    '_voiceController': _voiceController,
    '_creditsLinksController': _creditsLinksController,
    '_nsfwGenitalsController': _nsfwGenitalsController,
    '_nsfwLewdSkillsController': _nsfwLewdSkillsController,
    '_nsfwAllowedController': _nsfwAllowedController,
    '_nsfwNotAllowedController': _nsfwNotAllowedController,
    for (final MapEntry<String, TextEditingController> e
        in _kinkControllers.entries)
      'kink:${e.key}': e.value,
  };

  @override
  String get draftKey => widget.character?.id != null
      ? 'editor_draft_1083_character_edit_${widget.character!.id}'
      : 'editor_draft_1083_character_new';

  @override
  bool get draftIsNew => widget.character?.id == null;

  @override
  Map<String, dynamic> draftStateJson() => {
    'controllers': {
      for (final MapEntry<String, TextEditingController> e
          in _draftControllers.entries)
        e.key: e.value.text,
    },
    'type': _type.name,
    'isAdopt': _isAdopt,
    'isRoleplay': _isRoleplay,
    'isNsfw': _isNsfw,
    'referenceSheet': _referenceSheet?.toJson(),
    'images': _images.map((i) => i.toJson()).toList(),
    'removedLocalImages': _removedLocalImages,
    'roleplaySkills': _roleplaySkills.map((s) => s.toJson()).toList(),
    'roleplayBlocks': journalBlocksToJson(_roleplayBlocks),
    'nsfwBlocks': journalBlocksToJson(_nsfwBlocks),
    'infoBlocks': journalBlocksToJson(_infoBlocks),
    'tagSource': _tagSource,
    'profileSource': _profileSource,
    'pendingRelationships': [
      for (final (StudioCharacter c, String r) in _pendingRelationships)
        {'id': c.id, 'relation': r},
    ],
  };

  @override
  void applyDraftStateJson(Map<String, dynamic> json) {
    final Map<String, dynamic> texts = (json['controllers'] as Map? ?? const {})
        .map((k, v) => MapEntry('$k', v));
    for (final MapEntry<String, TextEditingController> e
        in _draftControllers.entries) {
      e.value.text = texts[e.key] as String? ?? '';
    }
    List<T> list<T>(Object? raw, T Function(Map<String, dynamic>) parse) => [
      for (final Object? item in (raw as List? ?? const []))
        if (item is Map) parse(item.map((k, v) => MapEntry('$k', v))),
    ];
    setState(() {
      _type = CharacterType.values.firstWhere(
        (t) => t.name == json['type'],
        orElse: () => CharacterType.oc,
      );
      _isAdopt = json['isAdopt'] as bool? ?? false;
      _isRoleplay = json['isRoleplay'] as bool? ?? false;
      _isNsfw = json['isNsfw'] as bool? ?? false;
      final Object? ref = json['referenceSheet'];
      _referenceSheet = ref is Map
          ? CharacterImage.fromJson(ref.map((k, v) => MapEntry('$k', v)))
          : null;
      _images
        ..clear()
        ..addAll(list(json['images'], CharacterImage.fromJson));
      _removedLocalImages
        ..clear()
        ..addAll(
          (json['removedLocalImages'] as List? ?? const []).map((e) => '$e'),
        );
      _roleplaySkills
        ..clear()
        ..addAll(list(json['roleplaySkills'], RoleplaySkill.fromJson));
      _roleplayBlocks = journalBlocksFromJson(
        json['roleplayBlocks'] as String?,
      );
      _nsfwBlocks = journalBlocksFromJson(json['nsfwBlocks'] as String?);
      _infoBlocks = journalBlocksFromJson(json['infoBlocks'] as String?);
      _tagSource = json['tagSource'] as String? ?? 'manual';
      _profileSource = json['profileSource'] as String?;
    });
    // Pending relationships restore by id (new character).
    _pendingRelationships.clear();
    for (final Object? item
        in (json['pendingRelationships'] as List? ?? const [])) {
      if (item is! Map) continue;
      final int? id = item['id'] as int?;
      final String relation = item['relation'] as String? ?? '';
      if (id == null) continue;
      _repository.get(id).then((related) {
        if (related != null && mounted) {
          setState(() => _pendingRelationships.add((related, relation)));
        }
      });
    }
  }

  @override
  bool draftStateIsEmpty(Map<String, dynamic> json) {
    final Map<String, dynamic> texts = (json['controllers'] as Map? ?? const {})
        .map((k, v) => MapEntry('$k', v));
    return texts.values.every((v) => '$v'.trim().isEmpty) &&
        ((json['images'] as List?) ?? const []).isEmpty;
  }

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

  /// The franchise a mainstream character comes from, free
  /// text (e.g. `'Beastars'`). Only shown — and only saved —
  /// for [CharacterType.mainstream] characters.
  late final TextEditingController _franchiseController = TextEditingController(
    text: widget.character?.franchise ?? '',
  );

  /// What kind of source a mainstream character comes from
  /// (`'franchise'`, `'comic'`, `'movie'`, `'series'`,
  /// `'anime'`, … — free text with suggestion chips, like the
  /// franchise). Only shown — and only saved — for
  /// [CharacterType.mainstream] characters.
  late final TextEditingController _sourceKindController =
      TextEditingController(text: widget.character?.sourceKind ?? '');

  late CharacterType _type =
      widget.character?.type ?? widget.initialType ?? CharacterType.oc;

  late final TextEditingController _nicknamesController = TextEditingController(
    text: (widget.character?.nicknames ?? []).join(', '),
  );
  late CharacterImage? _referenceSheet = widget.character?.referenceSheet;
  late bool _isAdopt = widget.character?.isAdoptOrFandomSpecies ?? false;
  late final TextEditingController _creatorArtistController =
      TextEditingController(text: widget.character?.creatorArtist ?? '');
  late final TextEditingController _creatorArtistUrlController =
      TextEditingController(text: widget.character?.creatorArtistUrl ?? '');
  late final TextEditingController _speciesUrlController =
      TextEditingController(text: widget.character?.speciesUrl ?? '');
  late final TextEditingController _adoptTermsController =
      TextEditingController(text: widget.character?.adoptTerms ?? '');

  late bool _isRoleplay = widget.character?.isRoleplay ?? false;
  late final List<RoleplaySkill> _roleplaySkills = List.of(
    widget.character?.roleplaySkills ?? const [],
  );
  late final TextEditingController _roleplayCurrencyController =
      TextEditingController(text: widget.character?.roleplayCurrency ?? '');
  late final TextEditingController _roleplayEnemiesController =
      TextEditingController(text: widget.character?.roleplayEnemies ?? '');
  late final TextEditingController _roleplayAlliesController =
      TextEditingController(text: widget.character?.roleplayAllies ?? '');
  late final TextEditingController _roleplayMissionsController =
      TextEditingController(text: widget.character?.roleplayMissions ?? '');
  late List<JournalBlock> _roleplayBlocks = List.of(
    widget.character?.roleplayBlocks ?? const [],
  );

  bool get _roleplayEnabled => _type == CharacterType.roleplay || _isRoleplay;

  late final TextEditingController _appearanceController =
      TextEditingController(text: widget.character?.appearance ?? '');
  late final TextEditingController _historyTimelineController =
      TextEditingController(text: widget.character?.historyTimeline ?? '');
  late final TextEditingController _personalityController =
      TextEditingController(text: widget.character?.personality ?? '');
  late final TextEditingController _likesDislikesController =
      TextEditingController(text: widget.character?.likesDislikes ?? '');
  late final TextEditingController _inventoryController = TextEditingController(
    text: widget.character?.inventory ?? '',
  );
  late final TextEditingController _voiceController = TextEditingController(
    text: widget.character?.voice ?? '',
  );
  late final TextEditingController _creditsLinksController =
      TextEditingController(text: widget.character?.creditsLinks ?? '');
  // Kinks entered as tags per level (§112): comma-separated
  // names in Fave/Yes/Maybe/No (plus a plain Fetishes list),
  // stored back as the `Level: a, b` lines.
  late final Map<String, TextEditingController> _kinkControllers = {
    for (final String group in const ['Fave', 'Yes', 'Maybe', 'No', 'Fetishes'])
      group: TextEditingController(
        text:
            (parseKinkGroups(widget.character?.nsfwFetishes ?? '')[group] ??
                    const [])
                .join(', '),
      ),
  };

  String get _nsfwFetishesText => formatKinkGroups({
    for (final MapEntry(key: group, value: controller)
        in _kinkControllers.entries)
      group: parseKinkNames(controller.text),
  });

  void _setKinksFromText(String text) {
    final Map<String, List<String>> groups = parseKinkGroups(text);
    for (final MapEntry(key: group, value: controller)
        in _kinkControllers.entries) {
      controller.text = (groups[group] ?? const []).join(', ');
    }
  }

  late final TextEditingController _nsfwGenitalsController =
      TextEditingController(text: widget.character?.nsfwGenitals ?? '');
  late final TextEditingController _nsfwLewdSkillsController =
      TextEditingController(text: widget.character?.nsfwLewdSkills ?? '');
  late final TextEditingController _nsfwAllowedController =
      TextEditingController(text: widget.character?.nsfwAllowed ?? '');
  late final TextEditingController _nsfwNotAllowedController =
      TextEditingController(text: widget.character?.nsfwNotAllowed ?? '');
  late bool _isNsfw = widget.character?.isNsfw ?? false;
  late List<JournalBlock> _nsfwBlocks = List.of(
    widget.character?.nsfwBlocks ?? const [],
  );

  /// Extra information: the same addable Journal blocks.
  late List<JournalBlock> _infoBlocks = List.of(
    widget.character?.infoBlocks ?? const [],
  );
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

  /// The image-URL field is resolving a pasted URL (a post
  /// link fetch): the add button stays disabled meanwhile.
  bool _resolvingImageUrl = false;

  /// The character's relationships, loaded once for an edited
  /// character (see [_loadRelationships]).
  late Future<List<(StudioCharacter, String)>> _relationshipsFuture =
      _loadRelationships();

  /// Relationships picked for a character that does not exist
  /// yet: there is no id to store them under until the save,
  /// so they wait here and are inserted right after it.
  final List<(StudioCharacter, String)> _pendingRelationships = [];

  Future<List<(StudioCharacter, String)>> _loadRelationships() {
    final int? id = widget.character?.id;
    if (id == null) return Future.value(const []);
    return _repository.relatedCharacters(id);
  }

  void _refreshRelationships() {
    if (!mounted) return;
    setState(() {
      _relationshipsFuture = _loadRelationships();
    });
  }

  /// Picks another character and a relation kind (see
  /// [pickCharacterRelationship]), then stores it: right away
  /// for an edited character, staged in
  /// [_pendingRelationships] for a new one.
  Future<void> _addRelationship() async {
    final ({int relatedId, String relation})? picked =
        await pickCharacterRelationship(
          context,
          _repository,
          excludeId: widget.character?.id,
        );
    if (picked == null || !mounted) return;
    final StudioCharacter? related = await _repository.get(picked.relatedId);
    if (related == null || !mounted) return;
    final int? id = widget.character?.id;
    if (id == null) {
      setState(() {
        _pendingRelationships.add((related, picked.relation));
      });
      return;
    }
    await _repository.insertRelationship(
      CharacterRelationship(
        characterId: id,
        relatedCharacterId: picked.relatedId,
        relation: picked.relation,
      ),
    );
    _refreshRelationships();
  }

  Future<void> _removeRelationship(
    StudioCharacter related,
    String relation,
  ) async {
    final int? id = widget.character?.id;
    if (id == null) {
      setState(() {
        _pendingRelationships.removeWhere(
          (entry) => entry.$1.id == related.id && entry.$2 == relation,
        );
      });
      return;
    }
    await _repository.removeRelationship(id, related.id!);
    _refreshRelationships();
  }

  String? _syncMessage;

  String? _profileSyncMessage;

  /// When the tags were last synced in this session, if they were.
  DateTime? _syncedAt;

  String? _formError;

  @override
  void initState() {
    super.initState();
    initDraftAutosave();
    listenDraftControllers(_draftControllers.values.toList());
  }

  @override
  void dispose() {
    disposeDraftAutosave();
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
    _roleplayCurrencyController.dispose();
    _roleplayEnemiesController.dispose();
    _roleplayAlliesController.dispose();
    _roleplayMissionsController.dispose();
    _franchiseController.dispose();
    _sourceKindController.dispose();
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
    final FilePickerResult? result;
    try {
      result = await FilePicker.platform.pickFiles(
        dialogTitle: 'Pick images for this character',
        type: FileType.custom,
        allowedExtensions: studioImagePickerExtensions,
        allowMultiple: true,
        // On Android the picker can return a content URI it cannot
        // resolve to a path (PlatformFile.path == null, e.g. picking
        // from Google Photos): withData keeps the bytes so the file
        // still saves instead of being silently dropped.
        withData: true,
      );
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _formError = 'Could not pick a file: $e');
      return;
    }
    final List<PlatformFile> picked = result?.files ?? [];
    if (picked.isEmpty || !mounted) return;
    setState(() => _pendingImages.addAll(picked));
  }

  /// Adds a pasted URL as an image — through the shared
  /// resolver, so a post link stores the post's image URL
  /// instead of the post page (which could never render as an
  /// image), and a URL that is neither a direct image nor a
  /// post link is refused with a visible error instead of
  /// being stored silently.
  Future<void> _addImageUrl() async {
    final String url = _imageUrlController.text.trim();
    if (url.isEmpty) return;
    final Uri? uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      setState(() => _formError = 'That is not a valid image URL.');
      return;
    }
    setState(() {
      _resolvingImageUrl = true;
      _formError = null;
    });
    try {
      final String resolved;
      if (widget.imageUrlResolver != null) {
        resolved = await widget.imageUrlResolver!(url);
      } else {
        resolved = await templateImageUrlForPaste(
          url,
          furAffinityCookie: await furAffinitySessionCookie(context),
        );
      }
      if (!mounted) return;
      setState(() {
        _images.add(CharacterImage.url(resolved));
        _imageUrlController.clear();
        _formError = null;
      });
    } on TemplateImageUrlException catch (e) {
      if (!mounted) return;
      setState(() => _formError = e.message);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _formError = 'Could not add that image: $e');
    } finally {
      if (mounted) setState(() => _resolvingImageUrl = false);
    }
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
        if (result.appearance.isNotEmpty) {
          _appearanceController.text = result.appearance;
        }
        if (result.nsfwFetishes.isNotEmpty) {
          _setKinksFromText(result.nsfwFetishes);
        }
        if (result.nsfwGenitals.isNotEmpty) {
          _nsfwGenitalsController.text = result.nsfwGenitals;
        }
        if (result.nsfwAllowed.isNotEmpty) {
          _nsfwAllowedController.text = result.nsfwAllowed;
        }
        if (result.nsfwNotAllowed.isNotEmpty) {
          _nsfwNotAllowedController.text = result.nsfwNotAllowed;
        }
        if (result.infoBlocks.isNotEmpty) _infoBlocks = result.infoBlocks;
        if (result.roleplayBlocks.isNotEmpty) {
          _roleplayBlocks = result.roleplayBlocks;
        }
        if (result.nsfwBlocks.isNotEmpty) _nsfwBlocks = result.nsfwBlocks;
        if (result.isRoleplay) _isRoleplay = true;
        if (result.isNsfw) _isNsfw = true;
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
        // The bytes are the reliable copy: a path from the picker
        // can point at a file that is already gone (Android
        // content URIs resolve through a cache the system may
        // clean), and copying it would fail the whole save even
        // though the bytes are right there.
        if (file.bytes != null) {
          stored = await _repository.storeLocalImageBytes(
            file.bytes!,
            file.name,
          );
        } else if (file.path != null) {
          stored = await _repository.storeLocalImage(
            File(file.path!),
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
      final bool isMainstream = _type == CharacterType.mainstream;
      final String franchiseText = _franchiseController.text.trim();
      final String? franchise = isMainstream && franchiseText.isNotEmpty
          ? franchiseText
          : null;
      final String sourceKindText = _sourceKindController.text.trim();
      final String? sourceKind = isMainstream && sourceKindText.isNotEmpty
          ? sourceKindText
          : null;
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
        franchise: franchise,
        sourceKind: sourceKind,
        images: images,
        tags: _parseTags(_tagsController.text),
        tagSource: _tagSource,
        tagLink: link.isEmpty ? null : link,
        tagUpdated: link.isEmpty
            ? null
            : (_syncedAt ?? widget.character?.tagUpdated),
        profileSource: _profileSource,
        bookAttachments: widget.character?.bookAttachments ?? const [],
        nicknames: _nicknamesController.text
            .split(',')
            .map((name) => name.trim())
            .where((name) => name.isNotEmpty)
            .toList(),
        referenceSheet: _referenceSheet,
        isAdoptOrFandomSpecies: _isAdopt,
        creatorArtist: _isAdopt ? _creatorArtistController.text.trim() : '',
        creatorArtistUrl: _isAdopt
            ? _creatorArtistUrlController.text.trim()
            : '',
        speciesUrl: _isAdopt ? _speciesUrlController.text.trim() : '',
        adoptTerms: _isAdopt ? _adoptTermsController.text.trim() : '',
        infoBlocks: _infoBlocks,
        appearance: _appearanceController.text.trim(),
        historyTimeline: _historyTimelineController.text.trim(),
        personality: _personalityController.text.trim(),
        likesDislikes: _likesDislikesController.text.trim(),
        inventory: _inventoryController.text.trim(),
        voice: _voiceController.text.trim(),
        creditsLinks: _creditsLinksController.text.trim(),
        isNsfw: _isNsfw,
        nsfwFetishes: _isNsfw ? _nsfwFetishesText : '',
        nsfwGenitals: _isNsfw ? _nsfwGenitalsController.text.trim() : '',
        nsfwLewdSkills: _isNsfw ? _nsfwLewdSkillsController.text.trim() : '',
        nsfwAllowed: _isNsfw ? _nsfwAllowedController.text.trim() : '',
        nsfwNotAllowed: _isNsfw ? _nsfwNotAllowedController.text.trim() : '',
        nsfwBlocks: _isNsfw ? _nsfwBlocks : const [],
        isRoleplay: _roleplayEnabled,
        roleplaySkills: _roleplayEnabled
            ? _roleplaySkills
                  .where((skill) => skill.name.trim().isNotEmpty)
                  .toList()
            : const [],
        roleplayCurrency: _roleplayEnabled
            ? _roleplayCurrencyController.text.trim()
            : '',
        roleplayEnemies: _roleplayEnabled
            ? _roleplayEnemiesController.text.trim()
            : '',
        roleplayAllies: _roleplayEnabled
            ? _roleplayAlliesController.text.trim()
            : '',
        roleplayMissions: _roleplayEnabled
            ? _roleplayMissionsController.text.trim()
            : '',
        roleplayBlocks: _roleplayEnabled ? _roleplayBlocks : const [],
        roleplaySystem: _roleplayEnabled
            ? _roleplaySystemController.text.trim()
            : '',
        createdAt: widget.character?.createdAt,
        updatedAt: widget.character?.updatedAt,
      );
      final int id;
      if (character.id == null) {
        id = await _repository.insert(character);
      } else {
        await _repository.update(character);
        id = character.id!;
      }
      // Relationships staged for a new character finally have
      // an id to store under.
      for (final (StudioCharacter, String) entry in _pendingRelationships) {
        if (entry.$1.id == null) continue;
        await _repository.insertRelationship(
          CharacterRelationship(
            characterId: id,
            relatedCharacterId: entry.$1.id!,
            relation: entry.$2,
          ),
        );
      }
      // The saved character (with its id) pops back, so a
      // caller that opened the editor to create one — the work
      // editor's inline create — can select it right away.
      await finishDraft();
      if (mounted) Navigator.of(context).pop(character.copyWith(id: id));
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
    // A prefilled character without an id is still new: callers
    // (e.g. "Add to Characters") open the editor with a draft
    // character to create — the save inserts when id is null, so
    // the title must say New, not Edit.
    final bool isNew = widget.character?.id == null;
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: Text(isNew ? 'New character' : 'Edit character'),
          actions: [
            IconButton(
              icon: const Icon(Icons.check),
              tooltip: context.tr('Save character'),
              onPressed: _saving ? null : _save,
            ),
          ],
        ),
      ),
      body: EditorPreviewLayout(
        preview: _characterPreview(context),
        form: LimitedWidthLayout.builder(
          builder: (context) => ListView(
            padding: LimitedWidthLayout.of(
              context,
            ).padding.add(defaultActionListPadding),
            children: [
              if (draftSavedAt != null) ...[
                draftBanner(context, saving: _saving),
                const SizedBox(height: 16),
              ],
              TextField(
                controller: _nameController,
                decoration: const InputDecoration(
                  labelText: 'Name *',
                  border: OutlineInputBorder(),
                ),
                enabled: !_saving,
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _nicknamesController,
                decoration: InputDecoration(
                  labelText: 'Nicknames (apodos)',
                  hintText: context.tr('Separate nicknames with commas'),
                  border: OutlineInputBorder(),
                ),
                enabled: !_saving,
              ),
              const SizedBox(height: 16),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(context.tr('Adopt / Fandom Species')),
                subtitle: Text(
                  context.tr(
                    'Bought adopt, or fursona of a closed/open species',
                  ),
                ),
                value: _isAdopt,
                onChanged: _saving
                    ? null
                    : (value) => setState(() => _isAdopt = value ?? false),
              ),
              if (_isAdopt) ...[
                TextField(
                  controller: _creatorArtistController,
                  decoration: const InputDecoration(
                    labelText: 'Creator artist name',
                    border: OutlineInputBorder(),
                  ),
                  enabled: !_saving,
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _creatorArtistUrlController,
                  decoration: const InputDecoration(
                    labelText: 'Creator artist link',
                    hintText: 'https://…',
                    border: OutlineInputBorder(),
                  ),
                  enabled: !_saving,
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _speciesUrlController,
                  decoration: const InputDecoration(
                    labelText: 'Species link',
                    hintText: 'https://…',
                    border: OutlineInputBorder(),
                  ),
                  enabled: !_saving,
                ),
                const SizedBox(height: 16),
                _multilineField(
                  controller: _adoptTermsController,
                  label: context.tr('Adopt / species terms of use'),
                ),
                const SizedBox(height: 16),
              ],
              Text(
                context.tr('Type'),
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              SegmentedButton<CharacterType>(
                segments: [
                  for (final CharacterType type in CharacterType.values)
                    ButtonSegment(
                      value: type,
                      icon: CharacterTypeIcon(type),
                      label: Text(type.label),
                    ),
                ],
                selected: {_type},
                onSelectionChanged: _saving
                    ? null
                    : (Set<CharacterType> value) =>
                          setState(() => _type = value.single),
              ),
              if (_type != CharacterType.mainstream) ...[
                const SizedBox(height: 8),
                CheckboxListTile(
                  title: const Text('Roleplay'),
                  subtitle: Text(
                    context.tr(
                      'Also appears in Roleplay Characters and enables the role fields.',
                    ),
                  ),
                  value: _roleplayEnabled,
                  onChanged: _saving || _type == CharacterType.roleplay
                      ? null
                      : (value) => setState(() => _isRoleplay = value ?? false),
                ),
              ],
              if (_roleplayEnabled) ...[
                const SizedBox(height: 16),
                const Text(
                  'Roleplay',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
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
                const SizedBox(height: 16),
                Text(
                  context.tr('Skills'),
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                for (int i = 0; i < _roleplaySkills.length; i++) ...[
                  const SizedBox(height: 8),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: TextFormField(
                                  initialValue: _roleplaySkills[i].name,
                                  decoration: const InputDecoration(
                                    labelText: 'Skill name',
                                    border: OutlineInputBorder(),
                                  ),
                                  onChanged: (value) => _roleplaySkills[i] =
                                      _roleplaySkills[i].copyWith(name: value),
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete),
                                tooltip: context.tr('Remove skill'),
                                onPressed: _saving
                                    ? null
                                    : () => setState(
                                        () => _roleplaySkills.removeAt(i),
                                      ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          TextFormField(
                            initialValue: _roleplaySkills[i].description,
                            decoration: const InputDecoration(
                              labelText: 'Description',
                              border: OutlineInputBorder(),
                            ),
                            maxLines: 2,
                            onChanged: (value) => _roleplaySkills[i] =
                                _roleplaySkills[i].copyWith(description: value),
                          ),
                          const SizedBox(height: 8),
                          TextFormField(
                            initialValue: _roleplaySkills[i].use,
                            decoration: const InputDecoration(
                              labelText: 'How it is used',
                              border: OutlineInputBorder(),
                            ),
                            maxLines: 2,
                            onChanged: (value) => _roleplaySkills[i] =
                                _roleplaySkills[i].copyWith(use: value),
                          ),
                          const SizedBox(height: 8),
                          TextFormField(
                            initialValue: _roleplaySkills[i].dice,
                            decoration: const InputDecoration(
                              labelText: 'Dice type',
                              hintText: 'd20, 2d6…',
                              border: OutlineInputBorder(),
                            ),
                            onChanged: (value) => _roleplaySkills[i] =
                                _roleplaySkills[i].copyWith(dice: value),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.tonalIcon(
                    onPressed: _saving
                        ? null
                        : () => setState(
                            () => _roleplaySkills.add(const RoleplaySkill()),
                          ),
                    icon: const Icon(Icons.add),
                    label: Text(context.tr('Add skill')),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _roleplayCurrencyController,
                  decoration: const InputDecoration(
                    labelText: 'Currency / money',
                    border: OutlineInputBorder(),
                  ),
                  enabled: !_saving,
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _roleplayEnemiesController,
                  decoration: const InputDecoration(
                    labelText: 'Enemies',
                    border: OutlineInputBorder(),
                  ),
                  maxLines: 3,
                  enabled: !_saving,
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _roleplayAlliesController,
                  decoration: const InputDecoration(
                    labelText: 'Allies',
                    border: OutlineInputBorder(),
                  ),
                  maxLines: 3,
                  enabled: !_saving,
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _roleplayMissionsController,
                  decoration: const InputDecoration(
                    labelText: 'Missions',
                    border: OutlineInputBorder(),
                  ),
                  maxLines: 3,
                  enabled: !_saving,
                ),
                const SizedBox(height: 16),
                Text(
                  context.tr('System-specific sections'),
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text(
                    context.tr(
                      'Configurable Journal blocks for this system. Drag to reorder.',
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                BlockEditor(
                  key: ValueKey('rp$draftBlocksEpoch'),
                  initialBlocks: _roleplayBlocks,
                  onChanged: (blocks) {
                    setState(() => _roleplayBlocks = blocks);
                    scheduleDraftAutosave();
                  },
                  enabled: !_saving,
                ),
              ],
              if (_type == CharacterType.mainstream) ...[
                const SizedBox(height: 16),
                TextField(
                  controller: _franchiseController,
                  decoration: const InputDecoration(
                    labelText: 'Franchise',
                    hintText: 'Beastars, My Little Pony…',
                    border: OutlineInputBorder(),
                  ),
                  enabled: !_saving,
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _sourceKindController,
                  decoration: InputDecoration(
                    labelText: 'Source kind',
                    hintText: context.tr(
                      'franchise, comic, movie, series, anime…',
                    ),
                    border: OutlineInputBorder(),
                  ),
                  enabled: !_saving,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final String kind in kMainstreamSourceKinds)
                      ActionChip(
                        label: Text(kind),
                        onPressed: _saving
                            ? null
                            : () => setState(
                                () => _sourceKindController.text = kind,
                              ),
                      ),
                  ],
                ),
                Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    context.tr(
                      'Pick a kind above, or type any other — the field is free text.',
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              TextField(
                controller: _speciesController,
                decoration: InputDecoration(
                  labelText: 'Species',
                  hintText: context.tr('Wolf, coyote, dragon…'),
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
              _multilineField(
                controller: _storiesController,
                label: context.tr('Stories'),
              ),
              const SizedBox(height: 16),
              _multilineField(controller: _loreController, label: 'Lore'),
              const SizedBox(height: 16),
              _multilineField(
                controller: _wishesController,
                label: context.tr('Wishes'),
              ),
              const SizedBox(height: 16),
              _multilineField(
                controller: _valuesController,
                label: context.tr('Values'),
              ),
              const SizedBox(height: 16),
              _multilineField(
                controller: _skillsController,
                label: context.tr('Skills'),
              ),
              const SizedBox(height: 16),
              _multilineField(
                controller: _genderIdentityController,
                label: context.tr('Gender identity'),
              ),
              const SizedBox(height: 16),
              _multilineField(
                controller: _sexualityController,
                label: context.tr('Sexuality'),
              ),
              const SizedBox(height: 16),
              const Divider(),
              Text(
                context.tr('Images'),
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text(
                  context.tr(
                    'The first image is the main image. Tap the star on an image to make it the main one.',
                  ),
                ),
              ),
              const SizedBox(height: 8),
              if (_images.isEmpty && _pendingImages.isEmpty)
                Card(
                  child: ListTile(
                    leading: Icon(Icons.image_outlined),
                    title: Text(context.tr('No images yet')),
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
                    // The tile is the image plus its file name
                    // below it, so the cell is taller than square.
                    childAspectRatio: 0.8,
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
                    label: Text(context.tr('Add from device')),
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
                    tooltip: context.tr('Add image URL'),
                    onPressed: _saving || _resolvingImageUrl
                        ? null
                        : _addImageUrl,
                  ),
                ],
              ),
              if (_resolvingImageUrl) ...[
                const SizedBox(height: 4),
                Text(context.tr('Resolving the link…')),
              ],
              const SizedBox(height: 16),
              Text(
                context.tr('Reference Sheet'),
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text(
                  context.tr(
                    'Choose which character image is the reference sheet, or none.',
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    label: Text(context.tr('None')),
                    selected: _referenceSheet == null,
                    onSelected: _saving
                        ? null
                        : (_) => setState(() => _referenceSheet = null),
                  ),
                  for (int i = 0; i < _images.length; i++)
                    ChoiceChip(
                      label: Text('Image ${i + 1}'),
                      selected: _referenceSheet == _images[i],
                      onSelected: _saving
                          ? null
                          : (_) => setState(() => _referenceSheet = _images[i]),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              const Divider(),
              Text(
                context.tr('Character columns'),
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text(
                  context.tr(
                    'Relationships are managed below. Appearance, history and the configurable columns live here.',
                  ),
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _appearanceController,
                decoration: const InputDecoration(
                  labelText: 'Appearance (palette, markings, alternate forms)',
                  border: OutlineInputBorder(),
                ),
                maxLines: 3,
                enabled: !_saving,
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _historyTimelineController,
                decoration: const InputDecoration(
                  labelText: 'History / timeline',
                  border: OutlineInputBorder(),
                ),
                maxLines: 3,
                enabled: !_saving,
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _personalityController,
                decoration: const InputDecoration(
                  labelText: 'Personality',
                  border: OutlineInputBorder(),
                ),
                maxLines: 3,
                enabled: !_saving,
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _likesDislikesController,
                decoration: const InputDecoration(
                  labelText: 'Likes / dislikes',
                  border: OutlineInputBorder(),
                ),
                maxLines: 3,
                enabled: !_saving,
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _inventoryController,
                decoration: const InputDecoration(
                  labelText: 'Inventory',
                  border: OutlineInputBorder(),
                ),
                maxLines: 3,
                enabled: !_saving,
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _voiceController,
                decoration: const InputDecoration(
                  labelText: 'Voice',
                  border: OutlineInputBorder(),
                ),
                maxLines: 3,
                enabled: !_saving,
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _creditsLinksController,
                decoration: const InputDecoration(
                  labelText: 'Credits / gallery links',
                  border: OutlineInputBorder(),
                ),
                maxLines: 3,
                enabled: !_saving,
              ),
              const SizedBox(height: 16),
              ValueListenableBuilder<bool>(
                valueListenable: context.read<Settings>().hideNsfwPublished,
                builder: (context, hideNsfw, _) {
                  if (hideNsfw) return const SizedBox.shrink();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      CheckboxListTile(
                        title: const Text('NSFW'),
                        subtitle: Text(
                          context.tr(
                            'Enables the NSFW column for this character.',
                          ),
                        ),
                        value: _isNsfw,
                        onChanged: _saving
                            ? null
                            : (value) =>
                                  setState(() => _isNsfw = value ?? false),
                      ),
                      if (_isNsfw) ...[
                        const SizedBox(height: 16),
                        Text(
                          context.tr('Kinks (tags, separated by commas)'),
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        for (final String group in const [
                          'Fave',
                          'Yes',
                          'Maybe',
                          'No',
                          'Fetishes',
                        ]) ...[
                          const SizedBox(height: 8),
                          TextField(
                            controller: _kinkControllers[group],
                            decoration: InputDecoration(
                              labelText: group == 'Fetishes'
                                  ? 'Fetishes (no level)'
                                  : 'Kinks — $group',
                              hintText: context.tr('kink one, kink two'),
                              border: const OutlineInputBorder(),
                            ),
                            maxLines: 2,
                            enabled: !_saving,
                          ),
                        ],
                        const SizedBox(height: 16),
                        TextField(
                          controller: _nsfwGenitalsController,
                          decoration: const InputDecoration(
                            labelText: 'Genitals',
                            border: OutlineInputBorder(),
                          ),
                          maxLines: 3,
                          enabled: !_saving,
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          controller: _nsfwLewdSkillsController,
                          decoration: const InputDecoration(
                            labelText: 'Lewd skills',
                            border: OutlineInputBorder(),
                          ),
                          maxLines: 3,
                          enabled: !_saving,
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          controller: _nsfwAllowedController,
                          decoration: const InputDecoration(
                            labelText: 'Allowed with this character',
                            border: OutlineInputBorder(),
                          ),
                          maxLines: 3,
                          enabled: !_saving,
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          controller: _nsfwNotAllowedController,
                          decoration: const InputDecoration(
                            labelText: 'Not allowed with this character',
                            border: OutlineInputBorder(),
                          ),
                          maxLines: 3,
                          enabled: !_saving,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          context.tr('NSFW sections'),
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 8),
                        BlockEditor(
                          key: ValueKey('nsfw$draftBlocksEpoch'),
                          initialBlocks: _nsfwBlocks,
                          onChanged: (blocks) {
                            setState(() => _nsfwBlocks = blocks);
                            scheduleDraftAutosave();
                          },
                          enabled: !_saving,
                        ),
                      ],
                    ],
                  );
                },
              ),
              const Divider(),
              Text(
                context.tr('Extra information'),
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text(
                  context.tr(
                    'The same addable blocks as Journals: text, headings, images, tables, files and more. Drag to reorder.',
                  ),
                ),
              ),
              const SizedBox(height: 8),
              BlockEditor(
                key: ValueKey('info$draftBlocksEpoch'),
                initialBlocks: _infoBlocks,
                onChanged: (blocks) {
                  setState(() => _infoBlocks = blocks);
                  scheduleDraftAutosave();
                },
                enabled: !_saving,
              ),
              const SizedBox(height: 16),
              const Divider(),
              Text(
                context.tr('Relationships'),
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text(
                  context.tr(
                    'Other characters this one is related to — at least whether they are friends. Tap a relationship to remove it.',
                  ),
                ),
              ),
              const SizedBox(height: 8),
              FutureBuilder<List<(StudioCharacter, String)>>(
                future: _relationshipsFuture,
                builder: (context, snapshot) {
                  final List<(StudioCharacter, String)> stored =
                      snapshot.data ?? const [];
                  final List<(StudioCharacter, String)> all = [
                    ...stored,
                    ..._pendingRelationships,
                  ];
                  if (all.isEmpty) {
                    return Card(
                      child: ListTile(
                        leading: Icon(Icons.group_outlined),
                        title: Text(context.tr('No relationships yet')),
                      ),
                    );
                  }
                  return Column(
                    children: [
                      for (final (StudioCharacter, String) entry in all)
                        Card(
                          child: ListTile(
                            leading: const Icon(Icons.pets),
                            title: Text(entry.$1.name),
                            subtitle: Text(entry.$2),
                            trailing: IconButton(
                              icon: const Icon(Icons.close),
                              tooltip: context.tr('Remove relationship'),
                              onPressed: _saving
                                  ? null
                                  : () =>
                                        _removeRelationship(entry.$1, entry.$2),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  FilledButton.tonalIcon(
                    onPressed: _saving ? null : _addRelationship,
                    icon: const Icon(Icons.add),
                    label: Text(context.tr('Add relationship')),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const Divider(),
              Text(
                context.tr('Tags'),
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: _tagSource,
                decoration: const InputDecoration(
                  labelText: 'Tag source',
                  border: OutlineInputBorder(),
                ),
                items: [
                  const DropdownMenuItem(
                    value: 'manual',
                    child: Text('Manual'),
                  ),
                  // Values are bare hosts (derpibooru.org, …): the tag
                  // sync reports its source the same way.
                  for (final SourcePreset preset in sourcePresets.where(
                    (preset) =>
                        !sourceHiddenWhenNsfwOff(preset.host) ||
                        !context.read<Settings>().hideNsfwPublished.value,
                  ))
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
              // No autofocus: TagInput autofocuses by default, which
              // pops the keyboard (and opens the tag suggestions box)
              // the moment the editor opens — the Name is the first
              // field, not Tags. It also leaves the box open across
              // the whole session, and its close animation calls
              // setState when it finishes, which throws after dispose
              // if the editor pops with the box still open
              // (flutter_typeahead race — same as the work editor).
              // The box still opens when the user taps the field.
              TagInput(
                controller: _tagsController,
                labelText: 'Tags',
                autofocus: false,
              ),
              Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text(
                  context.tr(
                    'Separate tags with spaces; use _ inside a tag name (pinkie_pie). Tag suggestions follow your current source.',
                  ),
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _linkController,
                decoration: InputDecoration(
                  labelText: 'Publication link (optional)',
                  hintText: context.tr(
                    'https://derpibooru.org/images/… or furaffinity.net/view/…',
                  ),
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
              Text(
                context.tr('Profile sync'),
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text(
                  context.tr(
                    'Import safe profile fields (name, species, gender, description, avatar) from an F-List, D&D Beyond or Kiln link. You get a preview first — nothing is applied until you confirm it.',
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  FilledButton.tonalIcon(
                    onPressed: _syncingProfile || _saving ? null : _syncProfile,
                    icon: const Icon(Icons.sync),
                    label: Text(_syncingProfile ? 'Syncing…' : 'Sync profile'),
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
      ),
    );
  }

  /// §1083 preview: the profile as it will read saved —
  /// name, species/pronouns/type, description, tags and the
  /// extra-information blocks, live from the draft.
  Widget _characterPreview(BuildContext context) {
    Widget section(String label, String text) => text.trim().isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  context.tr(label),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(text.trim()),
              ],
            ),
          );
    final String subtitle = [
      _speciesController.text.trim(),
      _pronounsController.text.trim(),
      _type.label,
      if (_franchiseController.text.trim().isNotEmpty)
        _franchiseController.text.trim(),
    ].where((v) => v.isNotEmpty).join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          _nameController.text.trim().isEmpty
              ? context.tr('Character')
              : _nameController.text.trim(),
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        if (_nicknamesController.text.trim().isNotEmpty)
          Text(_nicknamesController.text.trim()),
        if (subtitle.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(subtitle, style: Theme.of(context).textTheme.bodyMedium),
        ],
        section('Description', _descriptionController.text),
        section('Appearance', _appearanceController.text),
        section('Personality', _personalityController.text),
        section('History', _historyTimelineController.text),
        section('Stories', _storiesController.text),
        section('Lore', _loreController.text),
        if (_parseTags(_tagsController.text).isNotEmpty) ...[
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final String tag in _parseTags(_tagsController.text))
                Chip(label: Text(tag)),
            ],
          ),
        ],
        if (_infoBlocks.isNotEmpty) ...[
          const SizedBox(height: 16),
          BlockListView(
            blocks: _infoBlocks,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
          ),
        ],
      ],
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
      // The bytes are the reliable copy: a path from the picker
      // can be stale (Android content URIs), and Image.file on
      // a dead path paints nothing — the pick then looks dead
      // even though the file is right there in memory.
      preview = file.bytes != null
          ? Image.memory(
              file.bytes!,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) =>
                  _previewPlaceholder(context),
            )
          : file.path != null
          ? Image.file(
              File(file.path!),
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) =>
                  _previewPlaceholder(context),
            )
          : _previewPlaceholder(context);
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Stack(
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
          ),
        ),
        const SizedBox(height: 4),
        Text(
          _imageTileName(index, pending: pending),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  /// The file name under an image tile: the picked file's own
  /// name while it is pending, the stored file's name (without
  /// the timestamp prefix the store adds) once saved, or the
  /// last URL segment for a remote image.
  String _imageTileName(int index, {required bool pending}) {
    if (pending) return _pendingImages[index].name;
    final CharacterImage image = _images[index];
    if (image.isLocal) return _storedDisplayName(image.path);
    return Uri.tryParse(image.path)?.pathSegments.lastOrNull ?? image.path;
  }

  Widget _previewPlaceholder(BuildContext context) => ColoredBox(
    color: Theme.of(context).colorScheme.surfaceContainerHighest,
    child: const Icon(Icons.image_outlined),
  );
}

/// The display name of a stored local file: the store prefixes
/// every file name with a microsecond timestamp
/// (`<timestamp>_<original>`), which is an implementation detail
/// — the tile shows the original name.
String _storedDisplayName(String stored) =>
    stored.replaceFirst(RegExp(r'^\d+_'), '');

/// Relation-kind suggestions for a character relationship
/// (see [CharacterRelationship.relation]): at minimum
/// `'friend'`; anything else is free text.
const List<String> kCharacterRelationKinds = [
  'friend',
  'rival',
  'sibling',
  'partner',
  'family',
  'mentor',
];

/// Picks a character to relate to, and the relation kind —
/// two dialogs: first the character (every character except
/// [excludeId], the character the relation belongs to), then
/// the kind (chips for the common kinds, free text for the
/// rest; `'friend'` by default). Returns null when the user
/// cancels either step. Shared by the character editor and
/// the character detail page.
Future<String?> _pickRelationKind(BuildContext context) async {
  final TextEditingController relationController = TextEditingController(
    text: 'friend',
  );
  final String? relation = await showDialog<String>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setDialogState) => AlertDialog(
        title: Text(context.tr('How are they related?')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: relationController,
              decoration: const InputDecoration(
                labelText: 'Relation',
                border: OutlineInputBorder(),
              ),
              autofocus: true,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final String kind in kCharacterRelationKinds)
                  ActionChip(
                    label: Text(kind),
                    onPressed: () =>
                        setDialogState(() => relationController.text = kind),
                  ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.tr('Cancel')),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(context).pop(relationController.text.trim()),
            child: Text(context.tr('Add')),
          ),
        ],
      ),
    ),
  );
  if (relation == null || relation.isEmpty) return null;
  return relation;
}

Future<({int relatedId, String relation})?> pickCharacterRelationship(
  BuildContext context,
  CharacterRepository repository, {
  int? excludeId,
}) async {
  final List<StudioCharacter> characters = await repository.all();
  final List<StudioCharacter> others = characters
      .where((character) => character.id != null && character.id != excludeId)
      .toList();
  if (!context.mounted) return null;
  // Existing characters, or a new one created / imported /
  // searched right here (Okami 2026-12-12 §113).
  final Object? picked = await showDialog<Object>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(context.tr('Add relationship')),
      content: SizedBox(
        width: double.maxFinite,
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              leading: const Icon(Icons.person_add),
              title: Text(context.tr('Create new character')),
              onTap: () => Navigator.of(context).pop('create'),
            ),
            ListTile(
              leading: const Icon(Icons.download),
              title: Text(context.tr('Import new character')),
              subtitle: Text(
                context.tr('F-List, D&D Beyond or Kiln profile link'),
              ),
              onTap: () => Navigator.of(context).pop('import'),
            ),
            ListTile(
              leading: const Icon(Icons.search),
              title: Text(context.tr('Search character')),
              subtitle: Text(
                context.tr(
                  'Find one in Characters sources (F-List), then import it',
                ),
              ),
              onTap: () => Navigator.of(context).pop('search'),
            ),
            const Divider(),
            if (others.isEmpty)
              ListTile(title: Text(context.tr('No other characters yet.')))
            else
              for (final StudioCharacter character in others)
                ListTile(
                  leading: const Icon(Icons.pets),
                  title: Text(character.name),
                  subtitle: Text(character.type.label),
                  onTap: () => Navigator.of(context).pop(character.id),
                ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.tr('Cancel')),
        ),
      ],
    ),
  );
  if (picked == null || !context.mounted) return null;
  if (picked is int) {
    final String? relation = await _pickRelationKind(context);
    if (relation == null) return null;
    return (relatedId: picked, relation: relation);
  }
  // New character: the relation is chosen FIRST, before
  // creating/importing/searching, and the finished character
  // is linked with it with no extra steps (§113).
  final String? relation = await _pickRelationKind(context);
  if (relation == null || !context.mounted) return null;
  int? newId;
  switch (picked) {
    case 'create':
      final StudioCharacter? created = await Navigator.of(context)
          .push<StudioCharacter>(
            MaterialPageRoute(
              builder: (context) => const CharacterEditorPage(),
            ),
          );
      newId = created?.id;
    case 'import':
    case 'search':
      final CharacterProfileSyncResult? result = picked == 'import'
          ? await showCharacterProfileSyncDialog(context)
          : await showFListSearchPage(context);
      if (result == null || !context.mounted) return null;
      newId = await repository.insert(
        result.applyTo(StudioCharacter(name: result.name)),
      );
      if (context.mounted) {
        final int downloadId = await recordCharacterDownload(
          context,
          result,
          newId,
        );
        if (context.mounted) {
          showDownloadRecordedSnackBar(
            context,
            message: 'Imported ${result.name} from ${result.source}.',
            category: DownloadCategory.characters,
            downloadId: downloadId,
          );
        }
      }
  }
  if (newId == null || newId == excludeId) return null;
  return (relatedId: newId, relation: relation);
}
