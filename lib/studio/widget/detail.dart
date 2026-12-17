import 'package:e1547/app/app.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/tag/tag.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

/// §495: one character as a complete shareable document —
/// the same shape [Share.chooseDocument] takes, built purely
/// so it is testable without the page.
typedef CharacterDocument = ({
  String title,
  String? subtitle,
  String body,
  List<String> tags,
  List<String> imageUrls,
  String? url,
});

/// §495: the complete character document for Share/Export:
/// every profile field the detail page shows (description,
/// appearance, personality, history, likes/dislikes,
/// inventory, voice, stories/lore/wishes/values/skills,
/// gender/sexuality/pronouns, adopt terms, credits, linked
/// items, books, extra/roleplay/NSFW blocks), its tags and
/// links, and every image (gallery + reference sheet + block
/// images) as the document gallery. [relationships] and
/// [stories] are the loaded relation/story lines the caller
/// fetched; [localImagePaths] maps a local image file name to
/// its resolved absolute path so PDF/EPUB can embed it (an
/// unresolved local image keeps its file name, never drops).
/// NSFW fields travel only when [includeNsfw] — the caller
/// passes the global NSFW switch, like the detail column.
CharacterDocument characterDocument(
  StudioCharacter character, {
  bool includeNsfw = true,
  List<String> relationships = const [],
  List<String> stories = const [],
  Map<String, String> localImagePaths = const {},
  List<String> owners = const [],
  List<String> notes = const [],
  List<String> works = const [],
  List<String> requests = const [],
  List<String> references = const [],
  List<String> extraImages = const [],
}) {
  final List<String> parts = [];
  void section(String title, String body) {
    if (body.trim().isEmpty) return;
    parts.add('## $title\n\n${body.trim()}');
  }

  void lines(String title, List<String> values) {
    final List<String> kept = [
      for (final String value in values)
        if (value.trim().isNotEmpty) value.trim(),
    ];
    if (kept.isEmpty) return;
    parts.add('## $title\n\n${kept.join('\n')}');
  }

  String blocks(List<JournalBlock> value) =>
      StudioNote(title: '', blocks: value).exportBody;

  lines('Details', [
    'Name: ${character.name}',
    'Type: ${character.type.label}',
    if (character.tags.isNotEmpty) 'Tags: ${character.tags.join(', ')}',
    if (character.createdAt.millisecondsSinceEpoch != 0)
      'Created: ${character.createdAt.toIso8601String()}',
    if (character.updatedAt.millisecondsSinceEpoch != 0)
      'Updated: ${character.updatedAt.toIso8601String()}',
    if (character.species.isNotEmpty) 'Species: ${character.species}',
    if (character.franchise != null && character.franchise!.isNotEmpty)
      'Franchise: ${character.franchise}',
    if (character.sourceKind != null && character.sourceKind!.isNotEmpty)
      'Source: ${character.sourceKind}',
    if (character.nicknames.isNotEmpty)
      'Nicknames: ${character.nicknames.join(', ')}',
    if (character.pronouns.isNotEmpty) 'Pronouns: ${character.pronouns}',
    if (character.genderIdentity.trim().isNotEmpty)
      'Gender identity: ${character.genderIdentity.trim()}',
    if (character.sexuality.trim().isNotEmpty)
      'Sexuality: ${character.sexuality.trim()}',
    'Profile source: ${CharacterSource.of(character).label}',
    if (character.tagSource != null && character.tagSource!.isNotEmpty)
      'Tags from: ${character.tagSource}',
  ]);
  section('Description', character.description);
  section('Appearance', character.appearance);
  section('Personality', character.personality);
  section('History / timeline', character.historyTimeline);
  section('Likes / dislikes', character.likesDislikes);
  section('Inventory', character.inventory);
  section('Voice', character.voice);
  section('Stories', character.stories);
  section('Lore', character.lore);
  section('Wishes', character.wishes);
  section('Values', character.values);
  section('Skills', character.skills);
  lines('Relationships', relationships);
  lines('Stories / Fanfics', stories);
  // §511: toda la información vinculada, no solo el perfil:
  // dueño/contactos, notas/journals, works, requests y
  // referencias que nombran a este personaje.
  lines('Owner / contacts', owners);
  if (notes.isNotEmpty)
    parts.add('## Notes / journals\n\n${notes.join('\n\n')}');
  lines('Works / commissions', works);
  lines('Artist requests', requests);
  lines('References', references);
  if (character.isAdoptOrFandomSpecies) {
    lines('Adopt / Fandom Species', [
      if (character.creatorArtist.isNotEmpty)
        'Creator artist: ${character.creatorArtist}',
      if (character.creatorArtistUrl.isNotEmpty)
        'Creator artist link: ${Share.sanitizeUrl(character.creatorArtistUrl)}',
      if (character.speciesUrl.isNotEmpty)
        'Species link: ${Share.sanitizeUrl(character.speciesUrl)}',
    ]);
    section('Terms of use', character.adoptTerms);
  }
  section('Credits / gallery links', character.creditsLinks);
  lines('Linked', [
    for (final CharacterLinkedItem item in character.linkedItems)
      [
        item.kind,
        if (item.title.isNotEmpty) item.title,
        item.ref.startsWith('http') ? Share.sanitizeUrl(item.ref) : item.ref,
        if (item.source.isNotEmpty) '(${item.source})',
      ].join(': '),
  ]);
  lines('Books (EPUB / PDF)', [
    for (final CharacterBookAttachment book in character.bookAttachments)
      '${book.kind.toUpperCase()}: '
          '${book.title.isEmpty ? book.file : book.title}',
  ]);
  section('Extra information', blocks(character.infoBlocks));
  if (character.roleplayEnabled ||
      character.roleplaySkills.isNotEmpty ||
      character.roleplayBlocks.isNotEmpty) {
    lines('Roleplay', [
      if (character.roleplaySystem.isNotEmpty)
        'System: ${character.roleplaySystem}',
      if (character.roleplayCurrency.isNotEmpty)
        'Currency / money: ${character.roleplayCurrency}',
      for (final RoleplaySkill skill in character.roleplaySkills)
        [
          skill.dice.isEmpty ? skill.name : '${skill.name} (${skill.dice})',
          if (skill.description.isNotEmpty) skill.description,
          if (skill.use.isNotEmpty) 'Use: ${skill.use}',
        ].join(' — '),
    ]);
    section('Enemies', character.roleplayEnemies);
    section('Allies', character.roleplayAllies);
    section('Missions', character.roleplayMissions);
    section('Roleplay notes', blocks(character.roleplayBlocks));
  }
  if (includeNsfw && character.isNsfw) {
    section('NSFW fetishes', character.nsfwFetishes);
    section('Genitals', character.nsfwGenitals);
    section('Lewd skills', character.nsfwLewdSkills);
    section('Allowed', character.nsfwAllowed);
    section('Not allowed', character.nsfwNotAllowed);
    section('NSFW notes', blocks(character.nsfwBlocks));
  }
  lines('Links', [
    if (character.tagLink != null && character.tagLink!.isNotEmpty)
      Share.sanitizeUrl(character.tagLink!),
    if (character.creatorArtistUrl.isNotEmpty)
      Share.sanitizeUrl(character.creatorArtistUrl),
    if (character.speciesUrl.isNotEmpty)
      Share.sanitizeUrl(character.speciesUrl),
  ]);

  String resolve(CharacterImage image) =>
      image.isLocal ? (localImagePaths[image.path] ?? image.path) : image.path;
  final List<String> images = {
    // §510/§511: main image first = export cover on top.
    if (character.mainImage != null) resolve(character.mainImage!),
    for (final CharacterImage image in character.images) resolve(image),
    ...extraImages,
    if (character.referenceSheet != null) resolve(character.referenceSheet!),
    ...StudioNote(title: '', blocks: character.infoBlocks).exportImages,
    ...StudioNote(title: '', blocks: character.roleplayBlocks).exportImages,
    if (includeNsfw && character.isNsfw)
      ...StudioNote(title: '', blocks: character.nsfwBlocks).exportImages,
  }.where((image) => image.trim().isNotEmpty).toList();

  final String subtitle = [
    character.type.label,
    if (character.species.isNotEmpty) character.species,
    if (character.franchise != null && character.franchise!.isNotEmpty)
      character.franchise!,
  ].join(' • ');
  final String? tagLink = character.tagLink;
  return (
    title: character.name,
    subtitle: subtitle.isEmpty ? null : subtitle,
    body: parts.join('\n\n'),
    tags: character.tags,
    imageUrls: images,
    url: tagLink != null && tagLink.startsWith('http')
        ? Share.sanitizeUrl(tagLink)
        : null,
  );
}

