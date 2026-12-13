// Guide bullets are long prose split across lines.
// ignore_for_file: no_adjacent_strings_in_list

import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// §180: Dev Tools explains how a Custom Host is adapted to
/// the app and what it requires, per mode. It is a guide plus
/// two real tools, not just shortcuts:
///
/// - a host/link checker that reports, from the same registry
///   the app reads with, whether a host already has an
///   adapter, its sign-in method, category and whether a
///   pasted link parses as post/user/search — or honestly
///   says no adapter exists yet and adding the host alone
///   will not read the site;
/// - a copyable adapter spec template with every field an
///   implementation needs to gather first;
/// - the requirements per mode (Gallery/Feeds/Fiction/
///   Creator) and the shared rules every Custom Host obeys.
///
/// The existing import shortcuts stay below the guide. The
/// "Enable custom hosts" switch stays in Sources; it is not
/// repeated here. Strings follow
/// [Settings.interfaceLanguage] (en/es); the rest of the app
/// is not translated yet and this section does not claim
/// otherwise.

/// What the checker found for [input] (a host or a pasted
/// link), one line per fact, in the chosen language. Pure so
/// it can be tested without pumping the page.
List<String> devToolsHostReport(String input, {required bool es}) {
  String t(String en, String esText) => es ? esText : en;
  final String text = input.trim();
  if (text.isEmpty) {
    return [
      t(
        'Type a host (example.com) or paste a link from the site.',
        'Escribe un host (ejemplo.com) o pega un link del sitio.',
      ),
    ];
  }
  final Uri? uri = Uri.tryParse(text);
  final String host = bareCustomHostName(text);
  final List<String> lines = [
    t('Host: $host', 'Host: $host'),
    t(
      'Category in source lists: ${sourceCategoryForHost(host).label}',
      'Categoría en las listas de fuentes: '
          '${sourceCategoryForHost(host).label}',
    ),
  ];
  if (uri != null && uri.scheme == 'http') {
    lines.add(
      t(
        'This link is http. Custom Hosts require https: sessions '
            'are never captured or sent over cleartext.',
        'Este link es http. Los Custom Hosts requieren https: '
            'las sesiones nunca se capturan ni se envían en claro.',
      ),
    );
  }
  final CustomHostSource? source = customHostGallerySourceForHost(host);
  final String? signIn = customHostSignInMethod(host);
  if (source != null) {
    lines.addAll([
      t(
        'Adapter: ${source.name} already has one. Enable custom '
            'hosts in Sources and add the exact host or a link '
            'on it; it is not a preset or a recommendation.',
        'Adaptador: ${source.name} ya tiene uno. Activa los '
            'custom hosts en Sources y añade el host exacto o un '
            'link suyo; no es un preset ni una recomendación.',
      ),
      t(
        'Sign-in: ${source.signInMethod}. Default rating when a '
            'card shows none: rating:${source.defaultRating}.',
        'Inicio de sesión: ${source.signInMethod}. Rating por '
            'defecto si una tarjeta no muestra ninguno: '
            'rating:${source.defaultRating}.',
      ),
    ]);
  } else if (signIn != null) {
    lines.addAll([
      t(
        'Adapter: ${customHostDisplayName(host)} already has a '
            'dedicated one. Enable custom hosts in Sources and '
            'add the exact host or a link on it.',
        'Adaptador: ${customHostDisplayName(host)} ya tiene uno '
            'dedicado. Activa los custom hosts en Sources y añade '
            'el host exacto o un link suyo.',
      ),
      t('Sign-in: $signIn.', 'Inicio de sesión: $signIn.'),
    ]);
  } else {
    lines.add(
      t(
        'Adapter: none yet. Adding this host alone will not read '
            'the site: someone first has to implement an adapter '
            '(registry entry, URL patterns, listing/detail '
            'parsing, session detection) following the '
            'requirements below.',
        'Adaptador: todavía no hay. Añadir este host solo no '
            'leerá el sitio: primero alguien tiene que implementar '
            'un adaptador (registro, patrones de URL, parseo de '
            'listado/detalle, detección de sesión) siguiendo los '
            'requerimientos de abajo.',
      ),
    );
  }
  if (uri != null && uri.host.isNotEmpty && uri.pathSegments.isNotEmpty) {
    final CustomHostLink? link = parseCustomHostLink(text);
    lines.add(
      link == null
          ? t(
              'Link: not recognized as a post, profile or search '
                  'link. An adapter needs a URL pattern for each '
                  'kind it opens.',
              'Link: no se reconoce como link de post, perfil o '
                  'búsqueda. Un adaptador necesita un patrón de URL '
                  'para cada tipo que abre.',
            )
          : t(
              'Link: recognized as ${link.kind}'
                  '${link.username == null ? '' : ' (${link.username})'}'
                  ' on ${link.source.name}. Import by link can '
                  'offer: open the post, import to Stories, '
                  'Characters or Materials, or add to a feed, '
                  'depending on the kind.',
              'Link: reconocido como ${link.kind}'
                  '${link.username == null ? '' : ' (${link.username})'}'
                  ' en ${link.source.name}. Importar por link '
                  'puede ofrecer: abrir el post, importar a '
                  'Stories, Characters o Materials, o añadir a '
                  'una feed, según el tipo.',
            ),
    );
  }
  lines.add(
    t(
      'Custom feed: if the site publishes RSS/Atom/RDF/JSON '
          'Feed, paste that feed URL in the feed tester below '
          'and in Feeds > Add a feed > Add a custom feed. No '
          'adapter code is needed for a public feed.',
      'Feed propia: si el sitio publica RSS/Atom/RDF/JSON '
          'Feed, pega esa URL de feed en el probador de feeds '
          'de abajo y en Feeds > Add a feed > Add a custom '
          'feed. Una feed pública no necesita código de '
          'adaptador.',
    ),
  );
  return lines;
}

/// What the feed tester found in a fetched feed: title, item
/// count and the first items with the fields the app reads.
/// Pure so it can be tested without the network.
List<String> devToolsFeedReport(FeedParseResult result, {required bool es}) {
  String t(String en, String esText) => es ? esText : en;
  final List<String> lines = [
    t(
      'Feed title: ${result.title ?? '(none)'} — '
          '${result.items.length} items',
      'Título de la feed: ${result.title ?? '(sin título)'} — '
          '${result.items.length} items',
    ),
  ];
  for (final FeedItem item in result.items.take(5)) {
    lines.add(
      '${item.kind.label}: ${item.title}\n'
      '${item.link}'
      '${item.published == null ? '' : '\n${item.published!.toIso8601String()}'}'
      '${item.tags.isEmpty ? '' : '\nTags: ${item.tags.join(', ')}'}'
      '\n${t('Cover', 'Portada')}: '
      '${item.imageUrl ?? t('none', 'ninguna')}'
      '${item.mediaUrl == null ? '' : '\nMedia: ${item.mediaUrl}'}',
    );
  }
  if (result.items.isEmpty) {
    lines.add(
      t(
        'The feed parsed but carries no items. Check the item '
            'elements (RSS item, Atom entry, JSON items) and '
            'that each has a title and a link.',
        'La feed se leyó pero no trae items. Revisa los '
            'elementos de item (item RSS, entry Atom, items '
            'JSON) y que cada uno tenga título y link.',
      ),
    );
  }
  return lines;
}

