import 'package:e1547/app/app.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter/material.dart';

/// The bare host of a client host value (`'https://derpibooru.org'`
/// → `'derpibooru.org'`): the form character tags are recorded
/// against (see [StudioCharacter.tagSource]).
String tagActionHost(String host) {
  final Uri? uri = Uri.tryParse(host);
  if (uri != null && uri.host.isNotEmpty) return uri.host;
  return host;
}

/// The tag-source a new character can carry in the editor: the
/// host itself when it is one of the known sources (the editor's
/// tag-source dropdown only lists those, plus `'manual'`), else
/// `'manual'` — an unknown host would make the dropdown throw.
String tagActionTagSource(String host) =>
    sourcePresetForHost(host) == null ? 'manual' : tagActionHost(host);

/// The choice the "Add to Characters" dialog returns: an
/// existing character to link the tag to, or create a new one.
typedef TagCharacterChoice = ({int? characterId, bool createNew});

/// "Add to Characters" for a gallery tag (round 25): links the
/// tag to a character's per-source tags — pick an already-created
/// character (any type: OC, fursona, ponysona, roleplay or
/// mainstream) or create a new one. The tag is added to the
/// character's tags (if it is not there yet) and the tag source
/// is recorded, so the character's detail can search the tag in
/// that source's gallery.
///
/// Always shows a visible confirmation (or error) — never a
/// silent no-op.
Future<void> showAddTagToCharacterDialog(
  BuildContext context, {
  required String tag,
  required String host,
}) async {
  final CharacterRepository repository = CharacterRepository(
    database: context.read<AppStorage>().sqlite,
  );
  final List<StudioCharacter> characters = await repository.all();
  if (!context.mounted) return;
  final TagCharacterChoice? choice = await showDialog<TagCharacterChoice>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Add "${tagToName(tag)}" to Characters'),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(context.tr('Link this tag to a character, so the character is findable by it in this source.'),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  ListTile(
                    leading: const Icon(Icons.add),
                    title: Text(context.tr('Create new character')),
                    subtitle: Text(context.tr('With this tag already linked.')),
                    onTap: () => Navigator.of(
                      context,
                    ).pop((characterId: null, createNew: true)),
                  ),
                  for (final StudioCharacter character in characters)
                    ListTile(
                      leading: CharacterAvatar(
                        character: character,
                        repository: repository,
                      ),
                      title: Text(character.name),
                      subtitle: Text(characterPickerSubtitle(character)),
                      onTap: () => Navigator.of(
                        context,
                      ).pop((characterId: character.id, createNew: false)),
                    ),
                ],
              ),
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
  if (choice == null || !context.mounted) return;
  final String source = tagActionHost(host);
  try {
    if (choice.createNew) {
      final StudioCharacter? created = await Navigator.of(context)
          .push<StudioCharacter>(
            MaterialPageRoute(
              builder: (context) => CharacterEditorPage(
                character: StudioCharacter(
                  name: tagToName(tag),
                  tags: [tag],
                  tagSource: tagActionTagSource(host),
                ),
              ),
            ),
          );
      if (created == null || !context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Created ${created.name} and linked "${tagToName(tag)}".',
          ),
        ),
      );
      return;
    }
    final StudioCharacter? character = await repository.get(
      choice.characterId!,
    );
    if (character == null) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tr('That character no longer exists.'))),
      );
      return;
    }
    final List<String> tags = List.of(character.tags);
    if (!tags.contains(tag)) tags.add(tag);
    await repository.update(character.copyWith(tags: tags, tagSource: source));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Linked "${tagToName(tag)}" to ${character.name}.'),
      ),
    );
  } on Object catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Could not link the tag: $e')));
  }
}

