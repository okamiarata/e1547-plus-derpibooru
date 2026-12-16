import 'package:e1547/shared/data/l10n.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:e1547/post/data/flist_gallery.dart'
    show fListIsNoResultsError, fListNormalizeSearchWords;
import 'package:e1547/post/data/prohibited_content.dart';
import 'package:e1547/shared/data/dio.dart';
import 'package:e1547/shared/data/sha256.dart';
import 'package:e1547/studio/data/character.dart';
import 'package:e1547/studio/data/journal_block.dart';
import 'package:e1547/studio/data/wiki_article.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse, parseFragment;

/// Syncs safe profile fields of a character from an external
/// roleplay site (f-list.net or wolfery.com) into the local
/// character gallery.
///
/// Read-only in both directions that matter: it never writes
/// anything to the remote site, and it never overwrites the local
/// character without the user confirming a preview first (see
/// `CharacterProfileSyncResult.applyTo` and the sync dialog).
/// Credentials are passed per call and never stored anywhere.
///
/// What is imported: name, species, gender, sexuality,
/// pronouns, description, lore (Wolfery "about"), images, and
/// for F-List the full profile mapped to the character columns
/// (Okami 2026-12-08): overview as wiki-style Journal blocks
/// (BBCode rendered, inline images kept), general details to
/// Appearance, RPing preferences to the Roleplay column, and
/// sexual details + kinks (Fave/Yes/Maybe/No) to the NSFW
/// column. Wolfery tags are shown in the preview but never
/// written to the character's tags.
///
/// ## f-list.net — VERIFIED live 2026-12-03 (curl)
/// - The public profile page `https://www.f-list.net/c/<name>`
///   renders fully without login once the 18+ warning cookie
///   (`warning=1`) is accepted, so v1 reads that page — no
///   account needed. The first request without the cookie only
///   returns the warning interstitial.
/// - `POST /json/getApiTicket.php` is live and answers JSON
///   (`{"error":"Login Failed. …"}` for bad credentials), but
///   every candidate character-data endpoint 404s:
///   `getCharacterData.php`, `getCharacterList.php`,
///   `getMappingList.php` (POST and GET, with and without
///   `.php`). The eribo function names the research inferred
///   those paths from do not map to real routes, so the JSON API
///   path is NOT implemented — do not invent endpoints.
/// - Profile images: avatar (`<img width="100" height="100">`),
///   inline description images, and every static.f-list.net
///   image in the page (Images tab) are imported; related
///   characters' avatars are excluded.
///
/// ## wolfery.com — PARTIALLY verified 2026-12-03
/// - `wss://api.wolfery.com` answers `101 Switching Protocols`
///   to a WebSocket upgrade with `Origin: https://wolfery.com`
///   (verified with a raw handshake). The Resgate call flow
///   (`auth.login` with `base64(sha256(password))`,
///   `call.core.getPlayer`, `get core.char.<id>.details`) follows
///   the author's own forum example and real client logs, but
///   could NOT be exercised end to end here: no Wolfery account
///   was available, and the test server
///   `wss://api.test.mucklet.com` answers `403 Forbidden` to
///   the upgrade from this environment. Treat the flow as
///   implemented-but-unverified until a real login is tried.
/// - There is no global search and no public profile URL: only
///   the account's own characters (`player.chars`) can be read.
/// - Resolving an image `rid` (`core.char.img.…`) to a
///   downloadable URL is unverified: the rid is surfaced on the
///   result (`imageRid`) but no URL is guessed from it.
/// - `dart:io` WebSocket is used on purpose (no new dependency);
///   that also means Wolfery sync is unavailable on web builds.
class CharacterProfileSyncException implements Exception {
  const CharacterProfileSyncException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Safe profile fields imported from an external roleplay site.
///
/// Every field except [name] is optional: what the source does
/// not provide stays as it is on the local character. [tags] are
/// Wolfery roleplay tags — shown in the preview, but [applyTo]
/// deliberately does not write them to the character, because
/// they are role tags, not image-search tags.
class CharacterProfileSyncResult {
  CharacterProfileSyncResult({
    required this.name,
    this.species = '',
    this.description = '',
    this.genderIdentity = '',
    this.sexuality = '',
    this.pronouns = '',
    this.lore = '',
    this.images = const [],
    this.infoBlocks = const [],
    this.roleplayBlocks = const [],
    this.nsfwBlocks = const [],
    this.appearance = '',
    this.nsfwFetishes = '',
    this.kinks = const {},
    this.nsfwGenitals = '',
    this.nsfwAllowed = '',
    this.nsfwNotAllowed = '',
    this.isRoleplay = false,
    this.isNsfw = false,
    this.characterId,
    this.isBookmarked,
    this.roleplaySystem = '',
    this.roleplaySkills = const [],
    this.roleplayCurrency = '',
    this.roleplayEnemies = '',
    this.roleplayAllies = '',
    this.personality = '',
    this.inventory = '',
    this.tags = const [],
    this.imageRid,
    required this.source,
    required this.link,
  });

  final String name;

  final String species;

  final String description;

  final String genderIdentity;

  final String sexuality;

  final String pronouns;

  /// Wolfery "about" text, mapped to the character's lore.
  final String lore;

  /// Avatar / image URLs (only values that are real http URLs).
  final List<CharacterImage> images;

  /// Wiki-style overview blocks (F-List description rendered).
  final List<JournalBlock> infoBlocks;
  final List<JournalBlock> roleplayBlocks;
  final List<JournalBlock> nsfwBlocks;
  final String appearance;
  final String nsfwFetishes;

  /// F-List kinks by preference list (`Fave`, `Yes`, `Maybe`,
  /// `No`), preserved for detail tags; [nsfwFetishes] remains
  /// the flattened import-column form.
  final Map<String, List<String>> kinks;
  final String nsfwGenitals;
  final String nsfwAllowed;
  final String nsfwNotAllowed;
  final bool isRoleplay;
  final bool isNsfw;

  /// F-List character id and bookmark state from the profile
  /// action menu, when the served page carries them.
  final String? characterId;
  final bool? isBookmarked;

  /// Editable import-dialog NSFW choice; overrides [isNsfw].
  bool? nsfwChoice;

  /// Roleplay column fields (D&D Beyond / Kiln imports).
  final String roleplaySystem;
  final List<RoleplaySkill> roleplaySkills;
  final String roleplayCurrency;
  final String roleplayEnemies;
  final String roleplayAllies;
  final String personality;
  final String inventory;

  /// Roleplay tags from the source (preview only, never applied).
  final List<String> tags;

  /// Wolfery image resource id (`core.char.img.…`), when the
  /// profile has an image whose URL could not be resolved.
  final String? imageRid;

  /// Source host, e.g. `'f-list.net'`, `'wolfery.com'`,
  /// `'dndbeyond.com'` or `'kilnrpg.com'`.
  final String source;

  /// Canonical profile URL, or `''` for Wolfery (no public URL).
  final String link;

  /// True when the result carries at least one safe field worth
  /// importing beyond the name itself (the name alone comes from
  /// the link the user pasted, so it is not enough).
  bool get hasImportableFields =>
      species.isNotEmpty ||
      description.isNotEmpty ||
      genderIdentity.isNotEmpty ||
      sexuality.isNotEmpty ||
      pronouns.isNotEmpty ||
      lore.isNotEmpty ||
      images.isNotEmpty ||
      infoBlocks.isNotEmpty ||
      nsfwFetishes.isNotEmpty;

