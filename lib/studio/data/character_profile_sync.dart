import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/studio/data/character.dart';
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
/// What is imported — only safe profile fields: name, species,
/// gender, sexuality, pronouns, description, lore (Wolfery
/// "about") and the avatar image URL. Explicit/NSFW content is
/// excluded by construction: the parsers never read f-list kinks
/// or custom kinks, and Wolfery tags are shown in the preview
/// but never written to the character's tags.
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
/// - Profile images beyond the avatar load through JavaScript
///   (`Character_displayImages()`), so v1 imports the avatar
///   only (`<img width="100" height="100">`).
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
  const CharacterProfileSyncResult({
    required this.name,
    this.species = '',
    this.description = '',
    this.genderIdentity = '',
    this.sexuality = '',
    this.pronouns = '',
    this.lore = '',
    this.images = const [],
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

  /// Roleplay tags from the source (preview only, never applied).
  final List<String> tags;

  /// Wolfery image resource id (`core.char.img.…`), when the
  /// profile has an image whose URL could not be resolved.
  final String? imageRid;

  /// `'f-list.net'` or `'wolfery.com'`.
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
      images.isNotEmpty;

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
      profileSource: source,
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
    'https://www.f-list.net/c/${Uri.encodeComponent(name)}';

/// Parses a fetched f-list profile page (raw HTML) into a sync
/// result, using the live page structure verified 2026-12-03:
/// infotags as `<span class="taglabel">Gender</span>: Male`,
/// the description in `#tabs-1 .FormattedBlock`, and the avatar
/// as the 100×100 image under `/images/avatar/`.
///
/// Kinks are never read: no selector here touches them.
///
/// Throws [CharacterProfileSyncException] when the page is the
/// 18+ warning interstitial, a 404 page, or carries no safe
/// fields to import.
CharacterProfileSyncResult parseFListCharacterHtml(String html, String name) {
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
  String species = '';
  String genderIdentity = '';
  String sexuality = '';
  String pronouns = '';
  // The same infotags appear twice on the page (sidebar statbox
  // and the Info tab): the first non-empty value per label wins.
  for (final Element label in doc.querySelectorAll('span.taglabel')) {
    final String key = label.text
        .trim()
        .replaceAll(RegExp(r':\s*$'), '')
        .toLowerCase();
    final String value = _infotagValue(label);
    if (value.isEmpty) continue;
    switch (key) {
      case 'species':
        species = species.isEmpty ? value : species;
      case 'gender':
        genderIdentity = genderIdentity.isEmpty ? value : genderIdentity;
      case 'orientation':
        sexuality = sexuality.isEmpty ? value : sexuality;
      case 'pronouns':
        pronouns = pronouns.isEmpty ? value : pronouns;
    }
  }
  String description = '';
  final Element? block =
      doc.querySelector('#tabs-1 .FormattedBlock') ??
      doc.querySelector('.FormattedBlock');
  if (block != null) {
    // `<br>` is the paragraph separator in the rendered
    // description; turn it into a newline before taking the
    // text, which also decodes the HTML entities.
    final String withBreaks = block.innerHtml.replaceAll(
      RegExp(r'<br\s*/?>', caseSensitive: false),
      '\n',
    );
    description = parseFragment(withBreaks).text ?? '';
    description = description
        .split('\n')
        .map((line) => line.trim())
        .join('\n')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
  }
  final List<CharacterImage> images = [];
  for (final Element img in doc.querySelectorAll('img')) {
    final String src = img.attributes['src'] ?? '';
    if (!src.startsWith('https://static.f-list.net/images/avatar/')) {
      continue;
    }
    // The profile avatar is the 100×100 image; the other avatar
    // images on the page are related characters or templates.
    if (img.attributes['width'] == '100' && img.attributes['height'] == '100') {
      images.add(CharacterImage.url(src));
      break;
    }
  }
  final CharacterProfileSyncResult result = CharacterProfileSyncResult(
    name: name,
    species: species,
    description: description,
    genderIdentity: genderIdentity,
    sexuality: sexuality,
    pronouns: pronouns,
    images: images,
    source: 'f-list.net',
    link: fListProfileUrl(name),
  );
  if (!result.hasImportableFields) {
    throw CharacterProfileSyncException(
      'The F-List profile of "$name" has no safe fields to import.',
    );
  }
  return result;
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
  final String? name = parseFListProfileLink(link);
  if (name == null) {
    throw const CharacterProfileSyncException(
      'That is not an F-List profile link '
      '(https://www.f-list.net/c/character name).',
    );
  }
  final Dio client =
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
  try {
    final Response<String> response = await client.get<String>(
      fListProfileUrl(name),
      options: Options(responseType: ResponseType.plain),
    );
    return parseFListCharacterHtml(response.data ?? '', name);
  } on CharacterProfileSyncException {
    rethrow;
  } on DioException catch (e) {
    throw CharacterProfileSyncException(_dioErrorMessage(e, name));
  }
}

String _dioErrorMessage(DioException e, String name) {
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
// wolfery.com
// ---------------------------------------------------------------------------

/// One of the user's own Wolfery characters, as listed by
/// `player.chars`: only an id and a name — details need a second
/// fetch per character.
typedef WolferyOwnCharacter = ({String id, String name});

/// Wolfery's password login hashes the password as
/// `base64(sha256(password))` (SHA-256 over the UTF-8 bytes,
/// base64 with the trailing `=` kept), per the author's own bot
/// example. `crypto` is only a transitive dependency, so the
/// hash is implemented here in pure Dart instead of adding a
/// dependency.
String wolferyPasswordHash(String password) {
  final List<int> digest = _sha256(utf8.encode(password));
  return base64Encode(digest);
}

/// Pure-Dart SHA-256 (FIPS 180-4), so Wolfery password login
/// needs no new dependency. Verified against the standard
/// vectors in `character_profile_sync_test.dart`.
List<int> _sha256(List<int> input) {
  const List<int> k = [
    0x428a2f98,
    0x71374491,
    0xb5c0fbcf,
    0xe9b5dba5,
    0x3956c25b,
    0x59f111f1,
    0x923f82a4,
    0xab1c5ed5,
    0xd807aa98,
    0x12835b01,
    0x243185be,
    0x550c7dc3,
    0x72be5d74,
    0x80deb1fe,
    0x9bdc06a7,
    0xc19bf174,
    0xe49b69c1,
    0xefbe4786,
    0x0fc19dc6,
    0x240ca1cc,
    0x2de92c6f,
    0x4a7484aa,
    0x5cb0a9dc,
    0x76f988da,
    0x983e5152,
    0xa831c66d,
    0xb00327c8,
    0xbf597fc7,
    0xc6e00bf3,
    0xd5a79147,
    0x06ca6351,
    0x14292967,
    0x27b70a85,
    0x2e1b2138,
    0x4d2c6dfc,
    0x53380d13,
    0x650a7354,
    0x766a0abb,
    0x81c2c92e,
    0x92722c85,
    0xa2bfe8a1,
    0xa81a664b,
    0xc24b8b70,
    0xc76c51a3,
    0xd192e819,
    0xd6990624,
    0xf40e3585,
    0x106aa070,
    0x19a4c116,
    0x1e376c08,
    0x2748774c,
    0x34b0bcb5,
    0x391c0cb3,
    0x4ed8aa4a,
    0x5b9cca4f,
    0x682e6ff3,
    0x748f82ee,
    0x78a5636f,
    0x84c87814,
    0x8cc70208,
    0x90befffa,
    0xa4506ceb,
    0xbef9a3f7,
    0xc67178f2,
  ];
  int rotr(int x, int n) => ((x >> n) | (x << (32 - n))) & 0xffffffff;
  final List<int> h = [
    0x6a09e667,
    0xbb67ae85,
    0x3c6ef372,
    0xa54ff53a,
    0x510e527f,
    0x9b05688c,
    0x1f83d9ab,
    0x5be0cd19,
  ];
  final List<int> bytes = List.of(input);
  final int bitLength = bytes.length * 8;
  bytes.add(0x80);
  while (bytes.length % 64 != 56) {
    bytes.add(0);
  }
  for (int i = 7; i >= 0; i--) {
    bytes.add((bitLength >> (i * 8)) & 0xff);
  }
  for (int offset = 0; offset < bytes.length; offset += 64) {
    final List<int> w = List.filled(64, 0);
    for (int i = 0; i < 16; i++) {
      w[i] =
          (bytes[offset + i * 4] << 24) |
          (bytes[offset + i * 4 + 1] << 16) |
          (bytes[offset + i * 4 + 2] << 8) |
          bytes[offset + i * 4 + 3];
    }
    for (int i = 16; i < 64; i++) {
      final int s0 =
          rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >> 3);
      final int s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >> 10);
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff;
    }
    int a = h[0];
    int b = h[1];
    int c = h[2];
    int d = h[3];
    int e = h[4];
    int f = h[5];
    int g = h[6];
    int hh = h[7];
    for (int i = 0; i < 64; i++) {
      final int s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
      final int ch = (e & f) ^ (~e & g);
      final int temp1 = (hh + s1 + ch + k[i] + w[i]) & 0xffffffff;
      final int s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
      final int maj = (a & b) ^ (a & c) ^ (b & c);
      final int temp2 = (s0 + maj) & 0xffffffff;
      hh = g;
      g = f;
      f = e;
      e = (d + temp1) & 0xffffffff;
      d = c;
      c = b;
      b = a;
      a = (temp1 + temp2) & 0xffffffff;
    }
    h[0] = (h[0] + a) & 0xffffffff;
    h[1] = (h[1] + b) & 0xffffffff;
    h[2] = (h[2] + c) & 0xffffffff;
    h[3] = (h[3] + d) & 0xffffffff;
    h[4] = (h[4] + e) & 0xffffffff;
    h[5] = (h[5] + f) & 0xffffffff;
    h[6] = (h[6] + g) & 0xffffffff;
    h[7] = (h[7] + hh) & 0xffffffff;
  }
  final List<int> digest = [];
  for (final int value in h) {
    digest.addAll([
      (value >> 24) & 0xff,
      (value >> 16) & 0xff,
      (value >> 8) & 0xff,
      value & 0xff,
    ]);
  }
  return digest;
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
    await _request('auth', {
      'rid': 'auth',
      'method': 'login',
      'params': {'name': name, 'pass': wolferyPasswordHash(password)},
    });
  }

  /// Logs in with a bot token (`bot.…`, supporter/pioneer
  /// accounts only). Prefer the password login: the token only
  /// works when the account has the supporter feature.
  Future<void> authenticateWithBotToken(String token) async {
    await _request('auth', {
      'rid': 'auth',
      'method': 'authenticate',
      'params': {'token': token},
    });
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
    Map<String, dynamic> params,
  ) async {
    final WebSocket? socket = _socket;
    if (socket == null) {
      throw const CharacterProfileSyncException('Not connected to Wolfery.');
    }
    final int id = _nextId++;
    final Completer<Map<String, dynamic>> completer = Completer();
    _pending[id] = completer;
    socket.add(jsonEncode({'id': id, 'method': method, 'params': params}));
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
    final Map<String, dynamic> response = await _request('call', {
      'rid': rid,
      'method': method,
      'params': <String, dynamic>{},
    });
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
    final Map<String, dynamic> response = await _request('get', {'rid': rid});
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
