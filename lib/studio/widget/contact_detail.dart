import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// §495: one contact as a complete shareable document —
/// the same shape [Share.chooseDocument] takes, built purely
/// so it is testable without the page.
typedef ContactDocument = ({
  String title,
  String? subtitle,
  String body,
  List<String> tags,
  List<String> imageUrls,
  String? url,
});

/// §495: the complete contact document for Share/Export:
/// category, every way to reach them (with the resolved
/// profile link), art/provider pages, artist and character
/// tags, and the avatar. The linked sections the detail page
/// shows (characters, depicted characters, requested works,
/// artist requests, materials) travel as preformatted lines
/// the caller loaded. [avatarPath] is the resolved absolute
/// path of a local avatar so PDF/EPUB can embed it; without
/// it a local avatar keeps its file name, never drops.
/// Unlike the contact card's older export, nothing here is
/// reduced to a bare list of links.
ContactDocument contactDocument(
  Contact contact, {
  String? avatarPath,
  List<String> characters = const [],
  List<String> depictedCharacters = const [],
  List<String> requestedWorks = const [],
  List<String> artistRequests = const [],
  List<String> materials = const [],
  List<String> notes = const [],
}) {
  final List<String> parts = [];
  void lines(String title, List<String> values) {
    final List<String> kept = [
      for (final String value in values)
        if (value.trim().isNotEmpty) value.trim(),
    ];
    if (kept.isEmpty) return;
    parts.add('## $title\n\n${kept.join('\n')}');
  }

  lines('Details', [
    'Category: ${contact.categoryLabel}',
    if (contact.isSelf) 'My contact',
    if (isArtistContact(contact)) 'Artist',
  ]);
  lines('Ways to reach them', [
    for (final ContactMethodEntry method in contact.methods)
      [
        method.isUrl
            ? Share.sanitizeUrl(method.displayWithNetwork)
            : method.displayWithNetwork,
        if (method.profileUrl != null) method.profileUrl!,
      ].join(' — '),
  ]);
  lines('Art pages', [
    for (final String page in contact.artistPages) Share.sanitizeUrl(page),
  ]);
  if (contact.providerPage != null && contact.providerPage!.trim().isNotEmpty) {
    lines('Provider page', [Share.sanitizeUrl(contact.providerPage!.trim())]);
  }
  lines('Tags', [
    if (contact.artistTag != null && contact.artistTag!.isNotEmpty)
      [
        'Artist tag: @${contact.artistTag}',
        if (contact.artistTagSource != null &&
            contact.artistTagSource!.isNotEmpty)
          '(${contact.artistTagSource})',
        if (contact.artistTagLink != null && contact.artistTagLink!.isNotEmpty)
          Share.sanitizeUrl(contact.artistTagLink!),
      ].join(' '),
    for (final ContactCharacterTag tag in contact.characterTags)
      [
        'Character tag: ${tag.tag}',
        if (tag.source != null && tag.source!.isNotEmpty) '(${tag.source})',
      ].join(' '),
  ]);
  lines('Characters', characters);
  lines('Depicted characters', depictedCharacters);
  lines('Requested by ${contact.name}', requestedWorks);
  lines('Artist requests', artistRequests);
  lines('Materials', materials);
  // Notes/descriptions linked to this contact (the contact
  // itself has no notes field; notes link to it instead).
  if (notes.isNotEmpty) {
    parts.add('## Notes\n\n${notes.join('\n\n')}');
  }

  final CharacterImage? image = contact.image;
  final String? url = contact.artistPages.isNotEmpty
      ? Share.sanitizeUrl(contact.artistPages.first)
      : (contact.providerPage != null &&
                contact.providerPage!.startsWith('http')
            ? contact.providerPage
            : contact.artistTagLink);
  return (
    title: contact.name,
    subtitle: contact.categoryLabel,
    body: parts.join('\n\n'),
    tags: [
      if (contact.artistTag != null && contact.artistTag!.isNotEmpty)
        contact.artistTag!,
      for (final ContactCharacterTag tag in contact.characterTags) tag.tag,
    ],
    imageUrls: [
      if (image != null && image.path.isNotEmpty)
        image.isLocal ? (avatarPath ?? image.path) : image.path,
    ],
    url: url != null && url.startsWith('http') ? Share.sanitizeUrl(url) : null,
  );
}

