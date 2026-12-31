import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Variable;
import 'package:e1547/app/data/storage.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/data/prohibited_content.dart';
import 'package:e1547/studio/data/note.dart';
import 'package:e1547/studio/data/task6.dart';
import 'package:e1547/studio/data/useful_page.dart';

/// §1269 single-flight for network directory seeds: opening
/// Resources/Useful (and every version bump while seeding)
/// must never start a second fetch/insert leg for the same
/// database+key while the first is still running.
final Expando<Map<String, Future<void>>> _seedInFlight1269 =
    Expando<Map<String, Future<void>>>('seedInFlight1269');

Future<void> _singleFlight1269(
  AppDatabase database,
  String key,
  Future<void> Function() run,
) {
  final Map<String, Future<void>> flights = _seedInFlight1269[database] ??=
      <String, Future<void>>{};
  final Future<void>? existing = flights[key];
  if (existing != null) return existing;
  late final Future<void> flight;
  flight = run().whenComplete(() {
    if (identical(flights[key], flight)) flights.remove(key);
  });
  flights[key] = flight;
  return flight;
}

/// §372 snapshot supplied by Okami as a PDF export of the
/// AppFlowy list on 2026-12-14. It is not the final list:
/// links, descriptions, tags and NSFW marks will be updated
/// gradually. Titles, URLs, sections and Furry/Brony placement
/// below are transcribed exactly; no description, tag or NSFW
/// value is invented. Tools were reviewed link by link and
/// land in Resources, as Okami asked.
const String usefulSeed372Version = 'appflowy-pdf-2026-12-14';

/// Useful Pages sections in the order marked in the snapshot,
/// including sections that are still empty (Video / Animation)
/// or have no Brony/General entries yet.
const List<String> usefulPageSections372 = [
  'Wiki',
  'Communities',
  'Chat / Social Network',
  'News',
  'Music',
  'Comics',
  'Art Sites',
  'Artists',
  'Tools',
  'Makers',
  'Markets / Shops',
  'Games',
  'Podcasts',
  'Historic Archive',
  'Conventions',
  'Projects',
  'Writing / Reading',
  'Video / Animation',
  'Fun Websites',
];

typedef _SeedEntry = (
  String section,
  UsefulAudience audience,
  String title,
  String url,
);

