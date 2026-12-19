// Guide bullets are long prose split across lines.
// ignore_for_file: no_adjacent_strings_in_list

import 'package:e1547/app/data/drawer_mode.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart' as urls;

/// Task 8: "How to use?" — the in-app guide, opened from the
/// drawer (help icon, every mode) and from the invalid
/// shared-link notice. One guide per mode plus the parts that
/// are not obvious from the menu alone: mode navigation,
/// Custom Hosts and their limited compatibility, links shared
/// into FluffyHoofs, and Dev Tools.
///
/// Strings follow [Settings.interfaceLanguage] (en/es), like
/// Dev Tools; the rest of the app is not translated yet and
/// this page does not claim otherwise.
class HowToUsePage extends StatefulWidget {
  const HowToUsePage({super.key, this.initialSectionTitleEn});

  /// §266: section to scroll to on open (Dev Tools links
  /// straight to the requirements section). Matched by
  /// [HowToUseSection.titleEn] so it works in both languages.
  final String? initialSectionTitleEn;

  @override
  State<HowToUsePage> createState() => _HowToUsePageState();
}

class _HowToUsePageState extends State<HowToUsePage> {
  final Map<String, GlobalKey> _sectionKeys = {
    for (final HowToUseSection section in howToUseSections)
      section.titleEn: GlobalKey(),
  };

