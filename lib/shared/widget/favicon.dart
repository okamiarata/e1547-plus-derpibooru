import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/user/widget/avatar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// §296/§318: built-in sources whose real favicon is not
/// bundled (WikiFur answered 403 from the VM; Fanlore was
/// added §214 without one; Fimfiction serves its icon from
/// static.fimfiction.net, so /favicon.ico on www fails and
/// left the generic book in Fanfic sources) load it from
/// the site itself — never the generic globe/book. Scoped
/// to these known hosts only, so arbitrary linked URLs do
/// not ping their hosts for an icon. Every SiteFavicon
/// surface (fanfic selector/button, cards, Feeds,
/// Downloads, Journal/Notes links, source lists) shares
/// this map.
const Map<String, List<String>> networkFaviconCandidates = {
  'en.wikifur.com': [
    'https://en.wikifur.com/favicon.png',
    'https://en.wikifur.com/favicon.ico',
  ],
  'es.wikifur.com': [
    'https://es.wikifur.com/favicon.png',
    'https://es.wikifur.com/favicon.ico',
    'https://en.wikifur.com/favicon.png',
  ],
  'wikifur.com': [
    'https://en.wikifur.com/favicon.png',
    'https://en.wikifur.com/favicon.ico',
  ],
  'fimfiction.net': [
    'https://static.fimfiction.net/images/favicon.png?9',
    'https://www.fimfiction.net/favicon.ico',
  ],
  'www.fimfiction.net': [
    'https://static.fimfiction.net/images/favicon.png?9',
    'https://www.fimfiction.net/favicon.ico',
  ],
  'static.fimfiction.net': [
    'https://static.fimfiction.net/images/favicon.png?9',
  ],
  // §678 Yerf VCL: no bundled icon could be fetched from
  // the VM (Cloudflare), so the site's own favicon loads
  // on device before the hexagon placeholder.
  'vcl.yerf.org': [
    'https://vcl.yerf.org/favicon.ico',
    'https://vcl.yerf.org/favicon.png',
    'https://vcl.yerf.org/apple-touch-icon.png',
  ],
  'fanlore.org': [
    'https://fanlore.org/favicon.ico',
    'https://fanlore.org/apple-touch-icon.png',
    'https://fanlore.org/w/favicon.ico',
  ],
};

class SiteFavicon extends StatelessWidget {
  const SiteFavicon({
    super.key,
    required this.url,
    this.size = 20,
    this.networkFallback = false,
  });

  final String url;
  final double size;

  /// §677: preset/source surfaces (Streaming Hanime,
  /// HentaiLa, Kick, Nextcloud…) try the site's own
  /// favicon candidates before the hexagon avatar
  /// placeholder — never the generic globe. Arbitrary
  /// linked URLs keep the scoped behavior by default.
  final bool networkFallback;

  @override
  Widget build(BuildContext context) {
    final String? host = getFaviconHost(url);
    if (host == null) {
      // No bundled icon (e.g. a Custom Host whose favicon
      // could not be bundled): try the site's own favicon
      // before the generic globe. §272: a Dev Tools JSON
      // spec carries the favicon detected from the site
      // page; then /favicon.ico, then apple-touch-icon.
      // §683: an own-server source saved before its URL
      // was typed has an empty baseUrl; Uri.tryParse('')
      // yields host '' (not null), so the networkFallback
      // branch built an empty candidate list and
      // attempt(0) threw RangeError in the Streaming
      // sources sheet (Okami tablet). Empty host or empty
      // candidates fall through to the hexagon
      // placeholder, in every section sharing this widget
      // (Streaming/Music/Video/Radio/Podcast/Gallery).
      final String name = Uri.tryParse(url.trim())?.host.toLowerCase() ?? '';
      final List<String>? known = networkFaviconCandidates[name];
      if (name.isNotEmpty &&
          (known != null || isCustomHostGalleryHost(name) || networkFallback)) {
        final String declared =
            JsonGallerySpecs.instance.forHost(name)?.faviconUrl ?? '';
        final List<String> candidates =
            known ??
            [if (declared.isNotEmpty) declared, ...siteFaviconCandidates(url)];
        if (candidates.isEmpty) {
          return EaredAvatarPlaceholder(radius: size / 2);
        }
        Widget attempt(int index) => Image.network(
          candidates[index],
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (context, _, _) => index + 1 < candidates.length
              ? attempt(index + 1)
              : EaredAvatarPlaceholder(radius: size / 2),
        );
        return ClipRRect(
          borderRadius: BorderRadius.circular(AppStyle.of(context).smallRadius),
          child: attempt(0),
        );
      }
      return EaredAvatarPlaceholder(radius: size / 2);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppStyle.of(context).smallRadius),
      child: Image.asset(
        'assets/icon/favicons/$host.png',
        width: size,
        height: size,
        // A host can be in [faviconHosts] without a bundled image
        // (or an image can go missing): fall back to the globe
        // instead of showing a broken image.
        errorBuilder: (context, _, _) =>
            EaredAvatarPlaceholder(radius: size / 2),
      ),
    );
  }
}