const List<_SeedEntry> _entries = [
  (
    'Wiki',
    UsefulAudience.furry,
    'WikiFur',
    'https://en.wikifur.com/wiki/WikiFur_Furry_Central',
  ),
  ('Communities', UsefulAudience.furry, 'Luskwood', 'https://luskwood.org/'),
  (
    'Chat / Social Network',
    UsefulAudience.furry,
    'Ferzu',
    'https://www.ferzu.com/',
  ),
  (
    'Chat / Social Network',
    UsefulAudience.furry,
    'Pawpalz',
    'https://www.pawpalz.us/',
  ),
  (
    'Chat / Social Network',
    UsefulAudience.furry,
    'Furry Telegram Groups',
    'https://www.furry-telegram-groups.net',
  ),
  // The visible PDF text is the linked page title; this URL is
  // the PDF link destination itself.
  ('News', UsefulAudience.furry, 'Furry Times', 'https://furrytimes.net/'),
  (
    'News',
    UsefulAudience.furry,
    'Global Furry Television',
    'https://globalfurrytv.news.blog/',
  ),
  (
    'Music',
    UsefulAudience.furry,
    'Cassidy Civet',
    'https://campsite.bio/cassidythecivet',
  ),
  (
    'Music',
    UsefulAudience.furry,
    'Pepper Coyote',
    'https://peppercoyote.bandcamp.com/',
  ),
  ('Comics', UsefulAudience.furry, 'Tailspace', 'https://tailspace.com/'),
  ('Comics', UsefulAudience.furry, 'Wukrii', 'https://www.wukrii.com/'),
  (
    'Comics',
    UsefulAudience.furry,
    'Part Time Dragons',
    'https://parttimedragons.com/',
  ),
  ('Comics', UsefulAudience.furry, 'Komika Books', 'https://x.com/komikabooks'),
  (
    'Comics',
    UsefulAudience.furry,
    'Faircrest Furries',
    'https://www.faircrestfurries.com/',
  ),
  ('Art Sites', UsefulAudience.furry, 'Transfur', 'https://www.transfur.com/'),
  (
    'Art Sites',
    UsefulAudience.furry,
    'The Yiff Gallery',
    'https://theyiffgallery.com/',
  ),
  (
    'Art Sites',
    UsefulAudience.furry,
    'Virtual Furry Museum',
    'https://sotalo.wixsite.com/virtualfurrymuseum',
  ),
  (
    'Artists',
    UsefulAudience.furry,
    'Melissa Mendelson',
    'https://www.melissamendelsonart.com/about-the-artist',
  ),
  ('Artists', UsefulAudience.furry, 'VinVulpis', 'https://www.vinvulpis.com/'),
  (
    'Makers',
    UsefulAudience.furry,
    'FurPic Makers',
    'https://furpic.net/makers',
  ),
  (
    'Makers',
    UsefulAudience.furry,
    'Fursuitreview',
    'https://fursuitreview.com/',
  ),
  ('Makers', UsefulAudience.furry, 'getfursu.it', 'https://getfursu.it/'),
  (
    'Makers',
    UsefulAudience.furry,
    'DZ Fiber Art',
    'https://dexterouszombie.wixsite.com/dexterouszombie/prices',
  ),
  (
    'Makers',
    UsefulAudience.furry,
    'Crunchy Curls Creations',
    'https://crunchycurl.com/',
  ),
  (
    'Makers',
    UsefulAudience.furry,
    'Made Fur You',
    'https://www.madefuryou.com/',
  ),
  ('Makers', UsefulAudience.furry, 'Rum Wolf', 'https://www.rumwolf.net/'),
  (
    'Markets / Shops',
    UsefulAudience.furry,
    'Furry Stuff',
    'https://furrystuff.ru/en/',
  ),
  (
    'Markets / Shops',
    UsefulAudience.furry,
    'Fursuit Supplies',
    'https://fursuitsupplies.com/',
  ),
  (
    'Markets / Shops',
    UsefulAudience.furry,
    'The Dealers Den',
    'https://www.thedealersden.com/',
  ),
  (
    'Markets / Shops',
    UsefulAudience.furry,
    'Fluff and Stuff',
    'https://fluffandstuff.net/',
  ),
  (
    'Markets / Shops',
    UsefulAudience.furry,
    'Nomad Complex',
    'https://nomadcomplex.com/',
  ),
  ('Markets / Shops', UsefulAudience.furry, 'Pawstar', 'https://pawstar.com/'),
  (
    'Markets / Shops',
    UsefulAudience.furry,
    'Sigida Plushies',
    'https://linktr.ee/Sigida_plushies',
  ),
  ('Markets / Shops', UsefulAudience.furry, 'Neotori', 'https://neotori.com/'),
  (
    'Markets / Shops',
    UsefulAudience.furry,
    'EZCoolDown',
    'https://www.ezcooldown.com/',
  ),
  (
    'Markets / Shops',
    UsefulAudience.furry,
    'Kihu',
    'https://kihu.bigcartel.com/',
  ),
  (
    'Markets / Shops',
    UsefulAudience.furry,
    'Melissa Mendelson',
    'https://www.melissamendelsonart.com/',
  ),
  ('Games', UsefulAudience.furry, 'Furpoco', 'https://fupoco.com/'),
  (
    'Podcasts',
    UsefulAudience.furry,
    'Bearly Furcasting',
    'https://bearlyfurcasting.buzzsprout.com/',
  ),
  (
    'Historic Archive',
    UsefulAudience.furry,
    'Furtopia',
    'http://web.archive.org/web/20050204093556/http://www.cloudchasershaconage.furtopia.org/furrydef.txt',
  ),
  (
    'Historic Archive',
    UsefulAudience.furry,
    'VCL',
    'https://us.vclart.net/vcl/',
  ),
  (
    'Historic Archive',
    UsefulAudience.furry,
    'Mischief Makers',
    'https://web.archive.org/web/20180805141136/https://www.fluffymischief.com/',
  ),
  (
    'Historic Archive',
    UsefulAudience.furry,
    'Artworktee',
    'https://web.archive.org/web/20230601065346/https://artworktee.com/',
  ),
  (
    'Historic Archive',
    UsefulAudience.furry,
    'FurNation',
    'https://furnationreborn.com/',
  ),
  (
    'Historic Archive',
    UsefulAudience.furry,
    'Blue Rabbit Studios',
    'https://web.archive.org/web/20161002011315/http://blue-rabbit-studios.com/',
  ),
  (
    'Historic Archive',
    UsefulAudience.furry,
    'Confurtiva',
    'https://web.archive.org/web/20190801191444/http://confurtiva.furrymx.org/home/',
  ),
  (
    'Historic Archive',
    UsefulAudience.furry,
    'Komika Store',
    'https://web.archive.org/web/20190427022553/https://komika.store/',
  ),
  (
    'Conventions',
    UsefulAudience.furry,
    'Furry Down Under',
    'https://furdu.com.au/',
  ),
  ('Conventions', UsefulAudience.furry, 'Furlandia', 'https://furlandia.org/'),
  (
    'Conventions',
    UsefulAudience.furry,
    'Furry Invation',
    'https://www.furryinvasion.org/',
  ),
  (
    'Conventions',
    UsefulAudience.furry,
    'Confurtiva',
    'https://www.facebook.com/Confurtiva',
  ),
  ('Projects', UsefulAudience.furry, 'FurScience', 'https://furscience.com/'),
  (
    'Projects',
    UsefulAudience.furry,
    'Fursonas (Documental)',
    'https://www.fursonasdoc.com/',
  ),
  (
    'Projects',
    UsefulAudience.furry,
    'Dutchfurs',
    'https://www.dutchfurs.nl/v7/',
  ),
  (
    'Projects',
    UsefulAudience.furry,
    'Mom’s Cat (film)',
    'https://ko-fi.com/s/83bf32fbd8',
  ),
  (
    'Writing / Reading',
    UsefulAudience.furry,
    'Uncle Bear Publishing',
    'https://www.unclebearpublishing.com/#/',
  ),
  // Fun Websites has no Furry/Brony subheading in the PDF, so
  // it stays General until Okami confirms its division.
  (
    'Fun Websites',
    UsefulAudience.general,
    'The New Furry’s Dictionary',
    'http://www.furrydolphin.net/furry-dict.html',
  ),
  (
    'Fun Websites',
    UsefulAudience.general,
    'A Furry Dictionary',
    'https://www.captainpackrat.com/furry/furry3.htm',
  ),
  (
    'Fun Websites',
    UsefulAudience.general,
    'Good Furry Awards',
    'https://www.unclebearpublishing.com/good-furry-awards.html#/',
  ),
  (
    'Fun Websites',
    UsefulAudience.general,
    'Ursa Major Awards',
    'https://ursamajorawards.org/',
  ),
  (
    'Fun Websites',
    UsefulAudience.general,
    'Furry Talk Translator',
    'https://lingojam.com/FurryTalk',
  ),
];

List<UsefulPage> usefulSeedPages372() => [
  for (final _SeedEntry e in _entries)
    UsefulPage(
      title: e.$3,
      url: e.$4,
      category: switch (e.$2) {
        UsefulAudience.furry => UsefulPageCategory.furry,
        UsefulAudience.brony => UsefulPageCategory.brony,
        UsefulAudience.general => UsefulPageCategory.other,
      },
      sectionName: e.$1,
      audience: e.$2,
    ),
];

/// Tools from the snapshot, reviewed one by one: all four are
/// tools/services rather than pages, so they live in Resources
/// under the exact marked category, audience Furry.
List<StudioResource> usefulSeedTools372() => const [
  StudioResource(
    kind: ResourceKind.tool,
    title: 'Fluffle',
    url: 'https://fluffle.xyz/',
    category: 'Tools',
    audience: UsefulAudience.furry,
  ),
  StudioResource(
    kind: ResourceKind.tool,
    title: 'F-List',
    url: 'https://www.f-list.net/',
    category: 'Tools',
    audience: UsefulAudience.furry,
  ),
  StudioResource(
    kind: ResourceKind.tool,
    title: 'Yiffalicious',
    url: 'https://www.yiffalicious.com/',
    category: 'Tools',
    audience: UsefulAudience.furry,
  ),
  StudioResource(
    kind: ResourceKind.tool,
    title: 'PostyBirb',
    url: 'https://www.postybirb.com/',
    category: 'Tools',
    audience: UsefulAudience.furry,
  ),
];