  @override
  void initState() {
    super.initState();
    final String? target = widget.initialSectionTitleEn;
    if (target != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final BuildContext? sectionContext =
            _sectionKeys[target]?.currentContext;
        if (sectionContext != null) {
          Scrollable.ensureVisible(sectionContext);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final Settings settings = context.watch<Settings>();
    return ValueListenableBuilder<String>(
      valueListenable: settings.interfaceLanguage,
      builder: (context, language, child) {
        final bool es = settings.normalizedInterfaceLanguage == 'es';
        return Scaffold(
          appBar: DefaultAppBar(title: Text(context.tr('How to use?'))),
          // Sections keep the menu button: the drawer lives on
          // this page, in every mode.
          drawer: routerDrawerFor(context),
          body: LimitedWidthLayout.builder(
            // §266: a column (not a lazy list) so every
            // section exists for the Dev Tools deep link.
            builder: (context) => SingleChildScrollView(
              primary: true,
              padding: defaultActionListPadding.add(
                LimitedWidthLayout.of(context).padding,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    child: Text(
                      es
                          ? 'FluffyHoofs tiene cuatro modos. El nombre '
                                'del modo actual va sobre los iconos del '
                                'menú, en el color de acento. Esta guía '
                                'explica cada modo y las partes que no se '
                                'ven solo con el menú.'
                          : 'FluffyHoofs has four modes. The current '
                                'mode name sits above the menu icons, in '
                                'the accent color. This guide explains '
                                'each mode and the parts the menu alone '
                                'does not show.',
                    ),
                  ),
                  for (final HowToUseSection section in howToUseSections)
                    _GuideCard(
                      key: _sectionKeys[section.titleEn],
                      section: section,
                      es: es,
                    ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _GuideCard extends StatelessWidget {
  const _GuideCard({super.key, required this.section, required this.es});

  final HowToUseSection section;
  final bool es;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colorScheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(section.icon, color: colorScheme.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    es ? section.titleEs : section.titleEn,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final String bullet
                in es ? section.bulletsEs : section.bulletsEn)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('•  '),
                    Expanded(child: Text(bullet)),
                  ],
                ),
              ),
            // §267: downloadable placeholder JSON per section
            // kind, so site owners publish the exact shape.
            if (section.titleEn == 'JSON templates (download)')
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final JsonSourceKind kind in JsonSourceKind.values)
                      OutlinedButton.icon(
                        // Download from the repo folder on
                        // GitHub (docs/json-templates).
                        onPressed: () => urls.launchUrl(
                          Uri.parse(jsonSourceTemplateDownloadUrl(kind)),
                          mode: urls.LaunchMode.externalApplication,
                        ),
                        icon: const Icon(Icons.download_outlined),
                        label: Text(kind.templateFile),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// One guide section, in both interface languages.
class HowToUseSection {
  const HowToUseSection({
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

/// The guide content: navigation first, then one section per
/// mode (same icons as the drawer switcher), then Custom
/// Hosts, shared links and Dev Tools.
const List<HowToUseSection> howToUseSections = [
  HowToUseSection(
    icon: Icons.menu,
    titleEn: 'Modes and navigation',
    titleEs: 'Modos y navegación',
    bulletsEn: [
      'Tap a mode icon in the menu to go to that mode\'s Home.',
      'The back arrow returns to where you were before, not to '
          'Home. The menu button stays next to it, so the menu '
          'is reachable from every page.',
      'Modes only change the menu and the Home/Search pages; '
          'they never change the active source.',
      'In Settings > Modes you can turn modes off and drag '
          'them into your own order. The image, video and '
          'reading viewers are global: they are always '
          'available and cannot be turned off.',
    ],
    bulletsEs: [
      'Toca el icono de un modo en el menú para ir al Home de '
          'ese modo.',
      'La flecha atrás vuelve a donde estabas antes, no al '
          'Home. El botón de menú queda junto a ella, así el '
          'menú se alcanza desde cualquier página.',
      'Los modos solo cambian el menú y las páginas de '
          'Home/Search; nunca cambian la fuente activa.',
      'En Settings > Modes puedes desactivar modos y '
          'arrastrarlos a tu propio orden. Los visores de '
          'imagen, video y lectura son globales: siempre están '
          'disponibles y no se pueden desactivar.',
    ],
  ),
  HowToUseSection(
    icon: Icons.image,
    titleEn: 'Gallery',
    titleEs: 'Gallery',
    bulletsEn: [
      'Browse the active source: Home, Hot, Search, '
          'Favorites, Timeline, New Submissions, Subscriptions, '
          'Bookmarks, Pools, Wiki / Tags and Forum.',
      'Change source with the source switcher in the app bar; '
          'the dot on a source shows whether it loaded '
          '(green), failed (red) or has not loaded yet (amber).',
      'Tap an artist or a tag to see their uploads and '
          'options such as follow, block or subscribe.',
      'The NSFW and AI switches in the menu hide that content '
          'everywhere while they are off.',
      'Some sources sign in with a website session: sign in '
          'on the site page and tap the checkmark only when it '
          'says the session is ready to save. Nothing is saved '
          'automatically.',
    ],
    bulletsEs: [
      'Explora la fuente activa: Home, Hot, Search, '
          'Favorites, Timeline, New Submissions, Subscriptions, '
          'Bookmarks, Pools, Wiki / Tags y Forum.',
      'Cambia de fuente con el selector de fuentes de la '
          'barra superior; el puntito de una fuente dice si '
          'cargó (verde), falló (rojo) o aún no carga (ámbar).',
      'Toca un artista o un tag para ver sus subidas y '
          'opciones como seguir, bloquear o suscribirte.',
      'Los interruptores NSFW e IA del menú ocultan ese '
          'contenido en todas partes mientras están apagados.',
      'Algunas fuentes entran con sesión web: inicia sesión '
          'en la página del sitio y toca la palomita solo '
          'cuando diga que la sesión está lista para guardar. '
          'Nada se guarda automáticamente.',
    ],
  ),
  HowToUseSection(
    icon: Icons.brush,
    titleEn: 'Creator',
    titleEs: 'Creator',
    bulletsEn: [
      'Your studio: All, Commissions, Artworks, Comics, '
          'Requests, Projects, References, Finished and Submit, '
          'plus Materials, Shop Lists and '
          'Services / Subscriptions.',
      'Commission platforms lists the commission sites as '
          'manual/link entries: open the site, do the request, '
          'bid, message or payment there, and keep the record '
          'here. FluffyHoofs does not automate any platform.',
      'Folders organize sections: send items into a folder '
          'from the section tools, and open a folder to see '
          'its items and subfolders.',
      'The "+" on a post can add it to Wishlist and/or '
          'Services, which is how shop and commission posts '
          'are kept.',
    ],
    bulletsEs: [
      'Tu estudio: All, Commissions, Artworks, Comics, '
          'Requests, Projects, References, Finished y Submit, '
          'más Materials, Shop Lists y '
          'Services / Subscriptions.',
      'Commission platforms lista los sitios de comisiones '
          'como entradas manuales/con link: abre el sitio, haz '
          'ahí la request, oferta, mensaje o pago, y guarda el '
          'registro aquí. FluffyHoofs no automatiza ninguna '
          'plataforma.',
      'Las carpetas organizan las secciones: manda elementos '
          'a una carpeta desde las herramientas de la sección, '
          'y abre una carpeta para ver sus elementos y '
          'subcarpetas.',
      'El "+" de un post puede añadirlo a Wishlist y/o '
          'Services, así se guardan los posts de tiendas y '
          'comisiones.',
    ],
  ),
  HowToUseSection(
    icon: Icons.pets,
    titleEn: 'Fiction',
    titleEs: 'Fiction',
    bulletsEn: [
      'Your character gallery, by type: Fursona / Ponysona, '
          'Original Characters, Roleplay Characters and Media '
          'Characters, plus Stories / Fanfics and Lore / Wiki.',
      'A character opens like a profile: the buttons under '
          'the image switch between its columns (about, '
          'gallery, stories, linked entries and more).',
      'Characters can be written by hand or imported from a '
          'profile or fanfic source; imported stories keep '
          'their chapters, tags and cast.',
      'Timeline in this mode is the Fiction '
          'change log: what you created, edited or deleted.',
    ],
    bulletsEs: [
      'Tu galería de personajes, por tipo: Fursona / '
          'Ponysona, Original Characters, Roleplay Characters '
          'y Media Characters, más Stories / Fanfics y '
          'Lore / Wiki.',
      'Un personaje se abre como un perfil: los botones bajo '
          'la imagen cambian entre sus columnas (about, '
          'galería, historias, ligados y más).',
      'Los personajes se pueden escribir a mano o importar '
          'desde un perfil o una fuente de fanfics; las '
          'historias importadas guardan capítulos, tags y '
          'reparto.',
      'Timeline en este modo es el registro de cambios de '
          'Fiction: lo que creaste, editaste o '
          'borraste.',
    ],
  ),
  HowToUseSection(
    icon: Icons.rss_feed,
    titleEn: 'Feeds',
    titleEs: 'Feeds',
    bulletsEn: [
      'Everything you subscribe to in one place: Feeds by '
          'category, New Submissions and Timeline from every '
          'source, New Comics and FANBOX.',
      'Wiki searches the wikis generally here (not just the '
          'active source), and articles open inside the app.',
      'Feed Favorites, Feed Watch Later, Feed History and '
          'Feed Saved keep what you marked, read or downloaded '
          'for offline.',
      'The status dot on a feed source works like in Gallery: '
          'green loaded, red failed, amber not loaded yet.',
    ],
    bulletsEs: [
      'Todo lo que sigues en un solo lugar: Feeds por '
          'categoría, New Submissions y Timeline de todas las '
          'fuentes, New Comics y FANBOX.',
      'Wiki busca en las wikis en general aquí (no solo en '
          'la fuente activa), y los artículos se abren dentro '
          'de la app.',
      'Feed Favorites, Feed Watch Later, Feed History y '
          'Feed Saved guardan lo que marcaste, leíste o '
          'descargaste para offline.',
      'El puntito de estado de una fuente de feeds funciona '
          'como en Gallery: verde cargó, rojo falló, ámbar aún '
          'no carga.',
    ],
  ),
  HowToUseSection(
    icon: Icons.dns_outlined,
    titleEn: 'Custom Hosts (limited compatibility)',
    titleEs: 'Custom Hosts (compatibilidad limitada)',
    bulletsEn: [
      'Custom Hosts are sites you add yourself; they are not '
          'presets and FluffyHoofs does not recommend them. '
          'Turn on "Enable custom hosts" in Sources, then add '
          'the host or account there.',
      'Known hosts are detected when you add them and show '
          'their sign-in method. Sign-in is usually a website '
          'session: sign in on the site and save with the '
          'checkmark when it is ready, never automatically.',
      'Compatibility is limited and depends on the site: '
          'browsing, searching and opening posts may work '
          'while likes, follows, comments or uploading do '
          'not, and some hosts are guest read-only.',
      'Because FluffyHoofs reads the site pages, a site '
          'redesign can break a Custom Host until it is '
          'adapted, and sessions can expire and need '
          'reconnecting. If something fails, reconnect the '
          'host first; the error says what could not be read.',
    ],
    bulletsEs: [
      'Los Custom Hosts son sitios que añades tú; no son '
          'presets y FluffyHoofs no los recomienda. Enciende '
          '"Enable custom hosts" en Sources y añade ahí el '
          'host o la cuenta.',
      'Los hosts conocidos se detectan al añadirlos y '
          'muestran su método de inicio de sesión. Casi '
          'siempre es sesión web: inicia sesión en el sitio y '
          'guarda con la palomita cuando esté lista, nunca '
          'automáticamente.',
      'La compatibilidad es limitada y depende del sitio: '
          'explorar, buscar y abrir posts puede funcionar '
          'mientras likes, follows, comentarios o subir no, '
          'y algunos hosts son solo lectura como invitado.',
      'Como FluffyHoofs lee las páginas del sitio, un '
          'rediseño puede romper un Custom Host hasta '
          'adaptarlo, y las sesiones pueden vencer y pedir '
          'reconectar. Si algo falla, reconecta el host '
          'primero; el error dice qué no se pudo leer.',
    ],
  ),
  HowToUseSection(
    icon: Icons.share_outlined,
    titleEn: 'Shared links',
    titleEs: 'Links compartidos',
    bulletsEn: [
      'Share a link to FluffyHoofs, or open it with '
          'FluffyHoofs, and choose what to do with it: Abrir '
          'post, Importar a Stories, Importar a Characters, '
          'Importar a Materials or Añadir al feed.',
      'A post link opens in the Gallery viewer of its own '
          'source. If that source is not added yet, add the '
          'account or host first (see Custom Hosts above).',
      'A link FluffyHoofs does not recognize shows an '
          'invalid-link notice with a button back to this '
          'guide. Check that the link is the post, profile, '
          'story or feed itself, not a search or login page.',
    ],
    bulletsEs: [
      'Comparte un link a FluffyHoofs, o ábrelo con '
          'FluffyHoofs, y elige qué hacer con él: Abrir post, '
          'Importar a Stories, Importar a Characters, '
          'Importar a Materials o Añadir al feed.',
      'El link de un post se abre en el visor Gallery de su '
          'propia fuente. Si esa fuente aún no está añadida, '
          'añade primero la cuenta o el host (ver Custom '
          'Hosts arriba).',
      'Un link que FluffyHoofs no reconoce muestra un aviso '
          'de enlace no válido con un botón de vuelta a esta '
          'guía. Revisa que el link sea el post, perfil, '
          'historia o feed en sí, no una búsqueda o un login.',
    ],
  ),
  HowToUseSection(
    icon: Icons.developer_mode_outlined,
    titleEn: 'Dev Tools',
    titleEs: 'Dev Tools',
    bulletsEn: [
      'Settings > Dev Tools has the tools to experiment; '
          'the full requirements are the sections right '
          'below this one in this guide: '
          'check a host or link to see whether an adapter '
          'already exists, make pages importable by link, '
          'publish and test a custom feed, experiment with '
          'the feed and HTML testers, and copy the adapter '
          'spec template.',
      'In Dev Tools the import shortcuts stay: Gallery '
          'and Creator add accounts and custom hosts, Feeds '
          'adds a feed including a custom feed URL, and '
          'Fiction opens the fanfic and character-profile '
          'sources.',
      'The "Enable custom hosts" switch itself stays in '
          'Sources; Dev Tools only points to it, it is not '
          'duplicated there.',
      'JSON gallery builder: if your gallery page renders '
          'from a public same-host JSON, analyze the page, '
          'test the JSON and save a spec on this device '
          '(sections, detail template with {id}, listing '
          'URL). Then add the host in Sources. Nothing is '
          'integrated or recommended by the app: adding '
          'your site is your step.',
      'Requirements that make that work: https JSON with '
          'id/title/thumbnail/image/tags/category, stable '
          'detail links (?id=), listing search/category '
          'links (?q= and ?filter= open Gallery search), '
          'and an SFW/NSFW switch or NSFW tag/field so '
          'NSFW-off hiding is exact. og:title/og:image/'
          'og:description on detail pages give shared '
          'links a cover.',
      'A journal is a feed: a journal page rendered from '
          'its own JSON (journal.html fetching '
          'journal.json, entries at journal_entry.html?id=) '
          'can be pasted in Feeds > Add a feed > Add a '
          'custom feed, page or JSON. Journal ?q= search '
          'and ?tag= filter links filter that feed, and '
          'entry links open in the reader.',
      'A host with no adapter and no public JSON/feed yet '
          'cannot be read by adding it alone: publish the '
          'JSON/feed above, or someone first has to '
          'implement the adapter following those '
          'requirements.',
    ],
    bulletsEs: [
      'Settings > Dev Tools explica cómo se adapta un Custom '
          'Host a la app y qué requerimientos necesita, por '
          'modo: revisa un host o link para ver si ya existe '
          'un adaptador, haz páginas importables por link, '
          'publica y prueba una feed propia, experimenta con '
          'los probadores de feed y HTML, y copia la '
          'plantilla de especificación.',
      'En Dev Tools quedan los atajos de importación: '
          'Gallery y Creator añaden cuentas y custom hosts, '
          'Feeds añade una feed incluida una URL de feed '
          'propia, y Fiction abre las fuentes de fanfics y '
          'perfiles de personaje.',
      'El interruptor "Enable custom hosts" se queda en '
          'Sources; Dev Tools solo lo menciona, no está '
          'duplicado ahí.',
      'Constructor de galería JSON: si tu galería se '
          'renderiza desde un JSON público del mismo host, '
          'analiza la página, prueba el JSON y guarda una '
          'especificación en este dispositivo (secciones, '
          'plantilla de detalle con {id}, URL de listado). '
          'Luego añade el host en Sources. La app no '
          'integra ni recomienda nada: añadir tu sitio es '
          'tu paso.',
      'Requerimientos para que funcione: JSON https con '
          'id/title/thumbnail/image/tags/category, links '
          'de detalle estables (?id=), links de búsqueda/'
          'categoría del listado (?q= y ?filter= abren la '
          'búsqueda de Gallery), y switch SFW/NSFW o tag/'
          'campo NSFW para ocultar exacto con NSFW '
          'apagado. og:title/og:image/og:description en '
          'el detalle dan portada a los links compartidos.',
      'Un journal es una feed: una página de journal '
          'renderizada desde su propio JSON (journal.html '
          'cargando journal.json, entradas en '
          'journal_entry.html?id=) se puede pegar en '
          'Feeds > Add a feed > Add a custom feed, página '
          'o JSON. Los links ?q= de búsqueda y ?tag= de '
          'filtro del journal filtran esa feed, y las '
          'entradas abren en el lector.',
      'Un host sin adaptador y sin JSON/feed público '
          'todavía no se lee añadiéndolo solo: publica el '
          'JSON/feed de arriba, o primero alguien tiene '
          'que implementar el adaptador siguiendo esos '
          'requerimientos.',
    ],
  ),
  HowToUseSection(
    icon: Icons.download_outlined,
    titleEn: 'JSON templates (download)',
    titleEs: 'Plantillas JSON (descarga)',
    bulletsEn: [
      'Download a generic placeholder JSON for your section, '
          'replace the placeholder text with your own items, '
          'publish it on your site (https, same host as your '
          'pages) and declare it in Settings > Dev Tools. '
          'The app ships no site: adding yours is your step. '
          'Templates live in the repo folder '
          'docs/json-templates on GitHub; the buttons below '
          'download them from there.',
      'artworks.json (Gallery): id, title, category, year, '
          'thumbnail, image, description, tags, techniques, '
          'and an optional artist per item (string, list, '
          'or {name, avatar} with the artist profile image; '
          'author/creator/uploader also read) — a personal '
          'page omits it and declares one artist and their '
          'profile image for the whole gallery in Dev '
          'Tools; a multi-artist site puts it on each item, '
          'it stays selectable, and the optional Dev Tools '
          'line naming which artist is you makes Profile '
          'detect only that artist content; '
          'adult items carry the nsfw tag (or your SFW/NSFW '
          'switch filters by it). Detail pages are '
          'artwork_detail.html?id=<id>, listing search/'
          'category links are artwork.html?q= and '
          'artwork.html?filter=. Extra images in `images` '
          '(URLs or {src, alt, thumbnail}) become child '
          'posts and the item pool.',
      'journal.json (Feed): id, title, date, description, '
          'cover, tags, blocks (text/image), draft and nsfw. '
          'Entries open at journal_entry.html?id=<id>; paste '
          'journal.html or journal.json in Feeds > Add a '
          'feed > Add a custom feed.',
      'stories.json (Fanfics): id, title, author, rating, '
          'status, synopsis, cover, tags and chapters with '
          'text or html. Saved in Dev Tools as a Fanfics JSON '
          'source, it joins fanfic search (title/author/tag) '
          'and imports with chapters.',
      'characters.json (Characters): id, name, species, '
          'description, avatar, images, tags, franchise, '
          'creator, nsfw. Saved as a Characters JSON source, '
          'it appears in Characters sources to search and '
          'import profiles.',
      'wiki.json (Wiki / lore): id, title, summary, cover, '
          'tags and html or text body. Saved as a Wiki JSON '
          'source, it joins the wiki search and articles '
          'open in the reader. A MediaWiki site instead only '
          'needs its api.php added as a custom wiki.',
      'products.json (Shop / materials): id, title, '
          'provider, price, currency, image, description, '
          'tags, nsfw — the shape Materials/Services/Wishlist '
          'import by link reads.',
      'Every kind follows the same rules: public https JSON '
          'on your host, stable detail links with ?id=, '
          'listing ?q= search / ?filter= category / ?tag= tag / ?artist= artist links, an NSFW signal '
          'per item, and og:title/og:image/og:description '
          'on detail pages for shared links.',
    ],
    bulletsEs: [
      'Descarga un JSON genérico con textos placeholder para '
          'tu sección, reemplaza el placeholder por tus '
          'items, publícalo en tu sitio (https, mismo host '
          'que tus páginas) y decláralo en Settings > Dev '
          'Tools. La app no trae ningún sitio: añadir el '
          'tuyo es tu paso. Las plantillas viven en la '
          'carpeta docs/json-templates del repo en GitHub; '
          'los botones de abajo las descargan desde ahí.',
      'artworks.json (Gallery): id, title, category, year, '
          'thumbnail, image, description, tags, techniques, '
          'and an optional artist per item (string, list, '
          'or {name, avatar} with the artist profile image; '
          'author/creator/uploader also read) — a personal '
          'page omits it and declares one artist and their '
          'profile image for the whole gallery in Dev '
          'Tools; a multi-artist site puts it on each item, '
          'it stays selectable, and the optional Dev Tools '
          'line naming which artist is you makes Profile '
          'detect only that artist content; '
          'los items adultos llevan el tag nsfw (o tu '
          'switch SFW/NSFW filtra por él). El detalle es '
          'artwork_detail.html?id=<id> y los links de '
          'búsqueda/categoría son artwork.html?q= y '
          'artwork.html?filter=. Las imágenes extra en '
          '`images` (URLs u objetos {src, alt, thumbnail}) '
          'se vuelven posts child y el pool del item.',
      'journal.json (Feed): id, title, date, description, '
          'cover, tags, blocks (text/image), draft y nsfw. '
          'Las entradas abren en journal_entry.html?id=<id>; '
          'pega journal.html o journal.json en Feeds > Add '
          'a feed > Add a custom feed.',
      'stories.json (Fanfics): id, title, author, rating, '
          'status, synopsis, cover, tags y chapters con '
          'text o html. Guardado en Dev Tools como fuente '
          'JSON de Fanfics, entra al buscador de fanfics '
          '(título/autor/tag) e importa con capítulos.',
      'characters.json (Characters): id, name, species, '
          'description, avatar, images, tags, franchise, '
          'creator, nsfw. Guardado como fuente JSON de '
          'Characters, aparece en Characters sources para '
          'buscar e importar perfiles.',
      'wiki.json (Wiki / lore): id, title, summary, cover, '
          'tags y cuerpo html o text. Guardado como fuente '
          'JSON de Wiki, entra al buscador de wikis y los '
          'artículos abren en el lector. Un sitio MediaWiki '
          'en cambio solo necesita su api.php como wiki '
          'propia.',
      'products.json (Shop / materials): id, title, '
          'provider, price, currency, image, description, '
          'tags, nsfw — la forma que lee importar por link '
          'en Materials/Services/Wishlist.',
      'Todo tipo sigue las mismas reglas: JSON https '
          'público en tu host, links de detalle estables '
          'con ?id=, links de listado ?q= búsqueda / ?filter= categoría / ?tag= tag / ?artist= artista, '
          'señal NSFW por item, y og:title/og:image/'
          'og:description en el detalle para links '
          'compartidos.',
    ],
  ),
  // §266: full requirements moved from Dev Tools.
  ...devToolsRequirementSections,
];

/// §266: full Custom Host requirements (shared rules and
/// per-mode adapters), moved out of Dev Tools; Dev Tools
/// links straight to the first of these sections.
const List<HowToUseSection> devToolsRequirementSections = [
  HowToUseSection(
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
  HowToUseSection(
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
  HowToUseSection(
    icon: Icons.link_outlined,
    titleEn: 'Make your pages importable by link',
    titleEs: 'Haz tus páginas importables por link',
    bulletsEn: [
      'Import by link works when the app can tell what a '
          'shared URL is. Give each kind its own stable URL '
          'pattern: post/detail, artist profile, search, '
          'story/chapter and feed. The checker in Settings > Dev Tools reports '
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
  HowToUseSection(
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
          'feed tester in Settings > Dev Tools (title, items, covers and media '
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
          'en el probador de feeds de Settings > Dev Tools (título, items, '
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
  HowToUseSection(
    icon: Icons.science_outlined,
    titleEn: 'Experiment with the app',
    titleEs: 'Experimentar con la app',
    bulletsEn: [
      'Host/link checker (Settings > Dev Tools): paste any host or link and '
          'see the adapter, sign-in method, category and link '
          'kind the app itself resolves. Nothing is saved.',
      'Feed tester (Settings > Dev Tools): fetch a feed URL through the '
          'same client Feeds uses and inspect title, items, '
          'dates, tags, covers and media before subscribing.',
      'HTML tester (Settings > Dev Tools): paste listing/detail HTML '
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
      'Revisor de host/link (Settings > Dev Tools): pega cualquier host o '
          'link y ve el adaptador, método de sesión, categoría '
          'y tipo de link que la propia app resuelve. Nada se '
          'guarda.',
      'Probador de feeds (Settings > Dev Tools): trae una URL de feed con '
          'el mismo cliente que usa Feeds e inspecciona '
          'título, items, fechas, tags, portadas y media antes '
          'de suscribirte.',
      'Probador HTML (Settings > Dev Tools): pega HTML de listado/detalle '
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
  HowToUseSection(
    icon: Icons.favorite_border,
    titleEn: 'Sign-in, likes, Follows and Favourites (Dev Tools)',
    titleEs: 'Inicio de sesión, likes, Follows y Favourites (Dev Tools)',
    bulletsEn: [
      'Optional: a personal page with no accounts or likes '
          'declares nothing and stays guest read-only. Likes '
          'need a real account system on your site first: '
          'users, a login page and a session cookie the '
          'browser keeps after signing in.',
      'Declare in Dev Tools: login URL (https, same host; '
          'the session capture opens there and saving stays '
          'manual with the lit check), like endpoint '
          'template with {id} (the stable JSON item id) and '
          'optionally an unlike endpoint and a CSRF token '
          'URL.',
      'Endpoint contract: POST like / DELETE unlike (or '
          'POST the unlike endpoint), JSON body {"id": ..., '
          '"liked": true|false}, session cookie only to your '
          'host. It must be idempotent (liking twice = one '
          'like), answer 401/403 when signed out, and may '
          'reply JSON {"liked": ..., "likes": n} to confirm.',
      'CSRF: if your site needs it, serve a same-host URL '
          'returning {"csrfToken": "..."} for the signed-in '
          'session; the app sends it back as X-CSRF-Token. '
          'Never put tokens or passwords in the JSON or the '
          'spec; the app never asks for the password.',
      'Like state: personalize the gallery JSON for the '
          'signed-in session (the app sends its cookie on '
          'the JSON read) with per-item "liked": true|false '
          'and "likes": count. Guest JSON omits liked. A '
          'favorites listing (your JSON filtered to liked '
          'items) is recommended so favorites sync.',
      'Choose the sign-in in Dev Tools: none (guest), '
          'website session, API key, Personal Access Token '
          '(PAT) or OAuth — website session may combine '
          'with one of the others. Secrets are entered in '
          'Edit account, stay on this device, go only to '
          'your host and are never exported with the spec.',
      'API key: declare the header name (default '
          'X-API-Key) or a query parameter instead. PAT: '
          'declare header + prefix (default Authorization: '
          'Bearer <pat>). The user pastes their own key/token '
          'in Edit account; never their password.',
      'OAuth: authorization-code + PKCE (S256), public '
          'client only — there is no client-secret field. '
          'Declare authorization/token URLs (https, your '
          'host), client ID and scopes, and register redirect '
          'fluffyhoof://oauth/custom/<your-host> on the '
          'provider. Optional userinfo URL returns '
          'username/name/login/handle.',
      'Account sections exist only when you assign them: '
          'Favourites endpoint, Follows endpoint, Follow/'
          'Unfollow endpoints and Post Updates endpoint are '
          'optional templates with {username}, {page} and '
          '{artist}. Empty = that section/button does not '
          'exist. Read-only sources show no Profile, '
          'Favourites or Follows/Post/Comic Updates block.',
      'Favourites and Post Updates endpoints return GET '
          'JSON in the same item shape as the gallery. The '
          'Follows endpoint returns a list of names or '
          '{name, avatar} objects (or {follows: [...]}). '
          'Follow is POST, unfollow DELETE (or POST its own '
          'endpoint), JSON body {"artist": ..., '
          '"following": true|false}; reply {"following": ...} '
          'to confirm.',
      'Safety: rate-limit the endpoint, check the session '
          'owns the like (one row per user+item), and keep '
          'writes same-host https. Without all of this the '
          'source honestly stays read-only.',
    ],
    bulletsEs: [
      'Opcional: una página personal sin cuentas ni likes '
          'no declara nada y queda guest de solo lectura. '
          'Los likes necesitan primero un sistema real de '
          'cuentas en tu sitio: usuarios, página de login y '
          'una cookie de sesión que el navegador conserve '
          'tras iniciar sesión.',
      'Declara en Dev Tools: URL de login (https, mismo '
          'host; la captura de sesión abre ahí y guardar '
          'sigue manual con la palomita encendida), '
          'plantilla de endpoint de like con {id} (el id '
          'estable del item JSON) y opcionalmente endpoint '
          'de unlike y URL de token CSRF.',
      'Contrato del endpoint: POST like / DELETE unlike '
          '(o POST al endpoint de unlike), cuerpo JSON '
          '{"id": ..., "liked": true|false}, cookie de '
          'sesión solo a tu host. Debe ser idempotente '
          '(like dos veces = un like), responder 401/403 sin '
          'sesión, y puede responder JSON {"liked": ..., '
          '"likes": n} para confirmar.',
      'CSRF: si tu sitio lo necesita, sirve una URL del '
          'mismo host que devuelva {"csrfToken": "..."} para '
          'la sesión firmada; la app lo devuelve como '
          'X-CSRF-Token. Nunca pongas tokens ni contraseñas '
          'en el JSON ni en la especificación; la app nunca '
          'pide la contraseña.',
      'Estado del like: personaliza el JSON de galería '
          'para la sesión firmada (la app manda su cookie al '
          'leer el JSON) con "liked": true|false y "likes": '
          'conteo por item. El JSON guest omite liked. Se '
          'recomienda un listado de favoritos (tu JSON '
          'filtrado a items con like) para sincronizar.',
      'Escoge el inicio de sesión en Dev Tools: ninguno '
          '(guest), sesión web, API key, Personal Access '
          'Token (PAT) u OAuth — la sesión web puede '
          'combinarse con uno de los otros. Los secretos se '
          'escriben en Edit account, quedan en este '
          'dispositivo, van solo a tu host y nunca se '
          'exportan con la especificación.',
      'API key: declara el nombre del header (por '
          'defecto X-API-Key) o un parámetro query. PAT: '
          'declara header + prefijo (por defecto '
          'Authorization: Bearer <pat>). El usuario pega su '
          'propia key/token en Edit account; nunca su '
          'contraseña.',
      'OAuth: authorization-code + PKCE (S256), solo '
          'cliente público — no hay campo de client secret. '
          'Declara URLs de autorización/token (https, tu '
          'host), client ID y scopes, y registra el redirect '
          'fluffyhoof://oauth/custom/<tu-host> en el '
          'proveedor. La URL userinfo opcional devuelve '
          'username/name/login/handle.',
      'Las secciones de cuenta existen solo si las '
          'asignas: endpoints de Favourites, Follows, '
          'Follow/Unfollow y Post Updates son plantillas '
          'opcionales con {username}, {page} y {artist}. '
          'Vacío = esa sección/botón no existe. Las fuentes '
          'de solo lectura no muestran Profile, Favourites '
          'ni el bloque Follows/Post/Comic Updates.',
      'Favourites y Post Updates devuelven JSON GET con '
          'la misma forma de item que la galería. Follows '
          'devuelve lista de nombres u objetos {name, '
          'avatar} (o {follows: [...]}). Follow es POST, '
          'unfollow DELETE (o POST a su endpoint), cuerpo '
          'JSON {"artist": ..., "following": true|false}; '
          'responde {"following": ...} para confirmar.',
      'Seguridad: limita la tasa del endpoint, verifica '
          'que la sesión sea dueña del like (una fila por '
          'usuario+item) y mantén las escrituras https en '
          'el mismo host. Sin todo esto, la fuente queda '
          'honestamente de solo lectura.',
    ],
  ),
  HowToUseSection(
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
          '(no raw markup); EPUB imports content, PDF attaches '
          'and opens in the in-app PDF viewer.',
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
          'EPUB importa contenido; el PDF se adjunta y se abre '
          'en el visualizador PDF de la app.',
      'Importar respeta la marca NSFW: los characters de una '
          'fuente adulta importan marcados NSFW, y con NSFW '
          'apagado la importación pregunta antes de seguir.',
      'Las sesiones siguen la misma regla que Gallery: website '
          'session capturada a mano, guardada solo con la '
          'palomita encendida, cookies solo para ese host.',
    ],
  ),
  HowToUseSection(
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

/// The mode a guide section belongs to, for the per-mode
/// sections; null for the general ones. Kept beside the
/// content so a renamed mode cannot drift from its guide.
DrawerMode? howToUseModeFor(HowToUseSection section) =>
    switch (section.titleEn) {
      'Gallery' => DrawerMode.viewer,
      'Manga / Series' => DrawerMode.manga,
      'Creator' => DrawerMode.creator,
      'Fiction' => DrawerMode.characters,
      'Feeds' => DrawerMode.feeds,
      'Multimedia' => DrawerMode.multimedia,
      'Streaming' => DrawerMode.streaming,
      _ => null,
    };
