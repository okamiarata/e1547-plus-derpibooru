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
/// or a custom category the user names themself.
enum ContactCategory {
  friend('Friend'),
  partner('Partner'),
  client('Client'),
  custom('Custom');

  const ContactCategory(this.label);

  final String label;

  static ContactCategory fromName(String? name) =>
      ContactCategory.values.firstWhere(
        (category) => category.name == name,
        orElse: () => ContactCategory.friend,
      );
}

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
  'Toyhouse',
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
  /// X, Facebook, Bluesky, FurAffinity, Toyhouse, and WhatsApp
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
    if (networkName.contains('toyhouse')) {
      return 'https://toyhouse.org/$encoded';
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

/// One saved contact in the Contact List (table `contacts`,
/// schema v19): a name, one or more ways to reach them, an
/// optional image, and what they are to the user. The list
/// starts empty — no seed entries.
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

  final DateTime createdAt;

  /// The category as shown on the card: the custom label when
  /// the category is custom and one was typed, else the
  /// category's own label.
  String get categoryLabel {
    if (category == ContactCategory.custom &&
        customLabel != null &&
        customLabel!.trim().isNotEmpty) {
      return customLabel!.trim();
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
    DateTime? createdAt,
  }) => Contact(
    id: id ?? this.id,
    name: name ?? this.name,
    methods: methods ?? this.methods,
    image: image ?? this.image,
    characterIds: characterIds ?? this.characterIds,
    category: category ?? this.category,
    customLabel: customLabel ?? this.customLabel,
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
    'created_at': createdAt.toIso8601String(),
  };
}