/// Applies this snapshot once. Reopening the section never
/// resurrects a seeded link Okami deleted or undoes an edit;
/// a later snapshot gets a new version key and merges through
/// the gradual import (existing description/tags/NSFW kept).
Future<void> ensureUsefulSeed372(AppDatabase database) async {
  await database.customStatement(
    'CREATE TABLE IF NOT EXISTS useful_seed_state '
    '(seed_key TEXT PRIMARY KEY, applied_at TEXT NOT NULL)',
  );
  final rows = await database
      .customSelect(
        'SELECT seed_key FROM useful_seed_state WHERE seed_key = ?',
        variables: [Variable.withString(usefulSeed372Version)],
      )
      .get();
  if (rows.isNotEmpty) return;
  final Task6Repository repo = Task6Repository(database: database);
  await repo.importUsefulPages(usefulSeedPages372());
  await repo.importResources(usefulSeedTools372());
  await database.customStatement(
    'INSERT OR IGNORE INTO useful_seed_state (seed_key, applied_at) '
    'VALUES (?, ?)',
    [usefulSeed372Version, DateTime.now().toIso8601String()],
  );
}

/// §1187 directory discovery seeds (Okami 2026-12-29 valuation,
/// integrated 2026-12-30): FurryGuides, GoFurry and Tool4Furry
/// enter as discovery links only — no mass copy of their
/// catalogues, descriptions or covers (no reuse licence on
/// record). Descriptions below are rewritten Spanish drafts
/// and tags are seed tags; Okami's curation (description,
/// tags, NSFW mark, order) is final. Mexican conventions seed
/// only with a verified official site and no dates: date,
/// venue, registration and age are always confirmed on the
/// official site before an event counts as upcoming (calendar
/// note). Expofur (Monterrey) is deliberately absent: no
/// official site could be verified and cancellation rumours
/// are on record, so it waits for Okami's confirmed link.
const String usefulSeed1187Version = 'directorios-1187-2026-12-30';

const String _tool4FurryDescription1187 =
    'Suite de herramientas en el navegador para creadores '
    'furry —arte, audio, desarrollo y comunidad—, con '
    'procesamiento local y enfoque de privacidad. Misma '
    'ficha en Useful Sites (Tools) y en Resources.';
const List<String> _tool4FurryTags1187 = [
  'tools',
  'browser-tools',
  'artistas',
  'audio',
  'developers',
  'comunidad',
  'privacidad',
  'open-source',
  'semilla',
];

/// §1187 Useful Sites discovery entries, all Furry audience.
/// GoFurry is marked NSFW because its own NSFW mode expands
/// to adult entries; it starts in SFW on the site itself.
List<UsefulPage> usefulSeedPages1187() => [
  UsefulPage(
    title: 'FurryGuides — Directorio de creadores',
    url: 'https://furryguides.com/directory',
    category: UsefulPageCategory.furry,
    sectionKind: UsefulSectionKind.sites,
    sectionName: 'Directories',
    audience: UsefulAudience.furry,
    description:
        'Directorio para descubrir makers de fursuits, '
        'artistas, tiendas y creadores furry, con estado de '
        'comisiones y enlaces oficiales. Entrada de '
        'descubrimiento: los destacados de pago del sitio no '
        'son recomendación; qué entra a Makers, Artists, '
        'Markets / Shops o Tools lo decides tú.',
    tags: const [
      'directorio',
      'descubrimiento',
      'makers',
      'fursuit-makers',
      'artistas',
      'tiendas',
      'comisiones',
      'semilla',
    ],
  ),
  UsefulPage(
    title: 'FurryGuides — Convenciones',
    url: 'https://furryguides.com/conventions/all-conventions',
    category: UsefulPageCategory.furry,
    sectionKind: UsefulSectionKind.sites,
    sectionName: 'Conventions',
    audience: UsefulAudience.furry,
    description:
        'Índice mundial de convenciones furry para descubrir '
        'eventos y planear viajes. Semilla para el calendario '
        'de eventos: fecha, sede, registro, edad y '
        'accesibilidad se confirman siempre en el sitio '
        'oficial de cada convención antes de darla por '
        'próxima; la guía orienta, no confirma.',
    tags: const [
      'directorio',
      'descubrimiento',
      'convenciones',
      'eventos',
      'calendario',
      'semilla',
    ],
  ),
  UsefulPage(
    title: 'Confuror',
    url: 'https://www.confuror.org/',
    category: UsefulPageCategory.furry,
    sectionKind: UsefulSectionKind.sites,
    sectionName: 'Conventions',
    audience: UsefulAudience.furry,
    description:
        'Convención furry en Guadalajara, México, sembrada '
        'desde el directorio de convenciones de FurryGuides. '
        'Verifica fecha, sede, registro y edad en el sitio '
        'oficial antes de planear o pasarla al calendario.',
    tags: const [
      'convencion',
      'mexico',
      'guadalajara',
      'eventos',
      'calendario',
      'semilla',
    ],
  ),
  UsefulPage(
    title: 'FurCan',
    url: 'https://furcan.com.mx/',
    category: UsefulPageCategory.furry,
    sectionKind: UsefulSectionKind.sites,
    sectionName: 'Conventions',
    audience: UsefulAudience.furry,
    description:
        'Convención furry en Puebla, México, sembrada desde '
        'el directorio de convenciones de FurryGuides. '
        'Verifica fecha, sede, registro y edad en el sitio '
        'oficial antes de planear o pasarla al calendario.',
    tags: const [
      'convencion',
      'mexico',
      'puebla',
      'eventos',
      'calendario',
      'semilla',
    ],
  ),
  UsefulPage(
    title: 'Garras Abiertas',
    url: 'https://www.garrasabiertas.com/',
    category: UsefulPageCategory.furry,
    sectionKind: UsefulSectionKind.sites,
    sectionName: 'Conventions',
    audience: UsefulAudience.furry,
    description:
        'Convención furry en Morelia, México, sembrada desde '
        'el directorio de convenciones de FurryGuides. '
        'Verifica fecha, sede, registro y edad en el sitio '
        'oficial antes de planear o pasarla al calendario.',
    tags: const [
      'convencion',
      'mexico',
      'morelia',
      'eventos',
      'calendario',
      'semilla',
    ],
  ),
  UsefulPage(
    title: 'GoFurry',
    url: 'https://go-furry.com/',
    category: UsefulPageCategory.furry,
    sectionKind: UsefulSectionKind.sites,
    sectionName: 'Directories',
    audience: UsefulAudience.furry,
    nsfw: true,
    description:
        'Directorio de sitios furry por categorías '
        '—comunidades, arte, literatura, herramientas, '
        'tiendas, noticias, juegos y eventos— para descubrir '
        'y rellenar huecos. Marcado NSFW porque su '
        'interruptor amplía a entradas adultas (arranca en '
        'SFW); no garantiza que cada destino siga vivo, así '
        'que se verifica antes de sembrar cada enlace.',
    tags: const [
      'directorio',
      'descubrimiento',
      'comunidades',
      'arte',
      'literatura',
      'herramientas',
      'eventos',
      'semilla',
    ],
  ),
  UsefulPage(
    title: 'Tool4Furry',
    url: 'https://tool4furry.com/',
    category: UsefulPageCategory.furry,
    sectionKind: UsefulSectionKind.sites,
    sectionName: 'Tools',
    audience: UsefulAudience.furry,
    description: _tool4FurryDescription1187,
    tags: _tool4FurryTags1187,
  ),
];