/// What the HTML tester found by running the real Custom
/// Host parsers over pasted listing/detail HTML for [source].
/// Experimenting here never saves anything and never sends
/// the HTML anywhere.
List<String> devToolsHtmlReport(
  CustomHostSource source,
  String html, {
  required String pageUrl,
  required bool es,
}) {
  String t(String en, String esText) => es ? esText : en;
  if (html.trim().isEmpty) {
    return [
      t(
        'Paste the listing or detail HTML of a page first '
            '(cookies and tokens removed).',
        'Pega primero el HTML de listado o detalle de una '
            'página (sin cookies ni tokens).',
      ),
    ];
  }
  final List<Post> cards = customHostListPageFromHtml(
    source,
    html,
    pageUrl: pageUrl,
  );
  final Post? detail = customHostPostFromDetailHtml(source, html, url: pageUrl);
  final List<String> lines = [
    t(
      'Listing parser: ${cards.length} cards',
      'Parser de listado: ${cards.length} tarjetas',
    ),
    for (final Post card in cards.take(5))
      '${card.sources.firstOrNull ?? ''}\n'
          '${t('Artist', 'Artista')}: ${card.uploaderName ?? '(none)'} · '
          'rating:${card.rating.name} · '
          '${t('tags', 'tags')}: ${card.allTags.length} · '
          '${t('thumbnail', 'thumbnail')}: '
          '${card.preview ?? card.sample ?? t('none', 'ninguno')}',
    if (detail != null)
      t(
        'Detail parser: media ${detail.file ?? detail.sample ?? 'none'}, '
            'artist ${detail.uploaderName ?? '(none)'}, '
            'rating:${detail.rating.name}, '
            '${detail.allTags.length} tags, description '
            '${detail.description.length} chars',
        'Parser de detalle: media '
            '${detail.file ?? detail.sample ?? 'ninguna'}, '
            'artista ${detail.uploaderName ?? '(ninguno)'}, '
            'rating:${detail.rating.name}, '
            '${detail.allTags.length} tags, descripción de '
            '${detail.description.length} caracteres',
      ),
    if (cards.isEmpty && detail == null)
      t(
        'Nothing parsed. The page probably renders its cards '
            'with JavaScript, walls guests, or uses markup the '
            'adapter does not know yet: that is the work an '
            'adapter implementation has to do.',
        'No se leyó nada. La página probablemente renderiza '
            'sus tarjetas con JavaScript, bloquea guests, o usa '
            'markup que el adaptador aún no conoce: ese es el '
            'trabajo que una implementación debe hacer.',
      ),
  ];
  return lines;
}

/// The adapter spec template Dev Tools copies, so whoever
/// implements a Custom Host gathers the same fields first.
String devToolsAdapterTemplate({required bool es}) => es
    ? 'Custom Host — especificación del adaptador\n'
          'Nombre:\n'
          'Host exacto (sin www):\n'
          'URL base https:\n'
          'Modo(s): Gallery / Feeds / Fiction / Creator\n'
          'Categoría: Furry / Brony / Commissions-Shop / '
          'Characters / General\n'
          'Términos del sitio: ¿permite lectura automatizada, '
          'API oficial o scraping? ¿robots.txt?\n'
          'Inicio de sesión: guest / website session / API key / '
          'OAuth / app password\n'
          'Cómo se prueba la sesión (cookie o token + marcador de '
          'página firmada):\n'
          'URL de browse/home:\n'
          'URL de búsqueda (parámetros reales):\n'
          'URL de perfil/artista:\n'
          'URL de detalle de post:\n'
          'Paginación (page=N, cursor, next link, scroll):\n'
          'Tarjeta de listado: link, thumbnail, título, artista, '
          'tags, rating, fecha\n'
          'Detalle: media completa, descripción, tags, artista '
          'seleccionable, rating, fecha, pools/series\n'
          'Rating: cómo se mapea a s/q/e y qué pasa sin señal\n'
          'NSFW apagado: qué se oculta sin tocar la cuenta\n'
          'Escrituras (like/follow): solo formulario servido por '
          'el sitio, nunca endpoint adivinado\n'
          'Importar por link: patrones de URL de post, perfil, '
          'búsqueda, historia y feed; URL canónica estable; '
          'og:title/og:image/og:description en el detalle\n'
          'Feed propia: URL RSS/Atom/RDF/JSON Feed, '
          'autodescubrimiento link rel=alternate, campos por '
          'item (título, link, fecha, autor, tags, cuerpo, '
          'enclosure/media, portada)\n'
          'Fixtures de prueba: HTML/JSON de listado, detalle y '
          'perfil, sin cookies ni tokens\n'
    : 'Custom Host — adapter spec\n'
          'Name:\n'
          'Exact host (no www):\n'
          'Base https URL:\n'
          'Mode(s): Gallery / Feeds / Fiction / Creator\n'
          'Category: Furry / Brony / Commissions-Shop / '
          'Characters / General\n'
          'Site terms: does it allow automated reading, an '
          'official API or scraping? robots.txt?\n'
          'Sign-in: guest / website session / API key / OAuth / '
          'app password\n'
          'How the session is proven (cookie or token + signed-in '
          'page marker):\n'
          'Browse/home URL:\n'
          'Search URL (real parameters):\n'
          'Profile/artist URL:\n'
          'Post detail URL:\n'
          'Pagination (page=N, cursor, next link, scroll):\n'
          'Listing card: link, thumbnail, title, artist, tags, '
          'rating, date\n'
          'Detail: full media, description, tags, selectable '
          'artist, rating, date, pools/series\n'
          'Rating: how it maps to s/q/e and what happens with no '
          'signal\n'
          'NSFW off: what hides without touching the account\n'
          'Writes (like/follow): only a form the site itself '
          'serves, never a guessed endpoint\n'
          'Import by link: post, profile, search, story and '
          'feed URL patterns; stable canonical URL; '
          'og:title/og:image/og:description on the detail\n'
          'Custom feed: RSS/Atom/RDF/JSON Feed URL, '
          'link rel=alternate autodiscovery, per-item fields '
          '(title, link, date, author, tags, body, '
          'enclosure/media, cover)\n'
          'Test fixtures: listing, detail and profile HTML/JSON, '
          'with no cookies or tokens\n';

