import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:desktop_webview_window/desktop_webview_window.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// The studio repository for the offline fallback, when the
/// widget tree provides one ([AppStorage]). Null in a bare
/// context — the reader still renders, just without the saved
/// copy (same pattern as the feed card).
StudioRepository? _maybeStudioRepository(BuildContext context) {
  try {
    return StudioRepository(database: context.read<AppStorage>().sqlite);
  } on Object catch (_) {
    return null;
  }
}

/// Embed URL for a YouTube video link, or null when the link is
/// not a YouTube video page. The reader plays video items
/// through this embed instead of the watch page.
String? youTubeEmbedUrl(String link) {
  final String? id = youTubeVideoId(link);
  if (id == null) return null;
  return 'https://www.youtube.com/embed/$id';
}

/// §541: a feed item that IS a PDF / YouTube / direct
/// video opens in the embedded viewer, never the reader
/// WebView loading the PDF/watch page. Returns true when
/// it opened a viewer.
Future<bool> openFeedItemEmbeddedViewer(
  BuildContext context,
  FeedItem item,
) async {
  for (final String? candidate in [item.link, item.mediaUrl]) {
    final String url = (candidate ?? '').trim();
    if (url.isEmpty) continue;
    if (isPdfUrl(url)) {
      await openPdfViewer(context, url: url, title: item.title);
      return true;
    }
    if (isYouTubeUrl(url) || isDirectVideoUrl(url)) {
      await openMediaViewer(
        context,
        videoUrl: url,
        posterUrl: item.imageUrl,
        title: item.title,
      );
      return true;
    }
  }
  return false;
}

/// Sanitizes feed HTML for the in-app reader: scripts and
/// embedded stylesheets go (the reader supplies its own CSS),
/// event-handler attributes and `javascript:` links go too.
/// Iframes stay — a YouTube embed is one, and the reader adds
/// one for video items. Links and images are untouched, so the
/// article still looks like the article.
String sanitizeFeedHtml(String html) {
  String result = html.replaceAll(
    RegExp(r'<script[^>]*>.*?</script>', caseSensitive: false, dotAll: true),
    '',
  );
  result = result.replaceAll(
    RegExp(r'<style[^>]*>.*?</style>', caseSensitive: false, dotAll: true),
    '',
  );
  result = result.replaceAll(
    RegExp(r'''\s+on\w+\s*=\s*"[^"]*"''', caseSensitive: false),
    '',
  );
  result = result.replaceAll(
    RegExp(r"\s+on\w+\s*=\s*'[^']*'", caseSensitive: false),
    '',
  );
  result = result.replaceAllMapped(
    RegExp(r'''(href|src)\s*=\s*(["'])\s*javascript:''', caseSensitive: false),
    (match) => '${match.group(1)}=${match.group(2)}blocked:',
  );
  // A thumbnail wrapped in a link to the full image file shows
  // the full image (a comic page at thumbnail size is unreadable
  // — Canterlot Comics), and a srcset shows its largest
  // candidate instead of the small first one.
  result = result.replaceAllMapped(
    RegExp(
      r'''<a\b[^>]*href=["']([^"']+\.(?:jpe?g|png|gif|webp|avif|bmp)(?:[?#][^"']*)?)["'][^>]*>\s*(<img\b[^>]*>)''',
      caseSensitive: false,
    ),
    (match) {
      final String img = match
          .group(2)!
          .replaceAllMapped(
            RegExp(r'''src\s*=\s*(["'])[^"']*\1''', caseSensitive: false),
            (src) => 'src="${match.group(1)}"',
          );
      return '<a href="${match.group(1)}">$img';
    },
  );
  result = result.replaceAllMapped(
    RegExp(r'<img\b[^>]*>', caseSensitive: false),
    (match) {
      String tag = match.group(0)!;
      final String? srcset = RegExp(
        r'''srcset\s*=\s*["']([^"']+)["']''',
        caseSensitive: false,
      ).firstMatch(tag)?.group(1);
      if (srcset != null) {
        String? best;
        double bestSize = -1;
        for (final String candidate in srcset.split(',')) {
          final List<String> parts = candidate.trim().split(RegExp(r'\s+'));
          if (parts.isEmpty || parts.first.isEmpty) continue;
          final double size = parts.length > 1
              ? double.tryParse(parts[1].replaceAll(RegExp(r'[wx]$'), '')) ?? 0
              : 0;
          if (size >= bestSize) {
            bestSize = size;
            best = parts.first;
          }
        }
        if (best != null) {
          tag = tag.replaceAllMapped(
            RegExp(r'''src\s*=\s*(["'])[^"']*\1''', caseSensitive: false),
            (src) => 'src="$best"',
          );
        }
      }
      // Language flags / inline icons render inline-small, never
      // full-width (Canterlot Comics' Spanish flag filled the
      // screen): a tiny width/height attribute or a flag/icon
      // path marks them, whatever their natural file size.
      final String src =
          RegExp(
            r'''src\s*=\s*["']([^"']+)["']''',
            caseSensitive: false,
          ).firstMatch(tag)?.group(1) ??
          '';
      final int? width = int.tryParse(
        RegExp(
              r'''width\s*=\s*["']?(\d+)''',
              caseSensitive: false,
            ).firstMatch(tag)?.group(1) ??
            '',
      );
      final int? height = int.tryParse(
        RegExp(
              r'''height\s*=\s*["']?(\d+)''',
              caseSensitive: false,
            ).firstMatch(tag)?.group(1) ??
            '',
      );
      final bool inlineIcon =
          (width != null && width <= 64) ||
          (height != null && height <= 64) ||
          RegExp(
            r'/(flags?|icons?|emoji)/|/(flag|icon)[-_]',
            caseSensitive: false,
          ).hasMatch(src);
      if (inlineIcon) {
        tag = tag.replaceAll(
          RegExp(r'''\sstyle\s*=\s*["'][^"']*["']''', caseSensitive: false),
          '',
        );
        tag = tag.replaceFirst(
          RegExp(r'<img', caseSensitive: false),
          '<img class="inline-icon"',
        );
      }
      return tag;
    },
  );
  return result;
}

