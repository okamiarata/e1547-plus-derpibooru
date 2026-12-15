import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

/// The Contact List: the user's own saved contacts (table
/// `contacts`, schema v19), in the drawer just below Useful
/// Pages, in every mode.
///
/// A grid of cards in the gallery style (like Useful Pages):
/// each card shows the contact's image, name, category and how
/// to reach them. Tapping a card opens the contact's detail
/// page; edit and delete live in the card's menu. The list
/// starts empty — no seed entries.
class ContactListPage extends StatefulWidget {
  const ContactListPage({super.key});

  @override
  State<ContactListPage> createState() => _ContactListPageState();
}

class _ContactListPageState extends State<ContactListPage> {
  late final ContactRepository _repository = ContactRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late final CharacterRepository _characterRepository = CharacterRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late Future<List<Contact>> _contactsFuture = _repository.all();
  late Future<Contact?> _selfFuture = _repository.getSelfContact();
  late Future<List<StudioCharacter>> _personasFuture = _loadPersonas();

  ContactCategory? _filter;

  /// The user's own personas, queried live by type — every
  /// fursona, ponysona and OC in Characters mode, NOT roleplay
  /// characters and NOT hand-picked, so a newly created fursona
  /// appears without extra linking.
  Future<List<StudioCharacter>> _loadPersonas() async {
    final List<StudioCharacter> all = await _characterRepository.all();
    return all
        .where(
          (character) =>
              character.type == CharacterType.fursona ||
              character.type == CharacterType.ponysona ||
              character.type == CharacterType.oc,
        )
        .toList();
  }

  @override
  void initState() {
    super.initState();
    ContactRepository.version.addListener(_refresh);
    CharacterRepository.version.addListener(_refresh);
  }

  @override
  void dispose() {
    ContactRepository.version.removeListener(_refresh);
    CharacterRepository.version.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    // A block body: the arrow form would return the Future from
    // `all()`, and setState() throws when its callback returns
    // a Future.
    setState(() {
      _contactsFuture = _repository.all();
      _selfFuture = _repository.getSelfContact();
      _personasFuture = _loadPersonas();
    });
  }

