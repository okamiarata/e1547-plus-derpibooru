import 'dart:async';
import 'dart:io';

import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:open_filex/open_filex.dart';
import 'package:pdfrx/pdfrx.dart';

/// Whether [path] names a PDF file (query/fragment ignored).
bool isPdfPath(String path) => path
    .trim()
    .toLowerCase()
    .split('?')
    .first
    .split('#')
    .first
    .endsWith('.pdf');

/// Whether [url] points directly at a PDF document.
bool isPdfUrl(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null || uri.host.isEmpty) return false;
  return uri.path.toLowerCase().endsWith('.pdf');
}

/// SharedPreferences key remembering the last page read for one
/// PDF (file path or URL). Hashed so long URLs stay short keys.
String pdfLastPageKey(String source) {
  // FNV-1a: stable across runs, no extra dependency for a
  // best-effort reading-position key.
  int hash = 0x811c9dc5;
  for (final int unit in source.codeUnits) {
    hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
  }
  return 'pdfLastPage.${hash.toRadixString(16)}.${source.length}';
}

/// Opens the basic in-app PDF viewer (§298): scroll, pinch and
/// double-tap zoom, page indicator with jump-to-page, zoom
/// buttons, password prompt for encrypted PDFs, last page
/// remembered per document, and an "open externally" escape
/// hatch. Exactly one of [file] / [url] must be given.
Future<void> openPdfViewer(
  BuildContext context, {
  File? file,
  String? url,
  String title = 'PDF',
  Map<String, String>? headers,
}) {
  assert((file == null) != (url == null));
  return Navigator.of(context).push(
    MaterialPageRoute(
      builder: (context) =>
          PdfViewerPage(file: file, url: url, title: title, headers: headers),
    ),
  );
}

class PdfViewerPage extends StatelessWidget {
  const PdfViewerPage({
    super.key,
    this.file,
    this.url,
    this.title = 'PDF',
    this.headers,
  });

  final File? file;
  final String? url;
  final String title;

  /// Extra HTTP headers for a remote PDF (referer/session-free
  /// media headers from the source that linked it).
  final Map<String, String>? headers;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: Text(title, overflow: TextOverflow.ellipsis),
          actions: [
            IconButton(
              icon: const Icon(Icons.open_in_new),
              tooltip: context.tr('Open externally'),
              onPressed: () => openPdfExternally(context, file: file, url: url),
            ),
          ],
        ),
      ),
      drawer: routerDrawerFor(context),
      body: PdfViewerBody(file: file, url: url, headers: headers),
    );
  }
}

/// Opens [file]/[url] in the system PDF viewer/browser — the
/// escape hatch when the in-app viewer cannot render it.
Future<void> openPdfExternally(
  BuildContext context, {
  File? file,
  String? url,
}) async {
  if (file != null) {
    final OpenResult result = await OpenFilex.open(
      file.path,
      type: 'application/pdf',
    );
    if (result.type != ResultType.done && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open file: ${result.message}')),
      );
    }
    return;
  }
  if (url != null && url.isNotEmpty) await launch(url);
}

/// Viewer + page bar without a Scaffold, so surfaces that
/// already have one (the shared media viewer) can embed it.
class PdfViewerBody extends StatefulWidget {
  const PdfViewerBody({super.key, this.file, this.url, this.headers});

  final File? file;
  final String? url;
  final Map<String, String>? headers;

  @override
  State<PdfViewerBody> createState() => _PdfViewerBodyState();
}

class _PdfViewerBodyState extends State<PdfViewerBody> {
  final PdfViewerController _controller = PdfViewerController();
  int _page = 1;
  int? _pageCount;
  int _initialPage = 1;
  bool _initialPageLoaded = false;
  String? _error;

  String get _source => widget.file?.path ?? widget.url ?? '';

  @override
  void initState() {
    super.initState();
    unawaited(_loadInitialPage());
  }