/// §495: Share/Export one character through the shared
/// document chooser, resolving its relationships, linked
/// stories and local image files first so the document is
/// complete wherever it is opened from (detail or Home).
/// The NSFW fields follow the global NSFW switch, exactly
/// like the detail page's NSFW column.
Future<void> shareOrExportCharacter(
  BuildContext context,
  StudioCharacter character,
  CharacterRepository repository, {
  required bool export,
}) async {
  final bool includeNsfw = !context.read<Settings>().hideNsfwPublished.value;
  // §511: export vacío/toda la información — reload the
  // complete stored character first (a Home/list tile may
  // carry a partial object), then every linked surface.
  final StudioCharacter full = character.id == null
      ? character
      : (await repository.get(character.id!) ?? character);
  if (!context.mounted) return;
  final database = context.read<AppStorage>().sqlite;
  final StudioRepository studio = StudioRepository(database: database);
  final List<String> relationships = full.id == null
      ? const []
      : [
          for (final (StudioCharacter, String) entry
              in await repository.relatedCharacters(full.id!))
            [
              '${entry.$1.name} — ${entry.$2}',
              if (entry.$1.species.isNotEmpty) entry.$1.species,
              if (entry.$1.description.trim().isNotEmpty)
                entry.$1.description.trim(),
            ].join(' • '),
        ];
  final List<CharacterStory> storyRows = full.id == null
      ? const []
      : await repository.storiesForCharacter(full.id!);
  final List<String> stories = [];
  final List<String> extraImages = [];
  for (final CharacterStory story in storyRows) {
    final List<CharacterChapter> chapters = story.id == null
        ? const []
        : await repository.chaptersForStory(story.id!);
    stories.add(
      [
        '### ${story.kind.label}: ${story.title}',
        if (story.author != null && story.author!.isNotEmpty)
          'Author: ${story.author}',
        if (story.synopsis.isNotEmpty) story.synopsis,
        if (story.tags.isNotEmpty) 'Tags: ${story.tags.join(', ')}',
        if (story.sourceUrl != null && story.sourceUrl!.isNotEmpty)
          Share.sanitizeUrl(story.sourceUrl!),
        for (final CharacterChapter chapter in chapters) ...[
          '#### ${chapter.title}',
          if (chapter.body.trim().isNotEmpty) chapter.body.trim(),
        ],
      ].join('\n\n'),
    );
    if (story.cover != null && story.cover!.value.isNotEmpty) {
      extraImages.add(story.cover!.value);
    }
  }
  final List<Contact> contacts = full.id == null
      ? const []
      : (await ContactRepository(database: database).all())
            .where((contact) => contact.characterIds.contains(full.id))
            .toList();
  final List<StudioNote> linkedNotes = full.id == null
      ? const []
      : (await studio.allNotes())
            .where(
              (note) =>
                  note.links.any(
                    (link) =>
                        link.targetType == 'character' &&
                        link.targetId == full.id,
                  ) ||
                  note.blocks.any((block) => block.characterId == full.id),
            )
            .toList();
  final List<StudioWork> works = full.id == null
      ? const []
      : (await studio.allWorks())
            .where(
              (work) =>
                  work.characterId == full.id ||
                  (full.tags.isNotEmpty &&
                      work.characterTag != null &&
                      full.tags.contains(work.characterTag)),
            )
            .toList();
  final List<ArtistRequest> requests = full.id == null
      ? const []
      : (await studio.allArtistRequests())
            .where((request) => request.characterIds.contains(full.id))
            .toList();
  final List<StudioReference> references = (await studio.allReferences())
      .where(
        (reference) =>
            reference.categoryValue == 'character:${full.id}' ||
            reference.categoryValue == '${full.id}' ||
            (full.tags.isNotEmpty &&
                reference.categoryType == StudioReferenceCategory.tag &&
                full.tags.contains(reference.categoryValue)),
      )
      .toList();
  // §531: linked notes export complete and resolved
  // (inline images), never raw local filenames in
  // extraImages.
  for (final StudioReference reference in references) {
    if (reference.path.startsWith('http')) extraImages.add(reference.path);
    if (reference.thumbnailPath != null &&
        reference.thumbnailPath!.startsWith('http')) {
      extraImages.add(reference.thumbnailPath!);
    }
  }
  final Map<String, String> localPaths = {};
  for (final CharacterImage image in [
    ...full.images,
    if (full.referenceSheet != null) full.referenceSheet!,
  ]) {
    if (!image.isLocal || localPaths.containsKey(image.path)) continue;
    final file = await repository.localImageFile(image.path);
    if (file != null) localPaths[image.path] = file.path;
  }
  final String? notesSection = linkedNotes.isEmpty
      ? null
      : await notesExportSection(context, linkedNotes, heading: '');
  if (!context.mounted) return;
  final CharacterDocument document = characterDocument(
    full,
    includeNsfw: includeNsfw,
    relationships: relationships,
    stories: stories,
    localImagePaths: localPaths,
    owners: [
      for (final Contact contact in contacts)
        [
          contact.name,
          contact.categoryLabel,
          for (final ContactMethodEntry method in contact.methods)
            method.displayWithNetwork,
          ...contact.artistPages.map(Share.sanitizeUrl),
        ].join(' — '),
    ],
    notes: [if (notesSection != null) notesSection],
    works: [
      for (final StudioWork work in works)
        [
          '${work.kind.label}: ${work.title}',
          work.status.label,
          if (work.description.isNotEmpty) work.description,
          if (work.tags.isNotEmpty) 'Tags: ${work.tags.join(', ')}',
          ...work.publishedUrls.map(Share.sanitizeUrl),
          if (work.externalUrl.isNotEmpty) Share.sanitizeUrl(work.externalUrl),
        ].join(' — '),
    ],
    requests: [
      for (final ArtistRequest request in requests)
        [
          request.status.label,
          if (request.description.isNotEmpty) request.description,
          if (request.tags.isNotEmpty) request.tags.join(', '),
          ...request.references.map(Share.sanitizeUrl),
          if (request.deliveredLink != null &&
              request.deliveredLink!.isNotEmpty)
            Share.sanitizeUrl(request.deliveredLink!),
        ].join(' — '),
    ],
    references: [
      for (final StudioReference reference in references)
        [
          reference.title,
          reference.kind.label,
          if (reference.note.isNotEmpty) reference.note,
          if (reference.path.startsWith('http'))
            Share.sanitizeUrl(reference.path),
        ].join(' — '),
    ],
    extraImages: extraImages,
  );
  await Share.chooseDocument(
    context,
    export: export,
    title: document.title,
    subtitle: document.subtitle,
    // §511: never an empty export — Details always travels.
    body: document.body.isEmpty
        ? 'Name: ${full.name}\nType: ${full.type.label}'
        : document.body,
    tags: document.tags,
    imageUrls: document.imageUrls,
    url: document.url,
  );
}

