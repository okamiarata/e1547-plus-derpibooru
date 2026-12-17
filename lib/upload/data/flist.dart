import 'dart:convert';

import 'package:e1547/post/data/prohibited_content.dart';

/// §645 F-List character submit (Okami captures,
/// 2026-12-16): create a new character — name first, then
/// Basic details (BBCode description, 100×100 avatar),
/// Settings, Character List, Images (limit 50), Profile
/// info (Contact details/Sites, Sexual details, General
/// details, RPing preferences), Kinks by category and
/// Custom Kinks (limit 500).
///
/// F-List is adults-only (RTA). The hard prohibited rule
/// applies with no unlock: a stated/apparent age under 18
/// or any minor signal in the description/kinks/custom
/// kinks blocks the form outright — sexual content with
/// minors is prohibited in FluffyHoofs, never editable.
///
/// The F-List create/edit route is not wired in the app
/// and no route is invented: these prepare and validate
/// exactly what the form asks and keep it in the draft
/// for manual posting, until a sanitized HAR of the
/// create-character flow wires it.

const int fListAvatarSize = 100;
const int fListImagesMax = 50;
const int fListImageMaxMb = 8;
const int fListImageMaxSide = 8000;
const int fListCustomKinksMax = 500;
const Set<String> fListImageExtensions = {'png', 'jpg', 'jpeg', 'gif'};

/// Contact details/Sites fields, capture order.
const List<String> fListContactSites = [
  'DeviantArt',
  'FFXIV',
  'Website',
  'Skype',
  'Tapestries',
  'Furcadia',
  'E-mail',
  'Second Life',
  'Steam',
  'Twitter',
  'Shangrila',
  'Furaffinity',
  'Inkbunny',
  'AIM',
  'Trillian',
  'HouseEros',
  'YIM',
  'Xbox Live',
  'Discord',
  'PSN',
  'WoW',
  'ICQ',
  'IRC',
  'Telegram Username',
  'IMVU',
  'XMPP (Jabber)',
];

/// Sexual details fields, capture order.
const List<String> fListSexualDetailFields = [
  'Nipple color',
  'Vulva type',
  'Knot Diameter (Inches)',
  'Uncut',
  'Dom/Sub Role',
  'Cock length (inches)',
  'Pubic hair',
  'Cumshot size',
  'Cock color',
  'Sheath',
  'Barbed',
  'Breast size',
  'Ball size',
  'Knotted',
  'Cock diameter (inches)',
  'Cock shape',
  'Position',
  'Measurements',
];

/// General details fields, capture order. Age and
/// Apparent Age feed the hard under-18 block.
const List<String> fListGeneralDetailFields = [
  'Fur/scale/skin color',
  'Orientation',
  'Species',
  'Height/Length',
  'Build',
  'Occupation',
  'Eye color',
  'Hair',
  'Weight',
  'Location',
  'Body type',
  'Personality',
  'Partner/Mate/Lover',
  'Pets/Slaves',
  'Master/Mistress/Owner',
  'Relationship',
  'Gender',
  'Body modifications',
  'Age',
  'Apparent Age',
];

/// RPing preferences fields, capture order.
const List<String> fListRpingPreferenceFields = [
  'Grammar competence',
  'Desired post length',
  'Desired RP method',
  'Desired RP length',
  'Post Perspective',
  'Furry preference',
  'Grammar competence required',
  'Language preference',
  'Currently looking for',
];

/// Kink categories, capture order. Age Related kinks are
/// still screened by the hard minor block — listing a
/// minor signal there never unlocks anything.
const List<String> fListKinkCategories = [
  'General Kinks',
  'Character Preferences',
  'Gender Preferences',
  'Species Preferences',
  'Age Related',
  'Anal Sex & Play',
  'Vaginal Sex & Play',
  'Oral Sex & Play',
  'Cock Play',
  'Cum Related',
  'Penetration & Sexual Themes',
  'Roleplay Preferences',
  'Themes & Settings',
  'Body Worship & Play',
  'Dress Up & Materials',
  'Dom / Sub & Psyche Play',
  'BDSM',
  'Roughness / Pain',
  'Gore / Torture / Death',
  'Inflation, Growth, & Sizeplay',
  'Transformation',
  'Pregnancy & Breeding',
  'Vore & Unbirth',
  'Unclean Themes & Play',
  'Watersports & Scat',
];