String _escapeText(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');

String _escapeAttribute(String text) =>
    text.replaceAll('&', '&amp;').replaceAll('"', '&quot;');

String _hex(Color color) =>
    '#${color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}';

/// The media block the reader shows above an item's body, when
/// the item has playable media the body does not already carry:
/// a YouTube embed for video items, a `<video>` for a video
/// file, an `<audio>` for an audio file. Empty when there is
/// nothing to play, or when the body already has its own
/// `<video>` / `<audio>` / YouTube embed.
String feedReaderMediaBlock(FeedItem item) {
  final String body = (item.content ?? '').toLowerCase();
  if (body.contains('<video') ||
      body.contains('<audio') ||
      body.contains('youtube.com/embed')) {
    return '';
  }
  if (item.kind == FeedItemKind.video) {
    final String? embed = youTubeEmbedUrl(item.link);
    if (embed != null) {
      return '<div class="media"><iframe src="${_escapeAttribute(embed)}" '
          'allowfullscreen frameborder="0" allow="accelerometer; autoplay; '
          'clipboard-write; encrypted-media; gyroscope; '
          'picture-in-picture"></iframe></div>';
    }
  }
  final String? media = item.mediaUrl;
  if (media != null) {
    if (item.kind == FeedItemKind.video) {
      return '<div class="media"><video controls preload="metadata" '
          'src="${_escapeAttribute(media)}"></video></div>';
    }
    if (item.kind == FeedItemKind.audio) {
      // Cover first (the episode/track thumbnail); without one
      // the card/reader header already carries the source icon.
      final String cover = item.imageUrl == null
          ? ''
          : '<img src="${_escapeAttribute(item.imageUrl!)}" alt="">';
      return '<div class="media">$cover<audio controls '
          'preload="metadata" '
          'src="${_escapeAttribute(media)}"></audio></div>';
    }
  }
  return '';
}

/// The full HTML document the reader renders for an item with
/// feed content: title, feed name + date, the media block, then
/// the sanitized body. A `<base>` tag resolves the body's
/// relative image/media URLs against the article URL, and the
/// base CSS follows the app theme (dark background, readable
/// text, images and players capped to the screen width).
String buildFeedReaderHtml({
  required FeedItem item,
  required Color background,
  required Color foreground,
  required Color muted,
  required Color link,
}) {
  final String date = item.published == null
      ? ''
      : ' • ${item.published!.year}-'
            '${item.published!.month.toString().padLeft(2, '0')}-'
            '${item.published!.day.toString().padLeft(2, '0')}';
  final StringBuffer html = StringBuffer();
  html.write('<!DOCTYPE html><html><head><meta charset="utf-8">');
  html.write(
    '<meta name="viewport" content="width=device-width, initial-scale=1">',
  );
  html.write('<base href="${_escapeAttribute(item.link)}">');
  html.write('<style>');
  html.write(
    'body{background:${_hex(background)};color:${_hex(foreground)};'
    " font-family:-apple-system,'Segoe UI',Roboto,sans-serif;"
    ' font-size:17px;line-height:1.6;margin:0;padding:16px;'
    ' overflow-wrap:break-word;}',
  );
  html.write('h1{font-size:22px;line-height:1.3;margin:0 0 4px;}');
  html.write('.meta{color:${_hex(muted)};font-size:13px;margin:0 0 16px;}');
  html.write('img,video,iframe{max-width:100%;height:auto;}');
  html.write('img{display:block;margin:12px auto;border-radius:8px;}');
  html.write(
    'img.inline-icon{display:inline-block;width:24px;height:auto;'
    'margin:0 4px;vertical-align:middle;border-radius:2px;}',
  );
  html.write('video,audio{width:100%;}');
  html.write(
    '.media{margin:0 0 16px;}'
    ' .media iframe{width:100%;aspect-ratio:16/9;border:0;border-radius:8px;}',
  );
  html.write('a{color:${_hex(link)};}');
  html.write('pre,code{white-space:pre-wrap;overflow-wrap:break-word;}');
  html.write(
    'blockquote{border-left:3px solid ${_hex(muted)};margin-left:0;'
    ' padding-left:12px;color:${_hex(muted)};}',
  );
  html.write('table{max-width:100%;display:block;overflow-x:auto;}');
  html.write('</style></head><body>');
  html.write('<h1>${_escapeText(item.title)}</h1>');
  // §313: a FANBOX item's creator lives in the native
  // tappable creator row above the reader; repeating the
  // small @handle subtitle here would bury it again.
  final bool fanboxCreator = fanboxCreatorIdFromItem(item) != null;
  html.write(
    '<p class="meta">${fanboxCreator ? '' : '${_escapeText(item.feedTitle)} • '}'
    '${item.kind.label}${item.nsfw ? ' • NSFW' : ''}$date</p>',
  );
  html.write(feedReaderMediaBlock(item));
  if (item.hasContent) {
    html.write(sanitizeFeedHtml(item.content!));
  } else {
    html.write(
      '<p>The feed published no readable body for this item — '
      'use “Browse” above to read the full article.</p>',
    );
  }
  html.write('</body></html>');
  return html.toString();
}

/// Browse + Copy link app-bar actions for a reinterpreted or
/// embedded page (rule, Okami 2026-12-11): always on top, so
/// the original page is one tap away either way.
class BrowseCopyLinkActions extends StatelessWidget {
  const BrowseCopyLinkActions({super.key, required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          icon: const Icon(Icons.link),
          tooltip: context.tr('Copy link'),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: url));
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  duration: const Duration(seconds: 2),
                  content: Text('Copied link: $url'),
                ),
              );
            }
          },
        ),
        IconButton(
          icon: const Icon(Icons.open_in_browser),
          tooltip: context.tr('Browse'),
          onPressed: () => launch(url),
        ),
      ],
    );
  }
}

