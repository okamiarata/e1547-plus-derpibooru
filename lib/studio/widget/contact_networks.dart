import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

/// The icon for a social network, used everywhere a method or a
/// network is shown (the "Add method" dropdown, the method rows
/// in the editor and on the detail page): the same icon in every
/// place, so a network is recognisable at a glance.
///
/// Brand icons come from `font_awesome_flutter` where they exist
/// (Telegram, Instagram, X/Twitter, Discord, Facebook, Bluesky,
/// Mastodon, WhatsApp, Pixiv). FurAffinity and Barq have NO brand icon in
/// Font Awesome, so both share ONE consistent fallback: the solid
/// paw — both are furry sites, and one fallback keeps the list
/// looking uniform instead of two different stand-ins. Unknown
/// networks (including "Other") fall back to the generic social
/// icon the methods used before.
///
/// A widget, not an [IconData]: Font Awesome's [FaIconData] is
/// not an [IconData], so brand icons render through [FaIcon] and
/// the generic ones through [Icon].
Widget networkIcon(String? network, {double? size}) {
  final String name = (network ?? '').toLowerCase();
  final FaIconData? brand = switch (name) {
    String _ when name.contains('telegram') => FontAwesomeIcons.telegram,
    String _ when name.contains('instagram') => FontAwesomeIcons.instagram,
    String _
        when name.contains('twitter') || name == 'x' || name.startsWith('x ') =>
      FontAwesomeIcons.xTwitter,
    String _ when name.contains('discord') => FontAwesomeIcons.discord,
    String _ when name.contains('facebook') => FontAwesomeIcons.facebook,
    String _ when name.contains('bluesky') => FontAwesomeIcons.bluesky,
    String _ when name.contains('mastodon') => FontAwesomeIcons.mastodon,
    String _ when name.contains('whatsapp') => FontAwesomeIcons.whatsapp,
    String _ when name.contains('pixiv') => FontAwesomeIcons.pixiv,
    String _ when name.contains('reddit') => FontAwesomeIcons.reddit,
    String _ when name.contains('furaffinity') || name.contains('barq') =>
      FontAwesomeIcons.paw,
    _ => null,
  };
  if (brand != null) return FaIcon(brand, size: size);
  return Icon(Icons.alternate_email, size: size);
}

/// The icon for one way to reach a contact: the network's icon
/// for social methods, the mail / phone icon otherwise. Shared by
/// the editor's method rows and the detail page's method rows.
Widget contactMethodIcon(ContactMethodEntry method, {double? size}) =>
    switch (method.type) {
      ContactMethod.social => networkIcon(method.network, size: size),
      ContactMethod.email => Icon(Icons.email, size: size),
      ContactMethod.phone => Icon(Icons.phone, size: size),
    };

// ------------------------------------------------------------ artist pages

/// The hosts whose artist pages the gallery can open, mirroring
/// the host sets in `lib/studio/data/links.dart` (Philomena and
/// the e621 family there, FurAffinity here).
const Set<String> _philomenaArtistHosts = {
  'derpibooru.org',
  'furbooru.org',
  'ponybooru.org',
  'tantabus.ai',
};

const Set<String> _e621ArtistHosts = {'e621.net', 'e926.net', 'blep.art'};

String _bareHost(String host) {
  String name = host.trim().toLowerCase();
  for (final String prefix in const ['www.', 'old.', 'm.', 'np.', 'sh.']) {
    if (name.startsWith(prefix)) {
      name = name.substring(prefix.length);
      break;
    }
  }
  return name;
}

