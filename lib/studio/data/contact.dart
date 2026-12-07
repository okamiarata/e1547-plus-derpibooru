import 'dart:convert';

import 'package:e1547/studio/data/character.dart';
import 'package:flutter/foundation.dart';

/// How a contact can be reached: a social network, an email
/// address, or a phone number.
enum ContactMethod {
  social('Social'),
  email('Email'),
  phone('Phone');

  const ContactMethod(this.label);

  final String label;

  static ContactMethod fromName(String? name) =>
      ContactMethod.values.firstWhere(
        (method) => method.name == name,
        orElse: () => ContactMethod.social,
      );
}

/// What a contact is to the user: a friend, a partner, a client,
/// an artist (someone the user commissions — see [Contact
/// .isArtist] and [isArtistContact]), a provider (someone who
/// supplies materials — see [Contact.providerPage]), or a custom
/// category the user names themself.
enum ContactCategory {
  friend('Friend'),
  partner('Partner'),
  client('Client'),
  artist('Artist'),
  provider('Provider'),
  custom('Custom');

  const ContactCategory(this.label);

  final String label;

  static ContactCategory fromName(String? name) =>
      ContactCategory.values.firstWhere(
        (category) => category.name == name,
        orElse: () => ContactCategory.friend,
      );
}

/// Whether [contact] counts as an artist: its category is
/// artist, or its [Contact.isArtist] flag is set (the "Artist"
/// checkbox the editor offers for friend/partner contacts — a
/// flagged friend shows under both its own category and Artist).
/// The Artist filter chip matches this predicate; Friend/Partner
/// chips keep matching by category.
bool isArtistContact(Contact contact) =>
    contact.category == ContactCategory.artist || contact.isArtist;

/// Suggested networks for a social method, offered in the
/// add/edit dialog. The network is stored as free text — anything
/// not on this list is typed in through "Other".
const List<String> suggestedSocialNetworks = [
  'Telegram',
  'Instagram',
  'X (Twitter)',
  'Discord',
  'Facebook',
  'Bluesky',
  'Mastodon',
  'WhatsApp',
  'FurAffinity',
  'Pixiv',
  'Reddit',
  'anthro.art',
  'Fursuit Database',
  'WildDream',
  'Barq',
];

/// One way to reach a contact: its type, the network (social
/// only), and the value — a profile URL, an @handle, a plain
/// username, or a gamertag.
@immutable
class ContactMethodEntry {
  const ContactMethodEntry({
    required this.type,
    this.network,
    required this.value,
  });

  factory ContactMethodEntry.fromJson(Map<String, dynamic> json) =>
      ContactMethodEntry(
        type: ContactMethod.fromName(json['type'] as String?),
        network: json['network'] as String?,
        value: json['value'] as String? ?? '',
      );

  final ContactMethod type;

  /// The social network, for social methods only.
  final String? network;

  /// The profile URL, @handle, username or gamertag.
  final String value;

  /// Whether the value is a link (opens in the browser) rather
  /// than a handle (copied, or resolved to a profile URL).
  bool get isUrl => value.startsWith('http://') || value.startsWith('https://');

  /// The value as shown: handles are displayed with their @,
  /// links, addresses and numbers as-is.
  String get display {
    if (type == ContactMethod.social && !isUrl) {
      final String handle = value.trim().replaceAll(RegExp(r'^@+'), '');
      return '@$handle';
    }
    return value;
  }

  /// The value as shown on the card: the network first for
  /// social methods that have one, then the display value.
  String get displayWithNetwork {
    if (type == ContactMethod.social &&
        network != null &&
        network!.trim().isNotEmpty) {
      return '${network!.trim()} • $display';
    }
    return display;
  }