/// §1187 Resources entries: Tool4Furry sharing the exact
/// Useful Sites card (same description and tags). §1264:
/// GoFurry games are NOT one directory card here — Okami
/// asked for the games list itself in Resources/Games, so
/// each game lands as its own entry via
/// [ensureGoFurryGames1264] below.
List<StudioResource> usefulSeedResources1187() => const [
  StudioResource(
    kind: ResourceKind.tool,
    title: 'Tool4Furry',
    url: 'https://tool4furry.com/',
    category: 'Tools',
    audience: UsefulAudience.furry,
    description: _tool4FurryDescription1187,
    tags: _tool4FurryTags1187,
  ),
];

/// Normalizes a URL for §1187 dedupe: scheme, a leading
/// `www.` and a trailing slash never make a second entry.
String usefulSeed1187NormalizeUrl(String url) {
  String u = url.trim().toLowerCase();
  u = u.replaceFirst(RegExp(r'^https?://'), '');
  if (u.startsWith('www.')) u = u.substring(4);
  while (u.endsWith('/')) {
    u = u.substring(0, u.length - 1);
  }
  return u;
}

/// Applies the §1187 directory seeds once, insert-only: a
/// URL Okami already saved (in any section, with any
/// spelling of scheme/www/trailing slash) keeps Okami's own
/// entry and metadata untouched, and reopening never
/// resurrects a seeded link Okami deleted.
Future<void> ensureUsefulSeed1187(AppDatabase database) async {
  await database.customStatement(
    'CREATE TABLE IF NOT EXISTS useful_seed_state '
    '(seed_key TEXT PRIMARY KEY, applied_at TEXT NOT NULL)',
  );
  final rows = await database
      .customSelect(
        'SELECT seed_key FROM useful_seed_state WHERE seed_key = ?',
        variables: [Variable.withString(usefulSeed1187Version)],
      )
      .get();
  if (rows.isNotEmpty) return;
  final Set<String> pageUrls = {
    for (final row
        in await database.customSelect('SELECT url FROM useful_pages').get())
      usefulSeed1187NormalizeUrl(row.read<String>('url')),
  };
  for (final UsefulPage page in usefulSeedPages1187()) {
    if (!pageUrls.add(usefulSeed1187NormalizeUrl(page.url))) continue;
    await database.customStatement(
      'INSERT INTO useful_pages (title, url, category, '
      'description, tags, custom_category, section_kind, '
      'section_name, audience, nsfw, icon, created_at) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        page.title,
        page.url,
        page.category.name,
        page.description,
        encodeTagList(page.tags),
        page.customCategory,
        page.sectionKind.name,
        page.sectionName,
        page.audience.name,
        if (page.nsfw) 1 else 0,
        encodeNoteImageField(page.icon),
        DateTime.now().toIso8601String(),
      ],
    );
  }
  final Task6Repository repo = Task6Repository(database: database);
  final Set<String> resourceUrls = {
    for (final StudioResource r in await repo.allResources())
      usefulSeed1187NormalizeUrl(r.url),
  };
  for (final StudioResource resource in usefulSeedResources1187()) {
    if (!resourceUrls.add(usefulSeed1187NormalizeUrl(resource.url))) {
      continue;
    }
    await repo.saveResource(resource);
  }
  await database.customStatement(
    'INSERT OR IGNORE INTO useful_seed_state (seed_key, applied_at) '
    'VALUES (?, ?)',
    [usefulSeed1187Version, DateTime.now().toIso8601String()],
  );
}

/// §1264 GoFurry games list (Okami 2026-12-30 19:53 CST:
/// «Pusiste el enlace de gofurry en vez de la lista de
/// juegos que estaba en la pagina»). The §1187 single
/// directory card was the wrong variant: Okami's recorded
/// decision (2026-12-29) is every game on the page as its
/// own Resources/Games entry. The list is read from the
/// public static page itself at seed time — title, genre
/// tags, cover and the game's own GoFurry profile link,
/// never copied descriptions — so the adult-marked games
/// the site's SFW switch hides still arrive, each with
/// its NSFW mark for the app switch. Insert-only by URL:
/// Okami's edits and deletions stick, and the untouched
/// §1187 directory card is removed once the list lands
/// (an edited card is Okami's and stays). A failed fetch
/// or empty parse marks nothing and retries next open,
/// keeping the directory card until the list replaces it.
const String goFurryGames1264Version = 'gofurry-games-1264-2026-12-30';
const String goFurryGames1264PageUrl = 'https://go-furry.com/games';

final Logger _goFurryGamesLogger = Logger('GoFurryGames');

String _decodeHtml1264(String text) => text
    .replaceAll('&amp;', '&')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&apos;', "'")
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&nbsp;', ' ')
    .trim();

List<String> _textChunks1264(String html) => [
  for (final String chunk
      in html.replaceAll(RegExp(r'<[^>]+>'), '\n').split('\n'))
    if (_decodeHtml1264(chunk).isNotEmpty) _decodeHtml1264(chunk),
];