/// §495: the "+" Share/Export menu of one character, shared
/// by the detail page and the Fiction Home tiles.
class CharacterShareExportMenu extends StatelessWidget {
  const CharacterShareExportMenu({
    super.key,
    required this.character,
    required this.repository,
  });

  final StudioCharacter character;
  final CharacterRepository repository;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      icon: const Icon(Icons.add),
      tooltip: context.tr('More options'),
      onSelected: (choice) => shareOrExportCharacter(
        context,
        character,
        repository,
        export: choice == 'export',
      ),
      itemBuilder: (context) => [
        Share.popupMenuItem(context: context),
        Share.exportPopupMenuItem(context: context),
      ],
    );
  }
}

/// The detail page of one character: all of its images, its tags and
/// its full profile (stories, lore, wishes, values, skills, gender
/// identity, sexuality, pronouns) and the publication its tags were
/// synced from, if any.
class CharacterDetailPage extends StatefulWidget {
  const CharacterDetailPage({super.key, required this.characterId});

  final int characterId;

  @override
  State<CharacterDetailPage> createState() => _CharacterDetailPageState();
}

class _CharacterDetailPageState extends State<CharacterDetailPage> {
  late final CharacterRepository _repository = CharacterRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late Future<StudioCharacter?> _characterFuture = _repository.get(
    widget.characterId,
  );

  late Future<List<(StudioCharacter, String)>> _relationshipsFuture =
      _repository.relatedCharacters(widget.characterId);

  late Future<List<CharacterStory>> _storiesFuture = _repository
      .storiesForCharacter(widget.characterId);

  int _imagePage = 0;
  final PageController _imageController = PageController();

  /// Character column shown: profile, roleplay or nsfw.
  /// Roleplay and NSFW are their own columns, never stacked
  /// into the main profile column.
  String _column = 'profile';

  bool _syncing = false;

  String? _syncMessage;

  @override
  void initState() {
    super.initState();
    CharacterRepository.version.addListener(_refresh);
  }