  /// Returns [existing] with the imported fields applied: a field
  /// is only overwritten when the result carries a non-empty
  /// value for it, and new image URLs are appended (never
  /// replacing the local images). Tags are never applied. The
  /// profile origin is always recorded on the character
  /// (`profileSource`), so the character shows under this source
  /// in the gallery filter — even when every other field was
  /// already filled in.
  StudioCharacter applyTo(StudioCharacter existing) {
    final List<CharacterImage> images = List.of(existing.images);
    for (final CharacterImage image in this.images) {
      if (!images.contains(image)) images.add(image);
    }
    return existing.copyWith(
      name: name,
      species: species.isNotEmpty ? species : null,
      description: description.isNotEmpty ? description : null,
      genderIdentity: genderIdentity.isNotEmpty ? genderIdentity : null,
      sexuality: sexuality.isNotEmpty ? sexuality : null,
      pronouns: pronouns.isNotEmpty ? pronouns : null,
      lore: lore.isNotEmpty ? lore : null,
      images: images,
      infoBlocks: infoBlocks.isNotEmpty ? infoBlocks : null,
      roleplayBlocks: roleplayBlocks.isNotEmpty ? roleplayBlocks : null,
      nsfwBlocks: nsfwBlocks.isNotEmpty ? nsfwBlocks : null,
      appearance: appearance.isNotEmpty ? appearance : null,
      nsfwFetishes: nsfwFetishes.isNotEmpty ? nsfwFetishes : null,
      nsfwGenitals: nsfwGenitals.isNotEmpty ? nsfwGenitals : null,
      nsfwAllowed: nsfwAllowed.isNotEmpty ? nsfwAllowed : null,
      nsfwNotAllowed: nsfwNotAllowed.isNotEmpty ? nsfwNotAllowed : null,
      isRoleplay: isRoleplay ? true : null,
      isNsfw: nsfwChoice ?? isNsfw,
      roleplaySystem: roleplaySystem.isNotEmpty ? roleplaySystem : null,
      roleplaySkills: roleplaySkills.isNotEmpty ? roleplaySkills : null,
      roleplayCurrency: roleplayCurrency.isNotEmpty ? roleplayCurrency : null,
      roleplayEnemies: roleplayEnemies.isNotEmpty ? roleplayEnemies : null,
      roleplayAllies: roleplayAllies.isNotEmpty ? roleplayAllies : null,
      personality: personality.isNotEmpty ? personality : null,
      inventory: inventory.isNotEmpty ? inventory : null,
      profileSource: source,
      // Importing an F-List character auto-links its image
      // pool (§166): the pool search for the character name on
      // f-list.net, deduped against existing links.
      linkedItems: source == 'f-list.net'
          ? [
              ...existing.linkedItems,
              if (!existing.linkedItems.any(
                (item) =>
                    item.kind == 'pool' &&
                    item.source == 'f-list.net' &&
                    item.ref.toLowerCase() == name.toLowerCase(),
              ))
                CharacterLinkedItem(
                  kind: 'pool',
                  ref: name,
                  title: '$name · f-list.net',
                  source: 'f-list.net',
                ),
            ]
          : null,
    );
  }
}

// ---------------------------------------------------------------------------
// f-list.net
// ---------------------------------------------------------------------------

/// Parses an f-list profile link
/// (`https://www.f-list.net/c/<character name>`) into the
/// character name, or `null` when the link is not one.
String? parseFListProfileLink(String link) {
  final Uri? uri = Uri.tryParse(link.trim());
  if (uri == null || uri.host.isEmpty) return null;
  final String host = uri.host.toLowerCase();
  if (host != 'f-list.net' && host != 'www.f-list.net') return null;
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (segments.length < 2 || segments[0] != 'c') return null;
  // `Uri.pathSegments` already URL-decodes (`%20` → space), and a
  // name with a `/` in it would arrive as extra segments.
  final String name = segments.sublist(1).join(' ').trim();
  return name.isEmpty ? null : name;
}

/// The canonical public profile URL for an f-list character.
String fListProfileUrl(String name) =>
    'https://www.f-list.net/c/${Uri.encodeComponent(name)}/';

/// Parses a fetched f-list profile page (raw HTML) into a sync
/// result, using the live page structure verified 2026-12-03:
/// infotags as `<span class="taglabel">Gender</span>: Male`,
/// the description in `#tabs-1 .FormattedBlock`, and the avatar
/// as the 100×100 image under `/images/avatar/`.
///
///
/// Throws [CharacterProfileSyncException] when the page is the
/// 18+ warning interstitial, a 404 page, or carries no safe
/// fields to import.
CharacterProfileSyncResult parseFListCharacterHtml(
  String html,
  String name, {
  List<CharacterImage> extraImages = const [],
  bool requireImportableFields = true,
}) {
  final Document doc = parse(html);
  final String title = doc.querySelector('title')?.text.trim() ?? '';
  if (title.contains('Warning')) {
    throw const CharacterProfileSyncException(
      'F-List showed its 18+ warning page instead of the profile. '
      'Open the profile once in your browser, accept the warning, '
      'then try again.',
    );
  }
  if (title.contains('Error 404')) {
    throw CharacterProfileSyncException(
      'No character named "$name" on F-List.',
    );
  }
  // Every infotag on the page (sidebar + Info tab), first
  // non-empty value per label: general details, RPing
  // preferences and sexual details all map below.
  final Map<String, String> info = {};
  for (final Element label in doc.querySelectorAll('span.taglabel')) {
    final String key = label.text
        .trim()
        .replaceAll(RegExp(r':\s*$'), '')
        .toLowerCase();
    final String value = _infotagValue(label);
    if (value.isNotEmpty) info.putIfAbsent(key, () => value);
  }
  String lines(List<String> keys) => [
    for (final String key in keys)
      if ((info[key] ?? '').isNotEmpty)
        '${key[0].toUpperCase()}${key.substring(1)}: ${info[key]}',
  ].join('\n');

  final Element? block =
      doc.querySelector('#tabs-1 .FormattedBlock') ??
      doc.querySelector('.FormattedBlock');
  final String rawDescription = block == null
      ? ''
      : (parseFragment(
                  block.innerHtml.replaceAll(
                    RegExp(r'<br\s*/?>', caseSensitive: false),
                    '\n',
                  ),
                ).text ??
                '')
            .split('\n')
            .map((line) => line.trim())
            .join('\n')
            .replaceAll(RegExp(r'\n{3,}'), '\n\n')
            .trim();

  // Images: only this character's avatar plus real character
  // images. Real uploads live under /images/charimage/<id>.<ext>
  // on the static host; every other static image is site
  // chrome (header logo, RTA badge, F-List book icon, related
  // characters' avatars) and must never import, like wiki
  // header/footer images (phone evidence 2026-12-08: the
  // Images grid showed RTA/book chrome and broken tiles).
  // Within charimage, collect every served shape: src,
  // data-src, srcset, linked href, background-image,
  // protocol-relative, relative, http and escaped script URLs
  // (inline Overview images and Images-tab data).
  final List<CharacterImage> images = [];
  final Set<String> seenImages = {};
  final String slug = name.toLowerCase().replaceAll(' ', '_');
  // charimage/<id>.<ext> is the gallery file; inline
  // description images render as charinline/<aa>/<bb>/<hash>
  // (HAR character-open 2026-12-10).
  final RegExp charImagePattern = RegExp(
    r'^https://static\.f-list\.net/images/'
    r'(?:charimage/\d+|charinline/[0-9a-f]{2}/[0-9a-f]{2}/[0-9a-f]+)'
    r'\.(?:jpg|jpeg|png|gif|webp)$',
    caseSensitive: false,
  );
  String? normalize(String raw) {
    String url = raw.trim().replaceAll(r'\/', '/');
    // Strip query/fragment: thumbnails may carry sizing params
    // that break the tile; the bare file is the real image.
    url = url.split('?').first.split('#').first;
    if (url.startsWith('//')) url = 'https:$url';
    if (url.startsWith('/images/')) {
      url = 'https://static.f-list.net$url';
    }
    if (url.startsWith('http://')) {
      url = 'https://${url.substring('http://'.length)}';
    }
    return url.startsWith('https://') ? url : null;
  }

  void addImage(String raw) {
    final String? url = normalize(raw);
    if (url == null || !charImagePattern.hasMatch(url)) return;
    if (!seenImages.add(url)) return;
    images.add(CharacterImage.url(url));
  }

  // Avatar: only the file named for this character; related
  // characters' avatars and chrome stay out. No match means
  // no avatar rather than someone else's.
  final List<String> avatarCandidates = [];
  final List<String> otherCandidates = [];
  void collect(String raw, {bool bigAvatar = false}) {
    final String? url = normalize(raw);
    if (url == null) return;
    if (url.contains('/images/avatar/')) {
      final String file = url.split('/').last.toLowerCase();
      if (bigAvatar ||
          file == '$slug.png' ||
          file == '$slug.jpg' ||
          file == '$slug.gif') {
        avatarCandidates.add(url);
      }
    } else if (charImagePattern.hasMatch(url)) {
      otherCandidates.add(url);
    }
  }

  for (final Element el in doc.querySelectorAll('img, a, div, span, td')) {
    for (final String attr in const [
      'src',
      'data-src',
      'data-original',
      'href',
    ]) {
      collect(
        el.attributes[attr] ?? '',
        bigAvatar:
            el.attributes['width'] == '100' && el.attributes['height'] == '100',
      );
    }
    final String srcset = el.attributes['srcset'] ?? '';
    for (final String part in srcset.split(',')) {
      collect(part.trim().split(RegExp(r'\s+')).first);
    }
    final String style = el.attributes['style'] ?? '';
    for (final RegExpMatch match in RegExp(
      r'url\(([^)]+)\)',
    ).allMatches(style)) {
      collect(match.group(1)!.replaceAll('"', '').replaceAll("'", ''));
    }
  }
  // Image URLs embedded in scripts (Images tab data), in
  // https, http, protocol-relative and escaped shapes.
  final String unescaped = html.replaceAll(r'\/', '/');
  for (final RegExpMatch match in RegExp(
    r'(?:https?:)?//static\.f-list\.net/images/[^\s"'
    r"'<>]+",
  ).allMatches(unescaped)) {
    collect(match.group(0)!);
  }
  if (avatarCandidates.isNotEmpty) {
    final String avatar = avatarCandidates.first;
    if (seenImages.add(avatar)) images.add(CharacterImage.url(avatar));
  }
  for (final String url in otherCandidates) {
    addImage(url);
  }
  for (final CharacterImage image in extraImages) {
    addImage(image.path);
  }

  // Overview as wiki-style blocks: rendered HTML when the page
  // carries it, BBCode converted when it carries raw BBCode
  // (phone evidence 2026-12-08: description imported as raw
  // [center][color=...] text with [img=id] placeholders).
  List<JournalBlock> infoBlocks = const [];
  String description = rawDescription;
  if (block != null &&
      block.querySelector('img, a, b, i, blockquote') != null) {
    infoBlocks =
        wikiArticleBlocksFromHtml(
              block.innerHtml,
              baseUrl: 'https://www.f-list.net',
            )
            .where(
              (b) =>
                  b.type != JournalBlockType.text || b.text.trim().isNotEmpty,
            )
            .toList();
  }
  if (RegExp(
    r'\[(?:b|i|center|color|quote|collapse|img)[=\]]',
  ).hasMatch(rawDescription)) {
    infoBlocks = fListBbCodeBlocks(
      rawDescription,
      images: images,
      profileUrl: fListProfileUrl(name),
    );
    description = fListBbCodePlainText(rawDescription);
  }
  if (infoBlocks.isEmpty && description.isNotEmpty) {
    infoBlocks = [
      for (final String para in description.split(RegExp(r'\n\s*\n')))
        if (para.trim().isNotEmpty) JournalBlock.text(para.trim()),
    ];
  }
  // Gallery grid at the end of the overview, wiki style.
  final List<JournalBlock> gallery = [
    for (final CharacterImage image in images.skip(1))
      JournalBlock.image(kind: 'url', value: image.path),
  ];
  if (gallery.length > 1) {
    infoBlocks = [
      ...infoBlocks,
      JournalBlock.heading('Images'),
      JournalBlock.grid(gallery),
    ];
  }

  final Map<String, List<String>> kinks = _fListKinks(doc);
  // Hard prohibited category (Okami, 2026-12-12): a
  // character whose accepted kinks or apparent age
  // indicate a minor in a sexual context cannot be
  // imported at all. A kink under "No" is a refusal.
  if (fListProfileIsProhibited(
    kinkTags: [
      ...(kinks['Fave'] ?? const []),
      ...(kinks['Yes'] ?? const []),
      ...(kinks['Maybe'] ?? const []),
    ],
    apparentAge: info['apparent age'] ?? info['age'] ?? '',
  )) {
    throw const CharacterProfileSyncException(prohibitedContentMessage);
  }
  String kinkLine(String key) =>
      (kinks[key] ?? const []).isEmpty ? '' : '$key: ${kinks[key]!.join(', ')}';
  final String fetishes = [
    kinkLine('Fave'),
    kinkLine('Yes'),
    kinkLine('Maybe'),
    kinkLine('No'),
  ].where((line) => line.isNotEmpty).join('\n');
  final String sexual = lines(['dom/sub role', 'position']);
  final String rp = lines([
    'desired post length',
    'desired rp length',
    'desired rp method',
    'grammar competence',
    'language preference',
    'post perspective',
  ]);

  final ({String? characterId, bool? isBookmarked}) bookmark =
      _fListBookmarkState(doc);
  final CharacterProfileSyncResult result = CharacterProfileSyncResult(
    name: name,
    characterId: bookmark.characterId,
    isBookmarked: bookmark.isBookmarked,
    species: info['species'] ?? '',
    description: description,
    genderIdentity: info['gender'] ?? '',
    sexuality: info['orientation'] ?? '',
    pronouns: info['pronouns'] ?? '',
    images: images,
    infoBlocks: infoBlocks,
    roleplayBlocks: rp.isEmpty
        ? const []
        : [JournalBlock.heading('RPing preferences'), JournalBlock.text(rp)],
    nsfwBlocks: sexual.isEmpty
        ? const []
        : [JournalBlock.heading('Sexual details'), JournalBlock.text(sexual)],
    appearance: lines([
      'apparent age',
      'build',
      'height/length',
      'eye color',
      'fur/scale/skin color',
    ]),
    personality: info['personality'] ?? '',
    nsfwFetishes: fetishes,
    kinks: kinks,
    nsfwGenitals: info['genitals'] ?? '',
    nsfwAllowed: [
      ...(kinks['Fave'] ?? const []),
      ...(kinks['Yes'] ?? const []),
    ].join(', '),
    nsfwNotAllowed: (kinks['No'] ?? const []).join(', '),
    isRoleplay: rp.isNotEmpty,
    // F-List is an adult directory: imported characters are
    // always marked NSFW automatically (Okami 2026-12-08);
    // the user can unmark locally afterwards.
    isNsfw: true,
    source: 'f-list.net',
    link: fListProfileUrl(name),
  );
  if (requireImportableFields && !result.hasImportableFields) {
    throw CharacterProfileSyncException(
      'The F-List profile of "$name" has no fields to import.',
    );
  }
  return result;
}

/// Bookmark action state from a profile page: the action menu
/// serves `#Character_PageAdd` as `bookmarkadd` or
/// `bookmarkdel`, with `FList.Character_track('<id>')` as its
/// click handler (HAR character-open 2026-12-10).
({String? characterId, bool? isBookmarked}) _fListBookmarkState(Document doc) {
  final Element? action = doc.querySelector('#Character_PageAdd');
  if (action == null) return (characterId: null, isBookmarked: null);
  final String onclick = action.attributes['onclick'] ?? '';
  final String? id = RegExp(
    r'''Character_track\(['"](\d+)['"]\)''',
  ).firstMatch(onclick)?.group(1);
  final Set<String> classes = action.classes;
  return (
    characterId: id,
    isBookmarked: classes.contains('bookmarkdel')
        ? true
        : classes.contains('bookmarkadd')
        ? false
        : null,
  );
}

/// Kink lists by Fave / Yes / Maybe / No, read defensively:
/// a heading element with that exact text, kinks in its
/// container's list items / links.
Map<String, List<String>> _fListKinks(Document doc) {
  final Map<String, List<String>> result = {};
  // Real profile structure (HAR character-open 2026-12-10):
  // <td id="Character_FetishlistFave"><h3>Fave</h3>
  // <a class="Character_Fetish ...">kink</a>… — an empty list
  // (e.g. No with no kinks) must stay empty, never fall back
  // to some other element whose text happens to be "No".
  for (final String key in const ['Fave', 'Yes', 'Maybe', 'No']) {
    final Element? cell = doc.querySelector('#Character_Fetishlist$key');
    if (cell != null) {
      final List<String> items = [];
      for (final Element item in cell.querySelectorAll('a.Character_Fetish')) {
        final String text = item.text.trim().replaceFirst(RegExp(r'^\*'), '');
        if (text.isNotEmpty &&
            !items.any((item) => item.toLowerCase() == text.toLowerCase())) {
          items.add(text);
        }
      }
      if (items.isNotEmpty) result[key] = items;
      continue;
    }
    for (final Element el in doc.querySelectorAll('div, td, th, span, b')) {
      if (el.text.trim() != key) continue;
      final Element? container = el.parent;
      if (container == null) continue;
      final List<String> items = [];
      for (final Element item in container.querySelectorAll('li, a')) {
        final String text = item.text.trim().replaceFirst(RegExp(r'^\*'), '');
        if (text.isNotEmpty &&
            text != key &&
            !items.any((item) => item.toLowerCase() == text.toLowerCase())) {
          items.add(text);
        }
      }
      if (items.isNotEmpty) {
        result[key] = items;
        break;
      }
    }
  }
  return result;
}

/// Plain text of F-List BBCode: formatting tags dropped,
/// collapse titles kept as headings lines, inline images as
/// their label.
String fListBbCodePlainText(String bbcode) {
  String text = bbcode
      .replaceAllMapped(
        RegExp(r'\[collapse=([^\]]+)\]', caseSensitive: false),
        (m) => '\n\n${m.group(1)}\n',
      )
      .replaceAll(RegExp(r'\[hr\]', caseSensitive: false), '\n\n')
      .replaceAllMapped(
        RegExp(r'\[img=\d+\]([^\[]*)\[/img\]', caseSensitive: false),
        (m) => '',
      )
      .replaceAll(RegExp(r'\[[^\]]+\]'), '');
  return text
      .split('\n')
      .map((line) => line.trim())
      .join('\n')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();
}

/// F-List BBCode as wiki-style Journal blocks: collapse titles
/// become headings, quotes text, [img=id]label[/img] the
/// matching gallery image when its URL carries the id, else a
/// link card to the profile (never a guessed image URL).
List<JournalBlock> fListBbCodeBlocks(
  String bbcode, {
  List<CharacterImage> images = const [],
  String profileUrl = '',
}) {
  final List<JournalBlock> blocks = [];
  final RegExp token = RegExp(
    r'\[collapse=([^\]]+)\]|\[img=(\d+)\]([^\[]*)\[/img\]|\[hr\]',
    caseSensitive: false,
  );
  int cursor = 0;
  void addText(String raw) {
    final String text = fListBbCodePlainText(raw);
    for (final String para in text.split(RegExp(r'\n\s*\n'))) {
      if (para.trim().isNotEmpty) blocks.add(JournalBlock.text(para.trim()));
    }
  }

  for (final RegExpMatch match in token.allMatches(bbcode)) {
    addText(bbcode.substring(cursor, match.start));
    cursor = match.end;
    if (match.group(1) != null) {
      blocks.add(JournalBlock.heading(match.group(1)!.trim()));
    } else if (match.group(2) != null) {
      final String id = match.group(2)!;
      final String label = (match.group(3) ?? '').trim();
      CharacterImage? found;
      for (final CharacterImage image in images) {
        if (image.path.contains(id)) found = image;
      }
      if (found != null) {
        blocks.add(
          JournalBlock.image(
            kind: 'url',
            value: found.path,
            caption: label.isEmpty ? null : label,
          ),
        );
      } else if (profileUrl.isNotEmpty) {
        blocks.add(
          JournalBlock.link(
            url: profileUrl,
            title: label.isEmpty ? 'F-List image' : label,
          ),
        );
      }
    }
  }
  addText(bbcode.substring(cursor));
  return blocks;
}

/// The value after an infotag label: the text node following the
/// `<span class="taglabel">` inside its parent (`: Male` in the
/// statbox, ` 24` in the Info tab where the colon is in the
/// label itself), up to the next element (`<br/>`).
String _infotagValue(Element label) {
  final Node? parent = label.parentNode;
  if (parent == null) return '';
  final List<Node> siblings = parent.nodes;
  final int index = siblings.indexOf(label);
  if (index < 0) return '';
  for (int i = index + 1; i < siblings.length; i++) {
    final Node node = siblings[i];
    if (node is Text) {
      return node.text.trim().replaceFirst(RegExp(r'^:\s*'), '').trim();
    }
    if (node is Element) return '';
  }
  return '';
}

Dio _fListProfileDio(Dio? dio) =>
    dio ??
    Dio(
      BaseOptions(
        headers: {
          HttpHeaders.userAgentHeader: _browserUserAgent,
          // Accept the 18+ warning once, so the server returns
          // the profile instead of the warning interstitial.
          HttpHeaders.cookieHeader: 'warning=1',
        },
        connectTimeout: const Duration(seconds: 30),
        sendTimeout: const Duration(seconds: 30),
        receiveTimeout: const Duration(seconds: 30),
      ),
    );

String _fListProfileName(String link) {
  final String? name = parseFListProfileLink(link);
  if (name == null) {
    throw const CharacterProfileSyncException(
      'That is not an F-List profile link '
      '(https://www.f-list.net/c/character name).',
    );
  }
  return name;
}

Future<String> _fetchFListProfileHtml(Dio client, String name) async {
  // A supplied Dio is the active F-List identity's transport:
  // its session cookie rides only to f-list.net (the client
  // interceptor strips it elsewhere). Add the age-warning
  // acknowledgement without replacing that session.
  final Object? existing = client.options.headers[HttpHeaders.cookieHeader];
  final String cookie = existing is String ? existing.trim() : '';
  final bool warned = cookie
      .split(';')
      .any((part) => part.trim().startsWith('warning='));
  try {
    final Response<String> response = await client.get<String>(
      fListProfileUrl(name),
      options: Options(
        responseType: ResponseType.plain,
        headers: {
          HttpHeaders.cookieHeader: warned
              ? cookie
              : cookie.isEmpty
              ? 'warning=1'
              : 'warning=1; $cookie',
          // Navigation shape (§101): a bare/XHR-shaped read
          // can serve a stripped page without the kink
          // cells, and the detail then showed no tags.
          'Accept':
              'text/html,application/xhtml+xml,'
              'application/xml;q=0.9,*/*;q=0.8',
          'Referer': fListProfileUrl(name),
        },
      ),
    );
    return response.data ?? '';
  } on DioException catch (e) {
    throw CharacterProfileSyncException(_dioErrorMessage(e, name));
  }
}

/// Fetches and parses one F-List profile without probing inline
/// image extensions. This is the deferred Gallery-detail read:
/// description, gender, sexuality and kinks come from the same
/// parser as the importer, while the image itself never waits
/// on the profile.
Future<CharacterProfileSyncResult> fetchFListCharacterProfile(
  String link, {
  Dio? dio,
}) async {
  final String name = _fListProfileName(link);
  // §101: one retry — a transient stripped/warning page
  // used to swallow the whole detail (no description, no
  // kinks, no gender/sexuality) in silence. The prohibited
  // verdict is never retried into visibility: it rethrows.
  Object? lastError;
  for (int attempt = 0; attempt < 2; attempt++) {
    try {
      final String html = await _fetchFListProfileHtml(
        _fListProfileDio(dio),
        name,
      );
      return parseFListCharacterHtml(
        html,
        name,
        requireImportableFields: false,
      );
    } on CharacterProfileSyncException catch (e) {
      if (e.message == prohibitedContentMessage) rethrow;
      lastError = e;
    } on Object catch (e) {
      lastError = e;
    }
  }
  Error.throwWithStackTrace(lastError!, StackTrace.current);
}

final Map<String, Future<CharacterProfileSyncResult?>>
_fListDetailProfileCache = {};

/// Cached [fetchFListCharacterProfile] for post detail, shared
/// by the description and tag sections so one profile page is
/// fetched once per identity/client generation. Failure is
/// reported as `null` and evicted, so reopening can retry and
/// Export character/Open are never blocked by it.
Future<CharacterProfileSyncResult?> fetchFListCharacterProfileCached(
  String link, {
  required Dio dio,
  required int identityId,
}) {
  final String? name = parseFListProfileLink(link);
  if (name == null) return Future<CharacterProfileSyncResult?>.value();
  final String key =
      '$identityId:${dio.queryGeneration ?? 0}:'
      '${name.toLowerCase()}';
  return _fListDetailProfileCache.putIfAbsent(key, () async {
    try {
      return await fetchFListCharacterProfile(link, dio: dio);
    } on Object {
      _fListDetailProfileCache.remove(key);
      return null;
    }
  });
}

/// Toggles the signed-in account's bookmark on one F-List
/// character and returns the new state.
///
/// Route verified from the site's own JS in
/// flist-bookmarks2.har (2026-12-10): the profile Bookmark
/// action POSTs `dest_character_id` + the page's CSRF token to
/// `json/userTrack.json`, answering `{error, state, count}`
/// with state `yes`/`no`. The profile is fetched fresh with
/// the identity's Dio so the character id, current state and
/// CSRF token are the ones the site just served; the token is
/// used transiently and never stored or logged.
Future<bool> toggleFListBookmark(String link, {required Dio dio}) async {
  final String name = _fListProfileName(link);
  final String html = await _fetchFListProfileHtml(dio, name);
  final Document doc = parse(html);
  final ({String? characterId, bool? isBookmarked}) bookmark =
      _fListBookmarkState(doc);
  final String? csrf = doc
      .querySelector('meta[name="csrf-token"]')
      ?.attributes['content']
      ?.trim();
  if (bookmark.characterId == null || csrf == null || csrf.isEmpty) {
    throw const CharacterProfileSyncException(
      'F-List did not serve a bookmark action for this '
      'character. Sign in with the website session and try '
      'again.',
    );
  }
  final Object? existing = dio.options.headers[HttpHeaders.cookieHeader];
  final String cookie = existing is String ? existing.trim() : '';
  final bool warned = cookie
      .split(';')
      .any((part) => part.trim().startsWith('warning='));
  try {
    final Response<dynamic> response = await dio.post<dynamic>(
      'https://www.f-list.net/json/userTrack.json',
      data: {'dest_character_id': bookmark.characterId, 'csrf_token': csrf},
      options: Options(
        contentType: Headers.formUrlEncodedContentType,
        headers: {
          HttpHeaders.cookieHeader: warned
              ? cookie
              : cookie.isEmpty
              ? 'warning=1'
              : 'warning=1; $cookie',
          'Referer': fListProfileUrl(name),
          // HAR flist-bookmark-character: jQuery XHR shape.
          'X-Requested-With': 'XMLHttpRequest',
          HttpHeaders.acceptHeader:
              'application/json, text/javascript, */*; q=0.01',
        },
      ),
    );
    final Object? data = response.data;
    final Map<dynamic, dynamic> json = data is Map
        ? data
        : data is String && data.trim().startsWith('{')
        ? jsonDecode(data) as Map<dynamic, dynamic>
        : const {};
    final String error = '${json['error'] ?? ''}'.trim();
    if (error.isNotEmpty) {
      throw CharacterProfileSyncException('F-List bookmark failed: $error');
    }
    final String state = '${json['state'] ?? ''}'.trim().toLowerCase();
    if (state == 'yes' || state == 'no') {
      _fListDetailProfileCache.removeWhere(
        (key, _) => key.endsWith(':${name.toLowerCase()}'),
      );
      return state == 'yes';
    }
    throw const CharacterProfileSyncException(
      'F-List bookmark answered without a state. Try again.',
    );
  } on CharacterProfileSyncException {
    rethrow;
  } on DioException catch (e) {
    throw CharacterProfileSyncException(_dioErrorMessage(e, name));
  }
}

/// Fetches an f-list character's public profile page and parses
/// its safe fields. No login is needed: the page renders without
/// an account once the 18+ warning cookie is sent (verified
/// live 2026-12-03).
///
/// Pass a [dio] only to inject a fake transport in tests.
Future<CharacterProfileSyncResult> syncFListCharacterFromLink(
  String link, {
  Dio? dio,
}) async {
  final String name = _fListProfileName(link);
  final Dio client = _fListProfileDio(dio);
  final String html = await _fetchFListProfileHtml(client, name);
  final List<CharacterImage> probed = await _probeFListInlineImages(
    client,
    html,
  );
  return parseFListCharacterHtml(html, name, extraImages: probed);
}

/// One F-List character-search result (contact-style row).
class FListSearchResult {
  const FListSearchResult({required this.name, this.avatarUrl, this.subtitle});

