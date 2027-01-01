import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/traits/traits.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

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

/// Splits [spans] into paragraphs on newlines, preserving each
/// span's link. Pure, for the media-preview rule below.
List<List<JournalTextSpan>> splitSpanParagraphs(List<JournalTextSpan> spans) {
  final List<List<JournalTextSpan>> paragraphs = [[]];
  for (final JournalTextSpan span in spans) {
    final List<String> parts = span.text.split('\n');
    for (int i = 0; i < parts.length; i++) {
      if (i > 0) paragraphs.add([]);
      if (parts[i].isNotEmpty) {
        paragraphs.last.add(JournalTextSpan(text: parts[i], url: span.url));
      }
    }
  }
  return paragraphs;
}

/// The media URL a paragraph previews, or null: the paragraph
/// must be one single link (anchor text plus whitespace only)
/// to a direct video, a YouTube video or a PDF (§299 — Okami's
/// journal showed bare "PDF" / "Video" text links with no
/// preview). Links inside a sentence stay inline text.
String? mediaPreviewUrl(List<JournalTextSpan> paragraph) {
  String? url;
  for (final JournalTextSpan span in paragraph) {
    if (span.text.trim().isEmpty) continue;
    final String? spanUrl = span.url?.trim();
    if (spanUrl == null || spanUrl.isEmpty) return null;
    if (url != null && url != spanUrl) return null;
    url = spanUrl;
  }
  if (url == null) return null;
  return (isPdfUrl(url) || isDirectVideoUrl(url) || isYouTubeUrl(url))
      ? url
      : null;
}

/// Journal text where a paragraph that is a single video/PDF
/// link renders as a preview card instead of a bare text link
/// (§299). Everything else is [LinkedJournalText] unchanged.
class LinkedJournalTextWithMediaPreviews extends StatelessWidget {
  const LinkedJournalTextWithMediaPreviews({
    super.key,
    required this.spans,
    this.style,
    this.linkResolver,
  });

  final List<JournalTextSpan> spans;
  final TextStyle? style;
  final PublicationLinkResolver? linkResolver;

  @override
  Widget build(BuildContext context) {
    final List<List<JournalTextSpan>> paragraphs = splitSpanParagraphs(spans);
    if (paragraphs.every((p) => mediaPreviewUrl(p) == null)) {
      return LinkedJournalText(
        spans: spans,
        style: style,
        linkResolver: linkResolver,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final List<JournalTextSpan> paragraph in paragraphs)
          if (paragraph.any((span) => span.text.trim().isNotEmpty))
            if (mediaPreviewUrl(paragraph) case final String url)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: _MediaLinkPreview(
                  url: url,
                  label: paragraph.map((span) => span.text).join().trim(),
                  linkResolver: linkResolver,
                ),
              )
            else
              LinkedJournalText(
                spans: paragraph,
                style: style,
                linkResolver: linkResolver,
              ),
      ],
    );
  }
}

/// Preview card for one video/PDF link: YouTube shows its real
/// thumbnail; a direct video shows a play card and a PDF its
/// document card (name + host) — neither downloads the file
/// just to preview it. Tap opens the same in-app destination
/// as the text link did.
class _MediaLinkPreview extends StatelessWidget {
  const _MediaLinkPreview({
    required this.url,
    required this.label,
    this.linkResolver,
  });

  final String url;
  final String label;
  final PublicationLinkResolver? linkResolver;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final Uri? uri = Uri.tryParse(url);
    final String host = uri?.host ?? '';
    final String fileName = (uri?.pathSegments.isNotEmpty ?? false)
        ? Uri.decodeComponent(uri!.pathSegments.last)
        : '';
    final String title = (label.isNotEmpty && label != url)
        ? label
        : (fileName.isNotEmpty ? fileName : host);
    void open() => openInlineLink(context, url, linkResolver: linkResolver);