/// §261: what a listing page needs to become a JSON gallery
/// Custom Host, from its own HTML. Pure for tests.
List<String> devToolsPageReport(
  JsonGalleryPageReport report,
  String pageUrl, {
  required bool es,
}) {
  String t(String en, String esText) => es ? esText : en;
  final List<String> lines = [
    t('Page: $pageUrl', 'Página: $pageUrl'),
    if (report.jsonUrls.isNotEmpty)
      t(
        'JSON the page itself loads: ${report.jsonUrls.join(', ')}. '
            'That file is the gallery: declare it in the JSON '
            'gallery builder below, no adapter code needed.',
        'JSON que la propia página carga: '
            '${report.jsonUrls.join(', ')}. Ese archivo es la '
            'galería: decláralo en el constructor JSON de '
            'abajo, sin código de adaptador.',
      )
    else
      t(
        'No same-host .json found in the page. If cards only '
            'appear after JavaScript with no public JSON, the '
            'site must publish one (or server-render cards) '
            'before it can be added.',
        'No se encontró .json del mismo host en la página. Si '
            'las tarjetas solo aparecen tras JavaScript sin '
            'JSON público, el sitio debe publicar uno (o '
            'renderizar tarjetas en servidor) antes de poder '
            'añadirse.',
      ),
    t(
      'Detail links with ?id=: ${report.detailIdLinks} in the '
          'HTML/scripts. The builder detail template is that '
          'link with {id} where the item id goes.',
      'Links de detalle con ?id=: ${report.detailIdLinks} en '
          'el HTML/scripts. La plantilla de detalle del '
          'constructor es ese link con {id} donde va el id.',
    ),
    t(
      report.hasOgImage
          ? 'og:image present: shared detail links carry a cover.'
          : 'No og:image: shared links import without a cover '
                'until detail pages serve og:title/og:image/'
                'og:description.',
      report.hasOgImage
          ? 'og:image presente: los links de detalle llevan portada.'
          : 'Sin og:image: los links compartidos importan sin '
                'portada hasta que el detalle sirva og:title/'
                'og:image/og:description.',
    ),
    t(
      report.hasCanonical
          ? 'Canonical link present.'
          : 'No canonical link: one stable https URL per post '
                'is still required for import by link.',
      report.hasCanonical
          ? 'Link canonical presente.'
          : 'Sin link canonical: igual se requiere una URL '
                'https estable por post para importar por link.',
    ),
    t(
      report.feedUrls.isEmpty
          ? report.journalFeedUrl != null
                ? 'No RSS/Atom advertised, but the journal '
                      'JSON below is the feed.'
                : 'No feed advertised (link rel=alternate): '
                      'publish RSS/Atom/JSON Feed to also '
                      'enter Feeds.'
          : 'Feed advertised: ${report.feedUrls.join(', ')}',
      report.feedUrls.isEmpty
          ? report.journalFeedUrl != null
                ? 'Sin RSS/Atom anunciado, pero el JSON del '
                      'journal de abajo es la feed.'
                : 'Sin feed anunciada (link rel=alternate): '
                      'publica RSS/Atom/JSON Feed para entrar '
                      'también a Feeds.'
          : 'Feed anunciada: ${report.feedUrls.join(', ')}',
    ),
    if (report.searchParam != null || report.filterParam != null)
      t(
        'Listing links resolve in Gallery: '
            '${report.searchParam != null ? '?${report.searchParam}= search' : ''}'
            '${report.searchParam != null && report.filterParam != null ? ' and ' : ''}'
            '${report.filterParam != null ? '?${report.filterParam}= category' : ''} '
            'open Gallery search (same rule in every section).',
        'Los links de listado resuelven en Gallery: '
            '${report.searchParam != null ? 'búsqueda ?${report.searchParam}=' : ''}'
            '${report.searchParam != null && report.filterParam != null ? ' y ' : ''}'
            '${report.filterParam != null ? 'categoría ?${report.filterParam}=' : ''} '
            'abren la búsqueda de Gallery (misma regla en '
            'todas las secciones).',
      ),
    if (report.journalFeedUrl != null)
      t(
        'Journal found: ${report.journalFeedUrl} is the '
            'site own feed. Paste the journal page or its '
            'JSON in Feeds > Add a feed > Add a custom feed; '
            'entries link as ${report.journalEntryTemplate}; '
            'journal ?q= search and ?tag= filter links '
            'filter that feed.',
        'Journal encontrado: ${report.journalFeedUrl} es la '
            'feed propia del sitio. Pega la página del '
            'journal o su JSON en Feeds > Add a feed > Add '
            'a custom feed; las entradas enlazan como '
            '${report.journalEntryTemplate} y los links '
            '?q=/?tag= del journal filtran esa feed.',
      ),
    if (report.searchParam != null || report.filterParam != null)
      t(
        'Listing links resolve in Gallery: '
            '${report.searchParam != null ? '?${report.searchParam}= search' : ''}'
            '${report.searchParam != null && report.filterParam != null ? ' and ' : ''}'
            '${report.filterParam != null ? '?${report.filterParam}= category' : ''} '
            'open Gallery search (same rule in every section).',
        'Los links de listado resuelven en Gallery: '
            '${report.searchParam != null ? 'búsqueda ?${report.searchParam}=' : ''}'
            '${report.searchParam != null && report.filterParam != null ? ' y ' : ''}'
            '${report.filterParam != null ? 'categoría ?${report.filterParam}=' : ''} '
            'abren la búsqueda de Gallery (misma regla en '
            'todas las secciones).',
      ),
    if (report.journalFeedUrl != null)
      t(
        'Journal found: ${report.journalFeedUrl} is the '
            'site own feed. Paste the journal page or its '
            'JSON in Feeds > Add a feed > Add a custom feed; '
            'entries link as ${report.journalEntryTemplate}; '
            'journal ?q= search and ?tag= filter links '
            'filter that feed.',
        'Journal encontrado: ${report.journalFeedUrl} es la '
            'feed propia del sitio. Pega la página del '
            'journal o su JSON en Feeds > Add a feed > Add '
            'a custom feed; las entradas enlazan como '
            '${report.journalEntryTemplate} y los links '
            '?q=/?tag= del journal filtran esa feed.',
      ),
    if (report.nsfwSwitch)
      t(
        'SFW/NSFW switch found on the page: that is the '
            'site rating mechanism, nothing is missing. The '
            'builder maps the JSON NSFW tag/field to explicit '
            'and untagged items to safe, exactly like the '
            'switch filters them.',
        'Switch SFW/NSFW encontrado en la página: ese es el '
            'mecanismo de rating del sitio, no falta nada. El '
            'constructor mapea el tag/campo NSFW del JSON a '
            'explicit y los items sin tag a safe, igual que '
            'el switch los filtra.',
      )
    else if (report.nsfwGate)
      t(
        'NSFW gate text found: declare the rating in the JSON '
            '(an nsfw tag per item, or an SFW/NSFW switch '
            'filtering by it) so NSFW-off hiding is exact '
            'instead of guessed.',
        'Texto de puerta NSFW encontrado: declara el rating '
            'en el JSON (tag nsfw por item, o un switch '
            'SFW/NSFW que filtre por él) para que ocultar '
            'con NSFW apagado sea exacto y no adivinado.',
      ),
  ];
  return lines;
}

/// §261: what a gallery JSON carries, with detected fields.
List<String> devToolsJsonReport(String body, {required bool es}) {
  String t(String en, String esText) => es ? esText : en;
  final Object? decoded;
  try {
    decoded = jsonDecode(body);
  } on Object {
    return [t('That is not valid JSON.', 'Eso no es JSON válido.')];
  }
  final List<Map<String, Object?>> items = jsonGalleryItemsOf(decoded);
  if (items.isEmpty) {
    return [
      t(
        'No list of items found. Expected a JSON array of '
            'objects (or an object holding one).',
        'No se encontró lista de items. Se espera un array '
            'JSON de objetos (o un objeto que lo contenga).',
      ),
    ];
  }
  final JsonGalleryFields f = detectJsonGalleryFields(items.first);
  int missing(String key) =>
      items.where((item) => '${item[key] ?? ''}'.trim().isEmpty).length;
  const List<String> nsfwTags = ['nsfw', 'adult', 'explicit', 'r18', '18+'];
  final int nsfw = items
      .where((item) => jsonGalleryItemRating(item, f, nsfwTags) == 'e')
      .length;
  final bool ratingField = items.any(
    (item) => const [
      'rating',
      'nsfw',
      'is_nsfw',
      'isNsfw',
      'adult',
      'mature',
      'sfw',
    ].any(item.containsKey),
  );
  return [
    t(
      '${items.length} items. Detected fields — id: ${f.id}, '
          'title: ${f.title}, thumbnail: ${f.thumbnail}, '
          'image: ${f.image}, description: ${f.description}, '
          'tags: ${f.tags}, category: ${f.category}, '
          'year: ${f.year}, images: ${f.images}.',
      '${items.length} items. Campos detectados — id: ${f.id}, '
          'title: ${f.title}, thumbnail: ${f.thumbnail}, '
          'image: ${f.image}, description: ${f.description}, '
          'tags: ${f.tags}, category: ${f.category}, '
          'year: ${f.year}, images: ${f.images}.',
    ),
    t(
      'Missing — id: ${missing(f.id)}, title: ${missing(f.title)}, '
          'thumbnail: ${missing(f.thumbnail)}, '
          'image: ${missing(f.image)}, tags: ${missing(f.tags)}.',
      'Faltan — id: ${missing(f.id)}, title: ${missing(f.title)}, '
          'thumbnail: ${missing(f.thumbnail)}, '
          'image: ${missing(f.image)}, tags: ${missing(f.tags)}.',
    ),
    if (nsfw > 0)
      t(
        'Rating signal present: $nsfw items marked NSFW'
            '${ratingField ? ' by rating field' : ' by tag'}. '
            'That is the SFW/NSFW switch mechanism: marked '
            'items are explicit, unmarked items are safe. '
            'Nothing is missing.',
        'Señal de rating presente: $nsfw items marcados '
            'NSFW${ratingField ? ' por campo de rating' : ' por tag'}. '
            'Ese es el mecanismo del switch SFW/NSFW: los '
            'marcados son explicit y los sin marca son safe. '
            'No falta nada.',
      )
    else
      t(
        'No NSFW tag or rating field in any item: untagged '
            'items take the spec default rating. Add an nsfw '
            'tag/field (or an SFW/NSFW switch filtering by '
            'it) so NSFW-off hiding is exact.',
        'Sin tag NSFW ni campo de rating en ningún item: '
            'los sin marca toman el rating por defecto. '
            'Añade tag/campo nsfw (o un switch SFW/NSFW que '
            'filtre por él) para ocultar exacto con NSFW '
            'apagado.',
      ),
    for (final Map<String, Object?> item in items.take(3))
      '${item[f.id]} — ${item[f.title]}',
  ];
}