  final String name;
  final String? avatarUrl;
  final String? subtitle;

  String get link => fListProfileUrl(name);
}

/// One page of F-List search results. [nextUrl] is the site's
/// own next-page link when the results page carries one.
class FListSearchResultsPage {
  const FListSearchResultsPage({required this.results, this.nextUrl});

  final List<FListSearchResult> results;
  final String? nextUrl;
}

/// Parses F-List search-results HTML: character links
/// (`/c/<name>`) with the avatar image from the same result
/// container. Header/footer chrome and duplicate links are
/// dropped; only `/images/avatar/` images count as avatars.
FListSearchResultsPage parseFListSearchHtml(String html, {String? baseUrl}) {
  final Document doc = parse(html);
  final Uri base = Uri.parse(baseUrl ?? 'https://www.f-list.net/');
  final Map<String, FListSearchResult> byName = {};
  for (final Element anchor in doc.querySelectorAll('a[href]')) {
    final String href = anchor.attributes['href'] ?? '';
    final Uri? uri = Uri.tryParse(href);
    if (uri == null) continue;
    final Uri resolved = base.resolveUri(uri);
    if (resolved.host != 'f-list.net' && resolved.host != 'www.f-list.net') {
      continue;
    }
    final String? name = parseFListProfileLink(resolved.toString());
    if (name == null) continue;
    Element? ancestor = anchor.parent;
    bool chrome = false;
    while (ancestor != null) {
      if (const {'header', 'footer', 'nav'}.contains(ancestor.localName)) {
        chrome = true;
        break;
      }
      ancestor = ancestor.parent;
    }
    if (chrome) continue;
    final String key = name.toLowerCase();
    if (byName.containsKey(key)) continue;
    // Avatar: inside the link, or a sibling in the smallest
    // ancestor that mentions only this character.
    String? avatar;
    Element? container = anchor;
    for (int depth = 0; depth < 5 && container != null; depth++) {
      final Set<String> names = {
        for (final Element a in container.querySelectorAll('a[href]'))
          ?parseFListProfileLink(
            base.resolveUri(Uri.parse(a.attributes['href'] ?? '')).toString(),
          )?.toLowerCase(),
      };
      if (names.length > 1) break;
      for (final Element img in container.querySelectorAll('img')) {
        final String src = img.attributes['src'] ?? '';
        if (src.contains('/images/avatar/')) {
          avatar = base.resolve(src).toString();
          break;
        }
      }
      if (avatar != null) break;
      container = container.parent;
    }
    avatar ??=
        'https://static.f-list.net/images/avatar/'
        '${Uri.encodeComponent(name.toLowerCase())}.png';
    final List<String> browseInfo = [
      for (final Element info in anchor.querySelectorAll(
        '.CharacterBrowseInfo',
      ))
        if (info.text.trim().isNotEmpty) info.text.trim(),
    ];
    final String text = anchor.text.trim();
    byName[key] = FListSearchResult(
      name: name,
      avatarUrl: avatar,
      subtitle: browseInfo.isNotEmpty
          ? browseInfo.join(' · ')
          : text.isNotEmpty && text.toLowerCase() != key
          ? text
          : null,
    );
  }
  String? nextUrl;
  for (final Element anchor in doc.querySelectorAll('a[href]')) {
    final String label = anchor.text.trim().toLowerCase();
    final String href = anchor.attributes['href'] ?? '';
    if ((label == 'next' || label.startsWith('next ')) &&
        href.isNotEmpty &&
        !href.startsWith('#')) {
      nextUrl = base.resolve(href).toString();
      break;
    }
  }
  return FListSearchResultsPage(
    results: byName.values.toList(),
    nextUrl: nextUrl,
  );
}

/// A user's characters from one profile page (HAR
/// flist-open-user 2026-12-10): opening a user lands on a
/// character profile (`/c/<name>`); the sidebar
/// #Character_InfoBox carries that character (.charname +
/// .Character_PageAvatar) and .charbox lists the account's
/// other characters as avatar+name profile links. Guestbook
/// and other CharacterLinks are not the user's characters.
List<FListSearchResult> parseFListUserCharactersHtml(
  String html, {
  required String name,
}) {
  final Document doc = parse(html);
  final String title = doc.querySelector('title')?.text.trim() ?? '';
  if (title.contains('Warning') || title.contains('Error 404')) {
    throw CharacterProfileSyncException(
      title.contains('Warning')
          ? 'F-List showed its 18+ warning page instead of the '
                'user profile. Reconnect the website session and '
                'try again.'
          : 'No character named "$name" on F-List.',
    );
  }
  final Element? infoBox = doc.querySelector('#Character_InfoBox');
  final String mainName =
      infoBox?.querySelector('.charname')?.text.trim().isNotEmpty == true
      ? infoBox!.querySelector('.charname')!.text.trim()
      : name;
  String? avatarOf(Element? scope) {
    final String src =
        scope?.querySelector('img')?.attributes['src']?.trim() ?? '';
    if (!src.contains('/images/avatar/')) return null;
    return Uri.parse('https://www.f-list.net/').resolve(src).toString();
  }

  final List<FListSearchResult> results = [
    FListSearchResult(
      name: mainName,
      avatarUrl:
          avatarOf(infoBox?.querySelector('.Character_PageAvatar')) ??
          'https://static.f-list.net/images/avatar/'
              '${Uri.encodeComponent(mainName.toLowerCase())}.png',
      subtitle: 'User profile character',
    ),
  ];
  final Set<String> seen = {mainName.toLowerCase()};
  for (final Element anchor in doc.querySelectorAll('.charbox a[href]')) {
    final String href = anchor.attributes['href'] ?? '';
    final String? linked = parseFListProfileLink(
      Uri.parse('https://www.f-list.net/').resolve(href).toString(),
    );
    if (linked == null || !seen.add(linked.toLowerCase())) continue;
    // Link text carries the display casing; href may lowercase.
    final String other = anchor.text.trim().isNotEmpty
        ? anchor.text.trim()
        : linked;
    results.add(
      FListSearchResult(
        name: other,
        avatarUrl:
            avatarOf(anchor) ??
            'https://static.f-list.net/images/avatar/'
                '${Uri.encodeComponent(other.toLowerCase())}.png',
        subtitle: 'Same user as $mainName',
      ),
    );
  }
  return results;
}

/// Loads a user's characters by character name or profile
/// link, with the saved website session when connected
/// (cookies only to f-list.net). Each result imports through
/// the full profile importer, like search rows.
Future<List<FListSearchResult>> fetchFListUserCharacters(
  String input, {
  Dio? dio,
  String? cookieHeader,
  String? userAgent,
}) async {
  final String trimmed = input.trim();
  final String? name =
      parseFListProfileLink(trimmed) ??
      (trimmed.isNotEmpty && !trimmed.contains('/') ? trimmed : null);
  if (name == null) {
    throw const CharacterProfileSyncException(
      'Type an F-List character name or paste a profile link '
      '(https://www.f-list.net/c/character name).',
    );
  }
  final Dio client = _fListClient(dio, userAgent);
  try {
    final Response<String> response = await client.get<String>(
      fListProfileUrl(name),
      options: Options(
        responseType: ResponseType.plain,
        headers: {HttpHeaders.cookieHeader: _fListCookieHeader(cookieHeader)},
      ),
    );
    return parseFListUserCharactersHtml(response.data ?? '', name: name);
  } on CharacterProfileSyncException {
    rethrow;
  } on DioException catch (e) {
    throw CharacterProfileSyncException(_dioErrorMessage(e, name));
  }
}

/// Your/My Characters (HARs flist-my-characters +
/// flist-open-my-character 2026-12-10): character_list.php
/// lists the signed-in account's own characters as
/// a.ResultListing links `c/<name>` (no avatar in the row;
/// opening one lands on its /c/<name> profile, importable
/// like any other). Create character shares the class and
/// is excluded by the profile-link check.
const String fListMyCharactersUrl = 'https://www.f-list.net/character_list.php';

List<FListSearchResult> parseFListMyCharactersHtml(String html) {
  final Document doc = parse(html);
  final String title = doc.querySelector('title')?.text.trim() ?? '';
  if (title.contains('Warning') ||
      html.contains('type="password"') ||
      html.contains("type='password'")) {
    throw const CharacterProfileSyncException(
      'F-List Your characters need the saved website session. '
      'Reconnect the F-List website session in Characters '
      'sources and try again.',
    );
  }
  final List<FListSearchResult> results = [];
  final Set<String> seen = {};
  for (final Element anchor in doc.querySelectorAll('a.ResultListing')) {
    final String href = anchor.attributes['href'] ?? '';
    final String? linked = parseFListProfileLink(
      Uri.parse('https://www.f-list.net/').resolve(href).toString(),
    );
    if (linked == null || !seen.add(linked.toLowerCase())) continue;
    final String name = anchor.text.trim().isNotEmpty
        ? anchor.text.trim()
        : linked;
    results.add(
      FListSearchResult(
        name: name,
        avatarUrl:
            'https://static.f-list.net/images/avatar/'
            '${Uri.encodeComponent(name.toLowerCase())}.png',
        subtitle: 'Your character',
      ),
    );
  }
  return results;
}

Future<List<FListSearchResult>> fetchFListMyCharacters({
  Dio? dio,
  String? cookieHeader,
  String? userAgent,
}) async {
  final Dio client = _fListClient(dio, userAgent);
  try {
    final Response<String> response = await client.get<String>(
      fListMyCharactersUrl,
      options: Options(
        responseType: ResponseType.plain,
        headers: {HttpHeaders.cookieHeader: _fListCookieHeader(cookieHeader)},
      ),
    );
    return parseFListMyCharactersHtml(response.data ?? '');
  } on CharacterProfileSyncException {
    rethrow;
  } on DioException catch (e) {
    throw CharacterProfileSyncException(_dioErrorMessage(e, 'Your characters'));
  }
}

/// The exact F-List character-search page (Okami, 2026-12-09).
const String fListSearchUrl = 'https://www.f-list.net/search.php';

/// The site's own character-search endpoint (HAR 2026-12-10,
/// flist-search-stolas.har): search.php has no <form>; its JS
/// POSTs offset/query/online_days here and renders the JSON
/// `listing` (10 per page) with `total` and `error`.
const String fListSearchEndpoint =
    'https://www.f-list.net/json/searchCharacters2.json';

/// Builds the site's search query the way search.php's
/// buildSearchQuery() does for its Name field: a plain query
/// becomes `(name: (<escaped>))` with `:`, `(` and `)`
/// backslash-escaped. A query that already carries advanced
/// syntax (a field colon or grouping parentheses, per
/// https://wiki.f-list.net/F-list_Search_Reference) is passed
/// through unchanged. `kink:<words>` / `custom_fetish:<words>`
/// (underscores become spaces) builds the site's kink field
/// `(custom_fetish: (<words>))` (HAR flist-search-kink
/// 2026-12-10; same endpoint/syntax in Gallery search).
String fListSearchQuery(String query) {
  final String trimmed = query.trim();
  final RegExpMatch? kink = RegExp(
    r'^(?:kink|custom[ _]fetish):\s*\"?\(?(.+?)\)?\"?$',
    caseSensitive: false,
  ).firstMatch(trimmed);
  if (kink != null) {
    final String words = fListNormalizeSearchWords(kink.group(1)!);
    final String escaped = words.replaceAllMapped(
      RegExp(r'[:()]'),
      (match) => '\\${match.group(0)}',
    );
    return '(custom_fetish: ($escaped))';
  }
  if (trimmed.contains(':') || trimmed.contains('(')) return trimmed;
  final String escaped = trimmed.replaceAllMapped(
    RegExp(r'[:()]'),
    (match) => '\\${match.group(0)}',
  );
  return '(name: ($escaped))';
}

bool fListSearchUrlAllowed(String url) {
  final Uri? uri = Uri.tryParse(url);
  if (uri == null || uri.scheme != 'https') return false;
  if (uri.host != 'f-list.net' && uri.host != 'www.f-list.net') {
    return false;
  }
  final String path = uri.path.toLowerCase();
  return path == '/search.php' ||
      path == '/json/searchcharacters2.json' ||
      path.contains('search');
}

/// F-List is PHP: an empty associative array is served as
/// `[]`, not `{}`, so fields like `properties` and `error`
/// arrive as a List when empty (Okami, 2026-12-11: searching
/// "stolas" died on casting that List to a Map). These
/// helpers read either shape without a raw cast error.
Map<dynamic, dynamic> _fListJsonMap(Object? value) =>
    value is Map ? value : const {};

List<dynamic> _fListJsonList(Object? value) => switch (value) {
  List<dynamic> list => list,
  Map<dynamic, dynamic> map => map.values.toList(),
  _ => const [],
};

String _fListJsonText(Object? value) => switch (value) {
  String text => text.trim(),
  num number => '$number',
  List<dynamic> list =>
    list.map(_fListJsonText).where((part) => part.isNotEmpty).join(', '),
  _ => '',
};

Object? _fListJsonDecode(Object? data, String what) {
  if (data is! String) return data;
  try {
    return jsonDecode(data);
  } on FormatException {
    throw CharacterProfileSyncException(
      'F-List $what answered with an unreadable response. '
      'Reconnect the F-List website session in Characters '
      'sources and try again.',
    );
  }
}

/// Parses one searchCharacters2.json response into contact
/// rows. [offset] is the page offset just loaded; the next
/// page (offset + 10) is offered while it is below the
/// site's `total`.
FListSearchResultsPage parseFListSearchJson(
  Object? data, {
  required int offset,
}) {
  final Object? decoded = _fListJsonDecode(data, 'search');
  // A bare list is read as the listing itself; anything else
  // unreadable is a readable error, never a raw cast.
  final Map<dynamic, dynamic> json = decoded is List
      ? {'listing': decoded}
      : _fListJsonMap(decoded);
  if (json.isEmpty && decoded is! Map && decoded is! List) {
    throw const CharacterProfileSyncException(
      'F-List search answered with an unreadable response. '
      'Reconnect the F-List website session in Characters '
      'sources and try again.',
    );
  }
  final String error = _fListJsonText(json['error']);
  // "No results found. Roll again." is the site's empty
  // answer (§133), not a failure: honest empty page.
  if (error.isNotEmpty && !fListIsNoResultsError(error)) {
    throw CharacterProfileSyncException('F-List search failed: $error');
  }
  final List<dynamic> listing = _fListJsonList(json['listing']);
  final List<FListSearchResult> results = [];
  final Set<String> seen = {};
  for (final dynamic entry in listing) {
    if (entry is! Map) continue;
    final String name = _fListJsonText(entry['name']);
    if (name.isEmpty || !seen.add(name.toLowerCase())) continue;
    final Map<dynamic, dynamic> properties = _fListJsonMap(entry['properties']);
    final String species = _fListJsonText(properties['species']);
    final String lastOnline = _fListJsonText(entry['last_online']);
    final List<String> subtitle = [
      if (species.isNotEmpty) 'Species: $species',
      if (lastOnline.isNotEmpty && lastOnline != '0')
        'Last Online: $lastOnline',
    ];
    results.add(
      FListSearchResult(
        name: name,
        avatarUrl:
            'https://static.f-list.net/images/avatar/'
            '${Uri.encodeComponent(name.toLowerCase())}.png',
        subtitle: subtitle.isEmpty ? null : subtitle.join(' · '),
      ),
    );
  }
  final int total =
      int.tryParse(_fListJsonText(json['total'])) ?? results.length;
  final int nextOffset = offset + 10;
  return FListSearchResultsPage(
    results: results,
    nextUrl: listing.isNotEmpty && nextOffset < total
        ? '$fListSearchEndpoint?offset=$nextOffset'
        : null,
  );
}

Dio _fListClient(Dio? dio, String? userAgent) {
  final Dio client =
      dio ??
      Dio(
        BaseOptions(
          headers: {
            // Present the agent the session was captured
            // under when known, like other website sessions.
            HttpHeaders.userAgentHeader:
                (userAgent == null || userAgent.isEmpty)
                ? _browserUserAgent
                : userAgent,
          },
          connectTimeout: const Duration(seconds: 30),
          sendTimeout: const Duration(seconds: 30),
          receiveTimeout: const Duration(seconds: 30),
        ),
      );
  // Literal cookie transport: Cronet regenerates Cookie from
  // its own store and the saved session never reaches F-List.
  if (dio == null) client.httpClientAdapter = IOHttpClientAdapter();
  return client;
}

String _fListCookieHeader(String? cookieHeader) =>
    cookieHeader == null || cookieHeader.isEmpty
    ? 'warning=1'
    : 'warning=1; $cookieHeader';

/// Searches F-List characters through the site's own
/// searchCharacters2.json endpoint with the saved website
/// session (cookies only to f-list.net). Plain queries go to
/// the Name field exactly like search.php builds them;
/// advanced syntax passes through unchanged. Pagination is
/// the site's offset paging, 10 results per page, carried in
/// [nextUrl].
Future<FListSearchResultsPage> searchFListCharacters(
  String query, {
  Dio? dio,
  String? nextUrl,
  String? cookieHeader,
  String? userAgent,
}) async {
  int offset = 0;
  if (nextUrl != null) {
    if (!fListSearchUrlAllowed(nextUrl)) {
      throw const CharacterProfileSyncException(
        'F-List search blocked a non-allowlisted URL.',
      );
    }
    offset =
        int.tryParse(Uri.parse(nextUrl).queryParameters['offset'] ?? '') ?? 0;
  }
  final Dio client = _fListClient(dio, userAgent);
  try {
    final Response<dynamic> response = await client.post<dynamic>(
      fListSearchEndpoint,
      data: {
        'offset': '$offset',
        'query': fListSearchQuery(query),
        // search.php sends parseInt('') = NaN when its
        // "Online since" field is empty (HAR-verified).
        'online_days': 'NaN',
      },
      options: Options(
        contentType: Headers.formUrlEncodedContentType,
        headers: {
          HttpHeaders.cookieHeader: _fListCookieHeader(cookieHeader),
          'Referer': fListSearchUrl,
        },
      ),
    );
    final Object? data = response.data;
    if (data is String &&
        (data.toLowerCase().contains('f-list - warning') ||
            data.toLowerCase().contains('type="password"'))) {
      throw const CharacterProfileSyncException(
        'F-List search answered with the warning/login page, so '
        'the saved website session was not accepted. Reconnect '
        'the F-List website session in Characters sources and '
        'try again; import by exact profile link still works.',
      );
    }
    return parseFListSearchJson(data, offset: offset);
  } on CharacterProfileSyncException {
    rethrow;
  } on DioException catch (e) {
    throw CharacterProfileSyncException(_dioErrorMessage(e, query));
  } on Object {
    throw const CharacterProfileSyncException(
      'F-List search answered with an unreadable response. '
      'Reconnect the F-List website session in Characters '
      'sources and try again.',
    );
  }
}

/// F-List character lists (HARs 2026-12-10): recently
/// created (`type=newest`) and recently updated
/// (`type=edited`) characters from character_browse.php,
/// 20 per page; plus the signed-in user's bookmarked
/// characters (favorites) from the dedicated bookmarks.php
/// section, whose JS loads getBookmarks.json 50 at a time
/// by `offset`. The profile-summary bookmarks widget calls
/// the same endpoint with amount=20 and carries no extra
/// fields, so the dedicated section is the contract used.
enum FListCharacterFeed {
  created('newest', 'Recently created'),
  updated('edited', 'Recently updated'),
  bookmarks('bookmarks', 'Bookmarks');