/// The in-app gallery search for one of an artist's art pages, or
/// null when [url] is not an artist page on a supported source.
///
/// Per-host mapping (the browser is the fallback when a URL cannot
/// be mapped — see [openArtistPage]):
/// - Derpibooru / Philomena (`derpibooru.org`, `furbooru.org`,
///   `ponybooru.org`, `tantabus.ai`): `/profiles/<name>` or a
///   search URL carrying `artist:<name>` → the `artist:<name>`
///   search (Philomena keeps `artist:`, not `uploader:`).
/// - e621 family (`e621.net`, `e926.net`, `blep.art`):
///   `/artists/<name>` or a posts URL carrying `artist:<name>` →
///   the `artist:<name>` search.
/// - FurAffinity (`furaffinity.net`): `/user/<name>` → the
///   `uploader:<name>` search (the FA adapter translates
///   `uploader:` to `@username`, same as the published-works
///   uploader search).
/// - Bluesky (`bsky.app`): `/profile/<handle>` → the
///   `user:<handle>` author feed (the handle keeps its dots).
/// - Pixiv (`pixiv.net`): `/users/<id>` (optional locale prefix)
///   → the `user:<id>` author works search.
///
/// Post links (`…/images/<id>`, `…/posts/<id>`, `…/view/<id>`)
/// are NOT artist pages and return null — the caller opens those
/// through the shared post resolver instead.
({String host, String artist, String searchTags})? artistPageGalleryTarget(
  String url,
) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  if (parsePublishedPostUrl(url) != null) return null;
  final String host = _bareHost(uri.host);
  final List<String> segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  String? artist;
  String Function(String name)? tagsFor;
  if (_philomenaArtistHosts.contains(host)) {
    tagsFor = (name) => 'artist:$name';
    if (segments.length >= 2 && segments[0] == 'profiles') {
      artist = Uri.decodeComponent(segments[1]);
    } else if (segments.isNotEmpty && segments[0] == 'search') {
      artist = _artistToken(uri.queryParameters['q']);
    }
  } else if (_e621ArtistHosts.contains(host)) {
    tagsFor = (name) => 'artist:$name';
    if (segments.length >= 2 && segments[0] == 'artists') {
      artist = Uri.decodeComponent(segments[1]);
    } else if (segments.isNotEmpty && segments[0] == 'posts') {
      artist = _artistToken(uri.queryParameters['tags']);
    }
  } else if (host == 'furaffinity.net') {
    tagsFor = (name) => 'uploader:$name';
    if (segments.length >= 2 && segments[0] == 'user') {
      artist = Uri.decodeComponent(segments[1]);
    }
  } else if (host == 'bsky.app') {
    tagsFor = (name) => 'user:$name';
    if (segments.length >= 2 && segments[0] == 'profile') {
      artist = Uri.decodeComponent(segments[1]);
    }
  } else if (host == 'reddit.com') {
    tagsFor = (name) => 'user:$name';
    if (segments.length >= 2 && (segments[0] == 'user' || segments[0] == 'u')) {
      artist = Uri.decodeComponent(segments[1]);
    }
  } else if (host == 'anthro.art') {
    tagsFor = (name) => 'user:$name';
    final AnthroArtLink? parsed = parseAnthroArtLink(url);
    if (parsed != null && parsed.kind == 'user') {
      artist = parsed.username;
    }
  } else if (host == 'db.fursuit.me') {
    tagsFor = (name) => 'user:$name';
    final FursuitDbLink? parsed = parseFursuitDbLink(url);
    if (parsed != null && parsed.kind == 'user') {
      artist = parsed.username;
    }
  } else if (host == 'wilddream.net' || host == 'static.zjuapa.com') {
    tagsFor = (name) => 'user:$name';
    final WildDreamLink? parsed = parseWildDreamLink(url);
    if (parsed != null && parsed.kind == 'user') {
      artist = parsed.username;
    }
  } else if (host == 'sofurry.com') {
    tagsFor = (name) => 'user:$name';
    final SoFurryLink? parsed = parseSoFurryLink(url);
    if (parsed != null && parsed.kind == 'user') {
      artist = parsed.handle;
    }
  } else if (host == 'tailspace.com') {
    tagsFor = (name) => 'user:$name';
    final TailspaceLink? parsed = parseTailspaceLink(url);
    if (parsed != null && parsed.kind == 'artist') {
      artist = parsed.username;
    }
  } else if (host == 'pixiv.net') {
    tagsFor = (name) => 'user:$name';
    final List<String> pixivSegments =
        segments.length >= 3 &&
            RegExp(r'^[a-z]{2}(-[a-z]{2})?$').hasMatch(segments.first)
        ? segments.sublist(1)
        : segments;
    if (pixivSegments.length >= 2 &&
        pixivSegments[0] == 'users' &&
        int.tryParse(pixivSegments[1]) != null) {
      artist = pixivSegments[1];
    }
  } else {
    return null;
  }
  if (artist == null || artist.trim().isEmpty) {
    return null;
  }
  final String name = artist.trim().replaceAll(' ', '_');
  return (host: host, artist: name, searchTags: tagsFor(name));
}