  /// The profile URL a bare handle resolves to, for the networks
  /// whose profiles live at a fixed address (Telegram, Instagram,
  /// X, Facebook, Bluesky, FurAffinity, Pixiv (numeric user id
  /// only), Barq, and WhatsApp
  /// when the value is a phone number). Null when the handle
  /// cannot be resolved — Discord and Mastodon handles, unknown
  /// networks, and anything that is already a URL — so the
  /// caller copies it instead of opening a wrong page.
  String? get profileUrl {
    if (type != ContactMethod.social || isUrl) return null;
    final String handle = value.trim().replaceAll(RegExp(r'^@+'), '');
    if (handle.isEmpty) return null;
    final String networkName = (network ?? '').toLowerCase();
    final String encoded = Uri.encodeComponent(handle);
    if (networkName.contains('telegram')) {
      return 'https://t.me/$encoded';
    }
    if (networkName.contains('instagram')) {
      return 'https://instagram.com/$encoded';
    }
    if (networkName.contains('twitter') || networkName == 'x') {
      return 'https://x.com/$encoded';
    }
    if (networkName.contains('facebook')) {
      return 'https://facebook.com/$encoded';
    }
    if (networkName.contains('bluesky')) {
      return 'https://bsky.app/profile/$encoded';
    }
    if (networkName.contains('furaffinity')) {
      return 'https://www.furaffinity.net/user/$encoded';
    }
    if (networkName.contains('pixiv')) {
      final int? id = int.tryParse(handle);
      return id == null || id <= 0 ? null : 'https://www.pixiv.net/users/$id';
    }
    if (networkName.contains('reddit')) {
      return 'https://www.reddit.com/user/$encoded';
    }
    if (networkName.contains('anthro')) {
      return 'https://anthro.art/$encoded';
    }
    if (networkName.contains('sofurry')) {
      return 'https://sofurry.com/u/$encoded';
    }
    if (networkName.contains('wilddream')) {
      return 'https://www.wilddream.net/user/$encoded';
    }
    if (networkName.contains('fursuit')) {
      return 'https://db.fursuit.me/?c=viewuser&nick=$encoded';
    }
    if (networkName.contains('barq')) {
      return 'https://barq.app/@$encoded';
    }
    if (networkName.contains('whatsapp')) {
      final String digits = handle.replaceAll(RegExp(r'[^0-9]'), '');
      if (digits.isEmpty) return null;
      return 'https://wa.me/$digits';
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
    'type': type.name,
    'network': network,
    'value': value,
  };

  @override
  bool operator ==(Object other) =>
      other is ContactMethodEntry &&
      other.type == type &&
      other.network == network &&
      other.value == value;

  @override
  int get hashCode => Object.hash(type, network, value);
}

/// One character tag a contact is findable by in a gallery
/// source: the tag itself plus the source it belongs to
/// (`'derpibooru'`, `'e621'`, …). Used for the contact's own
/// characters' tags (case b of the tag-info "Add to contact"
/// action) — see [Contact.characterTags].
@immutable
class ContactCharacterTag {
  const ContactCharacterTag({required this.tag, this.source});

  factory ContactCharacterTag.fromJson(Map<String, dynamic> json) =>
      ContactCharacterTag(
        tag: json['tag'] as String? ?? '',
        source: json['source'] as String?,
      );

  /// The tag, e.g. `'okami_arata'`.
  final String tag;

  /// The source the tag belongs to, e.g. `'derpibooru'`.
  final String? source;

  Map<String, dynamic> toJson() => {'tag': tag, 'source': source};

  @override
  bool operator ==(Object other) =>
      other is ContactCharacterTag &&
      other.tag == tag &&
      other.source == source;

  @override
  int get hashCode => Object.hash(tag, source);
}

/// One saved contact in the Contact List (table `contacts`,
/// schema v19): a name, one or more ways to reach them, an
/// optional image, and what they are to the user. The list
/// starts empty — no seed entries.
///
/// Round 25 adds the artist / provider / self fields: [isArtist]
/// (the "Artist" checkbox for friend/partner contacts),
/// [artistPages] (the art pages where an artist can be found),
/// [providerPage] (a provider's store page), [isSelf] (the
/// user's own contact — at most one, see [ContactRepository
/// .setSelfContact]), and the tag links [artistTag] /
/// [artistTagSource] / [artistTagLink] plus [characterTags].
///
/// Methods are stored as a JSON list in the `methods` column
/// (same pattern as character images and tags — a separate
/// methods table would need its own cascade handling for
/// nothing the list gains). The image is stored the same way
/// as a template image: a [CharacterImage] — `local` (a file
/// name in the contacts folder, see `ContactRepository`) or
/// `url` — serialized as JSON in the `image` column, null when
/// the contact has no image.
@immutable
class Contact {
  Contact({
    this.id,
    required this.name,
    this.methods = const [],
    this.image,
    this.characterIds = const [],
    this.category = ContactCategory.friend,
    this.customLabel,
    this.isArtist = false,
    this.artistPages = const [],
    this.providerPage,
    this.isSelf = false,
    this.artistTag,
    this.artistTagSource,
    this.artistTagLink,
    this.characterTags = const [],
    DateTime? createdAt,
  }) : createdAt = createdAt ?? _epoch;