  /// Whether [contact] shows under the current filter chip. The
  /// Artist chip matches [isArtistContact] (a flagged friend
  /// shows under both Friend and Artist); every other chip
  /// matches by category.
  bool _matchesFilter(Contact contact) {
    if (_filter == null) return true;
    if (_filter == ContactCategory.artist) return isArtistContact(contact);
    return contact.category == _filter;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: const Text('Contact List'),
          actions: [
            const SectionFoldersButton(
              section: 'contacts',
              label: 'Contact List',
            ),
            IconButton(
              icon: const Icon(Icons.add),
              tooltip: 'Add a contact',
              onPressed: () async {
                await showContactEditDialog(context, _repository);
              },
            ),
          ],
        ),
      ),
      // Sections keep the menu button: the drawer lives on this page.
      drawer: const RouterDrawer(),
      body: Column(
        children: [
          SectionFoldersStrip(section: 'contacts', label: 'Contact List'),
          Expanded(
            child: LimitedWidthLayout.builder(
              builder: (context) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _myContactSection(context),
                  Expanded(
                    child: ValueListenableBuilder<int>(
                      valueListenable: ContactRepository.version,
                      builder: (context, _, _) => FutureBuilder<List<Contact>>(
                        future: _contactsFuture,
                        builder: (context, snapshot) {
                          if (snapshot.connectionState ==
                              ConnectionState.waiting) {
                            return const Center(
                              child: HexagonalLoadingIndicator(),
                            );
                          }
                          if (snapshot.hasError) {
                            return const IconMessage(
                              icon: Icon(Icons.warning_amber),
                              title: Text('Failed to load the contacts'),
                            );
                          }
                          // The self contact lives in the My Contact
                          // section above, not in the grid below.
                          final List<Contact> contacts =
                              (snapshot.data ?? const [])
                                  .where((contact) => !contact.isSelf)
                                  .toList();
                          if (contacts.isEmpty) {
                            return _emptyState();
                          }
                          final List<Contact> visible = contacts
                              .where(_matchesFilter)
                              .toList();
                          final Set<ContactCategory> present = contacts
                              .map((contact) => contact.category)
                              .toSet();
                          if (contacts.any(isArtistContact)) {
                            present.add(ContactCategory.artist);
                          }
                          // A grid, not a list: one card per contact, in the
                          // gallery style (like Useful Pages).
                          return Padding(
                            padding: LimitedWidthLayout.of(
                              context,
                            ).padding.add(defaultActionListPadding),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (present.length > 1) ...[
                                  CategorySegmentedButton<ContactCategory?>(
                                    segments: [
                                      (
                                        value: null,
                                        label: 'All',
                                        icon: Icons.select_all,
                                      ),
                                      for (final ContactCategory category
                                          in ContactCategory.values)
                                        if (present.contains(category))
                                          (
                                            value: category,
                                            label: category.label,
                                            icon: Icons.contacts_outlined,
                                          ),
                                    ],
                                    selected: _filter,
                                    onChanged: (value) =>
                                        setState(() => _filter = value),
                                  ),
                                  const SizedBox(height: 8),
                                ],
                                Expanded(
                                  child: GridView.builder(
                                    padding: EdgeInsets.zero,
                                    gridDelegate:
                                        const SliverGridDelegateWithFixedCrossAxisCount(
                                          crossAxisCount: 2,
                                          mainAxisSpacing: 8,
                                          crossAxisSpacing: 8,
                                          childAspectRatio: 0.75,
                                        ),
                                    itemCount: visible.length,
                                    itemBuilder: (context, index) =>
                                        _contactCard(visible[index]),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// "My Contact" at the very top of the list: the user's own
  /// contact (same shape as any contact, editable through the
  /// existing editor), with their fursonas, ponysonas and OCs
  /// below it and a "+" that opens the Characters-mode creator
  /// and returns to the list.
  ///
  /// Takes the [LimitedWidthLayout.builder] context: the
  /// State's own context sits outside the layout, so
  /// `LimitedWidthLayout.of` on it throws.
  Widget _myContactSection(BuildContext context) {
    return Padding(
      padding: LimitedWidthLayout.of(
        context,
      ).padding.add(defaultActionListPadding),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    'My Contact',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const Spacer(),
                  FutureBuilder<Contact?>(
                    future: _selfFuture,
                    builder: (context, snapshot) {
                      final Contact? self = snapshot.data;
                      if (self == null) {
                        return FilledButton.tonalIcon(
                          onPressed: _createSelfContact,
                          icon: const Icon(Icons.add),
                          label: const Text('Set up my contact'),
                        );
                      }
                      return IconButton(
                        icon: const Icon(Icons.edit),
                        tooltip: 'Edit my contact',
                        onPressed: () async {
                          await showContactEditDialog(
                            context,
                            _repository,
                            self,
                          );
                        },
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: 8),
              FutureBuilder<Contact?>(
                future: _selfFuture,
                builder: (context, snapshot) {
                  final Contact? self = snapshot.data;
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const SizedBox(
                      height: 56,
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  if (self == null) {
                    return const Text(
                      'Add your own contact — your name, how to '
                      'reach you, and your picture — so it can be '
                      'shared like any contact.',
                    );
                  }
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: ContactAvatar(
                      contact: self,
                      repository: _repository,
                      radius: 24,
                    ),
                    title: Text(self.name),
                    subtitle: Text(self.categoryLabel),
                    onTap: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (context) =>
                              ContactDetailPage(contactId: self.id!),
                        ),
                      );
                    },
                  );
                },
              ),
              const SizedBox(height: 8),
              Text(
                'Your characters',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              FutureBuilder<List<StudioCharacter>>(
                future: _personasFuture,
                builder: (context, snapshot) {
                  final List<StudioCharacter> personas =
                      snapshot.data ?? const [];
                  return SizedBox(
                    height: 96,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        for (final StudioCharacter character in personas)
                          if (character.id != null) _personaTile(character),
                        _addPersonaTile(),
                      ],
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// One of the user's personas in the My Contact section:
  /// thumbnail + name, tap opens the character.
  Widget _personaTile(StudioCharacter character) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        onTap: () async {
          await Navigator.of(context).push(
            MaterialPageRoute(
              builder: (context) =>
                  CharacterDetailPage(characterId: character.id!),
            ),
          );
        },
        child: SizedBox(
          width: 72,
          child: Column(
            children: [
              SizedBox(
                width: 64,
                height: 64,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: character.images.isEmpty
                      ? ColoredBox(
                          color: Theme.of(
                            context,
                          ).colorScheme.surfaceContainerHighest,
                          child: const Icon(Icons.person),
                        )
                      : CharacterImageView(
                          repository: _characterRepository,
                          image: character.images.first,
                          height: 64,
                          width: 64,
                        ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                character.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The "+" at the end of the personas row: opens the
  /// Characters-mode creator and returns to the list (the
  /// character listener refreshes the row behind it).
  Widget _addPersonaTile() {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        onTap: () async {
          await Navigator.of(context).push(
            MaterialPageRoute(
              builder: (context) => const CharacterEditorPage(),
            ),
          );
        },
        child: SizedBox(
          width: 72,
          child: Column(
            children: [
              SizedBox(
                width: 64,
                height: 64,
                child: ColoredBox(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: const Icon(Icons.add),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Add character',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _createSelfContact() async {
    await showContactEditDialog(context, _repository, null, null, true);
  }

  Widget _emptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.contacts, size: 48),
            const SizedBox(height: 16),
            const Text(
              'No contacts yet',
              style: TextStyle(fontSize: 20),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            const Text(
              'Save the people you keep in touch with — friends, '
              'partners, clients — by social network, email or '
              'phone number, and reach them from here.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () async {
                await showContactEditDialog(context, _repository);
              },
              icon: const Icon(Icons.add),
              label: const Text('Add a contact'),
            ),
          ],
        ),
      ),
    );
  }

  /// One contact as a grid card: its image as the cover, then
  /// its name, category and how to reach them. Tapping opens
  /// the contact's detail page; edit and delete live in the
  /// card's menu.
  Widget _contactCard(Contact contact) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () async {
          await Navigator.of(context).push(
            MaterialPageRoute(
              builder: (context) => ContactDetailPage(contactId: contact.id!),
            ),
          );
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ContactImageView(
                contact: contact,
                repository: _repository,
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          contact.name,
                          style: Theme.of(context).textTheme.titleMedium,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      PopupMenuButton<String>(
                        tooltip: 'Contact actions',
                        onSelected: (String action) async {
                          switch (action) {
                            case 'folder':
                              if (contact.id != null) {
                                await moveSectionItemToFolder(
                                  context,
                                  section: 'contacts',
                                  label: 'Contact List',
                                  itemId: '${contact.id}',
                                );
                              }
                            case 'unfolder':
                              if (contact.id != null) {
                                await removeSectionItemFromFolder(
                                  section: 'contacts',
                                  itemId: '${contact.id}',
                                );
                              }
                            case 'edit':
                              await showContactEditDialog(
                                context,
                                _repository,
                                contact,
                              );
                            case 'nsfw':
                              await ContentMarks.instance.toggleElementNsfw(
                                'contact:${contact.id}',
                              );
                            case 'share':
                            case 'export':
                              await Share.chooseDocument(
                                context,
                                export: action == 'export',
                                title: contact.name,
                                subtitle: contact.categoryLabel,
                                url: contact.artistPages.isEmpty
                                    ? contact.artistTagLink
                                    : contact.artistPages.first,
                                body: [
                                  ...contact.artistPages,
                                  if (contact.providerPage != null)
                                    contact.providerPage!,
                                  if (contact.artistTag != null)
                                    '@${contact.artistTag}',
                                  for (final tag in contact.characterTags)
                                    tag.tag,
                                ].join('\n'),
                                imageUrls: [
                                  if (contact.image != null)
                                    contact.image!.path,
                                ],
                              );
                            case 'delete':
                              await _deleteContact(contact);
                          }
                        },
                        itemBuilder: (context) => [
                          const PopupMenuItem(
                            value: 'folder',
                            child: Text('Move to…'),
                          ),
                          const PopupMenuItem(
                            value: 'unfolder',
                            child: Text('Remove from folder'),
                          ),
                          PopupMenuItem(
                            value: 'nsfw',
                            child: Text(
                              ContentMarks.instance.isElementNsfw(
                                    'contact:${contact.id}',
                                  )
                                  ? 'Unmark NSFW'
                                  : 'Mark NSFW',
                            ),
                          ),
                          Share.popupMenuItem(),
                          Share.exportPopupMenuItem(),
                          PopupMenuItem(value: 'edit', child: Text('Edit')),
                          PopupMenuItem(value: 'delete', child: Text('Delete')),
                        ],
                      ),
                    ],
                  ),
                  Text(
                    contact.categoryLabel,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (contact.methodsSummary.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      contact.methodsSummary,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _deleteContact(Contact contact) async {
    await _repository.delete(contact.id!);
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Deleted ${contact.name}')));
    }
  }
}