/// The `artist:<name>` token inside a search query (`q=` on
/// Philomena, `tags=` on e621), or null when there is none.
String? _artistToken(String? query) {
  if (query == null || query.isEmpty) return null;
  final RegExpMatch? match = RegExp(r'artist:([^\s,]+)').firstMatch(query);
  return match?.group(1);
}

/// Opens one of an artist's art pages: a sheet offering "Open in
/// gallery" (when the URL maps to a gallery search or a post —
/// see [artistPageGalleryTarget]) and "Open in browser". The
/// browser is the fallback when the URL cannot be mapped at all.
Future<void> openArtistPage(BuildContext context, String url) async {
  final String trimmed = url.trim();
  final ({String host, String artist, String searchTags})? target =
      artistPageGalleryTarget(trimmed);
  final bool isPost = parsePublishedPostUrl(trimmed) != null;
  if (target == null && !isPost) {
    await _launchOrCopy(context, trimmed);
    return;
  }
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.grid_view),
            title: const Text('Open in gallery'),
            subtitle: Text(
              isPost
                  ? 'Opens the post in the gallery'
                  : 'Opens ${target!.artist} on ${target.host} in the gallery',
            ),
            onTap: () async {
              Navigator.of(context).pop();
              if (isPost) {
                await _openPostInGallery(context, trimmed);
              } else {
                await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) => ArtistGalleryPage(
                      host: target!.host,
                      artist: target.artist,
                      searchTags: target.searchTags,
                      pageUrl: trimmed,
                    ),
                  ),
                );
              }
            },
          ),
          ListTile(
            leading: const Icon(Icons.open_in_new),
            title: const Text('Open in browser'),
            subtitle: const Text('Opens the page on the site'),
            onTap: () async {
              Navigator.of(context).pop();
              await _launchOrCopy(context, trimmed);
            },
          ),
        ],
      ),
    ),
  );
}

/// Resolves a post link through the shared resolver and opens it
/// in the gallery detail; a failure falls back to the browser so
/// the tap never silently does nothing.
Future<void> _openPostInGallery(BuildContext context, String url) async {
  final PublicationLinkResolution resolution = await resolvePublicationLink(
    url,
    furAffinityCookie: await _faCookie(context),
  );
  if (!context.mounted) return;
  if (resolution is PublicationLinkResolved) {
    pushResolvedPostDetail(context, resolution.post);
    return;
  }
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(
      content: Text(
        'Could not open that post in the gallery — opening it in the browser instead.',
      ),
    ),
  );
  await _launchOrCopy(context, url);
}

/// The stored FurAffinity session cookies, for the post-link
/// resolutions that need them (see [furAffinitySessionCookie]).
Future<String?> _faCookie(BuildContext context) async {
  try {
    return await furAffinitySessionCookie(context);
  } on Object {
    return null;
  }
}

Future<void> _launchOrCopy(BuildContext context, String url) async {
  try {
    await launch(url);
  } on Object catch (_) {
    if (!context.mounted) return;
    await Clipboard.setData(ClipboardData(text: url));
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Link copied')));
  }
}