/// §495: Share/Export one contact through the shared
/// document chooser — the ONE path for the detail page and
/// the Contact List card, so both export the same complete
/// document: avatar (local file resolved), every network/
/// page, artist + character tags, linked characters and
/// depicted characters, requested works, artist requests,
/// materials, and notes linked to the contact, with every
/// link sanitized by [contactDocument].
Future<void> shareOrExportContact(
  BuildContext context,
  Contact contact,
  ContactRepository repository, {
  required bool export,
}) async {
  final StudioRepository studio = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );
  final int? id = contact.id;
  final List<StudioCharacter> characters = await repository.linkedCharacters(
    contact,
  );
  final List<DepictedCharacter> depicted = id == null
      ? const []
      : await studio.depictedCharactersForOwner(id);
  final List<StudioWork> works = id == null
      ? const []
      : (await studio.allWorks())
            .where((work) => work.requesterContactId == id)
            .toList();
  final List<ArtistRequest> requests = id == null
      ? const []
      : await studio.artistRequestsForContact(id);
  final List<StudioMaterial> materials = id == null
      ? const []
      : await studio.materialsByProviderContact(id);
  final List<StudioNote> notes = id == null
      ? const []
      : (await studio.allNotes())
            .where(
              (note) => note.links.any(
                (link) => link.targetType == 'contact' && link.targetId == id,
              ),
            )
            .toList();
  String? avatarPath;
  final CharacterImage? image = contact.image;
  if (image != null && image.isLocal) {
    avatarPath = (await repository.localImageFile(image.path))?.path;
  }
  // §531: linked notes complete and resolved, like posts.
  final String? notesSection = notes.isEmpty
      ? null
      : await notesExportSection(context, notes, heading: '');
  if (!context.mounted) return;
  final ContactDocument document = contactDocument(
    contact,
    avatarPath: avatarPath,
    characters: [
      for (final StudioCharacter character in characters)
        '${character.name} — ${character.type.label}'
            '${character.species.isEmpty ? '' : ' • ${character.species}'}',
    ],
    depictedCharacters: [
      for (final DepictedCharacter character in depicted)
        '${character.name} — ${character.kind.label}'
            '${character.franchise.isEmpty ? '' : ' • ${character.franchise}'}',
    ],
    requestedWorks: [
      for (final StudioWork work in works)
        '${work.title} — ${work.status.label}'
            '${work.dueDate == null ? '' : ' • due ${DateFormatting.named(work.dueDate!)}'}',
    ],
    artistRequests: [
      for (final ArtistRequest request in requests)
        [
          request.status.label,
          if (request.description.isNotEmpty) request.description,
          if (request.tags.isNotEmpty) request.tags.join(', '),
          if (request.deliveredLink != null &&
              request.deliveredLink!.isNotEmpty)
            Share.sanitizeUrl(request.deliveredLink!),
        ].join(' — '),
    ],
    materials: [
      for (final StudioMaterial material in materials)
        [
          material.name,
          if (material.category.isNotEmpty) material.category,
          formatCurrencyAmount(material.price, material.currency.code),
          'Stock: ${material.stock}',
        ].join(' — '),
    ],
    notes: [if (notesSection != null) notesSection],
  );
  await Share.chooseDocument(
    context,
    export: export,
    title: document.title,
    subtitle: document.subtitle,
    body: document.body.isEmpty ? null : document.body,
    tags: document.tags,
    imageUrls: document.imageUrls,
    url: document.url,
  );
}

/// One contact's detail page, designed like the app's own
/// profile page (`UserPage`): a large circular avatar on top,
/// the name below it, then the category and the list of ways to
/// reach them, with edit and delete actions. A detail page
/// keeps the back button only (no drawer, like the other
/// detail pages).
class ContactDetailPage extends StatefulWidget {
  const ContactDetailPage({super.key, required this.contactId});

  final int contactId;

  @override
  State<ContactDetailPage> createState() => _ContactDetailPageState();
}