    if (isPdfUrl(url)) {
      return Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: open,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Container(
                  width: 56,
                  height: 72,
                  decoration: BoxDecoration(
                    color: colors.primaryContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    Icons.picture_as_pdf,
                    size: 32,
                    color: colors.onPrimaryContainer,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        host.isEmpty ? 'PDF' : 'PDF · $host',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right),
              ],
            ),
          ),
        ),
      );
    }

    final String? youtubeId = youTubeVideoId(url);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: open,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (youtubeId != null)
                    CachedNetworkImage(
                      imageUrl:
                          'https://img.youtube.com/vi/$youtubeId/hqdefault.jpg',
                      cacheManager: context.read<BaseCacheManager>(),
                      fit: BoxFit.cover,
                      errorWidget: (context, url, error) => ColoredBox(
                        color: colors.surfaceContainerHighest,
                        child: const Icon(Icons.smart_display, size: 56),
                      ),
                    )
                  else
                    ColoredBox(
                      color: colors.surfaceContainerHighest,
                      child: const Icon(Icons.movie, size: 56),
                    ),
                  Center(
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: const BoxDecoration(
                        color: Colors.black54,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.play_arrow,
                        size: 36,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          host.isEmpty ? 'Video' : 'Video · $host',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// §495: the client for the saved identity on [host] when it
/// is not the active one, so a post resolved from a link
/// (Fluffle/FuzzySearch result, journal link) likes/bookmarks
/// on its exact source, never the currently selected one.
/// Null when the active client already is that identity or
/// none is saved.
Future<Client?> exactSourceClientOverride(
  BuildContext context,
  String host,
) async {
  final Client? exact = await exactSourceClient(context, host);
  if (!context.mounted) return null;
  if (exact == null ||
      exact.identity.id == context.read<Client?>()?.identity.id) {
    return null;
  }
  return exact;
}

/// §526: the client for the saved identity on [host] itself
/// (the active client when it already is that source), so a
/// Fluffle/FuzzySearch/journal post link is fetched through
/// its exact source account — session, API key and media
/// sid included — instead of a guest fetch that fails on
/// FurAffinity/Weasyl or returns an Inkbunny/e621 post whose
/// image never loads. Null when no identity for [host] is
/// saved.
Future<Client?> exactSourceClient(BuildContext context, String host) async {
  try {
    final String wanted = host.toLowerCase().replaceFirst(
      RegExp(r'^www\.'),
      '',
    );
    final Client? active = context.read<Client?>();
    bool signed(Identity identity) =>
        hasPixivSession(identity.headers) ||
        (identity.headers?.values.any((value) => value.trim().isNotEmpty) ??
            false);
    if (active != null) {
      final String h =
          Uri.tryParse(active.identity.host)?.host ?? active.identity.host;
      // §627: the panel's chosen account on this host is
      // the exact account, signed or not — never swap it
      // for another saved account on the same host.
      if (h.toLowerCase().replaceFirst(RegExp(r'^www\.'), '') == wanted) {
        return active;
      }
    }
    final List<Identity> all = await context.read<IdentityClient>().all();
    Identity? match;
    for (final Identity e in all) {
      final String h = Uri.tryParse(e.host)?.host ?? e.host;
      final String bare = h.toLowerCase().replaceFirst(RegExp(r'^www\.'), '');
      if (bare != wanted) continue;
      // §559: Pixiv general and Pixiv R-18 share the host.
      // A guest/general identity opened safe feed posts but
      // left R-18 unavailable, so a signed identity on the
      // exact host always wins over an unsigned one.
      if (match == null ||
          (signed(e) && !signed(match)) ||
          (signed(e) == signed(match) &&
              e.username != null &&
              match.username == null)) {
        match = e;
      }
    }
    if (match == null &&
        active != null &&
        (Uri.tryParse(active.identity.host)?.host ?? active.identity.host)
                .toLowerCase()
                .replaceFirst(RegExp(r'^www\.'), '') ==
            wanted) {
      return active;
    }
    if (!context.mounted || match == null) return null;
    return context.read<ClientFactory>().create(
      ClientConfig(
        identity: match,
        traits: context.read<TraitsClient>().notifier,
        storage: context.read<AppStorage>(),
      ),
    );
  } on Object {
    return null;
  }
}

/// §526: a post link on a source the app knows always opens
/// in the Gallery viewer of its exact source; when it cannot
/// be loaded the honest error is shown — never the embedded
/// browser/article reader (FurAffinity/Weasyl Fluffle
/// results, phone 2026-12-16).
String inlinePublicationFailureMessage(
  String url,
  PublicationLinkResolution resolution,
) {
  if (resolution is PublicationLinkFailed) return resolution.message;
  final String host = Uri.tryParse(url)?.host ?? '';
  return 'That post could not be loaded${host.isEmpty ? '' : ' from $host'}. '
      'Check the account for that source in Gallery and try again.';
}

/// §555: a post that could not be read in the app (Fluffle
/// Weasyl result refused without the user's own API key,
/// phone 2026-12-16) still offers the way out Okami asked
/// for: the error comes with "Open in browser
/// alternatively", opening the original post URL in the
/// external browser. Shared by every surface that shows a
/// post-link failure with a known URL (inline links,
/// Feeds, Bookmarks, Playlist) so the action never drifts.
/// The rejected Rule34 variant is never surfaced, not even
/// as this fallback.
SnackBar postFailureSnackBar(
  BuildContext context, {
  required String url,
  required String message,
  Future<void> Function(String url)? browserLauncher,
}) {
  final String host = Uri.tryParse(url.trim())?.host.toLowerCase() ?? '';
  final bool offerBrowser =
      (host.isNotEmpty) &&
      host != 'rule34.xxx' &&
      !host.endsWith('.rule34.xxx');
  return SnackBar(
    content: Text(message),
    duration: const Duration(seconds: 10),
    action: offerBrowser
        ? SnackBarAction(
            label: context.tr('Open in browser alternatively'),
            onPressed: () => (browserLauncher ?? launch)(url.trim()),
          )
        : null,
  );
}

/// Opens a hyperlink inside the app whenever FluffyHoofs knows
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

  if (isPdfUrl(trimmed)) {
    await openPdfViewer(context, url: trimmed, title: 'PDF');
    return;
  }
  if (isExternalOnlyUrl(trimmed)) {
    await launch(trimmed);
    return;
  }
  if (isDirectImageUrl(trimmed)) {
    await openMediaViewer(
      context,
      imageUrl: trimmed,
      title: context.tr('Image'),
    );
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
        ScaffoldMessenger.of(context).showSnackBar(
          postFailureSnackBar(context, url: trimmed, message: '$error'),
        );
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
        ScaffoldMessenger.of(context).showSnackBar(
          postFailureSnackBar(context, url: trimmed, message: '$error'),
        );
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

  final CharacterPublicationLink? publication = parseCharacterPublicationLink(
    trimmed,
  );
  if (publication != null) {
    // §526: fetch through the saved account of the exact
    // source first (all sources, not only FA/Weasyl): the
    // guest resolution failed on session-gated posts and
    // fell back to the embedded browser, and guest
    // Inkbunny/e621 posts opened with an image that never
    // loaded. The public resolver stays as fallback for
    // sources with no saved identity or no by-id fetch.
    final Client? exact = await exactSourceClient(context, publication.host);
    if (!context.mounted) return;
    if (exact != null) {
      try {
        final post = await exact.posts.get(id: publication.id);
        if (!context.mounted) return;
        pushResolvedPostDetail(context, post, clientOverride: exact);
        return;
      } on Object {
        if (!context.mounted) return;
        // Fall through to the public resolution below.
      }
    }
    final PublicationLinkResolver resolver =
        linkResolver ?? PublicationLinkResolver();
    final PublicationLinkResolution resolution = await resolvePostLinkForTile(
      context,
      trimmed,
      resolver,
    );
    if (!context.mounted) return;
    if (resolution is PublicationLinkResolved) {
      final Client? override =
          exact ?? await exactSourceClientOverride(context, resolution.host);
      if (!context.mounted) return;
      pushResolvedPostDetail(
        context,
        resolution.post,
        clientOverride: override,
      );
      return;
    }
    // Gallery detail or an honest error for every known
    // source; never a silent browser fallback — §555 the
    // error itself offers "Open in browser alternatively"
    // so the user chooses it.
    ScaffoldMessenger.of(context).showSnackBar(
      postFailureSnackBar(
        context,
        url: trimmed,
        message: inlinePublicationFailureMessage(trimmed, resolution),
      ),
    );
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

  // §1363: known-source link (artist/post/pool/search on a
  // source we have) opens that source in-app, never the
  // article fallback separate window.
  if (await openSourceLinkInApp(context, trimmed)) return;
  if (!context.mounted) return;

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