/// The in-app reader for a feed item (Feeds mode): the item's
/// HTML body with its images, video and audio, rendered in the
/// app's WebView instead of the browser.
///
/// - Mobile and macOS: an embedded `webview_flutter` WebView.
///   JavaScript is on (a YouTube embed and real article pages
///   need it), but the injected body is sanitized first, so no
///   feed script ever runs. Links to other sites open in the
///   article reinterpreted in a new reader page (embedded
///   WebView only when extraction fails), never straight to
///   the external browser.
/// - Windows and Linux: `webview_flutter` has no implementation
///   there, so the article opens in a `desktop_webview_window`
///   native window (the same stack the Philomena website helper
///   uses) and this page shows what opened and how to reopen it.
/// - When the feed carried no readable body, the reader loads
///   the article URL itself in the same WebView instead.
///
/// Rule (Okami, 2026-12-11): reinterpret the feed result in
/// the app whenever possible; when it cannot be extracted,
/// the embedded WebView loads the page itself — and either
/// way the app bar carries Browse and Copy link on top.
class FeedReaderPage extends StatefulWidget {
  const FeedReaderPage({super.key, required this.item, this.contentBuilder});

  final FeedItem item;

  /// Test seam: builds the content area instead of the platform
  /// WebView. Production passes nothing and gets the real reader.
  final Widget Function(BuildContext context, FeedItem item)? contentBuilder;