class _ContactDetailPageState extends State<ContactDetailPage> {
  late final ContactRepository _repository = ContactRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late final CharacterRepository _characterRepository = CharacterRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late final StudioRepository _studioRepository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late Future<Contact?> _contactFuture = _repository.get(widget.contactId);
  late Future<List<StudioWork>> _worksFuture = _loadWorks();
  late Future<List<ArtistRequest>> _artistRequestsFuture =
      _loadArtistRequests();
  late Future<List<StudioMaterial>> _materialsFuture = _loadMaterials();
  late Future<List<DepictedCharacter>> _depictedFuture = _loadDepicted();

  /// Every work this contact requested, any status — the
  /// "Requested by <name>" section. Filtered in Dart: the
  /// repository has no requester query, and the list is small.
  Future<List<StudioWork>> _loadWorks() async {
    final List<StudioWork> works = await _studioRepository.allWorks();
    return works
        .where((work) => work.requesterContactId == widget.contactId)
        .toList();
  }

  Future<List<ArtistRequest>> _loadArtistRequests() =>
      _studioRepository.artistRequestsForContact(widget.contactId);

  Future<List<StudioMaterial>> _loadMaterials() =>
      _studioRepository.materialsByProviderContact(widget.contactId);

  Future<List<DepictedCharacter>> _loadDepicted() =>
      _studioRepository.depictedCharactersForOwner(widget.contactId);

  @override
  void initState() {
    super.initState();
    ContactRepository.version.addListener(_refresh);
    StudioRepository.version.addListener(_refresh);
  }

  @override
  void dispose() {
    ContactRepository.version.removeListener(_refresh);
    StudioRepository.version.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    // A block body: the arrow form would return the Future from
    // `get()`, and setState() throws when its callback returns
    // a Future.
    setState(() {
      _contactFuture = _repository.get(widget.contactId);
      _worksFuture = _loadWorks();
      _artistRequestsFuture = _loadArtistRequests();
      _materialsFuture = _loadMaterials();
      _depictedFuture = _loadDepicted();
    });
  }