  Future<void> _loadInitialPage() async {
    int page = 1;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      page = prefs.getInt(pdfLastPageKey(_source)) ?? 1;
    } on Object {
      page = 1;
    }
    if (!mounted) return;
    setState(() {
      _initialPage = page < 1 ? 1 : page;
      _page = _initialPage;
      _initialPageLoaded = true;
    });
  }

  void _rememberPage(int page) {
    unawaited(() async {
      try {
        final SharedPreferences prefs = await SharedPreferences.getInstance();
        await prefs.setInt(pdfLastPageKey(_source), page);
      } on Object {
        // Remembering the page is best-effort only.
      }
    }());
  }

  Future<String?> _password() async {
    if (!mounted) return null;
    final TextEditingController controller = TextEditingController();
    final String? password = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('Password-protected PDF')),
        content: TextField(
          controller: controller,
          obscureText: true,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Password'),
          onSubmitted: (value) => Navigator.of(context).pop(value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: Text(context.tr('Open')),
          ),
        ],
      ),
    );
    controller.dispose();
    return (password == null || password.isEmpty) ? null : password;
  }

  Future<void> _jumpToPage() async {
    final int? count = _pageCount;
    if (count == null || count < 1) return;
    final TextEditingController controller = TextEditingController(
      text: '$_page',
    );
    final int? target = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Go to page (1–$count)'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Page'),
          onSubmitted: (value) =>
              Navigator.of(context).pop(int.tryParse(value.trim())),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.tr('Cancel')),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(context).pop(int.tryParse(controller.text.trim())),
            child: Text(context.tr('Go')),
          ),
        ],
      ),
    );
    controller.dispose();
    if (target == null || !_controller.isReady) return;
    await _controller.goToPage(pageNumber: target.clamp(1, count));
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Column(
      children: [
        Expanded(
          child: !_initialPageLoaded
              ? const Center(child: HexagonalLoadingIndicator())
              : _viewer(colors),
        ),
        _pageBar(colors),
      ],
    );
  }

  Widget _viewer(ColorScheme colors) {
    final PdfViewerParams params = PdfViewerParams(
      backgroundColor: colors.surfaceContainerHighest,
      onViewerReady: (document, controller) {
        if (!mounted) return;
        setState(() {
          _pageCount = document.pages.length;
          _error = null;
        });
      },
      onPageChanged: (page) {
        if (page == null || !mounted) return;
        setState(() => _page = page);
        _rememberPage(page);
      },
      loadingBannerBuilder: (context, bytesDownloaded, totalBytes) => Center(
        child: CircularProgressIndicator(
          value: (totalBytes != null && totalBytes > 0)
              ? bytesDownloaded / totalBytes
              : null,
        ),
      ),
      errorBannerBuilder: (context, error, stackTrace, documentRef) {
        // Report after build; the banner itself stays honest and
        // offers the external viewer instead of a dead end.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _error != '$error') {
            setState(() => _error = '$error');
          }
        });
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.picture_as_pdf, size: 56),
                const SizedBox(height: 12),
                Text(context.tr('Could not open this PDF in the app.'),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  '$error',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () => openPdfExternally(
                    context,
                    file: widget.file,
                    url: widget.url,
                  ),
                  icon: const Icon(Icons.open_in_new),
                  label: Text(context.tr('Open externally')),
                ),
              ],
            ),
          ),
        );
      },
    );
    final File? file = widget.file;
    if (file != null) {
      return PdfViewer.file(
        file.path,
        controller: _controller,
        params: params,
        initialPageNumber: _initialPage,
        passwordProvider: _password,
      );
    }
    return PdfViewer.uri(
      Uri.parse(widget.url!),
      controller: _controller,
      params: params,
      initialPageNumber: _initialPage,
      passwordProvider: _password,
      headers: widget.headers,
      timeout: const Duration(seconds: 60),
    );
  }

  Widget _pageBar(ColorScheme colors) {
    final int? count = _pageCount;
    final bool ready = count != null && _error == null;
    return Material(
      color: colors.surfaceContainer,
      child: SafeArea(
        top: false,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              icon: const Icon(Icons.chevron_left),
              tooltip: context.tr('Previous page'),
              onPressed: ready && _page > 1
                  ? () => _controller.goToPage(pageNumber: _page - 1)
                  : null,
            ),
            TextButton(
              onPressed: ready ? _jumpToPage : null,
              child: Text(count == null ? 'Page $_page' : '$_page / $count'),
            ),
            IconButton(
              icon: const Icon(Icons.chevron_right),
              tooltip: context.tr('Next page'),
              onPressed: ready && _page < count
                  ? () => _controller.goToPage(pageNumber: _page + 1)
                  : null,
            ),
            const SizedBox(width: 16),
            IconButton(
              icon: const Icon(Icons.zoom_out),
              tooltip: context.tr('Zoom out'),
              onPressed: ready ? () => _controller.zoomDown() : null,
            ),
            IconButton(
              icon: const Icon(Icons.zoom_in),
              tooltip: context.tr('Zoom in'),
              onPressed: ready ? () => _controller.zoomUp() : null,
            ),
          ],
        ),
      ),
    );
  }
}