class _GuideSection {
  const _GuideSection({
    required this.icon,
    required this.titleEn,
    required this.titleEs,
    required this.bulletsEn,
    required this.bulletsEs,
  });

  final IconData icon;
  final String titleEn;
  final String titleEs;
  final List<String> bulletsEn;
  final List<String> bulletsEs;
}

const List<_GuideSection> _guideSections = [
  _GuideSection(
    icon: Icons.rule_outlined,
    titleEn: 'Requirements every Custom Host obeys',
    titleEs: 'Requerimientos de todo Custom Host',
    bulletsEn: [
      'A Custom Host is never a preset or a recommendation: '
          'the adapter only activates after the user enables '
          'custom hosts in Sources and types or pastes the '
          'exact host or a link on it.',
      'Check the site terms first. If automated reading is '
          'forbidden or needs approval/an official API, the '
          'source stays out or read-only guest until that '
          'exists; compatibility is the user decision and '
          'responsibility.',
      'https only. The app never asks for or stores the '
          'password: a website session is captured in the '
          'browser view and saved only when the user taps the '
          'lit check/Confirm, never automatically.',
      'Cookies and tokens only ever go to that host (and its '
          'www variant), never to another site or a third '
          'party, and never appear in errors or logs.',
      'Reads are user-initiated, sequential and paced. '
          'Purchases, bids, messages, orders and payments are '
          'never automated.',
      'No invented endpoints: browse, search, pagination and '
          'writes use routes the site itself serves. The /api/ '
          'routes of a site are not used for compatibility '
          '(Tailspace is the one exception its owner approved).',
      'Filtering is local: NSFW/AI hiding and blacklists live '
          'in the app and never change the account or its '
          'settings on the site.',
      'Every adapter ships with tests over saved listing, '
          'detail and profile fixtures with cookies and tokens '
          'removed, so a site redesign fails a test instead of '
          'failing silently.',
    ],
    bulletsEs: [
      'Un Custom Host nunca es un preset ni una recomendación: '
          'el adaptador solo se activa cuando el usuario activa '
          'los custom hosts en Sources y escribe o pega el host '
          'exacto o un link suyo.',
      'Revisa primero los términos del sitio. Si la lectura '
          'automatizada está prohibida o necesita aprobación/API '
          'oficial, la fuente queda fuera o guest de solo '
          'lectura hasta que eso exista; la compatibilidad es '
          'decisión y responsabilidad del usuario.',
      'Solo https. La app nunca pide ni guarda la contraseña: '
          'una website session se captura en la vista del '
          'navegador y se guarda solo cuando el usuario toca la '
          'palomita/Confirm encendida, nunca sola.',
      'Cookies y tokens solo van a ese host (y su variante '
          'www), nunca a otro sitio ni a un tercero, y nunca '
          'aparecen en errores ni logs.',
      'Las lecturas son iniciadas por el usuario, secuenciales '
          'y con pausa. Compras, pujas, mensajes, órdenes y '
          'pagos nunca se automatizan.',
      'Sin endpoints inventados: browse, búsqueda, paginación '
          'y escrituras usan rutas que el propio sitio sirve. '
          'Las rutas /api/ de un sitio no se usan por '
          'compatibilidad (Tailspace es la única excepción '
          'aprobada por su dueño).',
      'El filtrado es local: ocultar NSFW/IA y las blacklists '
          'viven en la app y nunca cambian la cuenta ni sus '
          'ajustes en el sitio.',
      'Cada adaptador lleva tests sobre fixtures guardados de '
          'listado, detalle y perfil sin cookies ni tokens, para '
          'que un rediseño del sitio falle un test y no en '
          'silencio.',
    ],
  ),
  _GuideSection(
    icon: Icons.photo_library_outlined,
    titleEn: 'Gallery adapter',
    titleEs: 'Adaptador Gallery',
    bulletsEn: [
      'Registry entry: id, name, exact host, base https URL, '
          'sign-in method, whether a website session unlocks '
          'real content, and the default rating when a card '
          'shows none (s only where the site forbids adult '
          'content, otherwise q).',
      'URL patterns for browse/home, search, artist profile '
          'and post detail, plus a link parser so a shared '
          'post/profile/search link opens in the app instead '
          'of the browser.',
      'Listing cards must yield link, real thumbnail, title, '
          'artist, tags, rating and date where the site shows '
          'them; chrome (logos, badges, buttons) is never '
          'media.',
      'Detail must yield the full media, description, tags, '
          'rating and a selectable artist that shows their '
          'uploads; pools/series map to pools where the site '
          'has them.',
      'Search translates the tag box honestly: user:/artist: '
          'for uploads, rating:s|q|e where the tier exists, '
          'plain words through a real site route or a local '
          'filter — never a pretend endpoint.',
      'Pagination follows the site (page, cursor or next '
          'link) and ends honestly; an empty result is an '
          'empty state, not an endless spinner.',
      'Session proof: a candidate session cookie or storage '
          'token plus a signed-in page marker lights the save '
          'check; guest cookies alone never do.',
    ],
    bulletsEs: [
      'Registro: id, nombre, host exacto, URL base https, '
          'método de inicio de sesión, si una website session '
          'desbloquea contenido real, y el rating por defecto '
          'si una tarjeta no muestra ninguno (s solo donde el '
          'sitio prohíbe contenido adulto, si no q).',
      'Patrones de URL para browse/home, búsqueda, perfil de '
          'artista y detalle de post, más un parser de links '
          'para que un link compartido de post/perfil/búsqueda '
          'abra en la app y no en el navegador.',
      'Las tarjetas de listado deben dar link, thumbnail real, '
          'título, artista, tags, rating y fecha donde el sitio '
          'los muestre; el chrome (logos, badges, botones) '
          'nunca es media.',
      'El detalle debe dar la media completa, descripción, '
          'tags, rating y un artista seleccionable que muestre '
          'sus uploads; pools/series se mapean a pools donde '
          'el sitio los tenga.',
      'La búsqueda traduce la caja de tags con honestidad: '
          'user:/artist: para uploads, rating:s|q|e donde el '
          'nivel exista, palabras por una ruta real del sitio o '
          'filtro local — nunca un endpoint fingido.',
      'La paginación sigue al sitio (página, cursor o link '
          'next) y termina con honestidad; un resultado vacío '
          'es un estado vacío, no un spinner infinito.',
      'Prueba de sesión: una cookie de sesión candidata o '
          'token de storage más un marcador de página firmada '
          'enciende la palomita de guardar; las cookies guest '
          'solas nunca.',
    ],
  ),
  _GuideSection(
    icon: Icons.link_outlined,
    titleEn: 'Make your pages importable by link',
    titleEs: 'Haz tus páginas importables por link',
    bulletsEn: [
      'Import by link works when the app can tell what a '
          'shared URL is. Give each kind its own stable URL '
          'pattern: post/detail, artist profile, search, '
          'story/chapter and feed. The checker above reports '
          'whether a pasted link already parses, and as what.',
      'Keep one canonical https URL per post/profile (no '
          'session ids, tracking parameters or shorteners in '
          'the shared link), and serve link rel=canonical '
          'pointing at it when aliases exist.',
      'Serve OpenGraph on detail and profile pages: '
          'og:title, og:image (the real cover, not the site '
          'logo) and og:description, plus twitter:title/ '
          'twitter:image if you use them. The detail parser '
          'reads them when the markup carries no better '
          'signal.',
      'Server-render the meaningful content (title, media, '
          'artist, tags, rating, date) in the HTML itself. '
          'Content that only appears after JavaScript, a '
          'login wall or a bot challenge cannot be imported '
          'reliably.',
      'Link the artist from every post and the posts from '
          'the artist profile with ordinary anchors, so the '
          'artist stays selectable and shows their uploads.',
      'Declare the rating where a human sees it (badge, tag '
          'or category). Without a signal the app must guess '
          'a default instead of inventing a Safe tier.',
      'A new site still needs its link patterns registered '
          'in the adapter; adapting the pages this way is '
          'what makes that registration small and reliable. '
          'An unrecognized link shows the invalid-link notice '
          'with a button to How to use?.',
    ],
    bulletsEs: [
      'Importar por link funciona cuando la app puede saber '
          'qué es una URL compartida. Dale a cada tipo su '
          'patrón de URL estable: post/detalle, perfil de '
          'artista, búsqueda, historia/capítulo y feed. El '
          'revisor de arriba dice si un link pegado ya se '
          'reconoce, y como qué.',
      'Mantén una URL https canónica por post/perfil (sin '
          'ids de sesión, parámetros de tracking ni '
          'acortadores en el link compartido), y sirve link '
          'rel=canonical apuntando a ella si hay alias.',
      'Sirve OpenGraph en detalle y perfil: og:title, '
          'og:image (la portada real, no el logo del sitio) y '
          'og:description, más twitter:title/twitter:image si '
          'los usas. El parser de detalle los lee cuando el '
          'markup no trae mejor señal.',
      'Renderiza en el servidor el contenido importante '
          '(título, media, artista, tags, rating, fecha) en '
          'el propio HTML. El contenido que solo aparece tras '
          'JavaScript, un muro de login o un reto anti-bot no '
          'se puede importar con fiabilidad.',
      'Enlaza al artista desde cada post y los posts desde '
          'el perfil con anchors normales, para que el artista '
          'sea seleccionable y muestre sus uploads.',
      'Declara el rating donde lo ve un humano (badge, tag o '
          'categoría). Sin señal, la app debe adivinar un '
          'defecto en vez de inventar un nivel Safe.',
      'Un sitio nuevo igual necesita registrar sus patrones '
          'de link en el adaptador; adaptar las páginas así '
          'hace ese registro chico y fiable. Un link no '
          'reconocido muestra el aviso de enlace no válido con '
          'botón a How to use?.',
    ],
  ),
  _GuideSection(
    icon: Icons.rss_feed,
    titleEn: 'Feeds source',
    titleEs: 'Fuente Feeds',
    bulletsEn: [
      'The site must serve a real feed: RSS 2.0, Atom, RDF '
          '(RSS 1.0) or JSON Feed at a stable https URL. That '
          'URL is all a custom feed needs; no adapter code.',
      'Each item should carry title, link, date, author, '
          'tags/categories and a summary or full body '
          '(content:encoded / Atom content); media rides as '
          'enclosure or media:content with its MIME type.',
      'A feed that only excerpts still works: the reader '
          'opens the article link. A page with no feed cannot '
          'be a Feeds source until the site (or a bridge the '
          'user runs) publishes one.',
      'Signed feeds are not custom feeds: content behind a '
          'login needs a dedicated source with its own session '
          'handling, like the built-in ones.',
      'To add yours: publish the feed, test its URL in the '
          'feed tester below (title, items, covers and media '
          'exactly as the app reads them), then Feeds > Add a '
          'feed > Add a custom feed and paste the same URL.',
      'Technical shape: RSS 2.0 is rss/channel/item with '
          'title, link, description or content:encoded, '
          'pubDate, category and enclosure; Atom is '
          'feed/entry with title, link rel=alternate, summary '
          'or content, published/updated and category term; '
          'JSON Feed is an items array with title, url, '
          'content_html/content_text, date_published, tags '
          'and attachments.',
      'Dates must parse: RFC 822 for RSS pubDate, ISO 8601 '
          'for Atom/JSON. Covers come from media:thumbnail, '
          'an image enclosure or the first real image in the '
          'body; repeated site chrome is dropped as cover.',
      'Advertise the feed on your pages with link '
          'rel=alternate type=application/rss+xml (or '
          'atom+xml) so people and tools can find it, and '
          'keep the feed URL stable and public https.',
    ],
    bulletsEs: [
      'El sitio debe servir una feed real: RSS 2.0, Atom, RDF '
          '(RSS 1.0) o JSON Feed en una URL https estable. Esa '
          'URL es todo lo que una feed propia necesita; sin '
          'código de adaptador.',
      'Cada item debería traer título, link, fecha, autor, '
          'tags/categorías y resumen o cuerpo completo '
          '(content:encoded / contenido Atom); la media va '
          'como enclosure o media:content con su tipo MIME.',
      'Una feed de solo extractos igual funciona: el lector '
          'abre el link del artículo. Una página sin feed no '
          'puede ser fuente Feeds hasta que el sitio (o un '
          'puente que corra el usuario) publique una.',
      'Las feeds firmadas no son feeds propias: el contenido '
          'tras un login necesita una fuente dedicada con su '
          'propio manejo de sesión, como las integradas.',
      'Para añadir la tuya: publica la feed, prueba su URL '
          'en el probador de feeds de abajo (título, items, '
          'portadas y media tal como los lee la app), y luego '
          'Feeds > Add a feed > Add a custom feed pegando la '
          'misma URL.',
      'Forma técnica: RSS 2.0 es rss/channel/item con '
          'title, link, description o content:encoded, '
          'pubDate, category y enclosure; Atom es feed/entry '
          'con title, link rel=alternate, summary o content, '
          'published/updated y category term; JSON Feed es un '
          'array items con title, url, '
          'content_html/content_text, date_published, tags y '
          'attachments.',
      'Las fechas deben parsear: RFC 822 para pubDate RSS, '
          'ISO 8601 para Atom/JSON. Las portadas salen de '
          'media:thumbnail, un enclosure de imagen o la '
          'primera imagen real del cuerpo; el chrome repetido '
          'del sitio se descarta como portada.',
      'Anuncia la feed en tus páginas con link '
          'rel=alternate type=application/rss+xml (o '
          'atom+xml) para que la gente y las herramientas la '
          'encuentren, y mantén la URL de la feed estable y '
          'https pública.',
    ],
  ),
  _GuideSection(
    icon: Icons.science_outlined,
    titleEn: 'Experiment with the app',
    titleEs: 'Experimentar con la app',
    bulletsEn: [
      'Host/link checker (above): paste any host or link and '
          'see the adapter, sign-in method, category and link '
          'kind the app itself resolves. Nothing is saved.',
      'Feed tester (below): fetch a feed URL through the '
          'same client Feeds uses and inspect title, items, '
          'dates, tags, covers and media before subscribing.',
      'HTML tester (below): paste listing/detail HTML '
          '(cookies and tokens removed) and run the real '
          'Custom Host parsers for a known source over it. '
          'The HTML never leaves the device.',
      'Copy the adapter spec template and fill it in while '
          'experimenting; it is the checklist an implementation '
          'needs, including link patterns and feed fields.',
      'Experimenting never subscribes, saves a session or '
          'writes to a site. Adding for real stays in Sources '
          'and Add a feed, with the manual save check.',
    ],
    bulletsEs: [
      'Revisor de host/link (arriba): pega cualquier host o '
          'link y ve el adaptador, método de sesión, categoría '
          'y tipo de link que la propia app resuelve. Nada se '
          'guarda.',
      'Probador de feeds (abajo): trae una URL de feed con '
          'el mismo cliente que usa Feeds e inspecciona '
          'título, items, fechas, tags, portadas y media antes '
          'de suscribirte.',
      'Probador HTML (abajo): pega HTML de listado/detalle '
          '(sin cookies ni tokens) y corre los parsers Custom '
          'Host reales de una fuente conocida sobre él. El '
          'HTML nunca sale del dispositivo.',
      'Copia la plantilla de especificación y llénala '
          'mientras experimentas; es la checklist que una '
          'implementación necesita, incluidos patrones de '
          'link y campos de feed.',
      'Experimentar nunca suscribe, guarda una sesión ni '
          'escribe en un sitio. Añadir de verdad sigue en '
          'Sources y Add a feed, con la palomita manual de '
          'guardar.',
    ],
  ),
  _GuideSection(
    icon: Icons.person_outline,
    titleEn: 'Fiction source',
    titleEs: 'Fuente Fiction',
    bulletsEn: [
      'A character-profile source needs a search route and a '
          'profile page that yields name, avatar/profile '
          'image, description and the profile sections '
          '(fields, images, links) without header/footer '
          'chrome.',
      'A story source needs search by title/author/tag, a '
          'chapter list and chapter text that imports clean '
          '(no raw markup); EPUB imports content, PDF only '
          'attaches.',
      'Importing must respect the NSFW mark: characters from '
          'an adult source import marked NSFW, and with NSFW '
          'off the import asks before proceeding.',
      'Sessions follow the same rule as Gallery: website '
          'session captured manually, saved only on the lit '
          'check, cookies scoped to that host.',
    ],
    bulletsEs: [
      'Una fuente de perfiles necesita ruta de búsqueda y una '
          'página de perfil que dé nombre, avatar/imagen de '
          'perfil, descripción y las secciones del perfil '
          '(campos, imágenes, links) sin chrome de '
          'header/footer.',
      'Una fuente de historias necesita búsqueda por '
          'título/autor/tag, lista de capítulos y texto de '
          'capítulo que importe limpio (sin markup crudo); '
          'EPUB importa contenido, PDF solo se adjunta.',
      'Importar respeta la marca NSFW: los characters de una '
          'fuente adulta importan marcados NSFW, y con NSFW '
          'apagado la importación pregunta antes de seguir.',
      'Las sesiones siguen la misma regla que Gallery: website '
          'session capturada a mano, guardada solo con la '
          'palomita encendida, cookies solo para ese host.',
    ],
  ),
  _GuideSection(
    icon: Icons.brush_outlined,
    titleEn: 'Creator source',
    titleEs: 'Fuente Creator',
    bulletsEn: [
      'Creator reuses the Gallery accounts and sessions: a '
          'published work resolves through the same identity, '
          'so a Creator source first needs its Gallery adapter '
          'or a manual/link entry.',
      'Commission platforms without a Gallery adapter stay '
          'manual/link in Creator Requests: the request, bid, '
          'message, payment and delivery happen on the site, '
          'never automated.',
      'A shop or listing source needs price, currency, '
          'provider/shop name and the listing link to fill '
          'Materials/Wishlist; buying and marking bought stay '
          'manual and outside the app.',
      'An official API with OAuth only ever covers the '
          'user own account/campaign, and its secret never '
          'ships inside the app.',
    ],
    bulletsEs: [
      'Creator reutiliza las cuentas y sesiones de Gallery: '
          'una obra publicada se resuelve con la misma '
          'identidad, así que una fuente Creator primero '
          'necesita su adaptador Gallery o una entrada '
          'manual/link.',
      'Las plataformas de comisiones sin adaptador Gallery '
          'quedan manual/link en Creator Requests: la request, '
          'puja, mensaje, pago y entrega pasan en el sitio, '
          'nunca automatizados.',
      'Una fuente de tienda o listing necesita precio, '
          'moneda, proveedor/tienda y el link del listing para '
          'llenar Materials/Wishlist; comprar y marcar '
          'comprado quedan manuales y fuera de la app.',
      'Una API oficial con OAuth solo cubre la cuenta/ '
          'campaña propia del usuario, y su secreto nunca va '
          'dentro de la app.',
    ],
  ),
];

