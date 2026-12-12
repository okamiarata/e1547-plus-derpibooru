import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// Text with preserved hyperlinks. Link color is always the
/// active theme accent, never the source site's blue.
class LinkedJournalText extends StatefulWidget {
  const LinkedJournalText({
    super.key,
    required this.spans,
    this.style,
    this.maxLines,
    this.overflow,
    this.linkResolver,
  });

  final List<JournalTextSpan> spans;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;
  final PublicationLinkResolver? linkResolver;

  @override
  State<LinkedJournalText> createState() => _LinkedJournalTextState();
}

class _LinkedJournalTextState extends State<LinkedJournalText> {
  final List<TapGestureRecognizer> _recognizers = [];

  @override
  void dispose() {
    for (final TapGestureRecognizer recognizer in _recognizers) {
      recognizer.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    for (final TapGestureRecognizer recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();
    final Color accent = Theme.of(context).colorScheme.primary;
    return Text.rich(
      TextSpan(
        children: [
          for (final JournalTextSpan span in widget.spans)
            if (span.url == null || span.url!.isEmpty)
              TextSpan(text: span.text)
            else
              TextSpan(
                text: span.text,
                style: TextStyle(
                  color: accent,
                  decoration: TextDecoration.underline,
                  decorationColor: accent,
                ),
                recognizer: TapGestureRecognizer()
                  ..onTap = () => openInlineLink(
                    context,
                    span.url!,
                    linkResolver: widget.linkResolver,
                  ),
              ),
        ],
      ),
      style: widget.style,
      maxLines: widget.maxLines,
      overflow: widget.overflow,
    );
  }
}

/// Opens a hyperlink inside the app whenever FluffyHoof knows
/// the destination: Gallery posts, e621/Philomena tag wikis,
/// MediaWiki articles, Urban Dictionary terms, getfursu.it
/// creator fiches and direct media.
/// Any other web page is reinterpreted as an article in the
/// feed reader (embedded WebView only if extraction fails);
/// the external browser is the last resort, for non-web
/// schemes and complex files.
Future<void> openInlineLink(
  BuildContext context,
  String url, {
  PublicationLinkResolver? linkResolver,
}) async {
  final String trimmed = url.trim();
  if (trimmed.isEmpty || trimmed.startsWith('#')) return;
  final Uri? uri = Uri.tryParse(trimmed);
  if (uri == null) return;
  final String host = uri.host.toLowerCase().replaceFirst(
    RegExp(r'^www\.'),
    '',
  );

  if (isExternalOnlyUrl(trimmed)) {
    await launch(trimmed);
    return;
  }
  if (isDirectImageUrl(trimmed)) {
    await openMediaViewer(context, imageUrl: trimmed, title: 'Image');
    return;
  }
  if (isDirectVideoUrl(trimmed) || isYouTubeUrl(trimmed)) {
    await openMediaViewer(context, videoUrl: trimmed, title: 'Video');
    return;
  }
  if (isDirectAudioUrl(trimmed)) {
    await openMediaViewer(context, audioUrl: trimmed, title: 'Audio');
    return;
  }

  final String? fListThreadId = parseFListThreadId(trimmed);
  if (fListThreadId != null) {
    // F-List thread anywhere: interpreted posts in the
    // reader with the saved session, same as its feed card.
    try {
      final FeedItem full = await resolveFeedItemForReader(
        context,
        linkedArticleItem(trimmed).copyWith(nsfw: true),
      );
      if (!context.mounted) return;
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => FeedReaderPage(item: full)));
    } on Object catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    }
    return;
  }

  final String? fanboxPostId = fanboxPostIdFromLink(trimmed);
  if (fanboxPostId != null) {
    // FANBOX post anywhere (reader links, journals, normal
    // Feeds): post.info interpreted in the reader, never the
    // browser — same as inside the FANBOX section.
    try {
      final FeedItem full = await fetchFanboxPost(
        fanboxPostId,
        headers: context.mounted ? await fanboxSessionHeaders(context) : null,
      );
      if (!context.mounted) return;
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => FeedReaderPage(item: full)));
    } on Object catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    }
    return;
  }
  final String? fanboxCreator = fanboxFeedCreatorId(
    fanboxFeedUrlFromInput(trimmed) ?? '',
  );
  if (fanboxCreator != null) {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FanboxCreatorPage(creatorId: fanboxCreator),
      ),
    );
    return;
  }

  if (parseCharacterPublicationLink(trimmed) != null) {
    final PublicationLinkResolver resolver =
        linkResolver ?? PublicationLinkResolver();
    final PublicationLinkResolution resolution = await resolvePostLinkForTile(
      context,
      trimmed,
      resolver,
    );
    if (!context.mounted) return;
    if (resolution is PublicationLinkResolved) {
      pushResolvedPostDetail(context, resolution.post);
      return;
    }
    if (parseBoothLink(trimmed)?.kind == 'item') {
      // BOOTH item (e.g. linked from a FANBOX post): Gallery
      // detail or an honest error; the browser is reached
      // from Browse in the detail if the user likes it.
      final String message = resolution is PublicationLinkFailed
          ? resolution.message
          : 'That BOOTH item could not be loaded.';
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
      return;
    }
    if (parseDeviantArtLink(trimmed)?.kind == 'deviation') {
      final String message = resolution is PublicationLinkFailed
          ? resolution.message
          : 'That DeviantArt post could not be loaded.';
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
      return;
    }
    await _openLinkedArticle(context, trimmed);
    return;
  }

  final String? creatorId = getFursuitCreatorIdFromUrl(trimmed);
  if (creatorId != null) {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => WikiReaderPage.load(
          title: creatorId,
          wikiName: 'getfursu.it',
          articleUrl: getFursuitCreatorUrl(creatorId),
          loader: () => GetFursuitClient().fetchArticle(creatorId),
        ),
      ),
    );
    return;
  }

  final String? urbanTerm = urbanDictionaryTermFromUrl(trimmed);
  if (urbanTerm != null) {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => WikiReaderPage.load(
          title: urbanTerm,
          wikiName: 'Urban Dictionary',
          articleUrl: urbanDictionaryTermUrl(urbanTerm),
          loader: () => UrbanDictionaryClient().fetchArticle(urbanTerm),
        ),
      ),
    );
    return;
  }

  if (uri.pathSegments.isNotEmpty && uri.pathSegments.first == 'wiki_pages') {
    final String title = uri.pathSegments.length > 1
        ? Uri.decodeComponent(uri.pathSegments[1])
        : '';
    if (title.isNotEmpty) {
      final WikiSite site = WikiSite(
        id: 'e621-wiki',
        name: 'e621 Wiki',
        apiUrl: 'https://e621.net/wiki_pages.json',
        articleUrl: 'https://e621.net/wiki_pages/',
        supportsExtracts: false,
        kind: WikiSiteKind.e621,
        sourceHost: isDanbooruUploadHost(host) ? host : 'e621.net',
      );
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) => WikiReaderPage.load(
            title: title,
            wikiName: site.name,
            articleUrl: e621WikiArticleUrl(title),
            loader: () => fetchWikiArticleForSite(site, title),
          ),
        ),
      );
      return;
    }
  }

  if (uri.pathSegments.length >= 2 &&
      uri.pathSegments.first == 'tags' &&
      isPhilomenaHost(host)) {
    final String slug = uri.pathSegments[1];
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => WikiReaderPage.load(
          title: Uri.decodeComponent(slug).replaceAll(RegExp(r'[-_]'), ' '),
          wikiName: host,
          articleUrl: trimmed,
          loader: () => fetchPhilomenaTagArticleBySlug(host: host, slug: slug),
        ),
      ),
    );
    return;
  }

  final int wikiIndex = uri.pathSegments.indexOf('wiki');
  if (wikiIndex >= 0 && wikiIndex + 1 < uri.pathSegments.length) {
    final String title = Uri.decodeComponent(
      uri.pathSegments.sublist(wikiIndex + 1).join('/'),
    ).replaceAll('_', ' ');
    WikiSite? site;
    for (final WikiSite candidate in builtInWikiSites) {
      if (candidate.kind != WikiSiteKind.mediaWiki) continue;
      final Uri? candidateUri = Uri.tryParse(candidate.articleUrl);
      if (candidateUri?.host.toLowerCase() == uri.host.toLowerCase()) {
        site = candidate;
        break;
      }
    }
    site ??= WikiSite(
      id: 'inline-$host',
      name: host,
      apiUrl: '${uri.scheme}://${uri.authority}/w/api.php',
      articleUrl: '${uri.scheme}://${uri.authority}/wiki/',
    );
    final WikiSite resolvedSite = site;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => WikiReaderPage.load(
          title: title,
          wikiName: resolvedSite.name,
          articleUrl: trimmed,
          loader: () async {
            try {
              return await WikiClient().fetchArticle(resolvedSite, title);
            } on Object catch (_) {
              // Unknown MediaWiki installs may expose api.php at
              // the root instead of /w/api.php (Fandom shape).
              final WikiSite fallback = WikiSite(
                id: resolvedSite.id,
                name: resolvedSite.name,
                apiUrl: '${uri.scheme}://${uri.authority}/api.php',
                articleUrl: resolvedSite.articleUrl,
                supportsExtracts: resolvedSite.supportsExtracts,
              );
              return WikiClient().fetchArticle(fallback, title);
            }
          },
        ),
      ),
    );
    return;
  }

  await _openLinkedArticle(context, trimmed);
}

/// Opens [url] reinterpreted in the feed reader. Non-web
/// schemes (mailto:, tel:) still go to the system.
Future<void> _openLinkedArticle(BuildContext context, String url) async {
  final Uri? uri = Uri.tryParse(url);
  if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
    await launch(url);
    return;
  }
  await Navigator.of(context).push(
    MaterialPageRoute(
      builder: (context) => FeedReaderPage(item: linkedArticleItem(url)),
    ),
  );
}