  const FListCharacterFeed(this.type, this.title);

  final String type;
  final String title;
}

const int fListBookmarksPageSize = 50;

String fListCharacterFeedUrl(FListCharacterFeed feed, {int offset = 0}) =>
    feed == FListCharacterFeed.bookmarks
    ? 'https://www.f-list.net/json/getBookmarks.json'
          '?offset=$offset&amount=$fListBookmarksPageSize'
    : 'https://www.f-list.net/character_browse.php'
          '?offset=$offset&type=${feed.type}';

bool fListCharacterFeedUrlAllowed(String url, FListCharacterFeed feed) {
  final Uri? uri = Uri.tryParse(url);
  if (uri == null || uri.scheme != 'https') return false;
  if (uri.host != 'f-list.net' && uri.host != 'www.f-list.net') {
    return false;
  }
  final int? offset = int.tryParse(uri.queryParameters['offset'] ?? '');
  if (offset == null || offset < 0) return false;
  if (feed == FListCharacterFeed.bookmarks) {
    return uri.path.toLowerCase() == '/json/getbookmarks.json' &&
        uri.queryParameters['amount'] == '$fListBookmarksPageSize';
  }
  if (uri.path.toLowerCase() != '/character_browse.php') return false;
  return uri.queryParameters['type'] == feed.type;
}

/// Parses one getBookmarks.json response into contact rows.
/// Each entry carries `character_id`, display `name` and
/// lowercase `friendlyname`; bookmarks.php links `c/<name>`
/// and serves the avatar from `images/avatar/<name
/// lowercased>.png`. `count` is the number returned on this
/// page (not a total), so a next page exists only after a
/// full page of [fListBookmarksPageSize].
FListSearchResultsPage parseFListBookmarksJson(
  Object? data, {
  required int offset,
}) {
  final Object? decoded = _fListJsonDecode(data, 'bookmarks');
  if (decoded is! Map && decoded is! List) {
    throw const CharacterProfileSyncException(
      'F-List bookmarks answered with an unreadable response.',
    );
  }
  final Map<dynamic, dynamic> json = decoded is List
      ? {'characters': decoded}
      : _fListJsonMap(decoded);
  final String error = _fListJsonText(json['error']);
  if (error.isNotEmpty) {
    final String lower = error.toLowerCase();
    if (lower.contains('log') ||
        lower.contains('session') ||
        lower.contains('account')) {
      throw const CharacterProfileSyncException(
        'F-List bookmarks need the saved website session. '
        'Reconnect the F-List website session in Characters '
        'sources and try again.',
      );
    }
    throw CharacterProfileSyncException('F-List bookmarks failed: $error');
  }
  final List<dynamic> characters = _fListJsonList(json['characters']);
  final List<FListSearchResult> results = [];
  final Set<String> seen = {};
  for (final dynamic entry in characters) {
    if (entry is! Map) continue;
    final String name = _fListJsonText(entry['name']);
    if (name.isEmpty || !seen.add(name.toLowerCase())) continue;
    results.add(
      FListSearchResult(
        name: name,
        avatarUrl:
            'https://static.f-list.net/images/avatar/'
            '${Uri.encodeComponent(name.toLowerCase())}.png',
      ),
    );
  }
  return FListSearchResultsPage(
    results: results,
    nextUrl: characters.length >= fListBookmarksPageSize
        ? fListCharacterFeedUrl(
            FListCharacterFeed.bookmarks,
            offset: offset + fListBookmarksPageSize,
          )
        : null,
  );
}

/// Loads one page of an F-List character feed with the saved
/// website session when connected (cookies only to
/// f-list.net). Results reuse the search result shape, so
/// tapping one imports through the full profile importer.
Future<FListSearchResultsPage> fetchFListCharacterFeed(
  FListCharacterFeed feed, {
  Dio? dio,
  String? nextUrl,
  String? cookieHeader,
  String? userAgent,
}) async {
  final String url = nextUrl ?? fListCharacterFeedUrl(feed);
  if (!fListCharacterFeedUrlAllowed(url, feed)) {
    throw const CharacterProfileSyncException(
      'F-List character feed blocked a non-allowlisted URL.',
    );
  }
  final Dio client = _fListClient(dio, userAgent);
  if (feed == FListCharacterFeed.bookmarks) {
    final int offset =
        int.tryParse(Uri.parse(url).queryParameters['offset'] ?? '') ?? 0;
    try {
      final Response<dynamic> response = await client.get<dynamic>(
        url,
        options: Options(
          headers: {
            HttpHeaders.cookieHeader: _fListCookieHeader(cookieHeader),
            'Referer': 'https://www.f-list.net/bookmarks.php',
            // HAR flist-bookmarks-list: jQuery XHR shape.
            'X-Requested-With': 'XMLHttpRequest',
            HttpHeaders.acceptHeader:
                'application/json, text/javascript, */*; q=0.01',
          },
        ),
      );
      final Object? data = response.data;
      if (data is String &&
          (data.toLowerCase().contains('f-list - warning') ||
              data.toLowerCase().contains('type="password"'))) {
        throw const CharacterProfileSyncException(
          'F-List bookmarks answered with the warning/login '
          'page, so the saved website session was not accepted. '
          'Reconnect the F-List website session in Characters '
          'sources and try again.',
        );
      }
      return parseFListBookmarksJson(data, offset: offset);
    } on CharacterProfileSyncException {
      rethrow;
    } on DioException catch (e) {
      throw CharacterProfileSyncException(_dioErrorMessage(e, feed.title));
    }
  }
  try {
    final Response<String> response = await client.get<String>(
      url,
      options: Options(
        responseType: ResponseType.plain,
        headers: {HttpHeaders.cookieHeader: _fListCookieHeader(cookieHeader)},
      ),
    );
    final String html = response.data ?? '';
    final FListSearchResultsPage page = parseFListSearchHtml(
      html,
      baseUrl: url,
    );
    if (page.results.isEmpty) {
      final String lower = html.toLowerCase();
      if (lower.contains('f-list - warning') ||
          lower.contains('may contain adult material') ||
          lower.contains('type="password"') ||
          lower.contains("type='password'")) {
        throw const CharacterProfileSyncException(
          'F-List character feed answered with the warning/login '
          'page, so the saved website session was not accepted. '
          'Reconnect the F-List website session in Characters '
          'sources and try again.',
        );
      }
    }
    // Only follow the site's own next link for this same feed.
    final String? next = page.nextUrl;
    return FListSearchResultsPage(
      results: page.results,
      nextUrl: next != null && fListCharacterFeedUrlAllowed(next, feed)
          ? next
          : null,
    );
  } on CharacterProfileSyncException {
    rethrow;
  } on DioException catch (e) {
    throw CharacterProfileSyncException(_dioErrorMessage(e, feed.title));
  }
}

/// Resolves inline `[img=<id>]` BBCode images whose URLs are
/// not in the served HTML (the Images tab data is not always
/// embedded): the static host serves them as
/// `images/charimage/<id>.<ext>`, so probe the extensions
/// with HEAD requests and keep the one that answers.
Future<List<CharacterImage>> _probeFListInlineImages(
  Dio client,
  String html,
) async {
  final Set<String> ids = {
    for (final RegExpMatch match in RegExp(
      r'\[img=(\d+)\]',
      caseSensitive: false,
    ).allMatches(html))
      match.group(1)!,
  };
  final List<CharacterImage> found = [];
  for (final String id in ids.take(60)) {
    if (html.contains('charimage/$id.') ||
        html.contains(
          r'charimage\/'
          '$id.',
        )) {
      continue;
    }
    for (final String ext in const ['jpg', 'png', 'gif', 'webp', 'jpeg']) {
      final String url = 'https://static.f-list.net/images/charimage/$id.$ext';
      try {
        final Response<void> response = await client.head<void>(
          url,
          options: Options(
            validateStatus: (status) => status != null && status < 500,
          ),
        );
        if (response.statusCode == 200) {
          found.add(CharacterImage.url(url));
          break;
        }
      } on Object {
        // Keep probing other extensions; a miss just leaves
        // the link-card fallback in the blocks.
      }
    }
  }
  return found;
}

String _dioErrorMessage(DioException e, String name) {
  if (isNetworkError(e)) {
    return networkErrorMessage(e, host: 'f-list.net');
  }
  final int? status = e.response?.statusCode;
  if (status == 404) {
    return 'No character named "$name" on F-List.';
  }
  if (status == 403 || status == 429) {
    return 'F-List blocked this request (bot check, HTTP $status). '
        'Open the profile in your browser first, then try again.';
  }
  if (status != null) {
    return 'F-List answered with HTTP $status. Try again later.';
  }
  return 'Could not reach F-List: ${e.message ?? e.type.name}. '
      'Check your connection and try again.';
}

/// A generic browser user agent for the public fetches: the tag
/// sync reads public pages, and Derpibooru's Anubis wall denies
/// the app's own agent on HTML pages outright.
const String _browserUserAgent =
    'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';

// ---------------------------------------------------------------------------
// dndbeyond.com
// ---------------------------------------------------------------------------

/// Parses a D&D Beyond character link
/// (`https://www.dndbeyond.com/characters/<id>[/<slug>]`) or a
/// bare numeric id into the character id, or `null`.
String? parseDndBeyondCharacterLink(String link) {
  final String text = link.trim();
  if (RegExp(r'^\d+$').hasMatch(text)) return text;
  final Uri? uri = Uri.tryParse(text);
  if (uri == null) return null;
  final String host = uri.host.toLowerCase();
  if (host != 'dndbeyond.com' && host != 'www.dndbeyond.com') return null;
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (segments.length < 2 || segments[0] != 'characters') return null;
  return RegExp(r'^\d+$').hasMatch(segments[1]) ? segments[1] : null;
}

const List<String> _dndAlignments = [
  '',
  'Lawful Good',
  'Neutral Good',
  'Chaotic Good',
  'Lawful Neutral',
  'Neutral',
  'Chaotic Neutral',
  'Lawful Evil',
  'Neutral Evil',
  'Chaotic Evil',
];

const List<String> _dndAbilities = [
  '',
  'Strength',
  'Dexterity',
  'Constitution',
  'Intelligence',
  'Wisdom',
  'Charisma',
];

const Set<String> _dndSkills = {
  'acrobatics',
  'animal-handling',
  'arcana',
  'athletics',
  'deception',
  'history',
  'insight',
  'intimidation',
  'investigation',
  'medicine',
  'nature',
  'perception',
  'performance',
  'persuasion',
  'religion',
  'sleight-of-hand',
  'stealth',
  'survival',
};

String _titleCase(String slug) => slug
    .split('-')
    .map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}')
    .join(' ');

