// Guide bullets are long prose split across lines.
// ignore_for_file: no_adjacent_strings_in_list

import 'package:e1547/app/data/drawer_mode.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// Task 8: "How to use?" — the in-app guide, opened from the
/// drawer (help icon, every mode) and from the invalid
/// shared-link notice. One guide per mode plus the parts that
/// are not obvious from the menu alone: mode navigation,
/// Custom Hosts and their limited compatibility, links shared
/// into FluffyHoof, and Dev Tools.
///
/// Strings follow [Settings.interfaceLanguage] (en/es), like
/// Dev Tools; the rest of the app is not translated yet and
/// this page does not claim otherwise.
class HowToUsePage extends StatelessWidget {
  const HowToUsePage({super.key});

  @override
  Widget build(BuildContext context) {
    final Settings settings = context.watch<Settings>();
    return ValueListenableBuilder<String>(
      valueListenable: settings.interfaceLanguage,
      builder: (context, language, child) {
        final bool es = settings.normalizedInterfaceLanguage == 'es';
        return Scaffold(
          appBar: const DefaultAppBar(title: Text('How to use?')),
          // Sections keep the menu button: the drawer lives on
          // this page, in every mode.
          drawer: const RouterDrawer(),
          body: LimitedWidthLayout.builder(
            builder: (context) => ListView(
              primary: true,
              padding: defaultActionListPadding.add(
                LimitedWidthLayout.of(context).padding,
              ),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: Text(
                    es
                        ? 'FluffyHoof tiene cuatro modos. El nombre '
                              'del modo actual va sobre los iconos del '
                              'menú, en el color de acento. Esta guía '
                              'explica cada modo y las partes que no se '
                              'ven solo con el menú.'
                        : 'FluffyHoof has four modes. The current '
                              'mode name sits above the menu icons, in '
                              'the accent color. This guide explains '
                              'each mode and the parts the menu alone '
                              'does not show.',
                  ),
                ),
                for (final HowToUseSection section in howToUseSections)
                  _GuideCard(section: section, es: es),
                const SizedBox(height: 16),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _GuideCard extends StatelessWidget {
  const _GuideCard({required this.section, required this.es});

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
          'here. FluffyHoof does not automate any platform.',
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
          'registro aquí. FluffyHoof no automatiza ninguna '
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
          'presets and FluffyHoof does not recommend them. '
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
      'Because FluffyHoof reads the site pages, a site '
          'redesign can break a Custom Host until it is '
          'adapted, and sessions can expire and need '
          'reconnecting. If something fails, reconnect the '
          'host first; the error says what could not be read.',
    ],
    bulletsEs: [
      'Los Custom Hosts son sitios que añades tú; no son '
          'presets y FluffyHoof no los recomienda. Enciende '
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
      'Como FluffyHoof lee las páginas del sitio, un '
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
      'Share a link to FluffyHoof, or open it with '
          'FluffyHoof, and choose what to do with it: Abrir '
          'post, Importar a Stories, Importar a Characters, '
          'Importar a Materials or Añadir al feed.',
      'A post link opens in the Gallery viewer of its own '
          'source. If that source is not added yet, add the '
          'account or host first (see Custom Hosts above).',
      'A link FluffyHoof does not recognize shows an '
          'invalid-link notice with a button back to this '
          'guide. Check that the link is the post, profile, '
          'story or feed itself, not a search or login page.',
    ],
    bulletsEs: [
      'Comparte un link a FluffyHoof, o ábrelo con '
          'FluffyHoof, y elige qué hacer con él: Abrir post, '
          'Importar a Stories, Importar a Characters, '
          'Importar a Materials o Añadir al feed.',
      'El link de un post se abre en el visor Gallery de su '
          'propia fuente. Si esa fuente aún no está añadida, '
          'añade primero la cuenta o el host (ver Custom '
          'Hosts arriba).',
      'Un link que FluffyHoof no reconoce muestra un aviso '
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
      'Settings > Dev Tools explains how a Custom Host is '
          'adapted to the app and what it requires, per mode: '
          'check a host or link to see whether an adapter '
          'already exists, make pages importable by link, '
          'publish and test a custom feed, experiment with '
          'the feed and HTML testers, and copy the adapter '
          'spec template.',
      'Below the guide, the import shortcuts stay: Gallery '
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
          'its own JSON (journal2.html fetching '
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
      'Debajo de la guía quedan los atajos de importación: '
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
          'renderizada desde su propio JSON (journal2.html '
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
];

/// The mode a guide section belongs to, for the per-mode
/// sections; null for the general ones. Kept beside the
/// content so a renamed mode cannot drift from its guide.
DrawerMode? howToUseModeFor(HowToUseSection section) =>
    switch (section.titleEn) {
      'Gallery' => DrawerMode.viewer,
      'Creator' => DrawerMode.creator,
      'Fiction' => DrawerMode.characters,
      'Feeds' => DrawerMode.feeds,
      _ => null,
    };