/// The in-app gallery for one artist page: the artist's posts on
/// the source the page belongs to, as a normal gallery search
/// ([PostsPage] with the target's search tags).
///
/// The search runs on the SAVED identity for that host (built the
/// same way the published-works sections build a client for an
/// identity other than the active one — see
/// `_createClientForIdentity` in `published.dart`): the artist's
/// page may live on a source that is not the active one, and the
/// gallery search has to run against the right host. When no
/// identity is configured for the host, the page says so and
/// offers the browser instead of searching the wrong source.
class ArtistGalleryPage extends StatefulWidget {
  const ArtistGalleryPage({
    super.key,
    required this.host,
    required this.artist,
    required this.searchTags,
    required this.pageUrl,
  });

  /// The bare host of the artist page (e.g. `derpibooru.org`).
  final String host;

  /// The artist name, as used in the search tags.
  final String artist;

  /// The gallery search tags (see [artistPageGalleryTarget]).
  final String searchTags;

  /// The artist page URL, for the browser fallback.
  final String pageUrl;

  @override
  State<ArtistGalleryPage> createState() => _ArtistGalleryPageState();
}

typedef _ArtistGalleryClient = ({TraitsClient traits, Client client});

class _ArtistGalleryPageState extends State<ArtistGalleryPage> {
  late final Future<_ArtistGalleryClient?> _clientFuture = _loadClient();

  _ArtistGalleryClient? _loaded;

  Future<_ArtistGalleryClient?> _loadClient() async {
    final List<Identity> allIdentities = await context
        .read<IdentityClient>()
        .all();
    if (!mounted) return null;
    Identity? match;
    for (final Identity candidate in allIdentities) {
      final String candidateHost = _bareHost(
        Uri.tryParse(candidate.host)?.host ?? candidate.host,
      );
      if (candidateHost == widget.host) {
        match = candidate;
        break;
      }
    }
    if (match == null) return null;
    final Identity identity = match;
    final AppStorage storage = context.read<AppStorage>();
    final IdentityClient identityClient = context.read<IdentityClient>();
    final ClientFactory factory = context.read<ClientFactory>();
    final TraitsClient traits = TraitsClient(
      database: storage.sqlite,
      onCreate: (int id) async {
        final Identity? found = await identityClient.getOrNull(id);
        if (found == null) return null;
        return factory.createDefaultTraits(found);
      },
    );
    try {
      await traits.activate(identity.id);
      final Client client = factory.create(
        ClientConfig(
          identity: identity,
          traits: traits.notifier,
          storage: storage,
          onHeadersChanged: (Map<String, String> headers) async {
            final Identity? current = await identityClient.getOrNull(
              identity.id,
            );
            if (current != null) {
              await identityClient.replace(current.copyWith(headers: headers));
            }
          },
        ),
      );
      final _ArtistGalleryClient loaded = (traits: traits, client: client);
      _loaded = loaded;
      return loaded;
    } catch (_) {
      traits.dispose();
      rethrow;
    }
  }

  @override
  void dispose() {
    _loaded?.client.dispose();
    _loaded?.traits.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_ArtistGalleryClient?>(
      future: _clientFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Scaffold(
            appBar: TransparentAppBar(
              child: DefaultAppBar(title: Text(widget.artist)),
            ),
            drawer: const RouterDrawer(),
            body: const Center(child: HexagonalLoadingIndicator()),
          );
        }
        if (snapshot.hasError || snapshot.data == null) {
          return Scaffold(
            appBar: TransparentAppBar(
              child: DefaultAppBar(title: Text(widget.artist)),
            ),
            // Sections keep the menu button: the drawer lives on
            // this page too.
            drawer: const RouterDrawer(),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.cloud_off, size: 48),
                    const SizedBox(height: 16),
                    Text(
                      'No source configured for ${widget.host}',
                      style: Theme.of(context).textTheme.titleLarge,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Add that source in the gallery first, or open '
                      'the page in the browser.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: () => _launchOrCopy(context, widget.pageUrl),
                      icon: const Icon(Icons.open_in_new),
                      label: const Text('Open in browser'),
                    ),
                  ],
                ),
              ),
            ),
          );
        }
        final _ArtistGalleryClient loaded = snapshot.data!;
        return Provider<Client>.value(
          value: loaded.client,
          child: PostsPage(params: PostParams(tags: widget.searchTags)),
        );
      },
    );
  }
}