String _str(Object? value) => value is String ? value.trim() : '';

Map<String, dynamic> _map(Object? value) =>
    value is Map ? value.cast<String, dynamic>() : const {};

List<dynamic> _list(Object? value) => value is List ? value : const [];

/// Parses the public D&D Beyond character-service JSON
/// (`data` object) into a sync result, mapped to the character
/// columns: race/background/classes and ability scores, feats
/// and spells as Roleplay blocks, proficient skills as
/// [RoleplaySkill]s (d20), currencies, allies/enemies and
/// backstory from the notes, traits to Personality, inventory
/// names to Inventory, avatar/backdrop as images.
///
/// The endpoint is unofficial and undocumented: it only answers
/// for characters whose privacy is Public, and it can change
/// or break without warning. Read-only; nothing is written
/// back. Throws when [data] carries no character.
CharacterProfileSyncResult parseDndBeyondCharacterJson(
  Map<String, dynamic> data,
) {
  final String name = _str(data['name']);
  if (name.isEmpty) {
    throw const CharacterProfileSyncException(
      'D&D Beyond did not return a public character. Set the '
      'character privacy to Public and try again.',
    );
  }
  final Map<String, dynamic> race = _map(data['race']);
  final String species = _str(race['fullName']).isNotEmpty
      ? _str(race['fullName'])
      : _str(race['baseName']);
  final List<String> classLines = [];
  int totalLevel = 0;
  for (final Object? raw in _list(data['classes'])) {
    final Map<String, dynamic> entry = _map(raw);
    final int level = (entry['level'] as num?)?.toInt() ?? 0;
    totalLevel += level;
    final String className = _str(_map(entry['definition'])['name']);
    final String subclass = _str(_map(entry['subclassDefinition'])['name']);
    if (className.isNotEmpty) {
      classLines.add(
        '$className $level${subclass.isEmpty ? '' : ' ($subclass)'}',
      );
    }
  }
  final String background = _str(
    _map(_map(data['background'])['definition'])['name'],
  );
  final int alignmentId = (data['alignmentId'] as num?)?.toInt() ?? 0;
  final String alignment = alignmentId >= 1 && alignmentId <= 9
      ? _dndAlignments[alignmentId]
      : '';

  final Map<String, dynamic> notes = _map(data['notes']);
  final Map<String, dynamic> traits = _map(data['traits']);
  final String personality = [
    if (_str(traits['personalityTraits']).isNotEmpty)
      _str(traits['personalityTraits']),
    if (_str(traits['ideals']).isNotEmpty) 'Ideals: ${_str(traits['ideals'])}',
    if (_str(traits['bonds']).isNotEmpty) 'Bonds: ${_str(traits['bonds'])}',
    if (_str(traits['flaws']).isNotEmpty) 'Flaws: ${_str(traits['flaws'])}',
  ].join('\n');
  final String appearance = [
    if (_str(traits['appearance']).isNotEmpty) _str(traits['appearance']),
    [
      if (data['age'] != null) 'Age ${data['age']}',
      if (_str(data['hair']).isNotEmpty) 'Hair ${_str(data['hair'])}',
      if (_str(data['eyes']).isNotEmpty) 'Eyes ${_str(data['eyes'])}',
      if (_str(data['skin']).isNotEmpty) 'Skin ${_str(data['skin'])}',
      if (_str(data['height']).isNotEmpty) 'Height ${_str(data['height'])}',
      if (data['weight'] != null) 'Weight ${data['weight']}',
      if (_str(data['faith']).isNotEmpty) 'Faith ${_str(data['faith'])}',
    ].join(' · '),
  ].where((line) => line.isNotEmpty).join('\n');

  // Ability scores: base + bonus, or the override when set.
  // Modifier bonuses from feats/items are not folded in, so the
  // sheet block labels these as base scores.
  final Map<int, int> bonus = {
    for (final Object? raw in _list(data['bonusStats']))
      if (_map(raw)['id'] is num)
        (_map(raw)['id'] as num).toInt():
            (_map(raw)['value'] as num?)?.toInt() ?? 0,
  };
  final Map<int, int?> override = {
    for (final Object? raw in _list(data['overrideStats']))
      if (_map(raw)['id'] is num)
        (_map(raw)['id'] as num).toInt(): (_map(raw)['value'] as num?)?.toInt(),
  };
  final List<String> abilityLines = [];
  for (final Object? raw in _list(data['stats'])) {
    final Map<String, dynamic> stat = _map(raw);
    final int id = (stat['id'] as num?)?.toInt() ?? 0;
    if (id < 1 || id > 6) continue;
    final int value =
        override[id] ??
        (((stat['value'] as num?)?.toInt() ?? 0) + (bonus[id] ?? 0));
    abilityLines.add('${_dndAbilities[id]} $value');
  }

  final List<RoleplaySkill> skills = [];
  final Set<String> seenSkills = {};
  final Map<String, dynamic> modifiers = _map(data['modifiers']);
  for (final Object? group in modifiers.values) {
    for (final Object? raw in _list(group)) {
      final Map<String, dynamic> modifier = _map(raw);
      final String subType = _str(modifier['subType']);
      final String type = _str(modifier['type']);
      if (!_dndSkills.contains(subType) || !seenSkills.add(subType)) {
        continue;
      }
      skills.add(
        RoleplaySkill(
          name: _titleCase(subType),
          description: type == 'expertise' ? 'Expertise' : 'Proficient',
          dice: 'd20',
        ),
      );
    }
  }
  skills.sort((a, b) => a.name.compareTo(b.name));

  final Map<String, dynamic> currencies = _map(data['currencies']);
  final String currency = [
    for (final String coin in ['pp', 'gp', 'ep', 'sp', 'cp'])
      if (((currencies[coin] as num?)?.toInt() ?? 0) != 0)
        '${currencies[coin]} $coin',
  ].join(', ');

  final List<String> inventoryLines = [];
  for (final Object? raw in _list(data['inventory'])) {
    final Map<String, dynamic> item = _map(raw);
    final String itemName = _str(_map(item['definition'])['name']);
    if (itemName.isEmpty) continue;
    final int quantity = (item['quantity'] as num?)?.toInt() ?? 1;
    inventoryLines.add(quantity > 1 ? '$itemName ×$quantity' : itemName);
  }

  final List<String> featNames = [];
  for (final Object? raw in _list(data['feats'])) {
    final String featName = _str(_map(_map(raw)['definition'])['name']);
    if (featName.isNotEmpty && !featNames.contains(featName)) {
      featNames.add(featName);
    }
  }

  final List<String> spellLines = [];
  void addSpells(Object? rawSpells) {
    for (final Object? raw in _list(rawSpells)) {
      final Map<String, dynamic> spell = _map(raw);
      final Map<String, dynamic> definition = _map(spell['definition']);
      final String spellName = _str(definition['name']);
      if (spellName.isEmpty) continue;
      final int level = (definition['level'] as num?)?.toInt() ?? 0;
      final String line =
          '${level == 0 ? 'Cantrip' : 'Level $level'}: $spellName';
      if (!spellLines.contains(line)) spellLines.add(line);
    }
  }

  for (final Object? raw in _list(data['classSpells'])) {
    addSpells(_map(raw)['spells']);
  }
  for (final Object? group in _map(data['spells']).values) {
    addSpells(group);
  }
  spellLines.sort();

  final int hitPoints =
      ((data['overrideHitPoints'] as num?)?.toInt() ??
          (((data['baseHitPoints'] as num?)?.toInt() ?? 0) +
              ((data['bonusHitPoints'] as num?)?.toInt() ?? 0))) -
      ((data['removedHitPoints'] as num?)?.toInt() ?? 0);
  final List<JournalBlock> roleplayBlocks = [
    JournalBlock.heading('D&D Beyond sheet'),
    JournalBlock.text(
      [
        if (classLines.isNotEmpty) classLines.join(', '),
        if (background.isNotEmpty) 'Background: $background',
        if (alignment.isNotEmpty) 'Alignment: $alignment',
        if (totalLevel > 0) 'Level $totalLevel',
        if (hitPoints > 0) 'Hit points: $hitPoints',
        if (((data['currentXp'] as num?)?.toInt() ?? 0) > 0)
          'XP: ${data['currentXp']}',
        if (abilityLines.isNotEmpty)
          'Ability scores (base): ${abilityLines.join(', ')}',
      ].join('\n'),
    ),
    if (featNames.isNotEmpty) ...[
      JournalBlock.heading('Feats'),
      JournalBlock.text(featNames.join('\n')),
    ],
    if (spellLines.isNotEmpty) ...[
      JournalBlock.heading('Spells'),
      JournalBlock.text(spellLines.join('\n')),
    ],
    if (_str(notes['organizations']).isNotEmpty) ...[
      JournalBlock.heading('Organizations'),
      JournalBlock.text(_str(notes['organizations'])),
    ],
    if (_str(notes['otherNotes']).isNotEmpty) ...[
      JournalBlock.heading('Other notes'),
      JournalBlock.text(_str(notes['otherNotes'])),
    ],
  ];

  final Map<String, dynamic> decorations = _map(data['decorations']);
  final List<CharacterImage> images = [
    for (final String key in ['avatarUrl', 'backdropAvatarUrl'])
      if (_str(decorations[key]).startsWith('http'))
        CharacterImage.url(_str(decorations[key])),
  ];

  final String id = '${data['id'] ?? ''}';
  return CharacterProfileSyncResult(
    name: name,
    species: species,
    description: [
      if (species.isNotEmpty) species,
      if (classLines.isNotEmpty) classLines.join(', '),
      if (background.isNotEmpty) background,
    ].join(' · '),
    genderIdentity: _str(data['gender']),
    lore: _str(notes['backstory']),
    images: images,
    roleplayBlocks: roleplayBlocks,
    appearance: appearance,
    isRoleplay: true,
    roleplaySystem: 'D&D 5e',
    roleplaySkills: skills,
    roleplayCurrency: currency,
    roleplayEnemies: _str(notes['enemies']),
    roleplayAllies: _str(notes['allies']),
    personality: personality,
    inventory: inventoryLines.join('\n'),
    source: 'dndbeyond.com',
    link: id.isEmpty ? '' : 'https://www.dndbeyond.com/characters/$id',
  );
}