/// Parses the game cards of the GoFurry games page: one
/// anchor per game (`/games/<id>`), collections excluded.
/// Pure, so the shape is unit-tested without the network.
List<StudioResource> parseGoFurryGames1264(String html) {
  final RegExp anchor = RegExp(
    r'''<a\b([^>]*?)href\s*=\s*["']([^"']*?/games/(\d+)[^"']*?)["']([^>]*?)>(.*?)</a>''',
    dotAll: true,
    caseSensitive: false,
  );
  final Map<String, StudioResource> byUrl = {};
  for (final RegExpMatch m in anchor.allMatches(html)) {
    final String attrs = '${m.group(1)} ${m.group(4)}';
    final String inner = m.group(5)!;
    final String url = 'https://go-furry.com/games/${m.group(3)}';
    if (byUrl.containsKey(url)) continue;
    final List<String> chunks = _textChunks1264(inner);
    String title = '';
    final RegExpMatch? heading = RegExp(
      r'<(?:h[1-6]|strong)\b[^>]*>(.*?)</(?:h[1-6]|strong)>',
      dotAll: true,
      caseSensitive: false,
    ).firstMatch(inner);
    if (heading != null) {
      title = _textChunks1264(heading.group(1)!).join(' ');
    }
    if (title.isEmpty && chunks.isNotEmpty) title = chunks.first;
    if (title.isEmpty) continue;
    final String haystack = '$attrs $inner'.toLowerCase();
    final bool nsfw =
        RegExp(
          r'data-(?:nsfw|adult|mature)\s*=\s*["'
          "'"
          r'](?:true|1|yes)',
        ).hasMatch(haystack) ||
        RegExp(
          r'data-rating\s*=\s*["'
          "'"
          r'](?:adult|nsfw|mature|r-?18)',
        ).hasMatch(haystack) ||
        RegExp(
          r'(?:class|id)\s*=\s*["'
          "'"
          r'][^"'
          "'"
          r']*(?:nsfw|adult|mature)',
        ).hasMatch(haystack) ||
        chunks.any(
          (c) => RegExp(
            r'^(?:nsfw|18\+|adult(?: only)?|r-?18)$',
            caseSensitive: false,
          ).hasMatch(c),
        );
    final List<String> tags =
        [
              for (final String chunk in chunks)
                if (chunk != title &&
                    !RegExp(
                      r'^(?:nsfw|sfw|18\+|adult(?: only)?|r-?18)$',
                      caseSensitive: false,
                    ).hasMatch(chunk))
                  ...chunk.split(RegExp(r'\s*[·•|,]\s*|\s{2,}')),
            ]
            .map((t) => t.trim().toLowerCase())
            .where((t) => t.isNotEmpty)
            .toSet()
            .take(8)
            .toList();
    // Hard block, no unlock: a minor signal with sexual or
    // adult context never lands, whatever the page says.
    final String signals = '$title ${tags.join(' ')}';
    if (hasMinorSignal(signals) && (nsfw || hasSexualSignal(signals))) {
      continue;
    }
    String cover = '';
    final RegExpMatch? img = RegExp(
      r'''<img\b[^>]*?(?:data-src|src)\s*=\s*["']([^"']+)["']''',
      caseSensitive: false,
    ).firstMatch(inner);
    if (img != null) {
      cover = _decodeHtml1264(img.group(1)!);
      if (cover.startsWith('//')) cover = 'https:$cover';
      if (cover.startsWith('/')) cover = 'https://go-furry.com$cover';
    }
    byUrl[url] = StudioResource(
      kind: ResourceKind.game,
      title: title,
      url: url,
      category: 'Games',
      audience: UsefulAudience.furry,
      nsfw: nsfw,
      imageUrl: cover,
      description:
          'Juego de la lista de GoFurry Games; abre su ficha '
          'para descripción, tienda y enlaces oficiales. '
          'Descripción y curaduría finales tuyas.',
      tags: [...tags, 'gofurry', 'semilla'],
    );
  }
  return byUrl.values.toList();
}

/// Applies §1264 once. [fetchPage] is injectable for tests;
/// the real leg is one bounded guest GET of the public
/// page, no cookies or account.
Future<void> ensureGoFurryGames1264(
  AppDatabase database, {
  Future<String> Function()? fetchPage,
}) => _singleFlight1269(
  database,
  goFurryGames1264Version,
  () => _ensureGoFurryGames1264(database, fetchPage: fetchPage),
);

Future<void> _ensureGoFurryGames1264(
  AppDatabase database, {
  Future<String> Function()? fetchPage,
}) async {
  await database.customStatement(
    'CREATE TABLE IF NOT EXISTS useful_seed_state '
    '(seed_key TEXT PRIMARY KEY, applied_at TEXT NOT NULL)',
  );
  final rows = await database
      .customSelect(
        'SELECT seed_key FROM useful_seed_state WHERE seed_key = ?',
        variables: [Variable.withString(goFurryGames1264Version)],
      )
      .get();
  if (rows.isNotEmpty) return;
  List<StudioResource> games;
  try {
    final String html =
        await (fetchPage ??
            () async {
              final Response<String> response = await Dio(
                BaseOptions(
                  connectTimeout: const Duration(seconds: 10),
                  receiveTimeout: const Duration(seconds: 20),
                  responseType: ResponseType.plain,
                ),
              ).get<String>(goFurryGames1264PageUrl);
              return response.data ?? '';
            })();
    games = parseGoFurryGames1264(html);
  } on Object catch (_) {
    _goFurryGamesLogger.info(
      'GoFurryGames leg outcome=fetch-error games=0 nsfw=0',
    );
    return;
  }
  if (games.isEmpty) {
    _goFurryGamesLogger.info(
      'GoFurryGames leg outcome=empty-parse games=0 nsfw=0',
    );
    return;
  }
  final Task6Repository repo = Task6Repository(database: database);
  final List<StudioResource> existing = await repo.allResources();
  final Set<String> urls = {
    for (final StudioResource r in existing) usefulSeed1187NormalizeUrl(r.url),
  };
  int added = 0;
  for (final StudioResource game in games) {
    if (!urls.add(usefulSeed1187NormalizeUrl(game.url))) continue;
    await repo.saveResource(game, notify: false);
    added++;
  }
  // The list replaces the §1187 directory card only while
  // it is still the untouched seed; an edited card stays.
  for (final StudioResource r in existing) {
    if (usefulSeed1187NormalizeUrl(r.url) ==
            usefulSeed1187NormalizeUrl(goFurryGames1264PageUrl) &&
        r.title.startsWith('GoFurry Games') &&
        r.tags.contains('directorio') &&
        r.id != null) {
      await repo.deleteResource(r.id!, notify: false);
    }
  }
  await database.customStatement(
    'INSERT OR IGNORE INTO useful_seed_state (seed_key, applied_at) '
    'VALUES (?, ?)',
    [goFurryGames1264Version, DateTime.now().toIso8601String()],
  );
  Task6Repository.version.value++;
  _goFurryGamesLogger.info(
    'GoFurryGames leg outcome=ok games=${games.length} '
    'added=$added nsfw=${games.where((g) => g.nsfw).length}',
  );
}