  @override
  State<FeedReaderPage> createState() => _FeedReaderPageState();
}

class _FeedReaderPageState extends State<FeedReaderPage> {
  late FeedItem _item = widget.item;

  WebViewController? _controller;

  bool _loading = true;

  bool _error = false;

  bool _started = false;

  /// True while the reader itself loads the article URL in
  /// the embedded WebView (no extractable body): that first
  /// load and its redirects stay; taps after it finishes go
  /// through [openInlineLink] like every other link.
  bool _embeddedInitialLoad = false;

  @override
  void initState() {
    super.initState();
    if (philomenaDesktopWebView || widget.contentBuilder != null) return;
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.transparent)
      ..addJavaScriptChannel(
        'FluffyHoofMedia',
        onMessageReceived: (message) {
          try {
            final Object? decoded = jsonDecode(message.message);
            if (decoded is Map<String, dynamic>) {
              final String kind = decoded['kind'] as String? ?? '';
              final String url = decoded['url'] as String? ?? '';
              if (url.isEmpty || !mounted) return;
              openMediaViewer(
                context,
                imageUrl: kind == 'image' ? url : null,
                videoUrl: kind == 'video' ? url : null,
                posterUrl: decoded['poster'] as String?,
                caption: decoded['alt'] as String?,
                title: kind == 'video' ? 'Video' : 'Image',
              );
            }
          } on Object catch (_) {
            // Ignore malformed media messages from article HTML.
          }
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) async {
            _embeddedInitialLoad = false;
            if (mounted) setState(() => _loading = false);
            await _controller?.runJavaScript(r'''
              (function() {
                if (window.__fluffyHoofMediaBound) return;
                window.__fluffyHoofMediaBound = true;
                document.addEventListener('click', function(event) {
                  var el = event.target.closest('img, video');
                  if (!el) return;
                  var url = el.currentSrc || el.src || el.getAttribute('data-src') || '';
                  if (!url) return;
                  event.preventDefault();
                  event.stopPropagation();
                  FluffyHoofMedia.postMessage(JSON.stringify({
                    kind: el.tagName.toLowerCase() === 'video' ? 'video' : 'image',
                    url: url,
                    poster: el.poster || null,
                    alt: el.alt || null
                  }));
                }, true);
              })();
            ''');
          },
          onWebResourceError: (error) {
            if (mounted && error.isForMainFrame == true) {
              setState(() => _error = true);
            }
          },
          onNavigationRequest: (request) {
            final Uri? uri = Uri.tryParse(request.url);
            if (uri == null) return NavigationDecision.prevent;
            // The injected document itself, same-page anchors
            // and the reader's own embedded first load stay;
            // every tapped link — same-site or external — is
            // reinterpreted in-app (Gallery post, wiki, media,
            // or a new reader page for the linked article),
            // never sent straight to the external browser.
            if (uri.scheme == 'about' || uri.scheme == 'data') {
              return NavigationDecision.navigate;
            }
            if (_embeddedInitialLoad) {
              return NavigationDecision.navigate;
            }
            final Uri base = Uri.parse(_item.link);
            if (uri.hasFragment &&
                uri.removeFragment() == base.removeFragment()) {
              return NavigationDecision.navigate;
            }
            openInlineLink(context, request.url);
            return NavigationDecision.prevent;
          },
        ),
      );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started || _controller == null) return;
    _started = true;
    final ThemeData theme = Theme.of(context);
    unawaited(_loadInitial(theme));
  }

  Future<FeedItem> _resolveItem() async {
    FeedItem item = widget.item;
    final ({bool downloaded, String? content}) loaded =
        await _loadSavedContent();
    final String? saved = loaded.content;
    // §301: a downloaded snapshot from before the full-
    // snapshot fix may be a title-only stub or carry remote
    // images that die offline. A stub is not used as the
    // article: the full item resolves below and the repaired
    // snapshot (images inlined) replaces it in the mark.
    final bool downloaded = loaded.downloaded;
    final bool savedIncomplete =
        downloaded && offlineSnapshotIsIncomplete(saved, title: item.title);
    if (saved != null &&
        saved.trim().isNotEmpty &&
        !savedIncomplete &&
        !feedContentIsExcerpt(saved, item.link)) {
      item = item.copyWith(content: saved, isExcerpt: false);
    }
    final String? fListThreadId = parseFListThreadId(item.link);
    if (fListThreadId != null &&
        (item.isExcerpt ||
            !item.hasContent ||
            (item.content ?? '').contains('Open the thread to read it'))) {
      // An F-List Groups thread card (forum subscription,
      // Favorites, a pasted thread link) interprets its real
      // posts with the saved session — never the listing
      // placeholder and never thread.php in a bare WebView.
      try {
        item = await resolveFeedItemForReader(context, item);
      } on Object catch (error) {
        item = item.copyWith(
          content: '<p>${item.summary ?? item.title}</p><p>$error</p>',
          isExcerpt: false,
        );
      }
    }
    final String? fanboxPostId = fanboxPostIdFromLink(item.link);
    if (fanboxPostId != null && (!item.hasContent || savedIncomplete)) {
      // A FANBOX post reached outside the FANBOX section
      // (normal Feeds, Favorites, downloads) interprets via
      // post.info exactly like inside it — never the
      // embedded browser loading fanbox.cc.
      try {
        item = await fetchFanboxPost(
          fanboxPostId,
          headers: mounted ? await fanboxSessionHeaders(context) : null,
        );
      } on Object catch (_) {
        // Keep the card snapshot; _loadInitial still renders
        // it interpreted below instead of webviewing FANBOX.
        item = item.copyWith(
          content: '<p>${item.summary ?? item.title}</p>',
          isExcerpt: false,
        );
      }
    } else if (item.isExcerpt || savedIncomplete) {
      try {
        item = await resolveFeedItemForReader(context, item);
      } on Object catch (_) {
        // Keep the excerpt if the article page cannot be read.
      }
    }
    if (downloaded && item.hasContent) {
      item = await _repairDownloadedSnapshot(item, saved);
    }
    return item;
  }

  /// §301: keeps a downloaded article truly offline. When the
  /// stored snapshot was a stub or still points at remote
  /// images, the resolved body is stored back with its images
  /// inlined. Offline (image fetch fails) the original saved
  /// copy stays untouched and still renders.
  Future<FeedItem> _repairDownloadedSnapshot(
    FeedItem item,
    String? saved,
  ) async {
    final String content = item.content ?? '';
    final bool remoteImages = RegExp(
      r'''<img\b[^>]*\bsrc\s*=\s*["']https?://''',
      caseSensitive: false,
    ).hasMatch(content);
    final bool stub =
        offlineSnapshotIsIncomplete(saved, title: item.title) &&
        !offlineSnapshotIsIncomplete(content, title: item.title);
    if (!remoteImages && !stub) return item;
    try {
      final OfflineFeedSnapshot snapshot = await buildOfflineFeedSnapshot(
        content,
        baseUrl: item.link,
        coverUrl: item.imageUrl,
      );
      if (snapshot.inlinedImages == 0 && !stub) return item;
      final StudioRepository? repository = _maybeStudioRepository(context);
      await repository?.setFeedMarkFields(
        item.link,
        saved: true,
        content: snapshot.html,
        title: item.title,
        feedTitle: item.feedTitle,
        imageUrl: item.imageUrl,
      );
      return item.copyWith(content: snapshot.html, isExcerpt: false);
    } on Object catch (_) {
      return item;
    }
  }

  Future<void> _loadInitial(ThemeData theme) async {
    // §541: PDF/YouTube items never load in the WebView.
    if (await openFeedItemEmbeddedViewer(context, widget.item)) {
      if (mounted) Navigator.of(context).pop();
      return;
    }
    final FeedItem item = await _resolveItem();
    if (!mounted || _controller == null) return;
    setState(() => _item = item);
    if (item.hasContent) {
      _controller!.loadHtmlString(
        buildFeedReaderHtml(
          item: item,
          background: theme.scaffoldBackgroundColor,
          foreground: theme.colorScheme.onSurface,
          muted: theme.colorScheme.onSurfaceVariant,
          link: theme.colorScheme.primary,
        ),
        // §297: a YouTube item's own host as base triggers
        // embed Error 152-4; use the app origin there.
        baseUrl: embedBaseUrlFor(item.link, item.link),
      );
    } else {
      _embeddedInitialLoad = true;
      _controller!.loadRequest(Uri.parse(item.link));
    }
  }

  /// The downloaded body of this item, when it was downloaded
  /// (the "+" menu's Download stores the feed item's HTML body
  /// in the mark's content). Null when nothing was downloaded.
  Future<({bool downloaded, String? content})> _loadSavedContent() async {
    final StudioRepository? repository = _maybeStudioRepository(context);
    if (repository == null) return (downloaded: false, content: null);
    final FeedMark? mark = await repository.getFeedMark(widget.item.link);
    if (mark == null || !mark.saved) {
      return (downloaded: false, content: null);
    }
    return (downloaded: true, content: mark.content);
  }

  void _reload() {
    setState(() {
      _loading = true;
      _error = false;
    });
    _controller?.reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: Text(
            _item.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            // The same like heart and "+" quick-save as the feed
            // card ([FeedItemActions], horizontal here): the
            // reader is where an article is actually read, so
            // the save controls belong here too.
            FeedItemActions(
              key: ValueKey(_item.link),
              item: _item,
              direction: Axis.horizontal,
              contentSnapshotLoader: () async {
                FeedItem item = _item;
                if (item.isExcerpt || parseFListThreadId(item.link) != null) {
                  item = await resolveFeedItemForReader(context, item);
                  if (mounted) setState(() => _item = item);
                }
                return item.content;
              },
            ),
            if (_controller != null)
              IconButton(
                icon: const Icon(Icons.refresh),
                tooltip: context.tr('Reload'),
                onPressed: _reload,
              ),
            BrowseCopyLinkActions(url: widget.item.link),
          ],
        ),
      ),
      // The drawer keeps the menu button (☰) on this pushed
      // page too, next to the back button (see
      // getLeadingConfiguration) — the menu is reachable from
      // every section instead of the back arrow replacing it.
      drawer: routerDrawerFor(context),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (fanboxCreatorIdFromItem(_item) != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: FanboxCreatorRow(item: _item),
            ),
          Expanded(
            child:
                widget.contentBuilder?.call(context, _item) ?? _body(context),
          ),
        ],
      ),
    );
  }

  Widget _body(BuildContext context) {
    if (philomenaDesktopWebView) {
      return _FeedReaderDesktop(item: _item);
    }
    final WebViewController? controller = _controller;
    if (controller == null) {
      return IconMessage(
        icon: Icon(Icons.warning_amber),
        title: Text(context.tr('The reader is not available here')),
      );
    }
    if (_error) {
      return IconMessage(
        icon: const Icon(Icons.warning_amber),
        title: Text(context.tr('Could not load this article')),
        action: Wrap(
          spacing: 8,
          alignment: WrapAlignment.center,
          children: [
            FilledButton.icon(
              onPressed: _reload,
              icon: const Icon(Icons.refresh),
              label: Text(context.tr('Retry')),
            ),
            OutlinedButton.icon(
              onPressed: () => launch(widget.item.link),
              icon: const Icon(Icons.open_in_browser),
              label: Text(context.tr('Browse')),
            ),
          ],
        ),
      );
    }
    return Stack(
      children: [
        WebViewWidget(controller: controller),
        if (_loading) const LinearProgressIndicator(),
      ],
    );
  }
}