  @override
  void dispose() {
    CharacterRepository.version.removeListener(_refresh);
    _imageController.dispose();
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {
      _characterFuture = _repository.get(widget.characterId);
      _relationshipsFuture = _repository.relatedCharacters(widget.characterId);
      _storiesFuture = _repository.storiesForCharacter(widget.characterId);
    });
  }

  /// Adds a relationship from the detail page (same picker as
  /// the editor — see [pickCharacterRelationship]).
  Future<void> _addRelationship(StudioCharacter character) async {
    final ({int relatedId, String relation})? picked =
        await pickCharacterRelationship(
          context,
          _repository,
          excludeId: character.id,
        );
    if (picked == null || !mounted) return;
    await _repository.insertRelationship(
      CharacterRelationship(
        characterId: character.id!,
        relatedCharacterId: picked.relatedId,
        relation: picked.relation,
      ),
    );
    _refresh();
  }

  Future<void> _removeRelationship(
    StudioCharacter character,
    StudioCharacter related,
  ) async {
    await _repository.removeRelationship(character.id!, related.id!);
    _refresh();
  }

  /// Opens the Gallery search for [character]'s [tag] in the
  /// source its tags came from (see [ArtistGalleryPage]): the
  /// character's per-source tags redirect to the Gallery
  /// search for that character with that tag in that source.
  /// Manual tags (or tags with no source) have no gallery to
  /// search, so they stay plain chips.
  void _openTagSearch(StudioCharacter character, String tag) {
    final String? source = character.tagSource;
    if (source == null || source.isEmpty || source == 'manual') return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => ArtistGalleryPage(
          host: source,
          artist: character.name,
          searchTags: tag.replaceAll(' ', '_'),
          pageUrl: character.tagLink ?? 'https://$source/',
        ),
      ),
    );
  }

  Future<void> _openEditor(StudioCharacter character) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => CharacterEditorPage(character: character),
      ),
    );
  }

  Future<void> _confirmDelete(StudioCharacter character) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${character.name}?'),
        content: Text(
          context.tr(
            'This deletes the character and its local images. This cannot be undone.',
          ),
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
      await _repository.delete(character.id!);
      if (mounted) Navigator.of(context).pop();
    }
  }

  Future<void> _syncProfile(StudioCharacter character) async {
    setState(() {
      _syncing = true;
      _syncMessage = null;
    });
    try {
      final CharacterProfileSyncResult? result =
          await showCharacterProfileSyncDialog(context);
      if (!mounted || result == null) return;
      // The dialog already showed a preview and the user
      // confirmed it: apply the imported fields and save.
      await _repository.update(result.applyTo(character));
      if (!mounted) return;
      final int downloadId = await recordCharacterDownload(
        context,
        result,
        character.id!,
      );
      if (!mounted) return;
      setState(() => _syncMessage = 'Profile synced from ${result.source}.');
      showDownloadRecordedSnackBar(
        context,
        message: 'Profile synced from ${result.source}.',
        category: DownloadCategory.characters,
        downloadId: downloadId,
      );
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _syncMessage = e.toString());
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  Future<void> _resync(StudioCharacter character) async {
    final String? link = character.tagLink;
    if (link == null || link.isEmpty) return;
    setState(() {
      _syncing = true;
      _syncMessage = null;
    });
    try {
      final CharacterTagSyncResult result = await syncCharacterTagsFromLink(
        link,
        furAffinityCookie: await furAffinitySessionCookie(context),
      );
      await _repository.update(
        character.copyWith(
          tags: result.tags,
          tagSource: result.source,
          tagLink: result.link,
          tagUpdated: DateTime.now(),
        ),
      );
      if (!mounted) return;
      setState(
        () => _syncMessage =
            'Synced ${result.tags.length} tags from ${result.source}.',
      );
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

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<StudioCharacter?>(
      future: _characterFuture,
      builder: (context, snapshot) {
        final StudioCharacter? character = snapshot.data;
        return Scaffold(
          appBar: TransparentAppBar(
            child: DefaultAppBar(
              title: Text(character?.name ?? 'Character'),
              actions: [
                // §650: like heart in the detail too.
                if (character?.id != null)
                  CharacterLikeButton(characterId: character!.id!),
                if (character != null)
                  CharacterShareExportMenu(
                    character: character,
                    repository: _repository,
                  ),
                if (character != null)
                  IconButton(
                    icon: const Icon(Icons.edit),
                    tooltip: context.tr('Edit character'),
                    onPressed: () => _openEditor(character),
                  ),
                if (character != null)
                  IconButton(
                    icon: const Icon(Icons.delete),
                    tooltip: context.tr('Delete character'),
                    onPressed: () => _confirmDelete(character),
                  ),
              ],
            ),
          ),
          body: switch (snapshot.connectionState) {
            ConnectionState.waiting => const Center(
              child: HexagonalLoadingIndicator(),
            ),
            _ when snapshot.hasError => IconMessage(
              icon: Icon(Icons.warning_amber),
              title: Text(context.tr('Failed to load character')),
            ),
            _ when character == null => IconMessage(
              icon: Icon(Icons.warning_amber),
              title: Text(context.tr('Character not found')),
            ),
            _ => _body(character),
          },
        );
      },
    );
  }

  Widget _body(StudioCharacter character) {
    final CharacterImage? mainImage = character.mainImage;
    // Like the contact detail header: a big circular avatar,
    // the name below it, then the type/category chip — then
    // the sections. The image pager below still shows every
    // image; the avatar is the main one.
    return ValueListenableBuilder<bool>(
      valueListenable: context.read<Settings>().hideNsfwPublished,
      builder: (context, hideNsfw, _) {
        // NSFW off: no NSFW column at all, and a character
        // left on that column falls back to Profile.
        final String column = hideNsfw && _column == 'nsfw'
            ? 'profile'
            : _column;
        return LimitedWidthLayout.builder(
          builder: (context) => ListView(
            padding: LimitedWidthLayout.of(
              context,
            ).padding.add(defaultActionListPadding),
            children: [
              const SizedBox(height: 16),
              Center(
                child: ClipOval(
                  child: SizedBox(
                    width: 100,
                    height: 100,
                    child: mainImage == null
                        ? ColoredBox(
                            color: Theme.of(
                              context,
                            ).colorScheme.surfaceContainerHighest,
                            child: const Icon(Icons.pets, size: 48),
                          )
                        : CharacterImageView(
                            repository: _repository,
                            image: mainImage,
                            interactive: true,
                          ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(
                  character.name,
                  style: Theme.of(context).textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  Chip(label: Text(character.type.label)),
                  if (character.franchise != null &&
                      character.franchise!.isNotEmpty)
                    Chip(label: Text(character.franchise!)),
                  if (character.sourceKind != null &&
                      character.sourceKind!.isNotEmpty)
                    Chip(label: Text(character.sourceKind!)),
                  if (character.species.isNotEmpty)
                    Chip(label: Text(character.species)),
                  if (character.pronouns.isNotEmpty)
                    Chip(label: Text(character.pronouns)),
                  if (character.type == CharacterType.roleplay &&
                      character.roleplaySystem.isNotEmpty)
                    Chip(label: Text('System: ${character.roleplaySystem}')),
                ],
              ),
              if (character.nicknames.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final String nickname in character.nicknames)
                      Chip(
                        avatar: const Icon(Icons.alternate_email, size: 16),
                        label: Text(nickname),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              if (character.images.isNotEmpty) ...[
                SizedBox(
                  height: 320,
                  child: SidewaysPageScope(
                    controller: _imageController,
                    child: PageView.builder(
                      controller: _imageController,
                      itemCount: character.images.length,
                      onPageChanged: (index) =>
                          setState(() => _imagePage = index),
                      itemBuilder: (context, index) => ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: CharacterImageView(
                          repository: _repository,
                          image: character.images[index],
                          interactive: true,
                        ),
                      ),
                    ),
                  ),
                ),
                if (character.images.length > 1) ...[
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (int i = 0; i < character.images.length; i++)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: Icon(
                            Icons.circle,
                            size: 8,
                            color: i == _imagePage
                                ? Theme.of(context).colorScheme.primary
                                : Theme.of(context).colorScheme.outline,
                          ),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 16),
              ],
              // With the global NSFW switch off the NSFW column
              // button does not appear at all (Okami 2026-12-12);
              // Profile/Roleplay stay, and turning NSFW back on
              // brings the button back.
              if (character.roleplayEnabled ||
                  (character.isNsfw && !hideNsfw)) ...[
                const SizedBox(height: 16),
                SegmentedButton<String>(
                  segments: [
                    ButtonSegment(
                      value: 'profile',
                      icon: Icon(Icons.person),
                      label: Text(context.tr('Profile')),
                    ),
                    if (character.roleplayEnabled)
                      const ButtonSegment(
                        value: 'roleplay',
                        icon: Icon(Icons.casino),
                        label: Text('Roleplay'),
                      ),
                    if (character.isNsfw && !hideNsfw)
                      const ButtonSegment(
                        value: 'nsfw',
                        icon: Icon(Icons.lock),
                        label: Text('NSFW'),
                      ),
                  ],
                  selected: {column},
                  onSelectionChanged: (selection) =>
                      setState(() => _column = selection.single),
                ),
              ],
              if (column == 'profile') ...[
                if (character.isAdoptOrFandomSpecies) ...[
                  const SizedBox(height: 16),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            context.tr('Adopt / Fandom Species'),
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          if (character.creatorArtist.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text('Creator artist: ${character.creatorArtist}'),
                          ],
                          if (character.creatorArtistUrl.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                              onPressed: () =>
                                  launch(character.creatorArtistUrl),
                              icon: const Icon(Icons.open_in_new),
                              label: Text(context.tr('Creator artist link')),
                            ),
                          ],
                          if (character.speciesUrl.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                              onPressed: () => launch(character.speciesUrl),
                              icon: const Icon(Icons.open_in_new),
                              label: Text(context.tr('Species link')),
                            ),
                          ],
                          if (character.adoptTerms.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            Text(
                              context.tr('Terms of use'),
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 4),
                            Text(character.adoptTerms),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
                if (character.referenceSheet != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    context.tr('Reference Sheet'),
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: CharacterImageView(
                      repository: _repository,
                      image: character.referenceSheet!,
                      interactive: true,
                    ),
                  ),
                ],
                if (character.tags.isNotEmpty) ...[
                  Text(
                    context.tr('Tags'),
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final String tag in character.tags)
                        if (character.tagSource != null &&
                            character.tagSource != 'manual')
                          ActionChip(
                            label: Text(tag.replaceAll('_', ' ')),
                            tooltip:
                                'Search ${tag.replaceAll('_', ' ')} on '
                                '${character.tagSource}',
                            visualDensity: VisualDensity.compact,
                            onPressed: () => _openTagSearch(character, tag),
                          )
                        else
                          Chip(
                            label: Text(tag.replaceAll('_', ' ')),
                            visualDensity: VisualDensity.compact,
                          ),
                    ],
                  ),
                  if (character.tagSource != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        character.tagSource == 'manual'
                            ? 'Tags added by hand.'
                            : 'Tags from ${character.tagSource}'
                                  '${character.tagUpdated != null ? ' — synced ${character.tagUpdated!.toLocal().toString().split('.').first}' : ''}. '
                                  'Tap a tag to search it in the gallery.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                ],
                if (character.description.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  _section('Description', character.description),
                ],
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        context.tr('Relationships'),
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () => _addRelationship(character),
                      icon: const Icon(Icons.add),
                      label: Text(context.tr('Add relationship')),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                FutureBuilder<List<(StudioCharacter, String)>>(
                  future: _relationshipsFuture,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const LinearProgressIndicator();
                    }
                    final List<(StudioCharacter, String)> related =
                        snapshot.data ?? const [];
                    if (related.isEmpty) {
                      return Text(context.tr('No relationships yet.'));
                    }
                    return Column(
                      children: [
                        for (final (StudioCharacter, String) entry in related)
                          Card(
                            child: ListTile(
                              leading: entry.$1.mainImage == null
                                  ? const Icon(Icons.pets)
                                  : ClipRRect(
                                      borderRadius: BorderRadius.circular(8),
                                      child: CharacterImageView(
                                        repository: _repository,
                                        image: entry.$1.mainImage!,
                                        width: 48,
                                        height: 48,
                                      ),
                                    ),
                              title: Text(entry.$1.name),
                              subtitle: Text(entry.$2),
                              trailing: IconButton(
                                icon: const Icon(Icons.close),
                                tooltip: context.tr('Remove relationship'),
                                onPressed: () =>
                                    _removeRelationship(character, entry.$1),
                              ),
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (context) => CharacterDetailPage(
                                    characterId: entry.$1.id!,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
                _richSection('Stories', character.stories),
                _richSection('Lore', character.lore),
                _richSection('Wishes', character.wishes),
                _richSection('Values', character.values),
                _richSection('Skills', character.skills),
                if (character.genderIdentity.trim().isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(
                    context.tr('Gender identity'),
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    children: [
                      TagCard(
                        tag: customHostNormalizeTag(character.genderIdentity),
                        label: character.genderIdentity.trim(),
                        category: TagCategory.gender.name,
                        searchTag:
                            'gender:${customHostNormalizeTag(character.genderIdentity)}',
                        aboutOnTap: true,
                      ),
                    ],
                  ),
                ],
                if (character.sexuality.trim().isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(
                    context.tr('Sexuality'),
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    children: [
                      TagCard(
                        tag: customHostNormalizeTag(character.sexuality),
                        label: character.sexuality.trim(),
                        category: TagCategory.sexuality.name,
                        searchTag:
                            'sexuality:${customHostNormalizeTag(character.sexuality)}',
                        aboutOnTap: true,
                      ),
                    ],
                  ),
                ],
                if (character.tagLink != null &&
                    character.tagLink!.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            context.tr('Linked publication'),
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            character.tagLink!,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (_syncMessage != null) ...[
                            const SizedBox(height: 8),
                            Text(_syncMessage!),
                          ],
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              FilledButton.tonalIcon(
                                onPressed: () => launch(character.tagLink!),
                                icon: const Icon(Icons.open_in_new),
                                label: Text(context.tr('View')),
                              ),
                              const SizedBox(width: 8),
                              FilledButton.tonalIcon(
                                onPressed: _syncing
                                    ? null
                                    : () => _resync(character),
                                icon: const Icon(Icons.sync),
                                label: Text(
                                  _syncing ? 'Syncing…' : 'Sync tags again',
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                _characterStoriesSection(character),
                const SizedBox(height: 16),
                _linkedSection(character),
              ],
              if (column == 'roleplay' && character.roleplayEnabled) ...[
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'Roleplay',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        if (character.roleplaySystem.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text('System: ${character.roleplaySystem}'),
                        ],
                        if (character.roleplayCurrency.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            'Currency / money: ${character.roleplayCurrency}',
                          ),
                        ],
                        if (character.roleplaySkills.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Text(
                            context.tr('Skills'),
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          for (final RoleplaySkill skill
                              in character.roleplaySkills) ...[
                            const SizedBox(height: 8),
                            Text(
                              skill.dice.isEmpty
                                  ? skill.name
                                  : '${skill.name} (${skill.dice})',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            if (skill.description.isNotEmpty)
                              Text(skill.description),
                            if (skill.use.isNotEmpty) Text('Use: ${skill.use}'),
                          ],
                        ],
                        if (character.roleplayEnemies.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Text(
                            context.tr('Enemies'),
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          Text(character.roleplayEnemies),
                        ],
                        if (character.roleplayAllies.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Text(
                            context.tr('Allies'),
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          Text(character.roleplayAllies),
                        ],
                        if (character.roleplayMissions.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Text(
                            context.tr('Missions'),
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          Text(character.roleplayMissions),
                        ],
                        if (character.roleplayBlocks.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          BlockListView(
                            blocks: character.roleplayBlocks,
                            shrinkWrap: true,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
              if (column == 'profile' && character.appearance.isNotEmpty) ...[
                const SizedBox(height: 16),
                _section('Appearance', character.appearance),
              ],
              if (column == 'profile' &&
                  character.historyTimeline.isNotEmpty) ...[
                const SizedBox(height: 16),
                _section('History / timeline', character.historyTimeline),
              ],
              if (column == 'profile' && character.personality.isNotEmpty) ...[
                const SizedBox(height: 16),
                _section('Personality', character.personality),
              ],
              if (column == 'profile' &&
                  character.likesDislikes.isNotEmpty) ...[
                const SizedBox(height: 16),
                _section('Likes / dislikes', character.likesDislikes),
              ],
              if (column == 'profile' && character.inventory.isNotEmpty) ...[
                const SizedBox(height: 16),
                _section('Inventory', character.inventory),
              ],
              if (column == 'profile' && character.voice.isNotEmpty) ...[
                const SizedBox(height: 16),
                _section('Voice', character.voice),
              ],
              if (column == 'profile' && character.creditsLinks.isNotEmpty) ...[
                const SizedBox(height: 16),
                _section('Credits / gallery links', character.creditsLinks),
              ],
              if (column == 'nsfw' && character.isNsfw)
                ValueListenableBuilder<bool>(
                  valueListenable: context.read<Settings>().hideNsfwPublished,
                  builder: (context, hideNsfw, _) {
                    if (hideNsfw) return const SizedBox.shrink();
                    return Card(
                      margin: const EdgeInsets.only(top: 16),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text(
                              'NSFW',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 8),
                            FilledButton.icon(
                              onPressed: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (context) => KinkCompatibilityPage(
                                    character: character,
                                    repository: _repository,
                                  ),
                                ),
                              ),
                              icon: const Icon(Icons.favorite),
                              label: Text(context.tr('Kink compatibility')),
                            ),
                            if (character.nsfwFetishes.isNotEmpty)
                              _KinkTagGroups(
                                groups: parseKinkGroups(character.nsfwFetishes),
                              ),
                            if (character.nsfwGenitals.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              Text(
                                context.tr('Genitals'),
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                              Text(character.nsfwGenitals),
                            ],
                            if (character.nsfwLewdSkills.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              Text(
                                context.tr('Lewd skills'),
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                              Text(character.nsfwLewdSkills),
                            ],
                            if (character.nsfwAllowed.isNotEmpty)
                              _KinkTagGroups(
                                groups: {
                                  'Allowed': parseKinkNames(
                                    character.nsfwAllowed,
                                  ),
                                },
                              ),
                            if (character.nsfwNotAllowed.isNotEmpty)
                              _KinkTagGroups(
                                groups: {
                                  'Not allowed': parseKinkNames(
                                    character.nsfwNotAllowed,
                                  ),
                                },
                              ),
                            if (character.nsfwBlocks.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              BlockListView(
                                blocks: character.nsfwBlocks,
                                shrinkWrap: true,
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                ),
              if (column == 'profile') ...[
                if (character.infoBlocks.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(
                    context.tr('Extra information'),
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  BlockListView(blocks: character.infoBlocks, shrinkWrap: true),
                ],
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          context.tr('Books (EPUB / PDF)'),
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          context.tr(
                            'EPUB imports its content into lore; PDF is only attached and opens in the external viewer.',
                          ),
                        ),
                        for (final CharacterBookAttachment book
                            in character.bookAttachments) ...[
                          const SizedBox(height: 8),
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              book.isPdf ? Icons.picture_as_pdf : Icons.book,
                            ),
                            title: Text(
                              book.title.isEmpty ? book.file : book.title,
                            ),
                            subtitle: Text(book.kind.toUpperCase()),
                            trailing: IconButton(
                              icon: const Icon(Icons.open_in_new),
                              tooltip: book.isPdf
                                  ? 'Open PDF'
                                  : 'Open EPUB file',
                              onPressed: () =>
                                  openStoredBook(context, book.file),
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        FilledButton.tonalIcon(
                          onPressed: () async {
                            final bool done = await attachBookToCharacter(
                              context,
                              character,
                            );
                            if (done && mounted) _refresh();
                          },
                          icon: const Icon(Icons.book),
                          label: Text(context.tr('Import EPUB / PDF')),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          context.tr('Profile sync'),
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          context.tr(
                            'Import safe profile fields from an F-List profile link, a public D&D Beyond sheet or a shared Kiln sheet — preview first.',
                          ),
                        ),
                        if (_syncMessage != null) ...[
                          const SizedBox(height: 8),
                          Text(_syncMessage!),
                        ],
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            FilledButton.tonalIcon(
                              onPressed: _syncing
                                  ? null
                                  : () => _syncProfile(character),
                              icon: const Icon(Icons.sync),
                              label: Text(
                                _syncing ? 'Syncing…' : 'Sync profile',
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 24),
              if (character.id != null)
                AttachmentSection(
                  ownerKind: AttachmentOwner.character,
                  ownerId: '${character.id}',
                ),
              const SizedBox(height: 16),
            ],
          ),
        );
      },
    );
  }

  StudioRepository get _studioRepository =>
      StudioRepository(database: context.read<AppStorage>().sqlite);

  /// Linked wikis/files/posts/pools/comics/Creator works
  /// (Okami 2026-12-12 §115), grid in the profile.
  Widget _linkedSection(StudioCharacter character) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                context.tr('Linked'),
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            FilledButton.tonalIcon(
              onPressed: () => _addLinked(character),
              icon: const Icon(Icons.add_link),
              label: Text(context.tr('Link')),
            ),
          ],
        ),
        const SizedBox(height: 8),
        FutureBuilder<(List<LoreEntry>, List<StudioWork>)>(
          future: () async {
            final List<LoreEntry> lore = await _studioRepository
                .allLoreEntries();
            final List<StudioWork> works = await _studioRepository.allWorks();
            return (
              lore
                  .where(
                    (entry) => entry.linkedEntities.any(
                      (entity) =>
                          entity.type == 'character' &&
                          entity.id == character.id,
                    ),
                  )
                  .toList(),
              works.where((work) => work.characterId == character.id).toList(),
            );
          }(),
          builder: (context, snapshot) {
            final List<LoreEntry> wikis = snapshot.data?.$1 ?? const [];
            final List<StudioWork> works = snapshot.data?.$2 ?? const [];
            if (wikis.isEmpty &&
                works.isEmpty &&
                character.linkedItems.isEmpty) {
              return Text(
                context.tr(
                  'No wikis, files, posts, pools, comics or Creator works linked yet.',
                ),
              );
            }
            Widget tile(
              IconData icon,
              String title,
              String kind,
              VoidCallback onTap,
            ) => Card(
              child: InkWell(
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(icon),
                      const SizedBox(height: 4),
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                      ),
                      Text(kind, style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ),
                ),
              ),
            );
            return GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                for (final LoreEntry entry in wikis)
                  tile(
                    Icons.menu_book,
                    entry.title,
                    'Wiki',
                    () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (context) =>
                            LoreEntryDetailPage(entryId: entry.id!),
                      ),
                    ),
                  ),
                for (final StudioWork work in works)
                  tile(
                    Icons.work,
                    work.title,
                    work.kind.label,
                    () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (context) => WorkDetailPage(workId: work.id!),
                      ),
                    ),
                  ),
                for (final CharacterLinkedItem item in character.linkedItems)
                  tile(
                    switch (item.kind) {
                      'file' => Icons.attach_file,
                      'pool' => Icons.collections,
                      'comic' => Icons.auto_stories,
                      _ => Icons.image,
                    },
                    item.title.isEmpty ? item.ref : item.title,
                    item.source.isEmpty
                        ? item.kind
                        : '${item.kind} · ${linkToDisplay(item.source)}',
                    () => _openLinked(item),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  String _hostKey(String value) => value
      .toLowerCase()
      .replaceFirst(RegExp(r'^https?://'), '')
      .replaceFirst(RegExp(r'^www\.'), '')
      .split('/')
      .first;

  /// Identity for a linked post/pool (§127): the exact
  /// account chosen for the search, else any identity on
  /// the item's source host (pasted link's own host).
  Future<Identity?> _identityForLinked(CharacterLinkedItem item) async {
    final IdentityClient identities = context.read<IdentityClient>();
    if (item.identityId != null) {
      final Identity? exact = await identities.getOrNull(item.identityId!);
      if (exact != null) return exact;
    }
    if (item.source.isEmpty) return null;
    final String wanted = _hostKey(item.source);
    for (final Identity identity in await identities.all()) {
      if (_hostKey(identity.host) == wanted) return identity;
    }
    return null;
  }

  Future<void> _openLinked(CharacterLinkedItem item) async {
    switch (item.kind) {
      case 'file':
        openStoredBook(context, item.ref);
      case 'comic':
        Navigator.of(context).push(
          MaterialPageRoute(builder: (context) => const CreatorComicsPage()),
        );
      default:
        // Linked search / pasted link (§127): select its
        // exact source first, then search there. Items
        // linked before §127 keep the old active-source
        // search.
        final Identity? identity = await _identityForLinked(item);
        if (!mounted) return;
        if (identity == null) {
          if (item.source.isNotEmpty) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'That source (${linkToDisplay(item.source)}) is '
                  'not configured anymore. Add it in Accounts to '
                  'open this link.',
                ),
              ),
            );
            return;
          }
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (context) => item.kind == 'pool' && item.isSearch
                  ? PoolsPage(search: PoolParams(name: item.ref))
                  : PostsPage(params: PostParams(tags: item.ref)),
            ),
          );
          return;
        }
        await context.read<IdentityClient>().activate(identity.id);
        if (!mounted) return;
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (context) => TagGallerySearchPage(
              identity: identity,
              tag: item.ref,
              rawQuery: !item.isSearch,
              // Linked pool search (§128) goes to the
              // source's Pools search, not normal search;
              // a pasted pool link keeps its exact source.
              pools: item.kind == 'pool' && item.isSearch,
            ),
          ),
        );
    }
  }

  Future<void> _saveLinked(
    StudioCharacter character,
    CharacterLinkedItem item,
  ) async {
    if (character.linkedItems.contains(item)) return;
    await _repository.update(
      character.copyWith(linkedItems: [...character.linkedItems, item]),
    );
    _refresh();
  }

  Future<void> _addLinked(StudioCharacter character) async {
    final String? choice = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(context.tr('Link to character')),
        children: [
          for (final (String value, IconData icon, String label) in const [
            ('wiki', Icons.menu_book, 'Wiki (existing, create or import)'),
            ('file', Icons.attach_file, 'File (attach)'),
            ('post', Icons.image, 'Post (paste link or search by tag)'),
            ('pool', Icons.collections, 'Pool (paste link or search by tag)'),
            ('comic', Icons.auto_stories, 'Comic (Creator / Fiction)'),
            ('work', Icons.work, 'Creator work'),
          ])
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(value),
              child: ListTile(leading: Icon(icon), title: Text(label)),
            ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    switch (choice) {
      case 'wiki':
        await _linkWiki(character);
      case 'file':
        await _linkFile(character);
      case 'post':
      case 'pool':
        await _linkPostOrPool(character, choice);
      case 'comic':
        await _linkComic(character);
      case 'work':
        await _linkWork(character);
    }
  }

  Future<void> _linkWiki(StudioCharacter character) async {
    final List<LoreEntry> entries = await _studioRepository.allLoreEntries();
    if (!mounted) return;
    final Object? picked = await showDialog<Object>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('Link wiki')),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(
                leading: const Icon(Icons.create),
                title: Text(context.tr('Create wiki entry')),
                onTap: () => Navigator.of(context).pop('create'),
              ),
              ListTile(
                leading: const Icon(Icons.download),
                title: Text(context.tr('Import new wiki')),
                subtitle: Text(
                  context.tr(
                    'Search the Feeds / Gallery wikis or paste a link',
                  ),
                ),
                onTap: () => Navigator.of(context).pop('import'),
              ),
              ListTile(
                leading: const Icon(Icons.link),
                title: Text(context.tr('Add wiki link')),
                subtitle: Text(context.tr('Title and URL of an external wiki')),
                onTap: () => Navigator.of(context).pop('link'),
              ),
              const Divider(),
              for (final LoreEntry entry in entries)
                ListTile(
                  leading: const Icon(Icons.menu_book),
                  title: Text(entry.title),
                  subtitle: Text(entry.source.label),
                  onTap: () => Navigator.of(context).pop(entry.id),
                ),
            ],
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    LoreEntry? entry;
    if (picked == 'create') {
      final Set<int?> before = entries.map((e) => e.id).toSet();
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (context) => const LoreEntryEditorPage()),
      );
      if (!mounted) return;
      entry = (await _studioRepository.allLoreEntries())
          .where((e) => !before.contains(e.id))
          .firstOrNull;
      if (entry == null) return;
    } else if (picked == 'import' || picked == 'link') {
      // Import a new wiki (Okami 2026-12-12 §122): search the
      // Feeds/Gallery wikis or paste a link; the imported
      // entry is linked here, reusing an already-imported
      // entry with the same source URL instead of duplicating.
      final (LoreEntry, bool)? imported = picked == 'import'
          ? await showWikiImportDialog(context, initialQuery: character.name)
          : await showWikiLinkDialog(context);
      if (imported == null || !mounted) return;
      entry = entries
          .where(
            (e) =>
                (imported.$1.sourceUrl?.isNotEmpty ?? false) &&
                e.sourceUrl == imported.$1.sourceUrl,
          )
          .firstOrNull;
      if (entry == null) {
        final int id = await _studioRepository.insertLoreEntry(imported.$1);
        await ContentMarks.instance.setElementNsfw('lore:$id', imported.$2);
        await _studioRepository.setFeedMarkFields(
          'lore:$id',
          nsfw: imported.$2,
          title: imported.$1.title,
        );
        entry = await _studioRepository.getLoreEntry(id);
      }
      if (entry == null || !mounted) return;
    } else {
      entry = await _studioRepository.getLoreEntry(picked as int);
      if (entry == null) return;
    }
    final LoreLinkedEntity entity = LoreLinkedEntity(
      type: 'character',
      id: character.id,
    );
    if (!entry.linkedEntities.contains(entity)) {
      await _studioRepository.updateLoreEntry(
        entry.copyWith(linkedEntities: [...entry.linkedEntities, entity]),
      );
    }
    _refresh();
  }

  Future<void> _linkFile(StudioCharacter character) async {
    final FilePickerResult? result;
    try {
      result = await FilePicker.platform.pickFiles(withData: true);
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not pick a file: $error')),
        );
      }
      return;
    }
    final PlatformFile? picked = result?.files.firstOrNull;
    if (picked?.bytes == null) return;
    final String stored = await storeBookFile(picked!.bytes!, picked.name);
    await _saveLinked(
      character,
      CharacterLinkedItem(kind: 'file', ref: stored, title: picked.name),
    );
  }

  Future<void> _linkPostOrPool(StudioCharacter character, String kind) async {
    final TextEditingController controller = TextEditingController();
    final String? link = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(kind == 'pool' ? 'Link pool' : 'Link post'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: controller,
              decoration: const InputDecoration(
                labelText: 'Post / pool link',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () => Navigator.of(context).pop('search'),
              icon: const Icon(Icons.search),
              label: Text(context.tr('Search by character tag')),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: Text(context.tr('Link')),
          ),
        ],
      ),
    );
    if (link == null || link.isEmpty || !mounted) return;
    if (link == 'search') {
      // Linked search (§127): choose the Gallery source
      // first (same selector as §126, F-List first); the
      // linked search belongs to that source and opens
      // there with it selected.
      final Identity? identity = await pickGallerySourceIdentity(
        context,
        title: kind == 'pool'
            ? 'Search pools in Gallery'
            : 'Search posts in Gallery',
        // Linked pool (§128): only sources with a pool
        // search; post keeps every Gallery source (§127).
        poolsOnly: kind == 'pool',
      );
      if (identity == null || !mounted) return;
      final String tag = character.tags.isNotEmpty
          ? character.tags.first
          : customHostNormalizeTag(character.name);
      final CharacterLinkedItem item = CharacterLinkedItem(
        kind: kind,
        ref: tag,
        title: '$tag · ${linkToDisplay(identity.host)}',
        source: identity.host,
        identityId: identity.id,
      );
      await _saveLinked(character, item);
      if (!mounted) return;
      await _openLinked(item);
      return;
    }
    // Pasted link keeps its exact source (§127).
    final Uri? uri = Uri.tryParse(link);
    await _saveLinked(
      character,
      CharacterLinkedItem(
        kind: kind,
        ref: link,
        title: link,
        source: (uri?.host.isNotEmpty ?? false) ? uri!.host : '',
      ),
    );
  }

  Future<void> _linkComic(StudioCharacter character) async {
    final List<CreatorComic> comics = await CreatorComicsStore.all();
    if (!mounted) return;
    String query = '';
    final String? picked = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(context.tr('Link comic')),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView(
              shrinkWrap: true,
              children: [
                ListTile(
                  leading: const Icon(Icons.create),
                  title: Text(context.tr('Create / import comic')),
                  onTap: () => Navigator.of(context).pop('create'),
                ),
                TextField(
                  decoration: InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: context.tr('Search comics'),
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (value) =>
                      setDialogState(() => query = value.trim().toLowerCase()),
                ),
                const Divider(),
                for (final CreatorComic comic in comics.where(
                  (comic) =>
                      query.isEmpty ||
                      comic.title.toLowerCase().contains(query),
                ))
                  ListTile(
                    leading: const Icon(Icons.auto_stories),
                    title: Text(comic.title),
                    subtitle: Text(comic.scope),
                    onTap: () => Navigator.of(context).pop(comic.id),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    if (picked == 'create') {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) => const CreatorComicsPage(autoAdd: true),
        ),
      );
      return;
    }
    final CreatorComic comic = comics.firstWhere((c) => c.id == picked);
    await _saveLinked(
      character,
      CharacterLinkedItem(kind: 'comic', ref: comic.id, title: comic.title),
    );
  }

  Future<void> _linkWork(StudioCharacter character) async {
    final List<StudioWork> works = await _studioRepository.allWorks();
    if (!mounted) return;
    final int? picked = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('Link Creator work')),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(
                leading: const Icon(Icons.create),
                title: Text(context.tr('Create Creator work')),
                subtitle: Text(context.tr('Linked to this character')),
                onTap: () => Navigator.of(context).pop(-1),
              ),
              const Divider(),
              if (works.isEmpty)
                ListTile(title: Text(context.tr('No Creator works yet.')))
              else
                for (final StudioWork work in works)
                  ListTile(
                    leading: const Icon(Icons.work),
                    title: Text(work.title),
                    subtitle: Text(work.kind.label),
                    onTap: () => Navigator.of(context).pop(work.id),
                  ),
            ],
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    if (picked == -1) {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) => WorkEditorPage(
            work: StudioWork(title: '', characterId: character.id),
          ),
        ),
      );
      _refresh();
      return;
    }
    final StudioWork work = works.firstWhere((w) => w.id == picked);
    if (work.characterId != character.id) {
      await _studioRepository.updateWork(
        work.copyWith(characterId: character.id),
      );
    }
    _refresh();
  }

  /// Add story/fanfic (Okami 2026-12-12 §114): pick an
  /// existing story/fanfic to link, or create, search or
  /// import one (the §87 Link/Search import); the result is
  /// linked to this character's cast with no duplicates
  /// (`addToCast` is a no-op when already linked).
  Future<void> _addStory(
    StudioCharacter character,
    CharacterStoryKind kind,
    bool media,
  ) async {
    final List<CharacterStory> all = await _repository.allStories();
    final List<CharacterStory> linked = await _repository.storiesForCharacter(
      character.id!,
    );
    final Set<int?> linkedIds = linked.map((story) => story.id).toSet();
    final List<CharacterStory> existing = all
        .where((story) => story.kind == kind && !linkedIds.contains(story.id))
        .toList();
    if (!mounted) return;
    final Object? picked = await showDialog<Object>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(media ? 'Add fanfic' : 'Add story'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(
                leading: const Icon(Icons.create),
                title: Text(media ? 'Create fanfic' : 'Create story'),
                onTap: () => Navigator.of(context).pop('create'),
              ),
              ListTile(
                leading: const Icon(Icons.search),
                title: Text(media ? 'Search fanfic' : 'Search story'),
                subtitle: Text(context.tr('By title, author or tag')),
                onTap: () => Navigator.of(context).pop('search'),
              ),
              ListTile(
                leading: const Icon(Icons.download),
                title: Text(media ? 'Import fanfic' : 'Import story'),
                subtitle: Text(context.tr('From a link')),
                onTap: () => Navigator.of(context).pop('import'),
              ),
              const Divider(),
              if (existing.isEmpty)
                ListTile(
                  title: Text(
                    media
                        ? 'No other fanfics created yet.'
                        : 'No other stories created yet.',
                  ),
                )
              else
                for (final CharacterStory story in existing)
                  ListTile(
                    leading: const Icon(Icons.menu_book),
                    title: Text(story.title),
                    subtitle: Text(story.kind.label),
                    onTap: () => Navigator.of(context).pop(story.id),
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
    if (picked == null || !mounted) return;
    int? storyId;
    switch (picked) {
      case final int id:
        storyId = id;
      case 'create':
        final CharacterStory? saved = await showStoryEditDialog(
          context,
          initialKind: kind,
        );
        if (saved == null || !mounted) return;
        storyId = await _repository.insertStory(saved);
      case 'search':
        storyId = await showFanficImportDialog(context, initialSearch: true);
      case 'import':
        storyId = await showFanficImportDialog(context);
    }
    if (storyId == null || !mounted) return;
    await _repository.addToCast(storyId, character.id!);
    _refresh();
  }

  /// Stories for the first three categories, Fanfics for
  /// Media Characters (Okami, 2026-12-07): stories whose
  /// cast includes this character, filtered by kind.
  Widget _characterStoriesSection(StudioCharacter character) {
    final bool media = CharacterSection.of(character).isMedia;
    final CharacterStoryKind kind = media
        ? CharacterStoryKind.fanfic
        : CharacterStoryKind.story;
    final String title = media ? 'Fanfics' : 'Stories';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            FilledButton.tonalIcon(
              onPressed: () => _addStory(character, kind, media),
              icon: const Icon(Icons.add),
              label: Text(media ? 'Add fanfic' : 'Add story'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        FutureBuilder<List<CharacterStory>>(
          future: _storiesFuture,
          builder: (context, snapshot) {
            final List<CharacterStory> stories = (snapshot.data ?? const [])
                .where((story) => story.kind == kind)
                .toList();
            if (stories.isEmpty) {
              return Text(
                media
                    ? 'No fanfics with this character yet.'
                    : 'No stories with this character yet.',
              );
            }
            return Column(
              children: [
                for (final CharacterStory story in stories)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.menu_book),
                      title: Text(story.title),
                      subtitle: Text(
                        story.synopsis.isEmpty
                            ? story.kind.label
                            : story.synopsis,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (context) =>
                              StoryDetailPage(storyId: story.id!),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _section(String title, String body) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
      const SizedBox(height: 4),
      Text(body),
    ],
  );

  Widget _richSection(String title, String body) {
    if (body.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: _section(title, body),
    );
  }
}

/// Kinks as tag-style chips grouped Fave/Yes/Maybe/No
/// (Okami 2026-12-12 §112), imported or manual — never
/// running text. Tapping a kink searches it: F-List syntax
/// `custom_fetish:(…)` (About with Block/Subscribe/Save)
/// on F-List, the normalized tag on other Gallery sources.
class _KinkTagGroups extends StatelessWidget {
  const _KinkTagGroups({required this.groups});

  final Map<String, List<String>> groups;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final MapEntry(key: group, value: kinks) in groups.entries)
          if (kinks.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(group, style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Wrap(
              children: [
                for (final String kink in kinks)
                  TagCard(
                    tag: customHostNormalizeTag(kink),
                    label: kink,
                    category: TagCategory.general.name,
                    // About always (§126): Block/Subscribe
                    // plus Search in Gallery, which adapts
                    // the kink per chosen source.
                    searchTag: 'custom_fetish:($kink)',
                    aboutOnTap: true,
                  ),
              ],
            ),
          ],
      ],
    );
  }
}
