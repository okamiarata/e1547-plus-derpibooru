import 'package:e1547/app/app.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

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
        content: const Text(
          'This deletes the character and its local images. '
          'This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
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
      setState(() => _syncMessage = 'Profile synced from ${result.source}.');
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
                if (character != null)
                  IconButton(
                    icon: const Icon(Icons.edit),
                    tooltip: 'Edit character',
                    onPressed: () => _openEditor(character),
                  ),
                if (character != null)
                  IconButton(
                    icon: const Icon(Icons.delete),
                    tooltip: 'Delete character',
                    onPressed: () => _confirmDelete(character),
                  ),
              ],
            ),
          ),
          body: switch (snapshot.connectionState) {
            ConnectionState.waiting => const Center(
              child: HexagonalLoadingIndicator(),
            ),
            _ when snapshot.hasError => const IconMessage(
              icon: Icon(Icons.warning_amber),
              title: Text('Failed to load character'),
            ),
            _ when character == null => const IconMessage(
              icon: Icon(Icons.warning_amber),
              title: Text('Character not found'),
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
              child: PageView.builder(
                itemCount: character.images.length,
                onPageChanged: (index) => setState(() => _imagePage = index),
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
          if (character.roleplayEnabled || character.isNsfw) ...[
            const SizedBox(height: 16),
            SegmentedButton<String>(
              segments: [
                const ButtonSegment(
                  value: 'profile',
                  icon: Icon(Icons.person),
                  label: Text('Profile'),
                ),
                if (character.roleplayEnabled)
                  const ButtonSegment(
                    value: 'roleplay',
                    icon: Icon(Icons.casino),
                    label: Text('Roleplay'),
                  ),
                if (character.isNsfw)
                  const ButtonSegment(
                    value: 'nsfw',
                    icon: Icon(Icons.lock),
                    label: Text('NSFW'),
                  ),
              ],
              selected: {_column},
              onSelectionChanged: (selection) =>
                  setState(() => _column = selection.single),
            ),
          ],
          if (_column == 'profile') ...[
            if (character.isAdoptOrFandomSpecies) ...[
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Adopt / Fandom Species',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      if (character.creatorArtist.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text('Creator artist: ${character.creatorArtist}'),
                      ],
                      if (character.creatorArtistUrl.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: () => launch(character.creatorArtistUrl),
                          icon: const Icon(Icons.open_in_new),
                          label: const Text('Creator artist link'),
                        ),
                      ],
                      if (character.speciesUrl.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: () => launch(character.speciesUrl),
                          icon: const Icon(Icons.open_in_new),
                          label: const Text('Species link'),
                        ),
                      ],
                      if (character.adoptTerms.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        const Text(
                          'Terms of use',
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
              const Text(
                'Reference Sheet',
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
              const Text('Tags', style: TextStyle(fontWeight: FontWeight.bold)),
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
                const Expanded(
                  child: Text(
                    'Relationships',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                FilledButton.tonalIcon(
                  onPressed: () => _addRelationship(character),
                  icon: const Icon(Icons.add),
                  label: const Text('Add relationship'),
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
                  return const Text('No relationships yet.');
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
                            tooltip: 'Remove relationship',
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
            _richSection('Gender identity', character.genderIdentity),
            _richSection('Sexuality', character.sexuality),
            if (character.tagLink != null && character.tagLink!.isNotEmpty) ...[
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Linked publication',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 4),
                      Text(character.tagLink!, overflow: TextOverflow.ellipsis),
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
                            label: const Text('View'),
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
          ],
          if (_column == 'roleplay' && character.roleplayEnabled) ...[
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
                      Text('Currency / money: ${character.roleplayCurrency}'),
                    ],
                    if (character.roleplaySkills.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      const Text(
                        'Skills',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      for (final RoleplaySkill skill
                          in character.roleplaySkills) ...[
                        const SizedBox(height: 8),
                        Text(
                          skill.dice.isEmpty
                              ? skill.name
                              : '${skill.name} (${skill.dice})',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        if (skill.description.isNotEmpty)
                          Text(skill.description),
                        if (skill.use.isNotEmpty) Text('Use: ${skill.use}'),
                      ],
                    ],
                    if (character.roleplayEnemies.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      const Text(
                        'Enemies',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      Text(character.roleplayEnemies),
                    ],
                    if (character.roleplayAllies.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      const Text(
                        'Allies',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      Text(character.roleplayAllies),
                    ],
                    if (character.roleplayMissions.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      const Text(
                        'Missions',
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
          if (_column == 'profile' && character.appearance.isNotEmpty) ...[
            const SizedBox(height: 16),
            _section('Appearance', character.appearance),
          ],
          if (_column == 'profile' && character.historyTimeline.isNotEmpty) ...[
            const SizedBox(height: 16),
            _section('History / timeline', character.historyTimeline),
          ],
          if (_column == 'profile' && character.personality.isNotEmpty) ...[
            const SizedBox(height: 16),
            _section('Personality', character.personality),
          ],
          if (_column == 'profile' && character.likesDislikes.isNotEmpty) ...[
            const SizedBox(height: 16),
            _section('Likes / dislikes', character.likesDislikes),
          ],
          if (_column == 'profile' && character.inventory.isNotEmpty) ...[
            const SizedBox(height: 16),
            _section('Inventory', character.inventory),
          ],
          if (_column == 'profile' && character.voice.isNotEmpty) ...[
            const SizedBox(height: 16),
            _section('Voice', character.voice),
          ],
          if (_column == 'profile' && character.creditsLinks.isNotEmpty) ...[
            const SizedBox(height: 16),
            _section('Credits / gallery links', character.creditsLinks),
          ],
          if (_column == 'nsfw' && character.isNsfw)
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
                          label: const Text('Kink compatibility'),
                        ),
                        if (character.nsfwFetishes.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          const Text(
                            'Fetishes',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          Text(character.nsfwFetishes),
                        ],
                        if (character.nsfwGenitals.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          const Text(
                            'Genitals',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          Text(character.nsfwGenitals),
                        ],
                        if (character.nsfwLewdSkills.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          const Text(
                            'Lewd skills',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          Text(character.nsfwLewdSkills),
                        ],
                        if (character.nsfwAllowed.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          const Text(
                            'Allowed',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          Text(character.nsfwAllowed),
                        ],
                        if (character.nsfwNotAllowed.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          const Text(
                            'Not allowed',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          Text(character.nsfwNotAllowed),
                        ],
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
          if (_column == 'profile') ...[
            if (character.infoBlocks.isNotEmpty) ...[
              const SizedBox(height: 16),
              const Text(
                'Extra information',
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
                    const Text(
                      'Books (EPUB / PDF)',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'EPUB imports its content into lore; PDF is '
                      'only attached and opens in the external viewer.',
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
                          tooltip: book.isPdf ? 'Open PDF' : 'Open EPUB file',
                          onPressed: () => openStoredBook(context, book.file),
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
                      label: const Text('Import EPUB / PDF'),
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
                    const Text(
                      'Profile sync',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Import safe profile fields from an F-List profile '
                      'link, a public D&D Beyond sheet or a shared Kiln sheet — '
                      'preview first.',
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
                          label: Text(_syncing ? 'Syncing…' : 'Sync profile'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
        ],
      ),
    );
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
              onPressed: () async {
                final CharacterStory? saved = await showStoryEditDialog(
                  context,
                  initialKind: kind,
                );
                if (saved == null || !mounted) return;
                final int storyId = await _repository.insertStory(saved);
                await _repository.addToCast(storyId, character.id!);
                _refresh();
              },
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