/// The desktop half of the reader: Windows and Linux have no
/// embedded WebView, so the article opens in a native browser
/// window and this page says what opened, with buttons to open
/// it again or in the system browser. A body the feed carried
/// is written to a temp HTML file and opened from there; without
/// one, the article URL itself opens.
class _FeedReaderDesktop extends StatefulWidget {
  const _FeedReaderDesktop({required this.item});

  final FeedItem item;

  @override
  State<_FeedReaderDesktop> createState() => _FeedReaderDesktopState();
}

class _FeedReaderDesktopState extends State<_FeedReaderDesktop> {
  bool _opened = false;

  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _open());
  }

  Future<void> _open() async {
    final ThemeData theme = Theme.of(context);
    FeedItem item = widget.item;
    try {
      final StudioRepository? repository = _maybeStudioRepository(context);
      final FeedMark? mark = await repository?.getFeedMark(item.link);
      final bool downloaded = mark?.saved ?? false;
      final bool savedIncomplete =
          downloaded &&
          offlineSnapshotIsIncomplete(mark?.content, title: item.title);
      if (mark != null &&
          mark.saved &&
          mark.content != null &&
          mark.content!.trim().isNotEmpty &&
          !savedIncomplete &&
          !feedContentIsExcerpt(mark.content, item.link)) {
        item = item.copyWith(content: mark.content, isExcerpt: false);
      }
      final String? fanboxPostId = fanboxPostIdFromLink(item.link);
      if (fanboxPostId != null && (!item.hasContent || savedIncomplete)) {
        item = await fetchFanboxPost(
          fanboxPostId,
          headers: mounted ? await fanboxSessionHeaders(context) : null,
        );
      } else if (item.isExcerpt ||
          savedIncomplete ||
          (parseFListThreadId(item.link) != null &&
              (item.content ?? '').contains('Open the thread to read it'))) {
        item = await resolveFeedItemForReader(context, item);
      }
      // §301: same offline repair as the mobile reader.
      if (downloaded && item.hasContent) {
        final OfflineFeedSnapshot snapshot = await buildOfflineFeedSnapshot(
          item.content!,
          baseUrl: item.link,
          coverUrl: item.imageUrl,
        );
        if (snapshot.inlinedImages > 0 || savedIncomplete) {
          await repository?.setFeedMarkFields(
            item.link,
            saved: true,
            content: snapshot.html,
            title: item.title,
            feedTitle: item.feedTitle,
            imageUrl: item.imageUrl,
          );
          item = item.copyWith(content: snapshot.html, isExcerpt: false);
        }
      }
    } on Object catch (_) {
      // Open whatever body the feed carried.
    }
    if (!mounted) return;
    try {
      if (!await WebviewWindow.isWebviewAvailable()) {
        throw UnsupportedError(
          'The WebView2 runtime is not installed on this computer, so '
          'the reader cannot open its window. Install "Microsoft Edge '
          'WebView2 Runtime" from Microsoft and try again.',
        );
      }
      final String url;
      if (item.hasContent) {
        final Directory temp = await getTemporaryDirectory();
        final File file = File(
          '${temp.path}/feed-reader-${DateTime.now().microsecondsSinceEpoch}.html',
        );
        await file.writeAsString(
          buildFeedReaderHtml(
            item: item,
            background: theme.scaffoldBackgroundColor,
            foreground: theme.colorScheme.onSurface,
            muted: theme.colorScheme.onSurfaceVariant,
            link: theme.colorScheme.primary,
          ),
        );
        url = file.uri.toString();
      } else {
        url = item.link;
      }
      final Webview webview = await WebviewWindow.create(
        configuration: CreateConfiguration(title: item.title),
      );
      await webview.launch(url);
      if (mounted) setState(() => _opened = true);
    } on Object catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return IconMessage(
        icon: const Icon(Icons.warning_amber),
        title: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(context.tr('Could not open the reader')),
            Text(_error!, textAlign: TextAlign.center),
          ],
        ),
        action: OutlinedButton.icon(
          onPressed: () => launch(widget.item.link),
          icon: const Icon(Icons.open_in_browser),
          label: Text(context.tr('Browse')),
        ),
      );
    }
    if (!_opened) {
      return const Center(child: HexagonalLoadingIndicator());
    }
    return IconMessage(
      icon: const Icon(Icons.open_in_new),
      title: Text(context.tr('The article opened in a separate window')),
      action: Wrap(
        spacing: 8,
        alignment: WrapAlignment.center,
        children: [
          FilledButton.icon(
            onPressed: _open,
            icon: const Icon(Icons.refresh),
            label: Text(context.tr('Open again')),
          ),
          OutlinedButton.icon(
            onPressed: () => launch(widget.item.link),
            icon: const Icon(Icons.open_in_browser),
            label: Text(context.tr('Browse')),
          ),
        ],
      ),
    );
  }
}
