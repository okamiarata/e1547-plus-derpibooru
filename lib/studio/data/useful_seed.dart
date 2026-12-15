import 'package:drift/drift.dart' show Variable;
import 'package:e1547/app/data/storage.dart';
import 'package:e1547/studio/data/task6.dart';
import 'package:e1547/studio/data/useful_page.dart';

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
  ('Makers', UsefulAudience.furry, 'Furtrack', 'https://www.furtrack.com/'),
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