class DevToolsSettings extends StatefulWidget {
  const DevToolsSettings({
    super.key,
    required this.settings,
    this.onImportViewerSource,
    this.onImportFeedsSource,
    this.onImportCharactersSource,
    this.onImportCreatorSource,
  });

  final Settings settings;

  /// Test seams: production passes nothing and the existing
  /// routes are used.
  final VoidCallback? onImportViewerSource;
  final VoidCallback? onImportFeedsSource;
  final VoidCallback? onImportCharactersSource;
  final VoidCallback? onImportCreatorSource;

  @override
  State<DevToolsSettings> createState() => _DevToolsSettingsState();
}

class _DevToolsSettingsState extends State<DevToolsSettings> {
  final TextEditingController _hostController = TextEditingController();
  final TextEditingController _feedController = TextEditingController();
  final TextEditingController _htmlController = TextEditingController();
  final TextEditingController _htmlUrlController = TextEditingController();
  List<String> _report = const [];
  List<String> _feedReport = const [];
  List<String> _htmlReport = const [];
  bool _feedBusy = false;
  CustomHostSource _htmlSource = customHostGallerySources.first;
  // §261 JSON gallery builder.
  final TextEditingController _pageController = TextEditingController();
  final TextEditingController _jsonUrlController = TextEditingController();
  final TextEditingController _specNameController = TextEditingController();
  final TextEditingController _specHostController = TextEditingController();
  final TextEditingController _specArtistController = TextEditingController();
  final TextEditingController _specSectionsController = TextEditingController();
  final TextEditingController _specImportController = TextEditingController();
  final TextEditingController _specFeedController = TextEditingController();
  final TextEditingController _specFeedEntryController =
      TextEditingController();
  List<String> _pageReport = const [];
  List<String> _jsonReport = const [];
  List<String> _specReport = const [];
  bool _builderBusy = false;
  // §262: untagged-item rating; an SFW/NSFW switch on the
  // analyzed page preselects safe.
  String _specDefaultRating = 'q';

