import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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

  late Future<Contact?> _contactFuture = _repository.get(widget.contactId);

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
    // `get()`, and setState() throws when its callback returns
    // a Future.
    setState(() {
      _contactFuture = _repository.get(widget.contactId);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: const Text('Contact'),
          actions: [
            IconButton(
              icon: const Icon(Icons.edit),
              tooltip: 'Edit contact',
              onPressed: () async {
                final Contact? contact = await _contactFuture;
                if (contact == null || !context.mounted) return;
                await showContactEditDialog(context, _repository, contact);
              },
            ),
            IconButton(
              icon: const Icon(Icons.delete),
              tooltip: 'Delete contact',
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
                return const IconMessage(
                  icon: Icon(Icons.warning_amber),
                  title: Text('Could not load this contact'),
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
                    'Ways to reach them',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  if (contact.methods.isEmpty)
                    const Text('No methods saved for this contact.'),
                  for (final ContactMethodEntry method in contact.methods)
                    Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        leading: Icon(_methodIcon(method.type)),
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
                            'Characters',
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
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  static IconData _methodIcon(ContactMethod method) => switch (method) {
    ContactMethod.social => Icons.alternate_email,
    ContactMethod.email => Icons.email,
    ContactMethod.phone => Icons.phone,
  };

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
