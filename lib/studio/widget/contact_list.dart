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

  late Future<List<Contact>> _contactsFuture = _repository.all();

  ContactCategory? _filter;

  @override
  void initState() {
    super.initState();
    ContactRepository.version.addListener(_refresh);
  }

  @override
  void dispose() {
    ContactRepository.version.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    // A block body: the arrow form would return the Future from
    // `all()`, and setState() throws when its callback returns
    // a Future.
    setState(() {
      _contactsFuture = _repository.all();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: const Text('Contact List'),
          actions: [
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
      body: LimitedWidthLayout.builder(
        builder: (context) => ValueListenableBuilder<int>(
          valueListenable: ContactRepository.version,
          builder: (context, _, _) => FutureBuilder<List<Contact>>(
            future: _contactsFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: HexagonalLoadingIndicator());
              }
              if (snapshot.hasError) {
                return const IconMessage(
                  icon: Icon(Icons.warning_amber),
                  title: Text('Failed to load the contacts'),
                );
              }
              final List<Contact> contacts = snapshot.data ?? const [];
              if (contacts.isEmpty) {
                return _emptyState();
              }
              final List<Contact> visible = _filter == null
                  ? contacts
                  : contacts
                        .where((contact) => contact.category == _filter)
                        .toList();
              final List<ContactCategory> present = contacts
                  .map((contact) => contact.category)
                  .toSet()
                  .toList();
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
                      Wrap(
                        spacing: 8,
                        children: [
                          ChoiceChip(
                            label: const Text('All'),
                            selected: _filter == null,
                            onSelected: (_) => setState(() => _filter = null),
                          ),
                          for (final ContactCategory category
                              in ContactCategory.values)
                            if (present.contains(category))
                              ChoiceChip(
                                label: Text(category.label),
                                selected: _filter == category,
                                onSelected: (_) =>
                                    setState(() => _filter = category),
                              ),
                        ],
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
    );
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
                            case 'edit':
                              await showContactEditDialog(
                                context,
                                _repository,
                                contact,
                              );
                            case 'delete':
                              await _deleteContact(contact);
                          }
                        },
                        itemBuilder: (context) => const [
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