  @override
  void dispose() {
    _hostController.dispose();
    _feedController.dispose();
    _htmlController.dispose();
    _htmlUrlController.dispose();
    _pageController.dispose();
    _jsonUrlController.dispose();
    _specNameController.dispose();
    _specHostController.dispose();
    _specArtistController.dispose();
    _specSectionsController.dispose();
    _specImportController.dispose();
    _specFeedController.dispose();
    _specFeedEntryController.dispose();
    super.dispose();
  }

  Future<void> _testFeed(bool es) async {
    final String url = _feedController.text.trim();
    if (url.isEmpty || _feedBusy) return;
    setState(() => _feedBusy = true);
    try {
      final FeedParseResult result = await FeedClient().fetchFeed(url);
      if (mounted) {
        setState(() => _feedReport = devToolsFeedReport(result, es: es));
      }
    } on Object catch (error) {
      if (mounted) setState(() => _feedReport = [error.toString()]);
    } finally {
      if (mounted) setState(() => _feedBusy = false);
    }
  }

  Future<void> _analyzePage(bool es) async {
    final String url = _pageController.text.trim();
    if (url.isEmpty || _builderBusy) return;
    setState(() => _builderBusy = true);
    try {
      final String html = await FeedClient().fetchText(url);
      final JsonGalleryPageReport report = analyzeJsonGalleryPage(html, url);
      if (!mounted) return;
      setState(() {
        _pageReport = devToolsPageReport(report, url, es: es);
        if (report.jsonUrls.isNotEmpty &&
            _jsonUrlController.text.trim().isEmpty) {
          _jsonUrlController.text = report.jsonUrls.first;
        }
        if (report.nsfwSwitch) _specDefaultRating = 's';
        final Uri? uri = Uri.tryParse(url);
        if (uri != null && _specHostController.text.trim().isEmpty) {
          _specHostController.text = bareCustomHostName(uri.host);
        }
      });
    } on Object catch (error) {
      if (mounted) setState(() => _pageReport = [error.toString()]);
    } finally {
      if (mounted) setState(() => _builderBusy = false);
    }
  }