/// Fetches a public D&D Beyond character by link or id through
/// the unofficial character-service JSON (verified live
/// 2026-12-08 with a public character). Private characters
/// answer without data and surface as a readable error; no
/// login or session cookie is used or stored.
///
/// Pass a [dio] only to inject a fake transport in tests.
Future<CharacterProfileSyncResult> syncDndBeyondCharacterFromLink(
  String link, {
  Dio? dio,
}) async {
  final String? id = parseDndBeyondCharacterLink(link);
  if (id == null) {
    throw const CharacterProfileSyncException(
      'That is not a D&D Beyond character link '
      '(https://www.dndbeyond.com/characters/<id>).',
    );
  }
  final Dio client =
      dio ??
      Dio(
        BaseOptions(
          headers: {HttpHeaders.userAgentHeader: _browserUserAgent},
          connectTimeout: const Duration(seconds: 30),
          sendTimeout: const Duration(seconds: 30),
          receiveTimeout: const Duration(seconds: 30),
        ),
      );
  try {
    final Response<dynamic> response = await client.get<dynamic>(
      'https://character-service.dndbeyond.com/character/v5/'
      'character/$id?includeCustomItems=true',
    );
    final Map<String, dynamic> body = _map(response.data);
    final Map<String, dynamic> data = _map(body['data']);
    if (body['success'] != true || data.isEmpty) {
      throw const CharacterProfileSyncException(
        'D&D Beyond did not return a public character. Set the '
        'character privacy to Public and try again.',
      );
    }
    return parseDndBeyondCharacterJson(data);
  } on CharacterProfileSyncException {
    rethrow;
  } on DioException catch (e) {
    final int? status = e.response?.statusCode;
    throw CharacterProfileSyncException(
      status == 403 || status == 429
          ? 'D&D Beyond blocked this request (HTTP $status). '
                'Try again later.'
          : 'Could not reach D&D Beyond'
                '${status == null ? '' : ' (HTTP $status)'}. '
                'Check the link and your connection.',
    );
  }
}

// ---------------------------------------------------------------------------
// kilnrpg.com
// ---------------------------------------------------------------------------