/// Why an F-List character image set would be rejected, or
/// null when it fits: at most [fListImagesMax] images,
/// PNG/JPG/GIF, strictly under [fListImageMaxMb] MB and
/// under [fListImageMaxSide] px per side when known.
String? validateFListCharacterImages(
  List<({String fileName, int fileSize, int? width, int? height})> files,
) {
  if (files.length > fListImagesMax) {
    return 'F-List takes at most $fListImagesMax character '
        'images; this has ${files.length}.';
  }
  for (final file in files) {
    final String extension = file.fileName.split('.').last.toLowerCase();
    if (!fListImageExtensions.contains(extension)) {
      return '${file.fileName}: F-List images are PNG/JPG/GIF only.';
    }
    if (file.fileSize >= fListImageMaxMb * 1024 * 1024) {
      return '${file.fileName}: F-List images must be less '
          'than $fListImageMaxMb MB.';
    }
    if ((file.width ?? 0) >= fListImageMaxSide ||
        (file.height ?? 0) >= fListImageMaxSide) {
      return '${file.fileName}: F-List images must be '
          'smaller than $fListImageMaxSide px in width '
          'and height.';
    }
  }
  return null;
}

Map<String, String> _stringMap(Object? raw) => {
  if (raw is Map)
    for (final MapEntry<Object?, Object?> e in raw.entries)
      if (e.key is String &&
          e.value is String &&
          (e.value as String).isNotEmpty)
        e.key as String: e.value as String,
};

class FListSubmissionDetails {
  const FListSubmissionDetails({
    this.name = '',
    this.description = '',
    this.avatar = '',
    this.removeAvatar = false,
    this.isPublic = true,
    this.showTimezone = true,
    this.unbookmarkable = false,
    this.showBadges = false,
    this.displayFriends = false,
    this.customKinksSortFirst = false,
    this.guestbook = false,
    this.moderateGuestbook = false,
    this.showInCharacterList = false,
    this.characterList = '',
    this.images = '',
    this.contactSites = const {},
    this.sexualDetails = const {},
    this.generalDetails = const {},
    this.rpingPreferences = const {},
    this.kinks = '',
    this.customKinks = '',
  });

  /// Character name (the first create step; age/species
  /// on this form are the character's, not the human's).
  final String name;

  /// Basic details description, BBCode with preview.
  final String description;

  /// Avatar file/URL/post text, [fListAvatarSize]×
  /// [fListAvatarSize]; may take hours to show to all.
  final String avatar;
  final bool removeAvatar;

  /// Settings, capture defaults: public and timezone on.
  final bool isPublic;
  final bool showTimezone;
  final bool unbookmarkable;
  final bool showBadges;
  final bool displayFriends;
  final bool customKinksSortFirst;
  final bool guestbook;
  final bool moderateGuestbook;

  /// Character List: show in a list, and which list.
  final bool showInCharacterList;
  final String characterList;

  /// Character images, one per line (file/URL/post), in
  /// display order — drag to reorder there, line order
  /// here. At most [fListImagesMax].
  final String images;

  /// Profile info field values by capture field name;
  /// empty fields are simply absent.
  final Map<String, String> contactSites;
  final Map<String, String> sexualDetails;
  final Map<String, String> generalDetails;
  final Map<String, String> rpingPreferences;

  /// Kinks picked per category, one per line as
  /// `Category: kink` (bare kink lines count too).
  final String kinks;

  /// Custom kinks, one per line, at most
  /// [fListCustomKinksMax].
  final String customKinks;

  List<String> get imageList => [
    for (final String line in images.split('\n'))
      if (line.trim().isNotEmpty) line.trim(),
  ];

  List<String> get kinkList => [
    for (final String line in kinks.split('\n'))
      if (line.trim().isNotEmpty) line.trim(),
  ];

  List<String> get customKinkList => [
    for (final String line in customKinks.split('\n'))
      if (line.trim().isNotEmpty) line.trim(),
  ];

  String get age => generalDetails['Age'] ?? '';
  String get apparentAge => generalDetails['Apparent Age'] ?? '';

  /// The hard block, no unlock: stated/apparent age under
  /// 18, or a minor signal anywhere in this adults-only
  /// form (description, kinks, custom kinks, profile
  /// fields). Reuses the shared prohibited rule.
  bool get isHardBlocked =>
      fListProfileIsProhibited(
        kinkTags: [...kinkList, ...customKinkList],
        apparentAge: apparentAge,
      ) ||
      _ageUnder18(age) ||
      hasMinorSignal(name) ||
      hasMinorSignal(description, prose: true) ||
      [
        ...sexualDetails.values,
        ...generalDetails.values,
      ].any((value) => hasMinorSignal(value));

  static bool _ageUnder18(String raw) {
    final String value = raw.trim();
    if (value.isEmpty) return false;
    if (hasMinorSignal(value)) return true;
    final int? years = int.tryParse(
      RegExp(r'\d{1,3}').firstMatch(value)?.group(0) ?? '',
    );
    return years != null && years < 18;
  }