  Future<void> _testJson(bool es) async {
    final String url = _jsonUrlController.text.trim();
    if (url.isEmpty || _builderBusy) return;
    setState(() => _builderBusy = true);
    try {
      final String body = await FeedClient().fetchText(url);
      if (mounted) {
        setState(() => _jsonReport = devToolsJsonReport(body, es: es));
      }
    } on Object catch (error) {
      if (mounted) setState(() => _jsonReport = [error.toString()]);
    } finally {
      if (mounted) setState(() => _builderBusy = false);
    }
  }

  JsonGallerySpec _specFromFields() {
    final List<JsonGallerySection> sections = [];
    for (final String line in _specSectionsController.text.split('\n')) {
      final List<String> parts = line.split('|').map((p) => p.trim()).toList();
      if (parts.length >= 3 && parts[1].isNotEmpty) {
        sections.add(
          JsonGallerySection(
            label: parts[0],
            jsonUrl: parts[1],
            detailTemplate: parts[2],
            listingUrl: parts.length >= 4 ? parts[3] : '',
          ),
        );
      }
    }
    return JsonGallerySpec(
      name: _specNameController.text.trim(),
      host: bareCustomHostName(_specHostController.text),
      artist: _specArtistController.text.trim(),
      sections: sections,
      defaultRating: _specDefaultRating,
      feedUrl: _specFeedController.text.trim(),
      feedEntryTemplate: _specFeedEntryController.text.trim(),
    );
  }

  Future<void> _saveSpec(bool es) async {
    final JsonGallerySpec spec = _specFromFields();
    final List<String> errors = spec.validate();
    if (errors.isNotEmpty) {
      setState(() => _specReport = errors);
      return;
    }
    await JsonGallerySpecs.instance.save(spec);
    if (!mounted) return;
    setState(() {
      _specReport = [
        es
            ? 'Guardada. Activa "Enable custom hosts" en Sources '
                  'y añade ${spec.host}: Gallery leerá su JSON '
                  'como guest. Nada quedó integrado sin tu alta.'
            : 'Saved. Enable custom hosts in Sources and add '
                  '${spec.host}: Gallery will read its JSON as '
                  'guest. Nothing was integrated without your '
                  'adding it.',
      ];
    });
  }