/// Parses a Kiln shared-content link
/// (`https://kilnrpg.com/<lang>/charactersheet?contentID=<id>`)
/// or a bare content id into the content id, or `null`.
String? parseKilnContentLink(String link) {
  final String text = link.trim();
  if (RegExp(r'^[A-Za-z0-9_-]{16,}$').hasMatch(text)) return text;
  final Uri? uri = Uri.tryParse(text);
  if (uri == null) return null;
  final String host = uri.host.toLowerCase();
  if (host != 'kilnrpg.com' && host != 'www.kilnrpg.com') return null;
  final String? contentId = uri.queryParameters['contentID'];
  return contentId == null || contentId.isEmpty ? null : contentId;
}

/// Decodes one Firestore REST value (`stringValue`,
/// `arrayValue`, `mapValue`, …) into plain Dart data.
Object? _firestoreValue(Object? raw) {
  final Map<String, dynamic> value = _map(raw);
  if (value.containsKey('stringValue')) return value['stringValue'];
  if (value.containsKey('integerValue')) {
    return int.tryParse('${value['integerValue']}');
  }
  if (value.containsKey('doubleValue')) return value['doubleValue'];
  if (value.containsKey('booleanValue')) return value['booleanValue'];
  if (value.containsKey('nullValue')) return null;
  if (value.containsKey('timestampValue')) return value['timestampValue'];
  if (value.containsKey('arrayValue')) {
    return [
      for (final Object? entry in _list(_map(value['arrayValue'])['values']))
        _firestoreValue(entry),
    ];
  }
  if (value.containsKey('mapValue')) {
    return {
      for (final MapEntry<String, dynamic> entry in _map(
        _map(value['mapValue'])['fields'],
      ).entries)
        entry.key: _firestoreValue(entry.value),
    };
  }
  return null;
}

Map<String, dynamic> _firestoreFields(Map<String, dynamic> document) => {
  for (final MapEntry<String, dynamic> entry in _map(
    document['fields'],
  ).entries)
    entry.key: _firestoreValue(entry.value),
};

String _kilnText(Object? value) {
  if (value == null) return '';
  if (value is num) {
    return value == value.roundToDouble() ? '${value.toInt()}' : '$value';
  }
  return '$value'.trim();
}

/// Renders one Kiln sheet module (and its nested modules) as
/// Roleplay blocks: module titles as headings, fields and
/// tables as text lines. Empty template fields are kept with
/// their title so the sheet structure survives the import.
List<JournalBlock> _kilnModuleBlocks(Object? rawModule) {
  final Map<String, dynamic> module = _map(rawModule);
  if (module.isEmpty) return const [];
  final List<JournalBlock> blocks = [];
  final String title = _str(module['title']);
  if (title.isNotEmpty) blocks.add(JournalBlock.heading(title, level: 3));
  final List<String> lines = [];
  for (final Object? rawField in _list(module['fields'])) {
    final Map<String, dynamic> field = _map(rawField);
    final String fieldTitle = _str(field['title']);
    final List<String> values = [
      for (final String key in ['value', 'value1', 'value2', 'value3'])
        if (_kilnText(field[key]).isNotEmpty) _kilnText(field[key]),
      if (field.containsKey('currentValue'))
        _kilnText(field['currentValue']) +
            (_kilnText(field['maxValue']).isEmpty ||
                    _kilnText(field['maxValue']) == '0'
                ? ''
                : ' / ${_kilnText(field['maxValue'])}'),
    ];
    if (fieldTitle.isEmpty && values.isEmpty) continue;
    lines.add(
      values.isEmpty ? fieldTitle : '$fieldTitle: ${values.join(' / ')}',
    );
  }
  for (final Object? rawRow in _list(module['tableData'])) {
    final List<String> cells = [
      for (final Object? cell in _list(rawRow))
        if (_kilnText(cell is Map ? _map(cell)['value'] : cell).isNotEmpty)
          _kilnText(cell is Map ? _map(cell)['value'] : cell),
    ];
    if (cells.isNotEmpty) lines.add(cells.join(' · '));
  }
  if (lines.isNotEmpty) blocks.add(JournalBlock.text(lines.join('\n')));
  for (final Object? sub in _list(module['modules'])) {
    blocks.addAll(_kilnModuleBlocks(sub));
  }
  return blocks;
}

/// Parses a Kiln shared sheet content (Firestore documents:
/// the `sheetContents` doc plus its sheets/items/categories)
/// into a sync result mapped to the character columns:
/// mainData to Appearance, money to Roleplay currency, sheet
/// modules to Roleplay blocks, belongings categories/items to
/// Inventory, gallery images as character images, and the
/// game name as the roleplay system.
///
/// Only shared/public content can be read this way (verified
/// live 2026-12-08 against a public template): a user's own
/// private characters need their Kiln login, which is not
/// collected. Throws when the content is not public.
CharacterProfileSyncResult parseKilnContent({
  required Map<String, dynamic> contentDocument,
  List<Map<String, dynamic>> sheetDocuments = const [],
  List<Map<String, dynamic>> itemDocuments = const [],
  List<Map<String, dynamic>> categoryDocuments = const [],
  required String contentId,
}) {
  final Map<String, dynamic> content = _firestoreFields(contentDocument);
  if (content.isEmpty || content['isPublic'] != true) {
    throw const CharacterProfileSyncException(
      'That Kiln sheet is not shared publicly. Share it from '
      'Kiln first, then paste the shared link.',
    );
  }
  final String name = _str(content['name']).isNotEmpty
      ? _str(content['name'])
      : _str(content['contentName']);
  if (name.isEmpty) {
    throw const CharacterProfileSyncException(
      'Kiln did not return a character sheet for that link.',
    );
  }
  final List<String> mainDataLines = [];
  String species = '';
  for (final Object? raw in _list(content['mainData'])) {
    final Map<String, dynamic> entry = _map(raw);
    final String title = _str(entry['title']);
    final String value = _kilnText(entry['value']);
    if (title.isEmpty) continue;
    mainDataLines.add(value.isEmpty ? title : '$title: $value');
    final String lower = title.toLowerCase();
    if (species.isEmpty &&
        (lower.contains('race') ||
            lower.contains('species') ||
            lower.contains('especie'))) {
      species = value;
    }
  }
  final String currency = [
    for (final Object? raw in _list(content['money']))
      if (_str(_map(raw)['title']).isNotEmpty)
        '${_kilnText(_map(raw)['currentValue'])} ${_str(_map(raw)['title'])}',
  ].join(', ');

  final List<JournalBlock> roleplayBlocks = [
    JournalBlock.heading('Kiln sheet'),
    if (_str(content['gameName']).isNotEmpty)
      JournalBlock.text('Game: ${_str(content['gameName'])}'),
  ];
  for (final Map<String, dynamic> sheetDocument in sheetDocuments) {
    final Map<String, dynamic> sheet = _firestoreFields(sheetDocument);
    if (_str(sheet['name']).isNotEmpty) {
      roleplayBlocks.add(JournalBlock.heading(_str(sheet['name'])));
    }
    for (final Object? module in _list(sheet['modules'])) {
      roleplayBlocks.addAll(_kilnModuleBlocks(module));
    }
  }

  final Map<String, String> itemNames = {};
  final List<String> inventoryLines = [];
  for (final Map<String, dynamic> itemDocument in itemDocuments) {
    final Map<String, dynamic> item = _firestoreFields(itemDocument);
    final String itemName = _str(item['name']).isNotEmpty
        ? _str(item['name'])
        : _str(item['title']);
    if (itemName.isEmpty) continue;
    final String docName = _str(itemDocument['name']);
    if (docName.isNotEmpty) itemNames[docName.split('/').last] = itemName;
    final List<String> details = [
      for (final MapEntry<String, dynamic> entry in item.entries)
        if (!{
              'name',
              'title',
              'icon',
              'tagIDs',
              'categoryID',
            }.contains(entry.key) &&
            _kilnText(entry.value).isNotEmpty &&
            entry.value is! List &&
            entry.value is! Map)
          '${entry.key}: ${_kilnText(entry.value)}',
    ];
    inventoryLines.add(
      details.isEmpty ? itemName : '$itemName (${details.join(', ')})',
    );
  }
  for (final Map<String, dynamic> categoryDocument in categoryDocuments) {
    final Map<String, dynamic> category = _firestoreFields(categoryDocument);
    final String categoryName = _str(category['name']);
    final List<String> names = [
      for (final Object? id in _list(category['itemIDs']))
        if (itemNames['$id'] != null) itemNames['$id']!,
    ];
    if (categoryName.isNotEmpty && names.isNotEmpty) {
      inventoryLines.add('$categoryName: ${names.join(', ')}');
    }
  }

  final List<CharacterImage> images = [];
  for (final Object? raw in _list(content['gallery'])) {
    final String url = raw is Map
        ? _str(_map(raw)['imageUrl']).isNotEmpty
              ? _str(_map(raw)['imageUrl'])
              : _str(_map(raw)['url'])
        : _str(raw);
    if (url.startsWith('http')) images.add(CharacterImage.url(url));
  }
  if (_str(content['authorImageUrl']).startsWith('http')) {
    images.add(CharacterImage.url(_str(content['authorImageUrl'])));
  }

  return CharacterProfileSyncResult(
    name: name,
    species: species,
    description: _str(content['description']),
    images: images,
    roleplayBlocks: roleplayBlocks,
    appearance: mainDataLines.join('\n'),
    isRoleplay: true,
    roleplaySystem: _str(content['gameName']),
    roleplayCurrency: currency,
    inventory: inventoryLines.join('\n'),
    source: 'kilnrpg.com',
    link: 'https://kilnrpg.com/en/charactersheet?contentID=$contentId',
  );
}

/// Fetches a shared/public Kiln sheet by link through the
/// public Firestore REST read the Kiln web app itself uses
/// (verified live 2026-12-08, no key or login for public
/// content). Private characters are not read: they need the
/// owner's Kiln login, which is never collected here.
///
/// Pass a [dio] only to inject a fake transport in tests.
Future<CharacterProfileSyncResult> syncKilnCharacterFromLink(
  String link, {
  Dio? dio,
}) async {
  final String? contentId = parseKilnContentLink(link);
  if (contentId == null) {
    throw const CharacterProfileSyncException(
      'That is not a Kiln shared sheet link '
      '(https://kilnrpg.com/en/charactersheet?contentID=…).',
    );
  }
  final Dio client =
      dio ??
      Dio(
        BaseOptions(
          headers: {HttpHeaders.userAgentHeader: _browserUserAgent},
          connectTimeout: const Duration(seconds: 30),
          sendTimeout: const Duration(seconds: 30),
          receiveTimeout: const Duration(seconds: 30),
        ),
      );
  const String base =
      'https://firestore.googleapis.com/v1/projects/kilnrpg/'
      'databases/(default)/documents';
  Future<Map<String, dynamic>> getDocument(String path) async {
    final Response<dynamic> response = await client.get<dynamic>('$base/$path');
    return _map(response.data);
  }

  Future<List<Map<String, dynamic>>> getCollection(String path) async {
    try {
      final Map<String, dynamic> body = await getDocument('$path?pageSize=100');
      return [for (final Object? doc in _list(body['documents'])) _map(doc)];
    } on DioException {
      // A missing subcollection must not sink the whole import.
      return const [];
    }
  }

  try {
    final Map<String, dynamic> content = await getDocument(
      'sheetContents/$contentId',
    );
    final List<List<Map<String, dynamic>>> parts = await Future.wait([
      getCollection('sheetContentSheets/$contentId/sheets'),
      getCollection('sheetContentItems/$contentId/items'),
      getCollection('sheetContentCategories/$contentId/categories'),
    ]);
    return parseKilnContent(
      contentDocument: content,
      sheetDocuments: parts[0],
      itemDocuments: parts[1],
      categoryDocuments: parts[2],
      contentId: contentId,
    );
  } on CharacterProfileSyncException {
    rethrow;
  } on DioException catch (e) {
    final int? status = e.response?.statusCode;
    throw CharacterProfileSyncException(
      status == 403 || status == 404
          ? 'That Kiln sheet is not shared publicly. Share it '
                'from Kiln first, then paste the shared link.'
          : 'Could not reach Kiln'
                '${status == null ? '' : ' (HTTP $status)'}. '
                'Check the link and your connection.',
    );
  }
}

// ---------------------------------------------------------------------------
// wolfery.com
// ---------------------------------------------------------------------------

/// One of the user's own Wolfery characters, as listed by
/// `player.chars`: only an id and a name — details need a second
/// fetch per character.
typedef WolferyOwnCharacter = ({String id, String name});

/// Wolfery's password login hashes the password as
/// `base64(sha256(password))` (SHA-256 over the UTF-8 bytes,
/// base64 with the trailing `=` kept), per the author's own bot
/// example. The hash is the shared pure-Dart [sha256Digest]
/// (`crypto` is only a transitive dependency).
String wolferyPasswordHash(String password) {
  final List<int> digest = sha256Digest(utf8.encode(password));
  return base64Encode(digest);
}

