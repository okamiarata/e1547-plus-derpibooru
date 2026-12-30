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
/// The full requirements live in How to use? > Dev Tools
/// (§266); this page only links to them.
///
/// The existing import shortcuts stay below the guide. The
/// "Enable custom hosts" switch stays in Sources; it is not
/// repeated here. Strings follow
/// [Settings.interfaceLanguage] (en/es); the rest of the app
/// is not translated yet and this section does not claim
/// otherwise.

/// §377: one recognizable icon per Dev Tools field, keyed
/// by the field's English label, so every form field says
/// what it is at a glance. Shared by all Dev Tools forms
/// (checker, HTML/JSON testers, gallery/section/source
/// editors, auth endpoints, spec import).
IconData devToolsFieldIcon(String label) {
  final String l = label.toLowerCase();
  if (l.contains('host')) return Icons.dns_outlined;
  if (l.contains('site name')) return Icons.badge_outlined;
  if (l.contains('favicon')) return Icons.image_outlined;
  if (l.contains('artist') && l.contains('image')) {
    return Icons.account_circle_outlined;
  }
  if (l.contains('artist') && !l.contains('endpoint')) {
    return Icons.palette_outlined;
  }
  if (l.contains('section')) return Icons.view_module_outlined;
  if (l.contains('journal') || l.contains('feed')) {
    return Icons.rss_feed_outlined;
  }
  if (l.contains('template') || l.contains('detail')) {
    return Icons.article_outlined;
  }
  if (l.contains('login') || l.contains('sign-in')) {
    return Icons.login_outlined;
  }
  if (l.contains('unlike')) return Icons.favorite_border;
  if (l.contains('like')) return Icons.favorite_outline;
  if (l.contains('csrf')) return Icons.shield_outlined;
  if (l.contains('api key')) return Icons.key_outlined;
  if (l.contains('pat')) return Icons.token_outlined;
  if (l.contains('oauth') && l.contains('client')) {
    return Icons.fingerprint;
  }
  if (l.contains('oauth') && l.contains('scope')) {
    return Icons.rule_outlined;
  }
  if (l.contains('oauth')) return Icons.lock_outline;
  if (l.contains('favourite') || l.contains('favorite')) {
    return Icons.star_outline;
  }
  if (l.contains('unfollow')) return Icons.person_remove_outlined;
  if (l.contains('follow')) return Icons.person_add_outlined;
  if (l.contains('post updates')) return Icons.update_outlined;
  if (l.contains('nsfw')) return Icons.explicit_outlined;
  if (l.contains('import') || l.contains('spec')) {
    return Icons.file_upload_outlined;
  }
  if (l.contains('json')) return Icons.data_object_outlined;
  if (l.contains('html')) return Icons.code_outlined;
  if (l.contains('listing')) return Icons.view_list_outlined;
  if (l.contains('check') || l.contains('test') || l.contains('analyze')) {
    return Icons.fact_check_outlined;
  }
  if (l.contains('url') || l.contains('link')) return Icons.link_outlined;
  return Icons.edit_outlined;
}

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
            'requirements in How to use? > Dev Tools.',
        'Adaptador: todavía no hay. Añadir este host solo no '
            'leerá el sitio: primero alguien tiene que implementar '
            'un adaptador (registro, patrones de URL, parseo de '
            'listado/detalle, detección de sesión) siguiendo los '
            'requerimientos en How to use? > Dev Tools.',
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
    if (report.searchParam != null ||
        report.filterParam != null ||
        report.tagParam != null ||
        report.artistParam != null)
      t(
        'Listing links resolve in Gallery: '
            '${report.searchParam != null ? '?${report.searchParam}= search' : ''}'
            '${report.searchParam != null && report.filterParam != null ? ' and ' : ''}'
            '${report.filterParam != null ? '?${report.filterParam}= category' : ''}'
            '${report.tagParam != null ? ' ?${report.tagParam}= tag' : ''}'
            '${report.artistParam != null ? ' ?${report.artistParam}= artist' : ''} '
            'open Gallery search (same rule in every section; '
            'detail posts use ?id=).',
        'Los links de listado resuelven en Gallery: '
            '${report.searchParam != null ? 'búsqueda ?${report.searchParam}=' : ''}'
            '${report.searchParam != null && report.filterParam != null ? ' y ' : ''}'
            '${report.filterParam != null ? 'categoría ?${report.filterParam}=' : ''}'
            '${report.tagParam != null ? ' tag ?${report.tagParam}=' : ''}'
            '${report.artistParam != null ? ' artista ?${report.artistParam}=' : ''} '
            'abren la búsqueda de Gallery (misma regla en '
            'todas las secciones; el post usa ?id=).',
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
    if (report.searchParam != null ||
        report.filterParam != null ||
        report.tagParam != null ||
        report.artistParam != null)
      t(
        'Listing links resolve in Gallery: '
            '${report.searchParam != null ? '?${report.searchParam}= search' : ''}'
            '${report.searchParam != null && report.filterParam != null ? ' and ' : ''}'
            '${report.filterParam != null ? '?${report.filterParam}= category' : ''}'
            '${report.tagParam != null ? ' ?${report.tagParam}= tag' : ''}'
            '${report.artistParam != null ? ' ?${report.artistParam}= artist' : ''} '
            'open Gallery search (same rule in every section; '
            'detail posts use ?id=).',
        'Los links de listado resuelven en Gallery: '
            '${report.searchParam != null ? 'búsqueda ?${report.searchParam}=' : ''}'
            '${report.searchParam != null && report.filterParam != null ? ' y ' : ''}'
            '${report.filterParam != null ? 'categoría ?${report.filterParam}=' : ''}'
            '${report.tagParam != null ? ' tag ?${report.tagParam}=' : ''}'
            '${report.artistParam != null ? ' artista ?${report.artistParam}=' : ''} '
            'abren la búsqueda de Gallery (misma regla en '
            'todas las secciones; el post usa ?id=).',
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
    if (report.faviconUrl != null)
      t(
        'Favicon detected: ${report.faviconUrl} — it '
            'becomes the source icon.',
        'Favicon detectado: ${report.faviconUrl} — será '
            'el icono de la fuente.',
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
  final int withArtist = items
      .where((item) => jsonGalleryItemArtists(item, f).isNotEmpty)
      .length;
  // §270: artist profile images + root owner line.
  final int withAvatar = items
      .where(
        (item) => jsonGalleryItemArtistProfiles(
          item,
          f,
        ).any((artist) => artist.avatar != null),
      )
      .length;
  final meta = jsonGalleryRootMeta(decoded);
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
          'year: ${f.year}, images: ${f.images}, '
          'artist: ${f.artist} (optional).',
      '${items.length} items. Campos detectados — id: ${f.id}, '
          'title: ${f.title}, thumbnail: ${f.thumbnail}, '
          'image: ${f.image}, description: ${f.description}, '
          'tags: ${f.tags}, category: ${f.category}, '
          'year: ${f.year}, images: ${f.images}, '
          'artist: ${f.artist} (opcional).',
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
    t(
      withArtist > 0
          ? 'Artist per item: $withArtist of ${items.length} '
                'items carry one; it wins over the spec artist '
                'for that post and stays selectable.'
          : 'No per-item artist: fine for a personal page — '
                'declare one artist for the whole gallery in '
                'the builder, or add an artist field per item '
                'for a multi-artist site.',
      withArtist > 0
          ? 'Artista por item: $withArtist de ${items.length} '
                'items traen uno; manda sobre el artista de la '
                'spec en ese post y queda seleccionable.'
          : 'Sin artista por item: está bien en una página '
                'personal — declara un artista para toda la '
                'galería en el constructor, o añade el campo '
                'artist por item en un sitio multi-artista.',
    ),
    if (withAvatar > 0)
      t(
        'Artist profile image: $withAvatar items carry one '
            '(artist object avatar or artistAvatar field); '
            'it shows on that artist Profile.',
        'Imagen de perfil de artista: $withAvatar items '
            'traen una (avatar en el objeto artist o campo '
            'artistAvatar); se muestra en el Profile de '
            'ese artista.',
      ),
    if (meta.ownerArtist.isNotEmpty)
      t(
        'Owner line found: "${meta.ownerArtist}" is declared '
            'the site owner in the JSON root; Profile will '
            'detect only that artist content.',
        'Línea de dueño encontrada: "${meta.ownerArtist}" '
            'está declarado dueño del sitio en la raíz del '
            'JSON; Profile detectará solo el contenido de '
            'ese artista.',
      ),
    for (final Map<String, Object?> item in items.take(3))
      '${item[f.id]} — ${item[f.title]}',
  ];
}

/// §267: what a section JSON carries, per kind, against the
/// downloadable placeholder shape.
List<String> devToolsJsonSourceReport(
  String body,
  JsonSourceKind kind, {
  required bool es,
}) {
  String t(String en, String esText) => es ? esText : en;
  final List<Map<String, Object?>> items;
  try {
    items = jsonSourceItems(body);
  } on Object {
    return [t('That is not valid JSON.', 'Eso no es JSON válido.')];
  }
  if (items.isEmpty) {
    return [
      t(
        'No list of items found. Download the ${kind.templateFile} '
            'template in How to use? > JSON templates and publish '
            'that shape.',
        'No se encontró lista de items. Descarga la plantilla '
            '${kind.templateFile} en How to use? > Plantillas JSON '
            'y publica esa forma.',
      ),
    ];
  }
  final Map<String, Object?> first = items.first;
  final List<String> expected = switch (kind) {
    JsonSourceKind.gallery => ['id', 'title', 'thumbnail', 'image', 'tags'],
    JsonSourceKind.feed => ['id', 'title', 'date', 'blocks'],
    JsonSourceKind.fanfic => ['id', 'title', 'author', 'chapters'],
    JsonSourceKind.character => ['id', 'name', 'description'],
    JsonSourceKind.wiki => ['id', 'title', 'summary'],
    JsonSourceKind.shop => ['id', 'title', 'price', 'currency'],
  };
  final List<String> missing = [
    for (final String field in expected)
      if (!first.containsKey(field)) field,
  ];
  return [
    t(
      '${items.length} items for ${kind.label}. '
          '${missing.isEmpty ? 'All expected fields present.' : 'Missing in first item: ${missing.join(', ')}.'}',
      '${items.length} items para ${kind.label}. '
          '${missing.isEmpty ? 'Todos los campos esperados están.' : 'Faltan en el primer item: ${missing.join(', ')}.'}',
    ),
    for (final Map<String, Object?> item in items.take(3))
      '${jsonSourceText(item, const ['id'])} — '
          '${jsonSourceText(item, const ['title', 'name'])}',
  ];
}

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
  final TextEditingController _specArtistAvatarController =
      TextEditingController();
  final TextEditingController _specOwnerArtistController =
      TextEditingController();
  final TextEditingController _specFaviconController = TextEditingController();
  final TextEditingController _specSectionsController = TextEditingController();
  final TextEditingController _specImportController = TextEditingController();
  final TextEditingController _specFeedController = TextEditingController();
  final TextEditingController _specFeedEntryController =
      TextEditingController();
  final TextEditingController _specLoginController = TextEditingController();
  final TextEditingController _specLikeController = TextEditingController();
  final TextEditingController _specUnlikeController = TextEditingController();
  final TextEditingController _specCsrfController = TextEditingController();
  // §354 auth + account endpoints.
  String _specAuthMode = 'none';
  final TextEditingController _specApiKeyHeaderController =
      TextEditingController(text: 'X-API-Key');
  final TextEditingController _specApiKeyQueryController =
      TextEditingController();
  final TextEditingController _specPatHeaderController = TextEditingController(
    text: 'Authorization',
  );
  final TextEditingController _specPatPrefixController = TextEditingController(
    text: 'Bearer ',
  );
  final TextEditingController _specOAuthAuthorizeController =
      TextEditingController();
  final TextEditingController _specOAuthTokenController =
      TextEditingController();
  final TextEditingController _specOAuthClientIdController =
      TextEditingController();
  final TextEditingController _specOAuthScopesController =
      TextEditingController();
  final TextEditingController _specOAuthUserinfoController =
      TextEditingController();
  final TextEditingController _specFavouritesController =
      TextEditingController();
  final TextEditingController _specFollowsController = TextEditingController();
  final TextEditingController _specFollowController = TextEditingController();
  final TextEditingController _specUnfollowController = TextEditingController();
  final TextEditingController _specPostUpdatesController =
      TextEditingController();
  List<String> _pageReport = const [];
  List<String> _jsonReport = const [];
  List<String> _specReport = const [];
  // §271: the just-saved gallery spec, for the direct
  // Add button that opens the Custom Host form prefilled.
  JsonGallerySpec? _savedSpec;
  bool _builderBusy = false;
  // §262: untagged-item rating; an SFW/NSFW switch on the
  // analyzed page preselects safe.
  String _specDefaultRating = 'q';
  // §267: generalized JSON source builder (fanfics,
  // characters, wiki, feed, shop — same system as gallery).
  JsonSourceKind _sourceKind = JsonSourceKind.fanfic;
  final TextEditingController _sourceNameController = TextEditingController();
  final TextEditingController _sourceHostController = TextEditingController();
  final TextEditingController _sourceJsonController = TextEditingController();
  final TextEditingController _sourceDetailController = TextEditingController();
  final TextEditingController _sourceListingController =
      TextEditingController();
  final TextEditingController _sourceImportController = TextEditingController();
  List<String> _sourceReport = const [];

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
    _specArtistAvatarController.dispose();
    _specOwnerArtistController.dispose();
    _specFaviconController.dispose();
    _specSectionsController.dispose();
    _specImportController.dispose();
    _specFeedController.dispose();
    _specFeedEntryController.dispose();
    _specLoginController.dispose();
    _specLikeController.dispose();
    _specUnlikeController.dispose();
    _specCsrfController.dispose();
    _specApiKeyHeaderController.dispose();
    _specApiKeyQueryController.dispose();
    _specPatHeaderController.dispose();
    _specPatPrefixController.dispose();
    _specOAuthAuthorizeController.dispose();
    _specOAuthTokenController.dispose();
    _specOAuthClientIdController.dispose();
    _specOAuthScopesController.dispose();
    _specOAuthUserinfoController.dispose();
    _specFavouritesController.dispose();
    _specFollowsController.dispose();
    _specFollowController.dispose();
    _specUnfollowController.dispose();
    _specPostUpdatesController.dispose();
    _sourceNameController.dispose();
    _sourceHostController.dispose();
    _sourceJsonController.dispose();
    _sourceDetailController.dispose();
    _sourceListingController.dispose();
    _sourceImportController.dispose();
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
        if (report.faviconUrl != null &&
            _specFaviconController.text.trim().isEmpty) {
          _specFaviconController.text = report.faviconUrl!;
        }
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
      artistAvatar: _specArtistAvatarController.text.trim(),
      ownerArtist: _specOwnerArtistController.text.trim(),
      faviconUrl: _specFaviconController.text.trim(),
      sections: sections,
      defaultRating: _specDefaultRating,
      feedUrl: _specFeedController.text.trim(),
      feedEntryTemplate: _specFeedEntryController.text.trim(),
      loginUrl: _specLoginController.text.trim(),
      likeUrlTemplate: _specLikeController.text.trim(),
      unlikeUrlTemplate: _specUnlikeController.text.trim(),
      csrfUrl: _specCsrfController.text.trim(),
      authMode: _specAuthMode,
      apiKeyHeader: _specApiKeyHeaderController.text.trim(),
      apiKeyQuery: _specApiKeyQueryController.text.trim(),
      patHeader: _specPatHeaderController.text.trim(),
      patPrefix: _specPatPrefixController.text,
      oauthAuthorizeUrl: _specOAuthAuthorizeController.text.trim(),
      oauthTokenUrl: _specOAuthTokenController.text.trim(),
      oauthClientId: _specOAuthClientIdController.text.trim(),
      oauthScopes: _specOAuthScopesController.text.trim(),
      oauthUserinfoUrl: _specOAuthUserinfoController.text.trim(),
      favouritesUrlTemplate: _specFavouritesController.text.trim(),
      followsUrlTemplate: _specFollowsController.text.trim(),
      followUrlTemplate: _specFollowController.text.trim(),
      unfollowUrlTemplate: _specUnfollowController.text.trim(),
      postUpdatesUrlTemplate: _specPostUpdatesController.text.trim(),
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
      _savedSpec = spec;
      _specReport = [
        es
            ? 'Guardada. Pulsa Agregar para dar de alta '
                  '${spec.host} como Custom Host con la URL '
                  'ya colocada; Gallery leerá su JSON como '
                  'guest. Nada quedó integrado sin tu alta.'
            : 'Saved. Tap Add to register ${spec.host} as '
                  'a Custom Host with the URL already placed; '
                  'Gallery will read its JSON as guest. '
                  'Nothing was integrated without your '
                  'adding it.',
      ];
    });
  }

  /// §271: straight to adding the saved site as a Custom
  /// Host, URL already placed in the form. Tapping Add is
  /// the manual step, so it also turns Enable custom hosts
  /// on (the form would otherwise refuse the host).
  void _addSavedSpec(JsonGallerySpec spec) {
    widget.settings.customHostsEnabled.value = true;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => IdentityPage(initialHost: spec.baseUrl),
      ),
    );
  }

  JsonSourceSpec _sourceSpecFromFields() => JsonSourceSpec(
    kind: _sourceKind,
    name: _sourceNameController.text.trim(),
    host: bareCustomHostName(_sourceHostController.text),
    jsonUrl: _sourceJsonController.text.trim(),
    detailTemplate: _sourceDetailController.text.trim(),
    listingUrl: _sourceListingController.text.trim(),
  );

  Future<void> _testSourceJson(bool es) async {
    final String url = _sourceJsonController.text.trim();
    if (url.isEmpty || _builderBusy) return;
    setState(() => _builderBusy = true);
    try {
      final String body = await FeedClient().fetchText(url);
      if (mounted) {
        setState(() {
          _sourceReport = devToolsJsonSourceReport(body, _sourceKind, es: es);
        });
      }
    } on Object catch (error) {
      if (mounted) setState(() => _sourceReport = [error.toString()]);
    } finally {
      if (mounted) setState(() => _builderBusy = false);
    }
  }

  Future<void> _saveSourceSpec(bool es) async {
    final JsonSourceSpec spec = _sourceSpecFromFields();
    final List<String> errors = spec.validate();
    if (errors.isNotEmpty) {
      setState(() => _sourceReport = errors);
      return;
    }
    await JsonSourceSpecs.instance.save(spec);
    if (!mounted) return;
    setState(() {
      _sourceReport = [
        es
            ? 'Guardada: ${spec.name} entra como fuente JSON de '
                  '${spec.kind.label}. Nada quedó integrado sin '
                  'tu alta.'
            : 'Saved: ${spec.name} joins as a ${spec.kind.label} '
                  'JSON source. Nothing was integrated without '
                  'your adding it.',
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
    // §378: not everyone uses Dev Tools, so the whole
    // section stays hidden behind an opt-in switch (off by
    // default, </> icon). Hiding it never deletes or
    // disables saved specs or Dev Tools sources.
    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.settings.devToolsEnabled,
        widget.settings.interfaceLanguage,
      ]),
      builder: (context, child) {
        final bool enabled = widget.settings.devToolsEnabled.value;
        final bool es = widget.settings.normalizedInterfaceLanguage == 'es';
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SwitchListTile(
              secondary: const Icon(Icons.code),
              title: Text(context.tr('Enable Dev Tools')),
              subtitle: Text(
                es
                    ? 'Muestra las herramientas para crear fuentes '
                          'propias. Tus specs y fuentes guardadas '
                          'siguen funcionando aunque esté apagado.'
                    : 'Show the tools to build your own sources. '
                          'Saved specs and sources keep working '
                          'while this is off.',
              ),
              value: enabled,
              onChanged: (value) =>
                  widget.settings.devToolsEnabled.value = value,
            ),
            if (enabled) _buildTools(context),
          ],
        );
      },
    );
  }

  Widget _buildTools(BuildContext context) {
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
                  'Tools to check a host or link and experiment '
                      'before adding a Custom Host. Custom hosts '
                      'are enabled with the "Enable custom hosts" '
                      'switch in Sources.',
                  'Herramientas para revisar un host o link y '
                      'experimentar antes de añadir un Custom Host. Los '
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
                        prefixIcon: Icon(
                          devToolsFieldIcon('Check a host or link'),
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
            // §266: requirements live in How to use?; Dev
            // Tools keeps only the tools and this link.
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) => const HowToUsePage(
                      initialSectionTitleEn:
                          'Requirements every Custom Host obeys',
                    ),
                  ),
                ),
                icon: const Icon(Icons.help_outline),
                label: Text(
                  t(
                    'See full requirements here',
                    'Ver requerimientos completos aquí',
                  ),
                ),
              ),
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
                        prefixIcon: Icon(devToolsFieldIcon('Test a feed URL')),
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
                      prefixIcon: Icon(devToolsFieldIcon('HTML tester source')),
                    ),
                    items: [
                      // §660: NSFW sources hide while NSFW off.
                      for (final CustomHostSource source
                          in offeredCustomHostGallerySources.where(
                            (source) =>
                                !sourceHiddenWhenNsfwOff(source.baseUrl) ||
                                !widget.settings.hideNsfwPublished.value,
                          ))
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
                      prefixIcon: Icon(
                        devToolsFieldIcon('Page URL of the HTML'),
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
                      prefixIcon: Icon(
                        devToolsFieldIcon(
                          'Paste listing/detail HTML (no cookies or ',
                        ),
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
                            prefixIcon: Icon(
                              devToolsFieldIcon('Analyze a gallery page URL'),
                            ),
                            hintText: 'https://example.com/artwork.html',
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
                            prefixIcon: Icon(
                              devToolsFieldIcon('Test a gallery JSON URL'),
                            ),
                            hintText: 'https://example.com/artworks.json',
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
                      prefixIcon: Icon(devToolsFieldIcon('Site name')),
                    ),
                  ),
                  TextField(
                    controller: _specHostController,
                    decoration: InputDecoration(
                      labelText: t(
                        'Exact host (no www)',
                        'Host exacto (sin www)',
                      ),
                      prefixIcon: Icon(
                        devToolsFieldIcon('Exact host (no www)'),
                      ),
                      hintText: 'example.com',
                    ),
                  ),
                  TextField(
                    controller: _specArtistController,
                    decoration: InputDecoration(
                      labelText: t(
                        'Artist for the whole gallery (optional; '
                            'per-item artist in the JSON wins)',
                        'Artista de toda la galería (opcional; '
                            'el artist por item del JSON manda)',
                      ),
                      prefixIcon: Icon(
                        devToolsFieldIcon(
                          'Artist for the whole gallery (optional; ',
                        ),
                      ),
                    ),
                  ),
                  TextField(
                    controller: _specArtistAvatarController,
                    keyboardType: TextInputType.url,
                    decoration: InputDecoration(
                      labelText: t(
                        'Artist profile image URL (optional)',
                        'URL de imagen de perfil del artista '
                            '(opcional)',
                      ),
                      prefixIcon: Icon(
                        devToolsFieldIcon(
                          'Artist profile image URL (optional)',
                        ),
                      ),
                      hintText: 'https://example.com/avatar.jpg',
                    ),
                  ),
                  TextField(
                    controller: _specOwnerArtistController,
                    decoration: InputDecoration(
                      labelText: t(
                        'Which artist in the JSON is you? '
                            '(optional; Profile shows only '
                            'that artist)',
                        '¿Cuál artista del JSON eres tú? '
                            '(opcional; Profile muestra solo '
                            'ese artista)',
                      ),
                      prefixIcon: Icon(
                        devToolsFieldIcon('Which artist in the JSON is you? '),
                      ),
                    ),
                  ),
                  TextField(
                    controller: _specFaviconController,
                    keyboardType: TextInputType.url,
                    decoration: InputDecoration(
                      labelText: t(
                        'Site favicon URL (optional; detected '
                            'when analyzing the page)',
                        'URL del favicon del sitio (opcional; '
                            'se detecta al analizar la página)',
                      ),
                      prefixIcon: Icon(
                        devToolsFieldIcon(
                          'Site favicon URL (optional; detected ',
                        ),
                      ),
                      hintText: 'https://example.com/favicon.png',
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
                      prefixIcon: Icon(
                        devToolsFieldIcon('Sections, one per line: '),
                      ),
                      hintText: context.tr(
                        'Artwork | https://example.com/artworks.json | https://example.com/artwork_detail.html?id={id} | https://example.com/artwork.html',
                      ),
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
                      prefixIcon: Icon(
                        devToolsFieldIcon('Journal / feed URL (optional)'),
                      ),
                      hintText: 'https://example.com/journal.html',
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
                      prefixIcon: Icon(
                        devToolsFieldIcon(
                          'Feed entry template {id} (optional)',
                        ),
                      ),
                      hintText:
                          'https://example.com/journal_entry.html?id={id}',
                    ),
                  ),

                  // §278: optional sign-in + likes. Empty =
                  // guest read-only (personal page).
                  TextField(
                    controller: _specLoginController,
                    keyboardType: TextInputType.url,
                    decoration: InputDecoration(
                      labelText: t(
                        'Login URL (website session)',
                        'URL de login (sesión web)',
                      ),
                      prefixIcon: Icon(
                        devToolsFieldIcon('Login URL (website session)'),
                      ),
                      hintText: 'https://example.com/login.html',
                    ),
                  ),
                  TextField(
                    controller: _specLikeController,
                    keyboardType: TextInputType.url,
                    decoration: InputDecoration(
                      labelText: t(
                        'Like endpoint {id} (optional; empty = '
                            'read-only)',
                        'Endpoint de like {id} (opcional; vacío '
                            '= solo lectura)',
                      ),
                      prefixIcon: Icon(
                        devToolsFieldIcon(
                          'Like endpoint {id} (optional; empty = ',
                        ),
                      ),
                      hintText: 'https://example.com/like?id={id}',
                    ),
                  ),
                  TextField(
                    controller: _specUnlikeController,
                    keyboardType: TextInputType.url,
                    decoration: InputDecoration(
                      labelText: t(
                        'Unlike endpoint {id} (optional; default '
                            'DELETE on the like endpoint)',
                        'Endpoint de unlike {id} (opcional; por '
                            'defecto DELETE al de like)',
                      ),
                      prefixIcon: Icon(
                        devToolsFieldIcon(
                          'Unlike endpoint {id} (optional; default ',
                        ),
                      ),
                      hintText: 'https://example.com/unlike?id={id}',
                    ),
                  ),
                  TextField(
                    controller: _specCsrfController,
                    keyboardType: TextInputType.url,
                    decoration: InputDecoration(
                      labelText: t(
                        'CSRF token URL (optional, returns '
                            '{"csrfToken": "..."})',
                        'URL de token CSRF (opcional, devuelve '
                            '{"csrfToken": "..."})',
                      ),
                      prefixIcon: Icon(
                        devToolsFieldIcon('CSRF token URL (optional, returns '),
                      ),
                      hintText: 'https://example.com/csrf.json',
                    ),
                  ),
                  // §354: sign-in mode chosen by the user.
                  DropdownButtonFormField<String>(
                    key: ValueKey<String>(_specAuthMode),
                    initialValue: _specAuthMode,
                    decoration: InputDecoration(
                      labelText: t(
                        'Sign-in for this source',
                        'Inicio de sesión de esta fuente',
                      ),
                      prefixIcon: Icon(
                        devToolsFieldIcon('Sign-in for this source'),
                      ),
                      helperText: t(
                        'Secrets are entered later in Edit '
                            'account, stay on this device and '
                            'are never exported with the spec.',
                        'Los secretos se escriben después en '
                            'Edit account, quedan en este '
                            'dispositivo y nunca se exportan '
                            'con la especificación.',
                      ),
                      helperMaxLines: 3,
                    ),
                    items: [
                      DropdownMenuItem(
                        value: 'none',
                        child: Text(t('None (guest)', 'Ninguno (guest)')),
                      ),
                      DropdownMenuItem(
                        value: 'web',
                        child: Text(t('Website session', 'Sesión web')),
                      ),
                      DropdownMenuItem(
                        value: 'api-key',
                        child: Text(t('API key', 'API key')),
                      ),
                      DropdownMenuItem(
                        value: 'pat',
                        child: Text(
                          t('Personal Access Token', 'Personal Access Token'),
                        ),
                      ),
                      const DropdownMenuItem(
                        value: 'oauth',
                        child: Text('OAuth (PKCE)'),
                      ),
                      DropdownMenuItem(
                        value: 'web+api-key',
                        child: Text(
                          t(
                            'Website session + API key',
                            'Sesión web + API key',
                          ),
                        ),
                      ),
                      DropdownMenuItem(
                        value: 'web+pat',
                        child: Text(
                          t('Website session + PAT', 'Sesión web + PAT'),
                        ),
                      ),
                      DropdownMenuItem(
                        value: 'web+oauth',
                        child: Text(
                          t('Website session + OAuth', 'Sesión web + OAuth'),
                        ),
                      ),
                    ],
                    onChanged: (value) => setState(() {
                      if (value != null) _specAuthMode = value;
                    }),
                  ),
                  if (_specAuthMode.contains('api-key')) ...[
                    TextField(
                      controller: _specApiKeyHeaderController,
                      decoration: InputDecoration(
                        labelText: t(
                          'API key header name',
                          'Nombre del header de la API key',
                        ),
                        prefixIcon: Icon(
                          devToolsFieldIcon('API key header name'),
                        ),
                        hintText: 'X-API-Key',
                      ),
                    ),
                    TextField(
                      controller: _specApiKeyQueryController,
                      decoration: InputDecoration(
                        labelText: t(
                          '…or API key query parameter (optional)',
                          '…o parámetro query de la API key '
                              '(opcional)',
                        ),
                        prefixIcon: Icon(
                          devToolsFieldIcon(
                            '…or API key query parameter (optional)',
                          ),
                        ),
                        hintText: 'api_key',
                      ),
                    ),
                  ],
                  if (_specAuthMode.contains('pat')) ...[
                    TextField(
                      controller: _specPatHeaderController,
                      decoration: InputDecoration(
                        labelText: t(
                          'PAT header name',
                          'Nombre del header del PAT',
                        ),
                        prefixIcon: Icon(devToolsFieldIcon('PAT header name')),
                        hintText: context.tr('Authorization'),
                      ),
                    ),
                    TextField(
                      controller: _specPatPrefixController,
                      decoration: InputDecoration(
                        labelText: t(
                          'PAT value prefix',
                          'Prefijo del valor del PAT',
                        ),
                        prefixIcon: Icon(devToolsFieldIcon('PAT value prefix')),
                        hintText: 'Bearer ',
                      ),
                    ),
                  ],
                  if (_specAuthMode.contains('oauth')) ...[
                    TextField(
                      controller: _specOAuthAuthorizeController,
                      keyboardType: TextInputType.url,
                      decoration: InputDecoration(
                        labelText: t(
                          'OAuth authorization URL',
                          'URL de autorización OAuth',
                        ),
                        prefixIcon: Icon(
                          devToolsFieldIcon('OAuth authorization URL'),
                        ),
                        hintText: 'https://example.com/oauth/authorize',
                      ),
                    ),
                    TextField(
                      controller: _specOAuthTokenController,
                      keyboardType: TextInputType.url,
                      decoration: InputDecoration(
                        labelText: t('OAuth token URL', 'URL de token OAuth'),
                        prefixIcon: Icon(devToolsFieldIcon('OAuth token URL')),
                        hintText: 'https://example.com/oauth/token',
                      ),
                    ),
                    TextField(
                      controller: _specOAuthClientIdController,
                      decoration: InputDecoration(
                        labelText: t(
                          'OAuth client ID (public client)',
                          'Client ID OAuth (cliente público)',
                        ),
                        prefixIcon: Icon(
                          devToolsFieldIcon('OAuth client ID (public client)'),
                        ),
                        helperText: t(
                          'No client secret: PKCE only. '
                              'Register redirect '
                              'fluffyhoof://oauth/custom/<host> '
                              'on the provider.',
                          'Sin client secret: solo PKCE. '
                              'Registra el redirect '
                              'fluffyhoof://oauth/custom/<host> '
                              'en el proveedor.',
                        ),
                        helperMaxLines: 3,
                      ),
                    ),
                    TextField(
                      controller: _specOAuthScopesController,
                      decoration: InputDecoration(
                        labelText: t(
                          'OAuth scopes (space separated)',
                          'Scopes OAuth (separados por espacio)',
                        ),
                        prefixIcon: Icon(
                          devToolsFieldIcon('OAuth scopes (space separated)'),
                        ),
                        hintText: 'read follows favourites',
                      ),
                    ),
                    TextField(
                      controller: _specOAuthUserinfoController,
                      keyboardType: TextInputType.url,
                      decoration: InputDecoration(
                        labelText: t(
                          'OAuth userinfo URL (optional)',
                          'URL userinfo OAuth (opcional)',
                        ),
                        prefixIcon: Icon(
                          devToolsFieldIcon('OAuth userinfo URL (optional)'),
                        ),
                        hintText: 'https://example.com/api/me',
                      ),
                    ),
                  ],
                  if (_specAuthMode != 'none') ...[
                    TextField(
                      controller: _specFavouritesController,
                      keyboardType: TextInputType.url,
                      decoration: InputDecoration(
                        labelText: t(
                          'Favourites endpoint {username} '
                              '(optional; empty = no Favourites)',
                          'Endpoint de favourites {username} '
                              '(opcional; vacío = sin Favourites)',
                        ),
                        prefixIcon: Icon(
                          devToolsFieldIcon('Favourites endpoint {username} '),
                        ),
                        hintText:
                            'https://example.com/api/favourites'
                            '?user={username}&page={page}',
                      ),
                    ),
                    TextField(
                      controller: _specFollowsController,
                      keyboardType: TextInputType.url,
                      decoration: InputDecoration(
                        labelText: t(
                          'Follows endpoint {username} '
                              '(optional; empty = no Follows)',
                          'Endpoint de follows {username} '
                              '(opcional; vacío = sin Follows)',
                        ),
                        prefixIcon: Icon(
                          devToolsFieldIcon('Follows endpoint {username} '),
                        ),
                        hintText:
                            'https://example.com/api/follows'
                            '?user={username}',
                      ),
                    ),
                    TextField(
                      controller: _specFollowController,
                      keyboardType: TextInputType.url,
                      decoration: InputDecoration(
                        labelText: t(
                          'Follow endpoint {artist} (optional)',
                          'Endpoint de follow {artist} '
                              '(opcional)',
                        ),
                        prefixIcon: Icon(
                          devToolsFieldIcon(
                            'Follow endpoint {artist} (optional)',
                          ),
                        ),
                        hintText: 'https://example.com/api/follow/{artist}',
                      ),
                    ),
                    TextField(
                      controller: _specUnfollowController,
                      keyboardType: TextInputType.url,
                      decoration: InputDecoration(
                        labelText: t(
                          'Unfollow endpoint {artist} (optional; '
                              'default DELETE on follow)',
                          'Endpoint de unfollow {artist} '
                              '(opcional; por defecto DELETE '
                              'al de follow)',
                        ),
                        prefixIcon: Icon(
                          devToolsFieldIcon(
                            'Unfollow endpoint {artist} (optional; ',
                          ),
                        ),
                        hintText: 'https://example.com/api/unfollow/{artist}',
                      ),
                    ),
                    TextField(
                      controller: _specPostUpdatesController,
                      keyboardType: TextInputType.url,
                      decoration: InputDecoration(
                        labelText: t(
                          'Post Updates endpoint {username} '
                              '(optional; empty = no Post/Comic '
                              'Updates)',
                          'Endpoint de Post Updates {username} '
                              '(opcional; vacío = sin Post/Comic '
                              'Updates)',
                        ),
                        prefixIcon: Icon(
                          devToolsFieldIcon(
                            'Post Updates endpoint {username} ',
                          ),
                        ),
                        hintText:
                            'https://example.com/api/updates'
                            '?user={username}&page={page}',
                      ),
                    ),
                  ],
                  DropdownButtonFormField<String>(
                    key: ValueKey<String>(_specDefaultRating),
                    initialValue: _specDefaultRating,
                    decoration: InputDecoration(
                      labelText: t(
                        'Items with no NSFW tag/field are',
                        'Items sin tag/campo NSFW son',
                      ),
                      prefixIcon: Icon(
                        devToolsFieldIcon('Items with no NSFW tag/field are'),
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
                  if (_savedSpec != null) ...[
                    FilledButton.icon(
                      onPressed: () => _addSavedSpec(_savedSpec!),
                      icon: const Icon(Icons.add),
                      label: Text(
                        t(
                          'Add ${_savedSpec!.host}',
                          'Agregar ${_savedSpec!.host}',
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  for (final JsonGallerySpec saved
                      in JsonGallerySpecs.instance.all)
                    ListTile(
                      dense: true,
                      leading: SiteFavicon(url: saved.baseUrl, size: 28),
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
                            icon: const Icon(Icons.add),
                            tooltip: t(
                              'Add as Custom Host',
                              'Agregar como Custom Host',
                            ),
                            onPressed: () => _addSavedSpec(saved),
                          ),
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
                              if (mounted) {
                                setState(() {
                                  if (_savedSpec?.host == saved.host) {
                                    _savedSpec = null;
                                  }
                                });
                              }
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
                      prefixIcon: Icon(
                        devToolsFieldIcon('Import a spec (paste its JSON)'),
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
                        if (mounted) {
                          setState(() => _savedSpec = spec);
                        }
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
            const Divider(),
            ListTile(
              leading: const Icon(Icons.source_outlined),
              title: Text(
                t(
                  'JSON source builder — every section',
                  'Constructor de fuentes JSON — todas las secciones',
                ),
              ),
              subtitle: Text(
                t(
                  'Same system as the gallery builder, for the '
                      'sections with their own sources: fanfics, '
                      'characters, wiki/lore, feed/journal and '
                      'shop/materials. Download the placeholder '
                      'JSON in How to use? > JSON templates, '
                      'publish that shape, test it here and save '
                      'the spec; the section then reads it '
                      'guest-only.',
                  'El mismo sistema del constructor de galería, '
                      'para las secciones con fuentes propias: '
                      'fanfics, characters, wiki/lore, '
                      'feed/journal y shop/materials. Descarga '
                      'el JSON placeholder en How to use? > '
                      'Plantillas JSON, publica esa forma, '
                      'pruébala aquí y guarda la especificación; '
                      'la sección la lee como guest.',
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DropdownButtonFormField<JsonSourceKind>(
                    initialValue: _sourceKind,
                    decoration: InputDecoration(
                      labelText: t('Section', 'Sección'),
                      prefixIcon: Icon(devToolsFieldIcon('Section')),
                    ),
                    items: [
                      for (final JsonSourceKind kind in JsonSourceKind.values)
                        DropdownMenuItem(
                          value: kind,
                          child: Text('${kind.label} (${kind.templateFile})'),
                        ),
                    ],
                    onChanged: (value) => setState(() {
                      if (value != null) _sourceKind = value;
                    }),
                  ),
                  TextField(
                    controller: _sourceNameController,
                    decoration: InputDecoration(
                      labelText: t('Site name', 'Nombre del sitio'),
                      prefixIcon: Icon(devToolsFieldIcon('Site name')),
                    ),
                  ),
                  TextField(
                    controller: _sourceHostController,
                    decoration: InputDecoration(
                      labelText: t(
                        'Exact host (no www)',
                        'Host exacto (sin www)',
                      ),
                      prefixIcon: Icon(
                        devToolsFieldIcon('Exact host (no www)'),
                      ),
                      hintText: 'example.com',
                    ),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _sourceJsonController,
                          keyboardType: TextInputType.url,
                          decoration: InputDecoration(
                            labelText: t('JSON URL', 'URL del JSON'),
                            prefixIcon: Icon(devToolsFieldIcon('JSON URL')),
                            hintText:
                                'https://example.com/'
                                '${_sourceKind.templateFile}',
                          ),
                          onSubmitted: (_) => _testSourceJson(es),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: _builderBusy
                            ? null
                            : () => _testSourceJson(es),
                        child: Text(t('Test JSON', 'Probar JSON')),
                      ),
                    ],
                  ),
                  TextField(
                    controller: _sourceDetailController,
                    keyboardType: TextInputType.url,
                    decoration: InputDecoration(
                      labelText: t(
                        'Detail template {id}',
                        'Plantilla de detalle {id}',
                      ),
                      prefixIcon: Icon(
                        devToolsFieldIcon('Detail template {id}'),
                      ),
                      hintText: 'https://example.com/detail.html?id={id}',
                    ),
                  ),
                  TextField(
                    controller: _sourceListingController,
                    keyboardType: TextInputType.url,
                    decoration: InputDecoration(
                      labelText: t(
                        'Listing URL (optional, ?q=/?filter=/?tag=)',
                        'URL de listado (opcional, ?q=/?filter=/?tag=)',
                      ),
                      prefixIcon: Icon(
                        devToolsFieldIcon(
                          'Listing URL (optional, ?q=/?filter=/?tag=)',
                        ),
                      ),
                      hintText: 'https://example.com/artwork.html',
                    ),
                  ),
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: () => _saveSourceSpec(es),
                    child: Text(
                      t(
                        'Save source spec on this device',
                        'Guardar fuente en este dispositivo',
                      ),
                    ),
                  ),
                  if (_sourceReport.isNotEmpty) _reportLines(_sourceReport),
                  for (final JsonSourceSpec saved
                      in JsonSourceSpecs.instance.all)
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.check_circle_outline),
                      title: Text('${saved.name} — ${saved.host}'),
                      subtitle: Text(saved.kind.label),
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
                              await JsonSourceSpecs.instance.remove(saved.id);
                              if (mounted) setState(() {});
                            },
                          ),
                        ],
                      ),
                    ),
                  TextField(
                    controller: _sourceImportController,
                    minLines: 2,
                    maxLines: 6,
                    decoration: InputDecoration(
                      labelText: t(
                        'Import a source spec (paste its JSON)',
                        'Importar fuente (pega su JSON)',
                      ),
                      prefixIcon: Icon(
                        devToolsFieldIcon(
                          'Import a source spec (paste its JSON)',
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: () async {
                      try {
                        final JsonSourceSpec? spec = JsonSourceSpec.decode(
                          _sourceImportController.text,
                        );
                        if (spec == null || spec.validate().isNotEmpty) {
                          setState(() {
                            _sourceReport =
                                spec?.validate() ??
                                [
                                  t(
                                    'That spec JSON is not valid.',
                                    'Ese JSON de especificación no '
                                        'es válido.',
                                  ),
                                ];
                          });
                          return;
                        }
                        await JsonSourceSpecs.instance.save(spec);
                        if (mounted) setState(() {});
                      } on Object catch (error) {
                        if (mounted) {
                          setState(() => _sourceReport = [error.toString()]);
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