  Widget _reportLines(List<String> lines) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final String line in lines)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: SelectableText(line),
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: widget.settings.interfaceLanguage,
      builder: (context, language, child) {
        final bool es = widget.settings.normalizedInterfaceLanguage == 'es';
        String t(String en, String esText) => es ? esText : en;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                t(
                  'How a Custom Host is adapted to the app and '
                      'what it requires, per mode. Custom hosts '
                      'are enabled with the "Enable custom hosts" '
                      'switch in Sources.',
                  'Cómo se adapta un Custom Host a la app y qué '
                      'requerimientos necesita, por modo. Los '
                      'custom hosts se activan con el interruptor '
                      '"Enable custom hosts" en Sources.',
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _hostController,
                      decoration: InputDecoration(
                        labelText: t(
                          'Check a host or link',
                          'Revisar un host o link',
                        ),
                        hintText: 'example.com',
                      ),
                      onSubmitted: (value) => setState(() {
                        _report = devToolsHostReport(value, es: es);
                      }),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () => setState(() {
                      _report = devToolsHostReport(
                        _hostController.text,
                        es: es,
                      );
                    }),
                    child: Text(t('Check', 'Revisar')),
                  ),
                ],
              ),
            ),
            if (_report.isNotEmpty) _reportLines(_report),
            for (final _GuideSection section in _guideSections)
              ExpansionTile(
                leading: Icon(section.icon),
                title: Text(es ? section.titleEs : section.titleEn),
                children: [
                  for (final String bullet
                      in es ? section.bulletsEs : section.bulletsEn)
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.check, size: 18),
                      title: Text(bullet),
                    ),
                ],
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _feedController,
                      keyboardType: TextInputType.url,
                      decoration: InputDecoration(
                        labelText: t(
                          'Test a feed URL',
                          'Probar una URL de feed',
                        ),
                        hintText: 'https://example.com/feed.xml',
                      ),
                      onSubmitted: (_) => _testFeed(es),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _feedBusy ? null : () => _testFeed(es),
                    child: Text(
                      _feedBusy
                          ? t('Testing…', 'Probando…')
                          : t('Test feed', 'Probar feed'),
                    ),
                  ),
                ],
              ),
            ),
            if (_feedReport.isNotEmpty) _reportLines(_feedReport),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DropdownButtonFormField<CustomHostSource>(
                    initialValue: _htmlSource,
                    decoration: InputDecoration(
                      labelText: t(
                        'HTML tester source',
                        'Fuente del probador HTML',
                      ),
                    ),
                    items: [
                      for (final CustomHostSource source
                          in customHostGallerySources)
                        DropdownMenuItem(
                          value: source,
                          child: Text(source.name),
                        ),
                    ],
                    onChanged: (value) => setState(() {
                      if (value != null) _htmlSource = value;
                    }),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _htmlUrlController,
                    keyboardType: TextInputType.url,
                    decoration: InputDecoration(
                      labelText: t(
                        'Page URL of the HTML',
                        'URL de la página del HTML',
                      ),
                      hintText: _htmlSource.baseUrl,
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _htmlController,
                    minLines: 3,
                    maxLines: 8,
                    decoration: InputDecoration(
                      labelText: t(
                        'Paste listing/detail HTML (no cookies or '
                            'tokens)',
                        'Pega HTML de listado/detalle (sin cookies '
                            'ni tokens)',
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: () => setState(() {
                      _htmlReport = devToolsHtmlReport(
                        _htmlSource,
                        _htmlController.text,
                        pageUrl: _htmlUrlController.text.trim().isEmpty
                            ? _htmlSource.baseUrl
                            : _htmlUrlController.text.trim(),
                        es: es,
                      );
                    }),
                    child: Text(t('Test HTML', 'Probar HTML')),
                  ),
                ],
              ),
            ),
            if (_htmlReport.isNotEmpty) _reportLines(_htmlReport),

            const Divider(),
            ListTile(
              leading: const Icon(Icons.data_object_outlined),
              title: Text(
                t(
                  'JSON gallery builder — add your own site',
                  'Constructor de galería JSON — añade tu sitio',
                ),
              ),
              subtitle: Text(
                t(
                  'For a gallery page rendered from a public '
                      'JSON file: analyze the page, test its '
                      'JSON, declare sections and save the spec '
                      'on this device. Then add the host in '
                      'Sources like any Custom Host. The app '
                      'ships no spec: adding it is your step.',
                  'Para una galería renderizada desde un JSON '
                      'público: analiza la página, prueba su '
                      'JSON, declara las secciones y guarda la '
                      'especificación en este dispositivo. Luego '
                      'añade el host en Sources como cualquier '
                      'Custom Host. La app no trae ninguna '
                      'especificación: añadirla es tu paso.',
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _pageController,
                          keyboardType: TextInputType.url,
                          decoration: InputDecoration(
                            labelText: t(
                              'Analyze a gallery page URL',
                              'Analizar URL de página de galería',
                            ),
                            hintText:
                                'https://example.com/artwork/artwork.html',
                          ),
                          onSubmitted: (_) => _analyzePage(es),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: _builderBusy ? null : () => _analyzePage(es),
                        child: Text(t('Analyze', 'Analizar')),
                      ),
                    ],
                  ),
                  if (_pageReport.isNotEmpty) _reportLines(_pageReport),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _jsonUrlController,
                          keyboardType: TextInputType.url,
                          decoration: InputDecoration(
                            labelText: t(
                              'Test a gallery JSON URL',
                              'Probar URL de JSON de galería',
                            ),
                            hintText:
                                'https://example.com/artwork/artworks.json',
                          ),
                          onSubmitted: (_) => _testJson(es),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: _builderBusy ? null : () => _testJson(es),
                        child: Text(t('Test JSON', 'Probar JSON')),
                      ),
                    ],
                  ),
                  if (_jsonReport.isNotEmpty) _reportLines(_jsonReport),
                  TextField(
                    controller: _specNameController,
                    decoration: InputDecoration(
                      labelText: t('Site name', 'Nombre del sitio'),
                    ),
                  ),
                  TextField(
                    controller: _specHostController,
                    decoration: InputDecoration(
                      labelText: t(
                        'Exact host (no www)',
                        'Host exacto (sin www)',
                      ),
                      hintText: 'example.com',
                    ),
                  ),
                  TextField(
                    controller: _specArtistController,
                    decoration: InputDecoration(
                      labelText: t(
                        'Artist (selectable, shows uploads)',
                        'Artista (seleccionable, muestra uploads)',
                      ),
                    ),
                  ),
                  TextField(
                    controller: _specSectionsController,
                    minLines: 2,
                    maxLines: 6,
                    decoration: InputDecoration(
                      labelText: t(
                        'Sections, one per line: '
                            'Label | JSON URL | detail template {id} '
                            '| listing URL (optional)',
                        'Secciones, una por línea: '
                            'Etiqueta | URL JSON | plantilla detalle {id} '
                            '| URL listado (opcional)',
                      ),
                      hintText:
                          'Artwork | https://example.com/artwork/'
                          'artworks.json | https://example.com/'
                          'artwork/artwork_detail.html?id={id}',
                    ),
                  ),
                  TextField(
                    controller: _specFeedController,
                    keyboardType: TextInputType.url,
                    decoration: InputDecoration(
                      labelText: t(
                        'Journal / feed URL (optional)',
                        'URL de journal / feed (opcional)',
                      ),
                      hintText: 'https://example.com/journal2.html',
                    ),
                  ),
                  TextField(
                    controller: _specFeedEntryController,
                    keyboardType: TextInputType.url,
                    decoration: InputDecoration(
                      labelText: t(
                        'Feed entry template {id} (optional)',
                        'Plantilla de entrada de feed {id} '
                            '(opcional)',
                      ),
                      hintText:
                          'https://example.com/journal_entry.html?id={id}',
                    ),
                  ),
                  DropdownButtonFormField<String>(
                    key: ValueKey<String>(_specDefaultRating),
                    initialValue: _specDefaultRating,
                    decoration: InputDecoration(
                      labelText: t(
                        'Items with no NSFW tag/field are',
                        'Items sin tag/campo NSFW son',
                      ),
                    ),
                    items: [
                      DropdownMenuItem(
                        value: 's',
                        child: Text(
                          t(
                            'Safe (site has an SFW/NSFW switch)',
                            'Safe (el sitio tiene switch SFW/NSFW)',
                          ),
                        ),
                      ),
                      DropdownMenuItem(
                        value: 'q',
                        child: Text(
                          t(
                            'Questionable (no rating signal)',
                            'Questionable (sin señal de rating)',
                          ),
                        ),
                      ),
                      DropdownMenuItem(
                        value: 'e',
                        child: Text(t('Explicit', 'Explicit')),
                      ),
                    ],
                    onChanged: (value) => setState(() {
                      if (value != null) _specDefaultRating = value;
                    }),
                  ),
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: () => _saveSpec(es),
                    child: Text(
                      t(
                        'Save spec on this device',
                        'Guardar especificación en este dispositivo',
                      ),
                    ),
                  ),
                  if (_specReport.isNotEmpty) _reportLines(_specReport),
                  for (final JsonGallerySpec saved
                      in JsonGallerySpecs.instance.all)
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.check_circle_outline),
                      title: Text('${saved.name} — ${saved.host}'),
                      subtitle: Text(
                        saved.sections
                            .map((section) => section.label)
                            .join(', '),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.content_copy_outlined),
                            tooltip: t('Copy spec', 'Copiar especificación'),
                            onPressed: () => Clipboard.setData(
                              ClipboardData(text: saved.encode()),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline),
                            tooltip: t('Delete spec', 'Borrar especificación'),
                            onPressed: () async {
                              await JsonGallerySpecs.instance.remove(
                                saved.host,
                              );
                              if (mounted) setState(() {});
                            },
                          ),
                        ],
                      ),
                    ),
                  TextField(
                    controller: _specImportController,
                    minLines: 2,
                    maxLines: 6,
                    decoration: InputDecoration(
                      labelText: t(
                        'Import a spec (paste its JSON)',
                        'Importar especificación (pega su JSON)',
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: () async {
                      try {
                        final JsonGallerySpec? spec = JsonGallerySpec.decode(
                          _specImportController.text,
                        );
                        if (spec == null || spec.validate().isNotEmpty) {
                          setState(() {
                            _specReport = [
                              ...(spec?.validate() ??
                                  [
                                    t(
                                      'That spec JSON is not valid.',
                                      'Ese JSON de especificación no '
                                          'es válido.',
                                    ),
                                  ]),
                            ];
                          });
                          return;
                        }
                        await JsonGallerySpecs.instance.save(spec);
                        if (mounted) setState(() {});
                      } on Object catch (error) {
                        if (mounted) {
                          setState(() => _specReport = [error.toString()]);
                        }
                      }
                    },
                    child: Text(t('Import spec', 'Importar especificación')),
                  ),
                ],
              ),
            ),
            ListTile(
              leading: const Icon(Icons.content_copy_outlined),
              title: Text(
                t(
                  'Copy adapter spec template',
                  'Copiar plantilla de especificación',
                ),
              ),
              subtitle: Text(
                t(
                  'Every field to gather before implementing a '
                      'Custom Host',
                  'Todos los campos a reunir antes de implementar '
                      'un Custom Host',
                ),
              ),
              onTap: () async {
                await Clipboard.setData(
                  ClipboardData(text: devToolsAdapterTemplate(es: es)),
                );
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(t('Template copied', 'Plantilla copiada')),
                    ),
                  );
                }
              },
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: Text(
                t('Import source — Gallery', 'Importar fuente — Gallery'),
              ),
              subtitle: Text(
                t(
                  'Add an account or a custom host for Gallery',
                  'Añade una cuenta o un custom host para Gallery',
                ),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap:
                  widget.onImportViewerSource ??
                  () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) => const IdentitiesPage(),
                    ),
                  ),
            ),
            ListTile(
              leading: const Icon(Icons.rss_feed),
              title: Text(
                t('Import source — Feeds', 'Importar fuente — Feeds'),
              ),
              subtitle: Text(
                t(
                  'Add a feed, including a custom feed URL',
                  'Añade una feed, incluida una URL de feed propia',
                ),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap:
                  widget.onImportFeedsSource ??
                  () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) => const FeedsPage() /* manage */,
                    ),
                  ),
            ),
            ListTile(
              leading: const Icon(Icons.person_outline),
              title: Text(
                t('Import source — Fiction', 'Importar fuente — Fiction'),
              ),
              subtitle: Text(
                t(
                  'Fanfic and character-profile sources',
                  'Fuentes de fanfics y perfiles de personaje',
                ),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap:
                  widget.onImportCharactersSource ??
                  () => showCharactersSourcesSheet(context),
            ),
            ListTile(
              leading: const Icon(Icons.brush_outlined),
              title: Text(
                t('Import source — Creator', 'Importar fuente — Creator'),
              ),
              subtitle: Text(
                t(
                  'Published works use the same accounts and sessions',
                  'Las obras publicadas usan las mismas cuentas y sesiones',
                ),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap:
                  widget.onImportCreatorSource ??
                  () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) => const IdentitiesPage(),
                    ),
                  ),
            ),
          ],
        );
      },
    );
  }
}