  factory Contact.fromRow(Map<String, dynamic> row) => Contact(
    id: row['id'] as int?,
    name: row['name'] as String? ?? '',
    methods: _methodsFromJson(row['methods'] as String?),
    image: _imageFromJson(row['image'] as String?),
    characterIds: _idsFromJson(row['characters'] as String?),
    category: ContactCategory.fromName(row['category'] as String?),
    // Null for rows saved before the custom label existed — and
    // for contacts whose category is not custom.
    customLabel: row['custom_label'] as String?,
    isArtist: (row['is_artist'] as int? ?? 0) != 0,
    artistPages: _stringsFromJson(row['artist_pages'] as String?),
    providerPage: row['provider_page'] as String?,
    isSelf: (row['is_self'] as int? ?? 0) != 0,
    artistTag: row['artist_tag'] as String?,
    artistTagSource: row['artist_tag_source'] as String?,
    artistTagLink: row['artist_tag_link'] as String?,
    characterTags: _characterTagsFromJson(row['character_tags'] as String?),
    createdAt: DateTime.tryParse(row['created_at'] as String? ?? ''),
  );

  static List<ContactMethodEntry> _methodsFromJson(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(ContactMethodEntry.fromJson)
          .toList();
    } on Exception catch (_) {
      return const [];
    }
  }