/// §1264/§1265 amendment (Okami 2026-12-30 19:57 CST: «Con
/// furry guides hiciste lo mismo, no obtuviste los enlaces
/// que guardan los directorios, pusiste directamente los
/// directorios»). Same wrong variant as GoFurry games: the
/// links the directories store land as their own Useful
/// entries in Okami's sections, read once from the public
/// category pages (guest, bounded) — GoFurry's eight site
/// categories (`/site/<id>` profile cards) and FurryGuides'
/// makers/stores/artists/creators/apps (heading anchors to
/// the official link where the page serves it, profile
/// anchors otherwise). Descriptions are never copied: own
/// Spanish draft, seed tags, Okami's curation final.
/// Adult-marked entries keep their NSFW mark for the app
/// switch; hard minor block intact. Insert-only by
/// normalized URL per source version key: edits/deletions
/// stick, a failed/empty leg marks nothing and retries on
/// reopen. The untouched §1187 directory cards (FurryGuides
/// creators, GoFurry) are removed once their links land; an
/// edited card is Okami's and stays. FurryGuides
/// conventions index and the Mexican conventions stay as
/// seeded (dates confirmed on the official site).
const String goFurrySites1264Version = 'gofurry-sites-1264-2026-12-30';
const String furryGuidesLinks1264Version = 'furryguides-links-1264-2026-12-30';

final Logger _directoryLinksLogger = Logger('DirectoryLinks');

/// §1264 amendment (Okami 2026-12-30 19:58 CST: «No solo en
/// resources games, recuerda que tiene muchas categorias»):
/// all eight GoFurry site categories, each landing in its
/// Useful section — Communities, Art Sites, Writing /
/// Reading, Tools, Markets / Shops, News, Games (the
/// gaming sites, distinct from the games list itself in
/// Resources/Games) and Conventions. Seeded on opening
/// Useful Pages or Resources, once per version key.
const Map<String, String> goFurrySiteCategories1264 = {
  'community': 'Communities',
  'gallery': 'Art Sites',
  'literature': 'Writing / Reading',
  'resources': 'Tools',
  'marketplace': 'Markets / Shops',
  'knowledge': 'News',
  'gaming': 'Games',
  'events': 'Conventions',
};

const Map<String, String> furryGuidesCategories1264 = {
  'makers': 'Makers',
  'stores': 'Markets / Shops',
  'artists': 'Artists',
  'creators': 'Artists',
  'apps': 'Tools',
};

bool _adultSignal1264(String text) => RegExp(
  r'\b(?:nsfw|18\+|adult(?:s)?(?:[- ]only| content| toys?)?|'
  r'r-?18|erotic|porn\w*|yiff)\b',
  caseSensitive: false,
).hasMatch(text);

/// §1274: the card's own icon image, absolutized against
/// the directory host. Without it the card favicon falls
/// back to the directory origin (GoFurry's icon on a
/// WildDream card, Okami 2026-12-31 09:14 CST).
String? _directoryIcon1274(String inner, String host) {
  final RegExpMatch? img = RegExp(
    r'''<img\b[^>]*?src\s*=\s*["']([^"']+)["']''',
    caseSensitive: false,
  ).firstMatch(inner);
  if (img == null) return null;
  String src = _decodeHtml1264(img.group(1)!).trim();
  if (src.isEmpty || src.startsWith('data:')) return null;
  if (src.startsWith('//')) src = 'https:$src';
  if (src.startsWith('/')) src = 'https://$host$src';
  return src.startsWith('http') ? src : null;
}

UsefulPage? _directoryPage1264({
  required String title,
  required String url,
  required String section,
  required String source,
  required bool nsfw,
  String? iconUrl,
}) {
  final String signals = '$title $url';
  if (hasMinorSignal(signals) && (nsfw || hasSexualSignal(signals))) {
    return null;
  }
  return UsefulPage(
    title: title,
    url: url,
    category: UsefulPageCategory.furry,
    sectionKind: UsefulSectionKind.sites,
    sectionName: section,
    audience: UsefulAudience.furry,
    nsfw: nsfw,
    description:
        'Enlace guardado en el directorio de $source, en la '
        'sección $section. Descripción y curaduría finales '
        'tuyas; verifica el destino oficial antes de usarlo.',
    tags: [source.toLowerCase(), 'semilla'],
    icon: iconUrl == null ? null : NoteImage.url(iconUrl),
  );
}

/// Parses GoFurry site cards (`/site/<id>`, strong title).
List<UsefulPage> parseGoFurrySites1264(String html, String section) {
  final RegExp anchor = RegExp(
    r'''<a\b([^>]*?)href\s*=\s*["']([^"']*?/site/(\d+)[^"']*?)["']([^>]*?)>(.*?)</a>''',
    dotAll: true,
    caseSensitive: false,
  );
  final Map<String, UsefulPage> byUrl = {};
  for (final RegExpMatch m in anchor.allMatches(html)) {
    final String url = 'https://go-furry.com/site/${m.group(3)}';
    if (byUrl.containsKey(url)) continue;
    final String inner = m.group(5)!;
    final RegExpMatch? strong = RegExp(
      r'<(?:strong|h[1-6])\b[^>]*>(.*?)</(?:strong|h[1-6])>',
      dotAll: true,
      caseSensitive: false,
    ).firstMatch(inner);
    final String title = strong == null
        ? ''
        : _textChunks1264(strong.group(1)!).join(' ');
    if (title.isEmpty) continue;
    final UsefulPage? page = _directoryPage1264(
      title: title,
      url: url,
      section: section,
      source: 'GoFurry',
      nsfw: _adultSignal1264('${m.group(1)} ${m.group(4)} $inner'),
      iconUrl: _directoryIcon1274(inner, 'go-furry.com'),
    );
    if (page != null) byUrl[url] = page;
  }
  return byUrl.values.toList();
}