/// Parses a `player` model (from `call.core.getPlayer`) into the
/// account's own characters: a list of `{id, name}` pairs from
/// `chars`. Malformed entries are skipped.
List<WolferyOwnCharacter> parseWolferyPlayerModel(Map<String, dynamic> model) {
  final List<WolferyOwnCharacter> characters = [];
  final Object? chars = model['chars'];
  if (chars is List) {
    for (final Object? entry in chars) {
      if (entry is Map<String, dynamic>) {
        final String id = entry['id']?.toString() ?? '';
        final String name = entry['name']?.toString() ?? '';
        if (id.isNotEmpty && name.isNotEmpty) {
          characters.add((id: id, name: name));
        }
      }
    }
  }
  return characters;
}

/// Parses a `core.char.<id>.details` model into a sync result,
/// using the field shape from real client logs: `name`,
/// `gender`, `species`, `desc`, `avatar`, `image: {rid}`, plus
/// the profile fields from the reporting release (`about`,
/// `tags`).
///
/// The `avatar` is only imported when it is a real http(s) URL;
/// a resource id is kept as [CharacterProfileSyncResult.imageRid]
/// instead of guessing a URL from it — resolving
/// `core.char.img.…` to a downloadable URL is unverified.
CharacterProfileSyncResult parseWolferyCharacterDetails(
  Map<String, dynamic> model,
) {
  final String name = model['name']?.toString() ?? '';
  final List<CharacterImage> images = [];
  String? imageRid;
  final Object? avatar = model['avatar'];
  if (avatar is String && avatar.startsWith('http')) {
    images.add(CharacterImage.url(avatar));
  } else if (avatar is String && avatar.isNotEmpty) {
    imageRid = avatar;
  }
  final Object? image = model['image'];
  if (image is Map<String, dynamic>) {
    final String rid = image['rid']?.toString() ?? '';
    if (rid.isNotEmpty) imageRid ??= rid;
  }
  final List<String> tags = [];
  final Object? rawTags = model['tags'];
  if (rawTags is List) {
    for (final Object? tag in rawTags) {
      if (tag is String && tag.isNotEmpty) {
        tags.add(tag);
      } else if (tag is Map<String, dynamic>) {
        final String tagName = tag['name']?.toString() ?? '';
        if (tagName.isNotEmpty) tags.add(tagName);
      }
    }
  }
  return CharacterProfileSyncResult(
    name: name,
    species: model['species']?.toString() ?? '',
    description: model['desc']?.toString() ?? '',
    genderIdentity: model['gender']?.toString() ?? '',
    lore: model['about']?.toString() ?? '',
    images: images,
    tags: tags,
    imageRid: imageRid,
    source: 'wolfery.com',
    link: '',
  );
}

/// A minimal Resgate client for Wolfery's API
/// (`wss://api.wolfery.com`), speaking just enough of the
/// protocol for a read-only sync: `auth`, `call` and `get`
/// requests with numeric ids, and the `result` / `error`
/// responses. Events the server pushes (character updates and
/// the like) are ignored: a sync only needs the answers to its
/// own requests.
///
/// The flow follows the author's forum example, but it is
/// UNVERIFIED end to end (no Wolfery account was available to
/// test against, and the test server answers 403 to the
/// WebSocket upgrade from this environment). Every failure
/// surfaces as a [CharacterProfileSyncException] with a readable
/// message instead of a protocol dump.
///
/// The password is only used to compute the login hash for one
/// `auth.login` call; it is never stored, logged or sent
/// anywhere else.
class WolferyResgateClient {
  WolferyResgateClient({this.url = 'wss://api.wolfery.com'});

  /// The API endpoint. Tests point this at a local WebSocket
  /// server instead.
  final String url;

  WebSocket? _socket;

  StreamSubscription<dynamic>? _subscription;

  int _nextId = 1;

  final Map<int, Completer<Map<String, dynamic>>> _pending = {};

  bool get isConnected => _socket != null;

  /// Opens the WebSocket. Throws [CharacterProfileSyncException]
  /// when the server cannot be reached or refuses the upgrade.
  Future<void> connect() async {
    try {
      // The socket is owned by this client (kept in `_socket`)
      // and closed by `close()`.
      // ignore: close_sinks
      final WebSocket socket = await WebSocket.connect(
        url,
        headers: {'Origin': 'https://wolfery.com'},
      ).timeout(const Duration(seconds: 20));
      _socket = socket;
      _subscription = socket.listen(
        _onMessage,
        onError: _onSocketError,
        onDone: _onSocketDone,
      );
    } on TimeoutException {
      throw const CharacterProfileSyncException(
        'Wolfery is not responding. Try again later.',
      );
    } on WebSocketException catch (e) {
      throw CharacterProfileSyncException(
        'Could not connect to Wolfery: ${e.message}',
      );
    } on SocketException catch (e) {
      throw CharacterProfileSyncException(
        'Could not reach Wolfery: ${e.message}',
      );
    }
  }

  /// Logs in with the account password. The hash is computed
  /// from the password in memory and the password itself is
  /// never kept.
  Future<void> authenticateWithPassword({
    required String name,
    required String password,
  }) async {
    // Resgate wire format: method is
    // `<type>.<resourceID>.<resourceMethod>` and params are
    // the method's own — nesting rid/method/params inside
    // params is what the server rejected as "Invalid request"
    // (phone evidence 2026-12-08).
    await _request('auth.auth.login', {
      'name': name,
      'pass': wolferyPasswordHash(password),
    });
  }

  /// Logs in with a bot token (`bot.…`, supporter/pioneer
  /// accounts only). Prefer the password login: the token only
  /// works when the account has the supporter feature.
  Future<void> authenticateWithBotToken(String token) async {
    await _request('auth.auth.authenticate', {'token': token});
  }

  /// The account's own characters (`player.chars`), as
  /// `{id, name}` pairs.
  Future<List<WolferyOwnCharacter>> getOwnCharacters() async {
    final Map<String, dynamic> player = await _getResource(
      await _callResource('core', 'getPlayer'),
    );
    final List<WolferyOwnCharacter> characters = parseWolferyPlayerModel(
      player,
    );
    if (characters.isEmpty) {
      throw const CharacterProfileSyncException(
        'Your Wolfery account has no characters.',
      );
    }
    return characters;
  }

  /// The safe profile fields of one of the account's own
  /// characters, by its internal id (`c…`).
  ///
  /// Note: whether reading `details` needs the character to be
  /// controlled/awake first is unverified. This tries the plain
  /// read; if the server refuses, the error is surfaced instead
  /// of silently waking the character up.
  Future<CharacterProfileSyncResult> getCharacterDetails(String charId) async {
    final Map<String, dynamic> details = await _getResource(
      'core.char.$charId.details',
    );
    final CharacterProfileSyncResult result = parseWolferyCharacterDetails(
      details,
    );
    if (result.name.isEmpty && !result.hasImportableFields) {
      throw const CharacterProfileSyncException(
        'Wolfery returned no profile data for that character.',
      );
    }
    return result;
  }

  /// Closes the connection. Safe to call when not connected.
  Future<void> close() async {
    await _subscription?.cancel();
    _subscription = null;
    for (final Completer<Map<String, dynamic>> pending in _pending.values) {
      if (!pending.isCompleted) {
        pending.completeError(
          const CharacterProfileSyncException('Wolfery connection closed.'),
        );
      }
    }
    _pending.clear();
    await _socket?.close();
    _socket = null;
  }

  void _onMessage(dynamic data) {
    if (data is! String) return;
    final Object? decoded = jsonDecode(data);
    if (decoded is! Map<String, dynamic>) return;
    final Object? id = decoded['id'];
    if (id is int && _pending.containsKey(id)) {
      _pending.remove(id)!.complete(decoded);
    }
    // Anything without an id we are waiting for is a server
    // event (model updates, …): ignored by design.
  }

  void _onSocketError(Object error) {
    for (final Completer<Map<String, dynamic>> pending in _pending.values) {
      if (!pending.isCompleted) {
        pending.completeError(
          CharacterProfileSyncException('Wolfery connection failed: $error'),
        );
      }
    }
    _pending.clear();
  }

  void _onSocketDone() {
    _onSocketError('the connection closed');
  }

  /// Sends one Resgate request and returns the decoded response
  /// message, throwing [CharacterProfileSyncException] on a
  /// protocol error or a 30 s timeout.
  Future<Map<String, dynamic>> _request(
    String method,
    Map<String, dynamic>? params,
  ) async {
    final WebSocket? socket = _socket;
    if (socket == null) {
      throw const CharacterProfileSyncException('Not connected to Wolfery.');
    }
    final int id = _nextId++;
    final Completer<Map<String, dynamic>> completer = Completer();
    _pending[id] = completer;
    socket.add(
      jsonEncode({
        'id': id,
        'method': method,
        if (params != null) 'params': params,
      }),
    );
    final Map<String, dynamic> response = await completer.future.timeout(
      const Duration(seconds: 30),
      onTimeout: () {
        _pending.remove(id);
        throw const CharacterProfileSyncException(
          'Wolfery is not responding. Try again later.',
        );
      },
    );
    final Object? error = response['error'];
    if (error is Map<String, dynamic>) {
      throw CharacterProfileSyncException(_resgateErrorMessage(error));
    }
    return response;
  }

  /// A `call` that returns a resource: the response's
  /// `result.rid` (falling back to a `result` that already looks
  /// like a model).
  Future<String> _callResource(String rid, String method) async {
    final Map<String, dynamic> response = await _request(
      'call.$rid.$method',
      <String, dynamic>{},
    );
    final Object? result = response['result'];
    if (result is Map<String, dynamic>) {
      final String resourceId = result['rid']?.toString() ?? '';
      if (resourceId.isNotEmpty) return resourceId;
      // A call that answers with the model directly: stash it so
      // `_getResource` can use it without a second round trip.
      _directModels[rid] = result;
      return rid;
    }
    throw const CharacterProfileSyncException(
      'Wolfery answered in a way this sync does not understand.',
    );
  }

  /// Models answered directly by a `call`, keyed by the rid the
  /// call was made on (see [_callResource]).
  final Map<String, Map<String, dynamic>> _directModels = {};

  /// A `get` on a resource id: returns the model from
  /// `result.models[rid]`, or a directly-answered model.
  Future<Map<String, dynamic>> _getResource(String rid) async {
    final Map<String, dynamic>? direct = _directModels.remove(rid);
    if (direct != null) return direct;
    final Map<String, dynamic> response = await _request('get.$rid', null);
    final Object? result = response['result'];
    if (result is Map<String, dynamic>) {
      final Object? models = result['models'];
      if (models is Map<String, dynamic>) {
        final Object? model = models[rid];
        if (model is Map<String, dynamic>) return model;
      }
      // Some servers answer a `get` with the model directly.
      if (result.containsKey('name') || result.containsKey('chars')) {
        return result;
      }
    }
    throw const CharacterProfileSyncException(
      'Wolfery answered in a way this sync does not understand.',
    );
  }

  String _resgateErrorMessage(Map<String, dynamic> error) {
    final String code = error['code']?.toString() ?? '';
    final String message = error['message']?.toString() ?? '';
    if (code.contains('accessDenied') || code.contains('notFound')) {
      return 'Wolfery refused that request (${message.isNotEmpty ? message : code}). '
          'Check your login and that the character is yours.';
    }
    if (code.contains('invalidAuth') || message.contains('auth')) {
      return 'Could not log in to Wolfery with those details. '
          'Check your username and password.';
    }
    if (message.isNotEmpty) return 'Wolfery refused the request: $message';
    if (code.isNotEmpty) return 'Wolfery refused the request ($code).';
    return 'Wolfery refused the request.';
  }
}

/// Lists the account's own Wolfery characters: connects,
/// authenticates (password login, or a `bot.…` token when
/// [botToken] is given instead of a password) and reads
/// `player.chars`, then closes the connection. Credentials are
/// only used for this one call.
Future<List<WolferyOwnCharacter>> listWolferyOwnCharacters({
  String? loginName,
  String? password,
  String? botToken,
  String url = 'wss://api.wolfery.com',
}) async {
  final WolferyResgateClient client = WolferyResgateClient(url: url);
  try {
    await client.connect();
    await _authenticate(client, loginName, password, botToken);
    return await client.getOwnCharacters();
  } finally {
    await client.close();
  }
}

/// Syncs one of the account's own Wolfery characters (by its
/// internal id) into a profile result: connects, authenticates
/// and reads `core.char.<id>.details`, then closes the
/// connection. Credentials are only used for this one call.
Future<CharacterProfileSyncResult> syncWolferyCharacter({
  String? loginName,
  String? password,
  String? botToken,
  required String charId,
  String url = 'wss://api.wolfery.com',
}) async {
  final WolferyResgateClient client = WolferyResgateClient(url: url);
  try {
    await client.connect();
    await _authenticate(client, loginName, password, botToken);
    return await client.getCharacterDetails(charId);
  } finally {
    await client.close();
  }
}

Future<void> _authenticate(
  WolferyResgateClient client,
  String? loginName,
  String? password,
  String? botToken,
) async {
  if (botToken != null && botToken.isNotEmpty) {
    await client.authenticateWithBotToken(botToken);
    return;
  }
  if (loginName != null &&
      loginName.isNotEmpty &&
      password != null &&
      password.isNotEmpty) {
    await client.authenticateWithPassword(name: loginName, password: password);
    return;
  }
  throw const CharacterProfileSyncException(
    'Enter your Wolfery login and password, or a bot token.',
  );
}
