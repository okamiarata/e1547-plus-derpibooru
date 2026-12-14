import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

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
  'fanlore.org': [
    'https://fanlore.org/favicon.ico',
    'https://fanlore.org/apple-touch-icon.png',
    'https://fanlore.org/w/favicon.ico',
  ],
};

class SiteFavicon extends StatelessWidget {
  const SiteFavicon({super.key, required this.url, this.size = 20});

  final String url;
  final double size;

  @override
  Widget build(BuildContext context) {
    final String? host = getFaviconHost(url);
    if (host == null) {
      // No bundled icon (e.g. a Custom Host whose favicon
      // could not be bundled): try the site's own favicon
      // before the generic globe. §272: a Dev Tools JSON
      // spec carries the favicon detected from the site
      // page; then /favicon.ico, then apple-touch-icon.
      final String? name = Uri.tryParse(url)?.host.toLowerCase();
      final List<String>? known = name == null
          ? null
          : networkFaviconCandidates[name];
      if (name != null && (known != null || isCustomHostGalleryHost(name))) {
        final String declared =
            JsonGallerySpecs.instance.forHost(name)?.faviconUrl ?? '';
        final List<String> candidates =
            known ??
            [
              if (declared.isNotEmpty) declared,
              'https://$name/favicon.ico',
              'https://$name/apple-touch-icon.png',
            ];
        Widget attempt(int index) => Image.network(
          candidates[index],
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (context, _, _) => index + 1 < candidates.length
              ? attempt(index + 1)
              : Icon(Icons.public, size: size, color: dimTextColor(context)),
        );
        return ClipRRect(
          borderRadius: BorderRadius.circular(AppStyle.of(context).smallRadius),
          child: attempt(0),
        );
      }
      return Icon(Icons.public, size: size, color: dimTextColor(context));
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
            Icon(Icons.public, size: size, color: dimTextColor(context)),
      ),
    );
  }
}