/// Parses FurryGuides directory entries: heading anchors to
/// the official link, or card anchors to a profile under
/// `/directory/<kind>/<slug>`. Nav, featured spots and
/// submit links never land.
List<UsefulPage> parseFurryGuidesLinks1264(String html, String section) {
  final RegExp anchor = RegExp(
    r'''<a\b([^>]*?)href\s*=\s*["']([^"']+)["']([^>]*?)>(.*?)</a>''',
    dotAll: true,
    caseSensitive: false,
  );
  final Map<String, UsefulPage> byUrl = {};
  for (final RegExpMatch m in anchor.allMatches(html)) {
    String href = _decodeHtml1264(m.group(2)!);
    final String inner = m.group(4)!;
    final RegExpMatch? heading = RegExp(
      r'<(?:h[1-6]|strong)\b[^>]*>(.*?)</(?:h[1-6]|strong)>',
      dotAll: true,
      caseSensitive: false,
    ).firstMatch(inner);
    String title = heading == null
        ? ''
        : _textChunks1264(heading.group(1)!).join(' ');
    if (title.isEmpty) {
      final RegExpMatch? alt = RegExp(
        r'''<img\b[^>]*?alt\s*=\s*["']([^"']+)["']''',
        caseSensitive: false,
      ).firstMatch(inner);
      if (alt != null) {
        title = _decodeHtml1264(alt.group(1)!)
            .replaceAll(
              RegExp(
                r'\s+(?:logo|official.*|profile.*|wordmark.*)$',
                caseSensitive: false,
              ),
              '',
            )
            .trim();
      }
    }
    if (title.isEmpty ||
        RegExp(
          r'^(?:featured|your .+ here|get a spot|submit.*|add .*|'
          r'ask about.*|logo)$',
          caseSensitive: false,
        ).hasMatch(title)) {
      continue;
    }
    final bool profile = RegExp(
      r'^(?:https://furryguides\.com)?/directory/'
      r'(?:makers|stores|artists|creators|apps)/[^/?#]+/?$',
    ).hasMatch(href);
    final bool external =
        href.startsWith('http') &&
        !href.contains('furryguides.com') &&
        heading != null;
    if (!profile && !external) continue;
    if (href.startsWith('/')) href = 'https://furryguides.com$href';
    if (byUrl.containsKey(href)) continue;
    final int after = m.end;
    final String tail = html.substring(
      after,
      after + 400 > html.length ? html.length : after + 400,
    );
    final UsefulPage? page = _directoryPage1264(
      title: title,
      url: href,
      section: section,
      source: 'FurryGuides',
      nsfw: _adultSignal1264('$inner ${_textChunks1264(tail).join(' ')}'),
      iconUrl: _directoryIcon1274(inner, 'furryguides.com'),
    );
    if (page != null) byUrl[href] = page;
  }
  return byUrl.values.toList();
}

Future<String> _fetchDirectoryPage1264(String url) async {
  final Response<String> response = await Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 25),
      responseType: ResponseType.plain,
    ),
  ).get<String>(url);
  return response.data ?? '';
}

Future<void> _ensureDirectoryLeg1264(
  AppDatabase database, {
  required String version,
  required String source,
  required Map<String, String> categories,
  required String Function(String slug) pageUrl,
  required List<UsefulPage> Function(String html, String section) parse,
  required String directoryCardUrl,
  required Future<String> Function(String url)? fetchPage,
}) async {
  await database.customStatement(
    'CREATE TABLE IF NOT EXISTS useful_seed_state '
    '(seed_key TEXT PRIMARY KEY, applied_at TEXT NOT NULL)',
  );
  final rows = await database
      .customSelect(
        'SELECT seed_key FROM useful_seed_state WHERE seed_key = ?',
        variables: [Variable.withString(version)],
      )
      .get();
  if (rows.isNotEmpty) return;
  final List<UsefulPage> entries = [];
  for (final MapEntry<String, String> category in categories.entries) {
    try {
      final String html = await (fetchPage ?? _fetchDirectoryPage1264)(
        pageUrl(category.key),
      );
      final List<UsefulPage> parsed = parse(html, category.value);
      if (parsed.isEmpty) {
        _directoryLinksLogger.info(
          'DirectoryLinks leg source=$source outcome=empty-parse '
          'category=${category.key} entries=0',
        );
        return;
      }
      entries.addAll(parsed);
    } on Object catch (_) {
      _directoryLinksLogger.info(
        'DirectoryLinks leg source=$source outcome=fetch-error '
        'category=${category.key} entries=0',
      );
      return;
    }
  }
  final Set<String> urls = {
    for (final row
        in await database.customSelect('SELECT url FROM useful_pages').get())
      usefulSeed1187NormalizeUrl(row.read<String>('url')),
  };
  int added = 0;
  for (final UsefulPage page in entries) {
    if (!urls.add(usefulSeed1187NormalizeUrl(page.url))) continue;
    await database.customStatement(
      'INSERT INTO useful_pages (title, url, category, '
      'description, tags, custom_category, section_kind, '
      'section_name, audience, nsfw, icon, created_at) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        page.title,
        page.url,
        page.category.name,
        page.description,
        encodeTagList(page.tags),
        page.customCategory,
        page.sectionKind.name,
        page.sectionName,
        page.audience.name,
        if (page.nsfw) 1 else 0,
        encodeNoteImageField(page.icon),
        DateTime.now().toIso8601String(),
      ],
    );
    added++;
  }
  // The stored links replace the untouched §1187 directory
  // card; an edited card (no seed tags) is Okami's and stays.
  await database.customStatement(
    'DELETE FROM useful_pages WHERE url = ? AND tags LIKE ?',
    [directoryCardUrl, '%directorio%'],
  );
  await database.customStatement(
    'INSERT OR IGNORE INTO useful_seed_state (seed_key, applied_at) '
    'VALUES (?, ?)',
    [version, DateTime.now().toIso8601String()],
  );
  _directoryLinksLogger.info(
    'DirectoryLinks leg source=$source outcome=ok '
    'entries=${entries.length} added=$added '
    'nsfw=${entries.where((e) => e.nsfw).length}',
  );
}

/// §1274 (Okami 2026-12-31 09:14 CST: «En useful pages hay
/// enlaces que aparecen duplicados, y ademas en vez de
/// venir con el icono de wilddream y su enlace, viene con
/// el de go furry y el enlace de go furry»). The §1264
/// card stored the GoFurry profile URL with no icon, so
/// the card showed GoFurry's favicon and opened the
/// profile, not the site; and the pre-§1269 concurrent
/// seeding inserted untouched seed rows more than once
/// (`useful_pages.url` is not unique). The profile page
/// serves the official link («Visit website») and the
/// site's own icon; both land on the seed row.
({String? officialUrl, String? iconUrl}) parseGoFurryProfile1274(String html) {
  String? officialUrl;
  for (final RegExpMatch m in RegExp(
    r'''<a\b[^>]*?href\s*=\s*["']([^"']+)["'][^>]*>(.*?)</a>''',
    dotAll: true,
    caseSensitive: false,
  ).allMatches(html)) {
    final String text = _textChunks1264(m.group(2)!).join(' ');
    if (!RegExp(
      r'visit (?:the )?website|official site',
      caseSensitive: false,
    ).hasMatch(text)) {
      continue;
    }
    String href = _decodeHtml1264(m.group(1)!).trim();
    if (href.contains('go-furry.com')) continue;
    if (href.startsWith('//')) href = 'https:$href';
    if (!href.startsWith('http')) href = 'https://$href';
    officialUrl = href;
    break;
  }
  final RegExpMatch? icon = RegExp(
    r'''<img\b[^>]*?src\s*=\s*["']([^"']*?/media/site/[^"']+)["']''',
    caseSensitive: false,
  ).firstMatch(html);
  String? iconUrl;
  if (icon != null) {
    iconUrl = _decodeHtml1264(icon.group(1)!).trim();
    if (iconUrl.startsWith('/')) iconUrl = 'https://go-furry.com$iconUrl';
  }
  return (officialUrl: officialUrl, iconUrl: iconUrl);
}