  /// §495: Share/Export this contact through the shared
  /// document chooser, loading every linked section the
  /// detail page shows and resolving a local avatar first.
  Future<void> _shareOrExport({required bool export}) async {
    final Contact? contact = await _contactFuture;
    if (contact == null || !mounted) return;
    // §495: the shared complete-contact path, same as the
    // Contact List card (see [shareOrExportContact]).
    await shareOrExportContact(context, contact, _repository, export: export);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: Text(context.tr('Contact')),
          actions: [
            PopupMenuButton<String>(
              icon: const Icon(Icons.add),
              tooltip: context.tr('More options'),
              onSelected: (choice) =>
                  _shareOrExport(export: choice == 'export'),
              itemBuilder: (context) => [
                Share.popupMenuItem(context: context),
                Share.exportPopupMenuItem(context: context),
              ],
            ),
            IconButton(
              icon: const Icon(Icons.edit),
              tooltip: context.tr('Edit contact'),
              onPressed: () async {
                final Contact? contact = await _contactFuture;
                if (contact == null || !context.mounted) return;
                await showContactEditDialog(context, _repository, contact);
              },
            ),
            IconButton(
              icon: const Icon(Icons.delete),
              tooltip: context.tr('Delete contact'),
              onPressed: () async {
                final Contact? contact = await _contactFuture;
                if (contact == null || !context.mounted) return;
                await _repository.delete(contact.id!);
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text('Deleted ${contact.name}')),
                );
                Navigator.of(context).pop();
              },
            ),
          ],
        ),
      ),
      body: LimitedWidthLayout.builder(
        builder: (context) => ValueListenableBuilder<int>(
          valueListenable: ContactRepository.version,
          builder: (context, _, _) => FutureBuilder<Contact?>(
            future: _contactFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: HexagonalLoadingIndicator());
              }
              final Contact? contact = snapshot.data;
              if (snapshot.hasError || contact == null) {
                return IconMessage(
                  icon: Icon(Icons.warning_amber),
                  title: Text(context.tr('Could not load this contact')),
                );
              }
              return ListView(
                padding: LimitedWidthLayout.of(
                  context,
                ).padding.add(defaultActionListPadding),
                children: [
                  const SizedBox(height: 16),
                  // Like the profile header: a large circular
                  // avatar, the name below it, then the category.
                  Center(
                    child: ContactAvatar(
                      contact: contact,
                      repository: _repository,
                      radius: 50,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Text(
                      contact.name,
                      style: Theme.of(context).textTheme.titleLarge,
                      textAlign: TextAlign.center,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Center(child: Chip(label: Text(contact.categoryLabel))),
                  const SizedBox(height: 24),
                  Text(
                    context.tr('Ways to reach them'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  if (contact.methods.isEmpty)
                    Text(context.tr('No methods saved for this contact.')),
                  for (final ContactMethodEntry method in contact.methods)
                    Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: contactMethodIcon(method),
                        title: Text(method.displayWithNetwork),
                        subtitle: Text(_methodActionLabel(method)),
                        trailing: Icon(
                          _methodOpens(method)
                              ? Icons.open_in_new
                              : Icons.copy_all,
                        ),
                        onTap: () => _openMethod(method),
                      ),
                    ),
                  // The art pages where an artist can be found
                  // (artist contacts only): each link offers both
                  // "Open in gallery" and "Open in browser" when
                  // it maps to a source — see [openArtistPage].
                  if (isArtistContact(contact) &&
                      contact.artistPages.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text(
                      context.tr('Art pages'),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    for (final String page in contact.artistPages)
                      Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          leading: const Icon(Icons.brush),
                          title: Text(page, maxLines: 1),
                          subtitle: Text(
                            artistPageGalleryTarget(page) != null ||
                                    parsePublishedPostUrl(page) != null
                                ? 'Opens in the gallery or in the browser'
                                : 'Opens in the browser',
                          ),
                          trailing: const Icon(Icons.open_in_new),
                          onTap: () => openArtistPage(context, page),
                        ),
                      ),
                  ],
                  // A provider's page (a URL — opens in the
                  // browser) and the materials bought from them.
                  if (contact.category == ContactCategory.provider) ...[
                    const SizedBox(height: 16),
                    _providerSection(context, contact),
                  ],
                  // The requests this contact asked US for
                  // (incoming — StudioWork with this contact as
                  // requester), any status. Tap opens the work
                  // detail. Never mixed with the outgoing artist
                  // requests below: those live in a separate
                  // table, linked by artistContactId.
                  const SizedBox(height: 16),
                  _requestedBySection(context, contact),
                  // The requests WE made to this artist (outgoing
                  // — the separate artist_requests table), pending
                  // and delivered, with their delivery state.
                  // Artist contacts only.
                  if (isArtistContact(contact)) ...[
                    const SizedBox(height: 16),
                    _artistRequestsSection(context, contact),
                  ],
                  // Their fursonas and OCs from the Characters
                  // gallery — hidden when none are linked. Tapping
                  // one opens its character page.
                  const SizedBox(height: 16),
                  FutureBuilder<List<StudioCharacter>>(
                    future: _repository.linkedCharacters(contact),
                    builder: (context, snapshot) {
                      final List<StudioCharacter> characters =
                          snapshot.data ?? const [];
                      if (characters.isEmpty) {
                        return const SizedBox.shrink();
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            context.tr('Characters'),
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          for (final StudioCharacter character in characters)
                            Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              child: ListTile(
                                leading: character.images.isEmpty
                                    ? const Icon(Icons.person)
                                    : SizedBox(
                                        width: 40,
                                        height: 40,
                                        child: ClipRRect(
                                          borderRadius: BorderRadius.circular(
                                            4,
                                          ),
                                          child: CharacterImageView(
                                            repository: _characterRepository,
                                            image: character.images.first,
                                            height: 40,
                                            width: 40,
                                          ),
                                        ),
                                      ),
                                title: Text(character.name),
                                subtitle: Text(character.type.label),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () async {
                                  await Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (context) => CharacterDetailPage(
                                        characterId: character.id!,
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                  // The depicted characters this contact owns
                  // (fan art / YCH characters with this contact
                  // as owner) — a grid of thumbnails with name and
                  // franchise, tap opens the character. Kept
                  // separate from the linked-characters "Characters"
                  // section above: those are the contact's own
                  // gallery characters, these are characters
                  // depicted in manual works that belong to them.
                  const SizedBox(height: 16),
                  FutureBuilder<List<DepictedCharacter>>(
                    future: _depictedFuture,
                    builder: (context, snapshot) {
                      final List<DepictedCharacter> characters =
                          snapshot.data ?? const [];
                      if (characters.isEmpty) {
                        return const SizedBox.shrink();
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            context.tr('Depicted characters'),
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          GridView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 3,
                                  mainAxisSpacing: 8,
                                  crossAxisSpacing: 8,
                                  childAspectRatio: 0.75,
                                ),
                            itemCount: characters.length,
                            itemBuilder: (context, index) {
                              final DepictedCharacter character =
                                  characters[index];
                              return _depictedTile(context, character);
                            },
                          ),
                        ],
                      );
                    },
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  /// One depicted character as a grid tile: thumbnail, name and
  /// franchise below. Tap opens the character (a dialog with its
  /// image and details — depicted characters have no gallery
  /// detail page of their own; the manual-works UI owns them).
  Widget _depictedTile(BuildContext context, DepictedCharacter character) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(character.name),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 240,
                  width: double.maxFinite,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: CharacterImageView(
                      repository: _characterRepository,
                      image: character.image,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                if (character.franchise.isNotEmpty)
                  Text('Franchise: ${character.franchise}'),
                Text('Kind: ${character.kind.label}'),
              ],
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(context.tr('Close')),
              ),
            ],
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: character.image.path.isEmpty
                  ? const Icon(Icons.person)
                  : CharacterImageView(
                      repository: _characterRepository,
                      image: character.image,
                    ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    character.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  if (character.franchise.isNotEmpty)
                    Text(
                      character.franchise,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The provider's page and materials: the page URL opens in the
  /// browser; the materials linked to this provider (by
  /// provider_contact_id) appear below, with a "+" that opens the
  /// Materials creator with this provider already linked.
  Widget _providerSection(BuildContext context, Contact contact) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.tr('Provider'),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        if (contact.providerPage != null &&
            contact.providerPage!.trim().isNotEmpty)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: const Icon(Icons.store),
              title: Text(contact.providerPage!, maxLines: 1),
              subtitle: Text(
                context.tr('Provider page • opens in the browser'),
              ),
              trailing: const Icon(Icons.open_in_new),
              onTap: () => _launchOrCopy(contact.providerPage!.trim()),
            ),
          )
        else
          Text(context.tr('No provider page saved for this contact.')),
        const SizedBox(height: 8),
        Row(
          children: [
            Text(
              context.tr('Materials'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const Spacer(),
            FilledButton.tonalIcon(
              onPressed: () async {
                await showMaterialEditDialog(
                  context,
                  initialProviderContactId: contact.id,
                  initialProviderName: contact.name,
                );
              },
              icon: const Icon(Icons.add),
              label: Text(context.tr('Add material')),
            ),
          ],
        ),
        const SizedBox(height: 8),
        FutureBuilder<List<StudioMaterial>>(
          future: _materialsFuture,
          builder: (context, snapshot) {
            final List<StudioMaterial> materials = snapshot.data ?? const [];
            if (materials.isEmpty) {
              return Text(
                context.tr('No materials linked to this provider yet.'),
              );
            }
            return Column(
              children: [
                for (final StudioMaterial material in materials)
                  Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      leading: SizedBox(
                        width: 48,
                        height: 48,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: material.mainImage == null
                              ? ColoredBox(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.surfaceContainerHighest,
                                  child: const Icon(Icons.inventory_2),
                                )
                              : MaterialImageView(
                                  image: material.mainImage!,
                                  repository: _studioRepository,
                                ),
                        ),
                      ),
                      title: Text(material.name),
                      subtitle: Text(
                        [
                          if (material.category.isNotEmpty) material.category,
                          formatCurrencyAmount(
                            material.price,
                            material.currency.code,
                          ),
                          if (material.stock <= 0)
                            'Out of stock'
                          else
                            'Stock: ${material.stock}',
                        ].join(' • '),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () async {
                        await showMaterialEditDialog(
                          context,
                          material: material,
                          initialProviderContactId: contact.id,
                          initialProviderName: contact.name,
                        );
                      },
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  /// "Requested by <contact name>": every StudioWork whose
  /// requesterContactId is this contact, ANY status. Tap opens
  /// the work detail. Hidden when the contact never requested
  /// anything.
  Widget _requestedBySection(BuildContext context, Contact contact) {
    return FutureBuilder<List<StudioWork>>(
      future: _worksFuture,
      builder: (context, snapshot) {
        final List<StudioWork> works = snapshot.data ?? const [];
        if (works.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Requested by ${contact.name}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            for (final StudioWork work in works)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  title: Text(work.title),
                  subtitle: Text(
                    [
                      work.status.label,
                      if (work.dueDate != null)
                        'due ${DateFormatting.named(work.dueDate!)}',
                    ].join(' • '),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (isWorkOverdue(
                        dueDate: work.dueDate,
                        status: work.status.name,
                      ))
                        Chip(label: Text(context.tr('Overdue'))),
                      const Icon(Icons.chevron_right),
                    ],
                  ),
                  onTap: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (context) => WorkDetailPage(workId: work.id!),
                      ),
                    );
                  },
                ),
              ),
          ],
        );
      },
    );
  }

  /// "Artist Request": the outgoing requests made to this artist
  /// contact, pending and delivered, with their delivery state.
  /// A "+" adds one. Always visible for artist contacts (even
  /// with no requests yet, so the first one can be added).
  Widget _artistRequestsSection(BuildContext context, Contact contact) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              context.tr('Artist Request'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const Spacer(),
            FilledButton.tonalIcon(
              onPressed: () async {
                await showArtistRequestEditor(
                  context,
                  repository: _studioRepository,
                  artistContactId: contact.id!,
                );
              },
              icon: const Icon(Icons.add),
              label: Text(context.tr('Add request')),
            ),
          ],
        ),
        const SizedBox(height: 8),
        FutureBuilder<List<ArtistRequest>>(
          future: _artistRequestsFuture,
          builder: (context, snapshot) {
            final List<ArtistRequest> requests = snapshot.data ?? const [];
            if (requests.isEmpty) {
              return Text(context.tr('No requests made to this artist yet.'));
            }
            return Column(
              children: [
                for (final ArtistRequest request in requests)
                  ArtistRequestCard(
                    request: request,
                    repository: _studioRepository,
                    characterRepository: _characterRepository,
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  /// Whether tapping this method opens something (a link, the
  /// mail app, the dialer, or a resolvable profile URL) rather
  /// than copying the handle.
  static bool _methodOpens(ContactMethodEntry method) => switch (method.type) {
    ContactMethod.email => true,
    ContactMethod.phone => true,
    ContactMethod.social => method.isUrl || method.profileUrl != null,
  };

  static String _methodActionLabel(ContactMethodEntry method) {
    if (!_methodOpens(method)) {
      return '${method.type.label} • copies the handle';
    }
    return switch (method.type) {
      ContactMethod.email => 'Email • opens the mail app',
      ContactMethod.phone => 'Phone • opens the dialer',
      ContactMethod.social =>
        method.isUrl ? 'Social • opens the link' : 'Social • opens the profile',
    };
  }

  /// Opens the method the useful way: mail for email, dial for
  /// phone, the link in the browser for a social URL, the
  /// resolved profile URL for a handle on a known network, and
  /// the clipboard for a handle that cannot be resolved. A
  /// failed open falls back to copying the value, so tapping
  /// never silently does nothing.
  Future<void> _openMethod(ContactMethodEntry method) async {
    switch (method.type) {
      case ContactMethod.email:
        await _launchOrCopy('mailto:${method.value.trim()}');
      case ContactMethod.phone:
        await _launchOrCopy('tel:${_dialable(method.value)}');
      case ContactMethod.social:
        if (method.isUrl) {
          await _launchOrCopy(method.value.trim());
        } else if (method.profileUrl != null) {
          await _launchOrCopy(method.profileUrl!);
        } else {
          await _copy(method.display, 'Handle copied');
        }
    }
  }

  /// A phone number as a `tel:` URI can only carry digits and a
  /// leading `+`: spaces, dashes and parentheses are stripped.
  static String _dialable(String value) =>
      value.replaceAll(RegExp(r'[^0-9+]'), '');

  Future<void> _launchOrCopy(String url) async {
    try {
      await launch(url);
    } on Object catch (_) {
      if (!mounted) return;
      await _copy(url, 'Link copied');
    }
  }

  Future<void> _copy(String text, String message) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }
}
