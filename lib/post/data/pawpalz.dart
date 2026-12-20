import 'package:e1547/post/post.dart';

/// §762 PawPalz Gallery: no public API and no API key
/// (§721) — the signed-in feed page is read with the
/// saved website session and its cards parsed here.
/// Anchors wrapping a real image (not avatar/logo/icon)
/// become posts; escaped RSC image URLs are the
/// fallback when the feed is a JS shell. A sanitized
/// HAR of the feed would wire exact routes/pagination.
List<Post> pawpalzPostsFromHtml(String html) {
  final List<Post> posts = [];
  final Set<String> seen = {};
  void add(String link, String? image, String title) {
    if (!seen.add(link)) return;
    posts.add(
      Post(
        id: link.hashCode.abs() % 900000000 + 100000000,
        file: image,
        sample: image,
        preview: image,
        width: 1000,
        height: 1000,
        ext: image == null ? 'txt' : 'jpg',
        size: 0,
        variants: null,
        tags: const {'general': <String>[], 'artist': <String>[]},
        uploaderId: 0,
        uploaderName: 'PawPalz',
        createdAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        updatedAt: null,
        score: 0,
        vote: null,
        isDeleted: false,
        // 18+ source: never invent a Safe tier.
        rating: Rating.e,
        favCount: 0,
        isFavorited: false,
        commentCount: 0,
        description: title,
        sources: [link],
        pools: null,
        relationships: const Relationships(
          parentId: null,
          hasChildren: false,
          hasActiveChildren: null,
          children: [],
        ),
      ),
    );
  }

  bool usableImage(String src) {
    final String lower = src.toLowerCase();
    return !src.startsWith('data:') &&
        !lower.contains('avatar') &&
        !lower.contains('logo') &&
        !lower.contains('icon') &&
        !lower.contains('favicon') &&
        !lower.endsWith('.svg');
  }

  for (final RegExpMatch match in RegExp(
    r'<a\b[^>]*href="([^"]+)"[^>]*>(.*?)</a>',
    dotAll: true,
    caseSensitive: false,
  ).allMatches(html)) {
    String href = (match.group(1) ?? '').replaceAll('&amp;', '&');
    if (href.startsWith('/')) href = 'https://www.pawpalz.us$href';
    final Uri? uri = Uri.tryParse(href);
    if (uri == null ||
        !(uri.host == 'pawpalz.us' ||
            uri.host.endsWith('.pawpalz.us') ||
            uri.host.endsWith('pawpalzsocial.com'))) {
      continue;
    }
    // Navigation/account links are not feed cards.
    if (RegExp(
      r'^/(login|register|settings|notifications|messages|logout|search|explore|groups|profile/edit)',
    ).hasMatch(uri.path)) {
      continue;
    }
    final String inner = match.group(2) ?? '';
    String? image;
    for (final RegExpMatch img in RegExp(
      r'<img\b[^>]*src="([^"]+)"',
      caseSensitive: false,
    ).allMatches(inner)) {
      final String src = (img.group(1) ?? '').replaceAll('&amp;', '&');
      if (!usableImage(src)) continue;
      image = src.startsWith('//') ? 'https:$src' : src;
      if (image.startsWith('/')) image = 'https://www.pawpalz.us$image';
      break;
    }
    if (image == null) continue;
    String title = inner
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll('&amp;', '&')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (title.isEmpty) {
      title =
          RegExp(
            r'alt="([^"]+)"',
            caseSensitive: false,
          ).firstMatch(inner)?.group(1)?.trim() ??
          'PawPalz post';
    }
    add('https://${uri.host}${uri.path}', image, title);
    if (posts.length >= 60) break;
  }
  if (posts.isNotEmpty) return posts;
  // JS-shell fallback: escaped image URLs in the payload.
  final String unescaped = html.replaceAll(r'\/', '/').replaceAll('&amp;', '&');
  for (final RegExpMatch match in RegExp(
    r'https?://[^\s"<>\\]+\.(?:jpg|jpeg|png|webp)(?:\?[^\s"<>\\]*)?',
    caseSensitive: false,
  ).allMatches(unescaped)) {
    final String src = match.group(0) ?? '';
    if (!usableImage(src)) continue;
    add(src, src, 'PawPalz post');
    if (posts.length >= 60) break;
  }
  return posts;
}