const String directoryRepair1274Version = 'directory-repair-1274-2026-12-31';

bool _untouchedSeed1274(String tags, String description) =>
    tags.contains('semilla') &&
    (tags.contains('gofurry') || tags.contains('furryguides')) &&
    description.startsWith('Enlace guardado en el directorio de');

/// §1274 one-time repair, after the §1264 legs: untouched
/// seed duplicates collapse to the first row, a seed row
/// duplicating one of Okami's own entries goes, and each
/// GoFurry seed profile resolves to the site's official
/// link + own icon (batches of 4, background leg; a
/// collision with an existing entry deletes the seed row,
/// never Okami's). Edited rows are never touched. Any
/// profile fetch failure marks nothing and retries on
/// reopen.
Future<void> _ensureDirectoryRepair1274(
  AppDatabase database, {
  required Future<String> Function(String url)? fetchPage,
}) async {
  await database.customStatement(
    'CREATE TABLE IF NOT EXISTS useful_seed_state '
    '(seed_key TEXT PRIMARY KEY, applied_at TEXT NOT NULL)',
  );
  final applied = await database
      .customSelect(
        'SELECT seed_key FROM useful_seed_state WHERE seed_key = ?',
        variables: [Variable.withString(directoryRepair1274Version)],
      )
      .get();
  if (applied.isNotEmpty) return;
  final rows = await database
      .customSelect(
        'SELECT id, url, tags, description, icon FROM useful_pages '
        'ORDER BY id',
      )
      .get();
  final Set<String> ownUrls = {
    for (final row in rows)
      if (!_untouchedSeed1274(
        row.readNullable<String>('tags') ?? '',
        row.readNullable<String>('description') ?? '',
      ))
        usefulSeed1187NormalizeUrl(row.read<String>('url')),
  };
  final Map<String, int> seedKept = {};
  final List<({int id, String url})> profiles = [];
  int deduped = 0;
  for (final row in rows) {
    final int id = row.read<int>('id');
    final String url = row.read<String>('url');
    final String normalized = usefulSeed1187NormalizeUrl(url);
    final bool seed = _untouchedSeed1274(
      row.readNullable<String>('tags') ?? '',
      row.readNullable<String>('description') ?? '',
    );
    if (!seed) continue;
    if (ownUrls.contains(normalized) || seedKept.containsKey(normalized)) {
      await database.customStatement('DELETE FROM useful_pages WHERE id = ?', [
        id,
      ]);
      deduped++;
      continue;
    }
    seedKept[normalized] = id;
    if (RegExp(r'^https://go-furry\.com/site/\d+$').hasMatch(url)) {
      profiles.add((id: id, url: url));
    }
  }
  int rewritten = 0;
  int icons = 0;
  bool failed = false;
  for (int i = 0; i < profiles.length; i += 4) {
    final chunk = profiles.skip(i).take(4).toList();
    final results = await Future.wait([
      for (final profile in chunk)
        () async {
          try {
            final String html = await (fetchPage ?? _fetchDirectoryPage1264)(
              profile.url,
            );
            return parseGoFurryProfile1274(html);
          } on Object catch (_) {
            return null;
          }
        }(),
    ]);
    for (int j = 0; j < chunk.length; j++) {
      final parsed = results[j];
      if (parsed == null) {
        failed = true;
        continue;
      }
      final profile = chunk[j];
      final String? official = parsed.officialUrl;
      if (official != null) {
        final String normalized = usefulSeed1187NormalizeUrl(official);
        final int? keptId = seedKept[normalized];
        if (ownUrls.contains(normalized) ||
            (keptId != null && keptId != profile.id)) {
          await database.customStatement(
            'DELETE FROM useful_pages WHERE id = ?',
            [profile.id],
          );
          deduped++;
          continue;
        }
        seedKept.remove(usefulSeed1187NormalizeUrl(profile.url));
        seedKept[normalized] = profile.id;
        await database.customStatement(
          'UPDATE useful_pages SET url = ? WHERE id = ?',
          [official, profile.id],
        );
        rewritten++;
      }
      if (parsed.iconUrl != null) {
        await database.customStatement(
          'UPDATE useful_pages SET icon = ? WHERE id = ?',
          [encodeNoteImageField(NoteImage.url(parsed.iconUrl!)), profile.id],
        );
        icons++;
      }
    }
  }
  if (failed) {
    _directoryLinksLogger.info(
      'DirectoryLinks leg source=repair1274 outcome=fetch-error '
      'deduped=$deduped rewritten=$rewritten icons=$icons',
    );
    return;
  }
  await database.customStatement(
    'INSERT OR IGNORE INTO useful_seed_state (seed_key, applied_at) '
    'VALUES (?, ?)',
    [directoryRepair1274Version, DateTime.now().toIso8601String()],
  );
  _directoryLinksLogger.info(
    'DirectoryLinks leg source=repair1274 outcome=ok '
    'deduped=$deduped rewritten=$rewritten icons=$icons',
  );
}

/// Applies both directory-link legs once each. [fetchPage]
/// is injectable for tests; real legs are bounded guest
/// GETs of the public category pages, no cookies/account.
Future<void> ensureDirectoryLinks1264(
  AppDatabase database, {
  Future<String> Function(String url)? fetchPage,
}) => _singleFlight1269(
  database,
  'directory-links-1264',
  () => _ensureDirectoryLinks1264(database, fetchPage: fetchPage),
);

Future<void> _ensureDirectoryLinks1264(
  AppDatabase database, {
  Future<String> Function(String url)? fetchPage,
}) async {
  await _ensureDirectoryLeg1264(
    database,
    version: goFurrySites1264Version,
    source: 'gofurry',
    categories: goFurrySiteCategories1264,
    pageUrl: (slug) => 'https://go-furry.com/categories/$slug',
    parse: parseGoFurrySites1264,
    directoryCardUrl: 'https://go-furry.com/',
    fetchPage: fetchPage,
  );
  await _ensureDirectoryLeg1264(
    database,
    version: furryGuidesLinks1264Version,
    source: 'furryguides',
    categories: furryGuidesCategories1264,
    pageUrl: (slug) => 'https://furryguides.com/directory/$slug',
    parse: parseFurryGuidesLinks1264,
    directoryCardUrl: 'https://furryguides.com/directory',
    fetchPage: fetchPage,
  );
  await _ensureDirectoryRepair1274(database, fetchPage: fetchPage);
}