/// §403: standard favicon candidates for a saved link, in
/// order. Many sites declare their icon at a custom path or
/// only ship a PNG/apple-touch icon, so `/favicon.ico` alone
/// left Useful Sites/Pages cards with the generic link glyph.
List<String> siteFaviconCandidates(String url) {
  final Uri? uri = Uri.tryParse(url);
  if (uri == null ||
      !uri.hasAuthority ||
      uri.host.isEmpty ||
      (uri.scheme != 'http' && uri.scheme != 'https')) {
    return const [];
  }
  final String origin = uri.origin;
  final List<String> candidates = [
    ...?networkFaviconCandidates[uri.host.toLowerCase()],
    '$origin/favicon.ico',
    '$origin/favicon.png',
    '$origin/apple-touch-icon.png',
    '$origin/apple-touch-icon-precomposed.png',
  ];
  return candidates.toSet().toList();
}

/// §403: resolves the icon a site declares in its own HTML
/// (`<link rel="icon">`), cached per origin for the session
/// (failures included, so a dead host is asked once). Only
/// consulted after the standard candidates all fail, and at
/// most four origins resolve at once so a grid of saved
/// links does not stampede their hosts.
class SiteFaviconResolver {
  SiteFaviconResolver._();

  static final Map<String, Future<String?>> _cache = {};
  static int _active = 0;
  static final List<Completer<void>> _waiting = [];

  static Future<String?> declaredIcon(String url) {
    final Uri? uri = Uri.tryParse(url);
    if (uri == null ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      return Future<String?>.value();
    }
    return _cache.putIfAbsent(uri.origin, () => _resolve(uri.origin));
  }

  static Future<String?> _resolve(String origin) async {
    if (_active >= 4) {
      final Completer<void> gate = Completer<void>();
      _waiting.add(gate);
      await gate.future;
    }
    _active++;
    try {
      final Response<String> response = await Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 6),
          receiveTimeout: const Duration(seconds: 6),
          responseType: ResponseType.plain,
          headers: const {'Accept': 'text/html'},
        ),
      ).get<String>('$origin/');
      final String? declared = jsonGalleryFaviconFromHtml(
        response.data ?? '',
        '$origin/',
      );
      // Flutter cannot paint SVG favicons; a declared SVG
      // alone keeps the fallback glyph.
      if (declared == null ||
          Uri.tryParse(declared)?.path.toLowerCase().endsWith('.svg') == true) {
        return null;
      }
      return declared;
    } on Object catch (_) {
      return null;
    } finally {
      _active--;
      if (_waiting.isNotEmpty) _waiting.removeAt(0).complete();
    }
  }
}

/// §403: a saved link's site icon with the full fallback
/// chain — bundled favicon, known network candidates,
/// standard `/favicon.*` candidates (disk-cached through
/// CachedNetworkImage), the icon declared in the site's
/// HTML, and only then [fallbackIcon]. Shared by Useful
/// Sites/Pages, Resources, link cards and feed icons so a
/// link never shows the generic glyph while its site has
/// a reachable icon.
class SiteLinkFavicon extends StatelessWidget {
  const SiteLinkFavicon({
    super.key,
    required this.url,
    this.size = 64,
    this.fallbackIcon = Icons.link,
    this.fallbackSize,
  });

  final String url;
  final double size;
  final IconData fallbackIcon;
  final double? fallbackSize;

  Widget _fallback() => Icon(fallbackIcon, size: fallbackSize ?? size);

  BaseCacheManager? _cacheManager(BuildContext context) {
    try {
      return context.read<BaseCacheManager>();
    } on Object catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<String> candidates = siteFaviconCandidates(url);
    if (candidates.isEmpty) return _fallback();

    Widget declared() => FutureBuilder<String?>(
      future: SiteFaviconResolver.declaredIcon(url),
      builder: (context, snapshot) {
        final String? icon = snapshot.data;
        if (icon == null || candidates.contains(icon)) return _fallback();
        return CachedNetworkImage(
          cacheManager: _cacheManager(context),
          imageUrl: icon,
          width: size,
          height: size,
          fit: BoxFit.contain,
          placeholder: (context, url) => _fallback(),
          errorWidget: (context, url, error) => _fallback(),
        );
      },
    );

    Widget attempt(int index) {
      if (index >= candidates.length) return declared();
      return CachedNetworkImage(
        cacheManager: _cacheManager(context),
        imageUrl: candidates[index],
        width: size,
        height: size,
        fit: BoxFit.contain,
        placeholder: (context, url) => _fallback(),
        errorWidget: (context, url, error) => attempt(index + 1),
      );
    }

    final String? bundled = getFaviconHost(url);
    if (bundled == null) return attempt(0);
    return Image.asset(
      'assets/icon/favicons/$bundled.png',
      width: size,
      height: size,
      fit: BoxFit.contain,
      errorBuilder: (context, _, _) => attempt(0),
    );
  }
}