/// "Add to contact" for a gallery tag (round 25), for two cases:
///
/// (a) the tag is the person's own artist tag in some source —
/// link it to the contact as their artist tag
/// ([Contact.artistTag] / [Contact.artistTagSource]);
/// (b) the contact's fursonas, ponysonas or OCs are registered
/// under some tag in a source — link that tag to the contact
/// ([Contact.characterTags]) so the contact (and its
/// characters) are findable by it.
///
/// The user picks a contact first, then the case. Both need a
/// contact picker; both show a visible confirmation (or error),
/// never a silent no-op.
Future<void> showAddTagToContactDialog(
  BuildContext context, {
  required String tag,
  required String host,
}) async {
  final ContactRepository repository = ContactRepository(
    database: context.read<AppStorage>().sqlite,
  );
  final List<Contact> contacts = await repository.all();
  if (!context.mounted) return;
  if (contacts.isEmpty) {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('Add to contact')),
        content: Text(context.tr('No contacts yet — add one in the Contact List first.'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.tr('Close')),
          ),
        ],
      ),
    );
    return;
  }
  final Contact? picked = await showDialog<Contact>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Add "${tagToName(tag)}" to a contact'),
      content: SizedBox(
        width: double.maxFinite,
        child: ListView.builder(
          shrinkWrap: true,
          itemCount: contacts.length,
          itemBuilder: (context, index) {
            final Contact contact = contacts[index];
            return ListTile(
              leading: ContactAvatar(contact: contact, repository: repository),
              title: Text(contact.name),
              subtitle: Text(
                '${contact.categoryLabel}'
                '${contact.methodsSummary.isEmpty ? '' : ' • ${contact.methodsSummary}'}',
              ),
              onTap: () => Navigator.of(context).pop(contact),
            );
          },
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
  if (picked == null || !context.mounted) return;
  final String? linkAs = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Link "${tagToName(tag)}" to ${picked.name} as…'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.brush),
            title: Text(context.tr('Their artist tag')),
            subtitle: Text(context.tr('This tag is how this person signs their art in this source.'),
            ),
            onTap: () => Navigator.of(context).pop('artist'),
          ),
          ListTile(
            leading: const Icon(Icons.pets),
            title: Text(context.tr('Their character tag')),
            subtitle: Text(context.tr('Their fursonas, ponysonas or OCs are registered under this tag in this source.'),
            ),
            onTap: () => Navigator.of(context).pop('character'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.tr('Cancel')),
        ),
      ],
    ),
  );
  if (linkAs == null || !context.mounted) return;
  final String source = tagActionHost(host);
  try {
    if (linkAs == 'artist') {
      await repository.update(
        picked.copyWith(artistTag: tag, artistTagSource: source),
      );
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Linked "${tagToName(tag)}" as ${picked.name}\'s artist tag.',
          ),
        ),
      );
      return;
    }
    final List<ContactCharacterTag> tags = List.of(picked.characterTags);
    final ContactCharacterTag entry = ContactCharacterTag(
      tag: tag,
      source: source,
    );
    if (!tags.contains(entry)) tags.add(entry);
    await repository.update(picked.copyWith(characterTags: tags));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Linked "${tagToName(tag)}" to ${picked.name} as a character tag.',
        ),
      ),
    );
  } on Object catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Could not link the tag: $e')));
  }
}

/// "Send to Contacts" for a creator profile (Okami
/// 2026-12-12): opens the existing contact editor with the
/// Artist category preselected and the creator's name,
/// avatar, profile link and source already filled — nothing
/// invented beyond what the profile serves. When a contact
/// already carries this artist tag/source or profile link,
/// offers to edit that contact instead of duplicating it.
Future<void> showSendCreatorToContacts(
  BuildContext context, {
  required String name,
  required String host,
  required String profileUrl,
  required String artistTag,
  String? avatarUrl,
}) async {
  final ContactRepository repository = ContactRepository(
    database: context.read<AppStorage>().sqlite,
  );
  final String source = tagActionHost(host);
  final List<Contact> contacts = await repository.all();
  if (!context.mounted) return;
  Contact? existing;
  for (final Contact contact in contacts) {
    final bool sameTag =
        contact.artistTag == artistTag && contact.artistTagSource == source;
    final bool samePage =
        contact.artistPages.contains(profileUrl) ||
        contact.methods.any((method) => method.value == profileUrl);
    if (sameTag || samePage) {
      existing = contact;
      break;
    }
  }
  if (existing != null) {
    final bool? edit = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('Already in Contacts')),
        content: Text(
          '"${existing!.name}" already carries this creator '
          'profile. Edit that contact instead of creating a '
          'duplicate?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(context.tr('Edit contact')),
          ),
        ],
      ),
    );
    if (edit != true || !context.mounted) return;
    await showContactEditDialog(context, repository, existing);
    return;
  }
  final bool? saved = await showContactEditDialog(
    context,
    repository,
    Contact(
      name: name,
      category: ContactCategory.artist,
      isArtist: true,
      image: avatarUrl == null || avatarUrl.isEmpty
          ? null
          : CharacterImage.url(avatarUrl),
      methods: [
        ContactMethodEntry(
          type: ContactMethod.social,
          network: source,
          value: profileUrl,
        ),
      ],
      artistPages: [profileUrl],
      artistTag: artistTag,
      artistTagSource: source,
      artistTagLink: profileUrl,
    ),
  );
  if (saved != true || !context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text('Sent "$name" to Contacts as Artist.')),
  );
}