  List<String> get problems => [
    if (isHardBlocked)
      'Blocked: sexual content with minors is prohibited '
          'in FluffyHoofs and cannot be unlocked. F-List '
          'characters here must be adults (age and '
          'apparent age 18+, no minor signals in the '
          'description, kinks or profile).',
    if (name.trim().isEmpty) 'F-List needs the character name.',
    if (imageList.length > fListImagesMax)
      'F-List takes at most $fListImagesMax character '
          'images; this has ${imageList.length}.',
    if (customKinkList.length > fListCustomKinksMax)
      'F-List custom kinks cap at $fListCustomKinksMax; '
          'this has ${customKinkList.length}.',
    'F-List character creation is not wired in the app '
        'yet — a sanitized HAR of the create-character '
        'flow wires it. The draft keeps these details '
        'for posting manually on F-List; nothing is sent.',
  ];

  FListSubmissionDetails copyWith({
    String? name,
    String? description,
    String? avatar,
    bool? removeAvatar,
    bool? isPublic,
    bool? showTimezone,
    bool? unbookmarkable,
    bool? showBadges,
    bool? displayFriends,
    bool? customKinksSortFirst,
    bool? guestbook,
    bool? moderateGuestbook,
    bool? showInCharacterList,
    String? characterList,
    String? images,
    Map<String, String>? contactSites,
    Map<String, String>? sexualDetails,
    Map<String, String>? generalDetails,
    Map<String, String>? rpingPreferences,
    String? kinks,
    String? customKinks,
  }) => FListSubmissionDetails(
    name: name ?? this.name,
    description: description ?? this.description,
    avatar: avatar ?? this.avatar,
    removeAvatar: removeAvatar ?? this.removeAvatar,
    isPublic: isPublic ?? this.isPublic,
    showTimezone: showTimezone ?? this.showTimezone,
    unbookmarkable: unbookmarkable ?? this.unbookmarkable,
    showBadges: showBadges ?? this.showBadges,
    displayFriends: displayFriends ?? this.displayFriends,
    customKinksSortFirst: customKinksSortFirst ?? this.customKinksSortFirst,
    guestbook: guestbook ?? this.guestbook,
    moderateGuestbook: moderateGuestbook ?? this.moderateGuestbook,
    showInCharacterList: showInCharacterList ?? this.showInCharacterList,
    characterList: characterList ?? this.characterList,
    images: images ?? this.images,
    contactSites: contactSites ?? this.contactSites,
    sexualDetails: sexualDetails ?? this.sexualDetails,
    generalDetails: generalDetails ?? this.generalDetails,
    rpingPreferences: rpingPreferences ?? this.rpingPreferences,
    kinks: kinks ?? this.kinks,
    customKinks: customKinks ?? this.customKinks,
  );

  Map<String, dynamic> toJson() => {
    'name': name,
    'description': description,
    'avatar': avatar,
    'remove_avatar': removeAvatar,
    'public': isPublic,
    'show_timezone': showTimezone,
    'unbookmarkable': unbookmarkable,
    'show_badges': showBadges,
    'display_friends': displayFriends,
    'custom_kinks_sort_first': customKinksSortFirst,
    'guestbook': guestbook,
    'moderate_guestbook': moderateGuestbook,
    'show_in_character_list': showInCharacterList,
    'character_list': characterList,
    'images': images,
    'contact_sites': contactSites,
    'sexual_details': sexualDetails,
    'general_details': generalDetails,
    'rping_preferences': rpingPreferences,
    'kinks': kinks,
    'custom_kinks': customKinks,
  };

  factory FListSubmissionDetails.fromJson(Map<String, dynamic> json) =>
      FListSubmissionDetails(
        name: json['name'] as String? ?? '',
        description: json['description'] as String? ?? '',
        avatar: json['avatar'] as String? ?? '',
        removeAvatar: json['remove_avatar'] as bool? ?? false,
        isPublic: json['public'] as bool? ?? true,
        showTimezone: json['show_timezone'] as bool? ?? true,
        unbookmarkable: json['unbookmarkable'] as bool? ?? false,
        showBadges: json['show_badges'] as bool? ?? false,
        displayFriends: json['display_friends'] as bool? ?? false,
        customKinksSortFirst: json['custom_kinks_sort_first'] as bool? ?? false,
        guestbook: json['guestbook'] as bool? ?? false,
        moderateGuestbook: json['moderate_guestbook'] as bool? ?? false,
        showInCharacterList: json['show_in_character_list'] as bool? ?? false,
        characterList: json['character_list'] as String? ?? '',
        images: json['images'] as String? ?? '',
        contactSites: _stringMap(json['contact_sites']),
        sexualDetails: _stringMap(json['sexual_details']),
        generalDetails: _stringMap(json['general_details']),
        rpingPreferences: _stringMap(json['rping_preferences']),
        kinks: json['kinks'] as String? ?? '',
        customKinks: json['custom_kinks'] as String? ?? '',
      );

  String toJsonString() => jsonEncode(toJson());

  static FListSubmissionDetails? fromJsonString(String raw) {
    if (raw.trim().isEmpty) return null;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map) {
        return FListSubmissionDetails.fromJson(decoded.cast<String, dynamic>());
      }
    } on FormatException {
      return null;
    }
    return null;
  }
}