  static CharacterImage? _imageFromJson(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      return CharacterImage.fromJson(decoded);
    } on Exception catch (_) {
      return null;
    }
  }

  /// Reads a JSON list of ints (the `characters` column): a bad
  /// value reads as no linked characters, never throws.
  static List<int> _idsFromJson(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded.whereType<int>().toList();
    } on Exception catch (_) {
      return const [];
    }
  }

  /// Reads a JSON list of strings (the `artist_pages` column):
  /// a bad value reads as no pages, never throws.
  static List<String> _stringsFromJson(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded.map((item) => item.toString()).toList();
    } on Exception catch (_) {
      return const [];
    }
  }

  /// Reads a JSON list of `{tag, source}` (the `character_tags`
  /// column): a bad value reads as no tags, never throws.
  static List<ContactCharacterTag> _characterTagsFromJson(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(ContactCharacterTag.fromJson)
          .toList();
    } on Exception catch (_) {
      return const [];
    }
  }

  static final DateTime _epoch = DateTime.fromMillisecondsSinceEpoch(0);

  final int? id;

  final String name;

  /// Every way to reach this contact. A contact has at least
  /// one method (the editor enforces it); rows read from the
  /// database may have none when the JSON was unreadable.
  final List<ContactMethodEntry> methods;

  /// The avatar / photo: a local file in the contacts folder or
  /// an image URL. Null when the contact has no image.
  final CharacterImage? image;

  /// The ids of the characters linked to this contact — their
  /// fursonas / OCs from the Characters gallery. This is the
  /// accessor the works editor reads: when a contact is chosen
  /// as the requester of a request or work, offer one of these
  /// characters. Stored as a JSON list in the `characters`
  /// column; see `ContactRepository.linkedCharacters` for the
  /// loaded characters.
  final List<int> characterIds;

  final ContactCategory category;

  /// The user-typed label, only when [category] is custom.
  final String? customLabel;

  /// True when the contact is an artist even though their
  /// category is friend or partner — the "Artist" checkbox the
  /// editor offers for those categories. See [isArtistContact]:
  /// a contact counts as an artist when this is true OR its
  /// category is artist. Rows written before schema v22 read as
  /// false.
  final bool isArtist;

  /// The art pages where the artist can be found (a list of
  /// links) — required for artist contacts. If one of the pages
  /// is one of the app's sources, the UI offers to open it in
  /// the gallery as well as in the browser. Rows written before
  /// schema v22 read as no pages.
  final List<String> artistPages;

  /// A provider's page (a URL, e.g. the store's website —
  /// opens in the browser). Only set for provider contacts.
  /// Null when unset.
  final String? providerPage;

  /// True when this is the user's own contact ("My Contact") —
  /// at most ONE contact in the table has this set; the
  /// repository clears it on all others when one is marked
  /// self. Rows written before schema v22 read as false.
  final bool isSelf;

  /// The contact's own artist tag in some source (case a of the
  /// tag-info "Add to contact" action): the tag name, e.g.
  /// `'okami_arata'`. Null when unset.
  final String? artistTag;

  /// The source [artistTag] belongs to, e.g. `'derpibooru'`.
  final String? artistTagSource;

  /// The publication URL [artistTag] was linked from, if any.
  final String? artistTagLink;

  /// The character tags the contact (and its characters) are
  /// findable by in the gallery sources (case b of the tag-info
  /// "Add to contact" action). Rows written before schema v22
  /// read as no tags.
  final List<ContactCharacterTag> characterTags;

  final DateTime createdAt;

  /// The category as shown on the card: the custom label when
  /// the category is custom and one was typed, else the
  /// category's own label. An artist-flagged friend or partner
  /// shows both labels (e.g. "Friend • Artist").
  String get categoryLabel {
    if (category == ContactCategory.custom &&
        customLabel != null &&
        customLabel!.trim().isNotEmpty) {
      return customLabel!.trim();
    }
    if (isArtist &&
        category != ContactCategory.artist &&
        category != ContactCategory.custom) {
      return '${category.label} • ${ContactCategory.artist.label}';
    }
    return category.label;
  }

  /// The first method, if any — the card's headline method.
  ContactMethodEntry? get primaryMethod =>
      methods.isEmpty ? null : methods.first;

  /// The methods as shown on the card: the first method, plus
  /// how many more there are.
  String get methodsSummary {
    final ContactMethodEntry? first = primaryMethod;
    if (first == null) return '';
    if (methods.length <= 1) return first.displayWithNetwork;
    return '${first.displayWithNetwork} · +${methods.length - 1} more';
  }

  /// The contact's initials for the avatar placeholder: the
  /// first letters of the first two words, upper-cased.
  String get initials {
    final List<String> words = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .toList();
    if (words.isEmpty) return '?';
    if (words.length == 1) return words.first[0].toUpperCase();
    return (words[0][0] + words[1][0]).toUpperCase();
  }

  Contact copyWith({
    int? id,
    String? name,
    List<ContactMethodEntry>? methods,
    CharacterImage? image,
    List<int>? characterIds,
    ContactCategory? category,
    String? customLabel,
    bool? isArtist,
    List<String>? artistPages,
    String? providerPage,
    bool? isSelf,
    String? artistTag,
    String? artistTagSource,
    String? artistTagLink,
    List<ContactCharacterTag>? characterTags,
    DateTime? createdAt,

    /// Clears [providerPage] (copyWith cannot set a nullable
    /// field to null on its own).
    bool clearProviderPage = false,

    /// Clears [artistTag].
    bool clearArtistTag = false,

    /// Clears [artistTagSource].
    bool clearArtistTagSource = false,

    /// Clears [artistTagLink].
    bool clearArtistTagLink = false,
  }) => Contact(
    id: id ?? this.id,
    name: name ?? this.name,
    methods: methods ?? this.methods,
    image: image ?? this.image,
    characterIds: characterIds ?? this.characterIds,
    category: category ?? this.category,
    customLabel: customLabel ?? this.customLabel,
    isArtist: isArtist ?? this.isArtist,
    artistPages: artistPages ?? this.artistPages,
    providerPage: clearProviderPage
        ? null
        : (providerPage ?? this.providerPage),
    isSelf: isSelf ?? this.isSelf,
    artistTag: clearArtistTag ? null : (artistTag ?? this.artistTag),
    artistTagSource: clearArtistTagSource
        ? null
        : (artistTagSource ?? this.artistTagSource),
    artistTagLink: clearArtistTagLink
        ? null
        : (artistTagLink ?? this.artistTagLink),
    characterTags: characterTags ?? this.characterTags,
    createdAt: createdAt ?? this.createdAt,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'methods': methods.map((method) => method.toJson()).toList(),
    'image': image?.toJson(),
    'characters': characterIds,
    'category': category.name,
    'custom_label': customLabel,
    'is_artist': isArtist ? 1 : 0,
    'artist_pages': artistPages,
    'provider_page': providerPage,
    'is_self': isSelf ? 1 : 0,
    'artist_tag': artistTag,
    'artist_tag_source': artistTagSource,
    'artist_tag_link': artistTagLink,
    'character_tags': characterTags.map((tag) => tag.toJson()).toList(),
    'created_at': createdAt.toIso8601String(),
  };
}
