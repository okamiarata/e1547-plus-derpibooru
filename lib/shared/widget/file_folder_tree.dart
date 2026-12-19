import 'package:dio/dio.dart';
import 'package:e1547/shared/data/file_listing.dart';
import 'package:e1547/shared/widget/hexagonal_loading.dart';
import 'package:flutter/material.dart';

/// §701 folder tree for file sources (Okami 2026-12-18):
/// the folder icon beside the tiles button opens this
/// tree for WebDAV/Nextcloud/IWIFTP instead of forcing
/// entry-by-entry navigation (IWIFTP Home grabbed the
/// first folder, Animals, with no way to choose). The
/// chevron expands a folder in place; tapping the row
/// chooses it. Returns the chosen folder URL, the root
/// URL for "All folders", or null when dismissed.
/// Credentials ride only as the listing auth headers to
/// that same server, never in the returned URL.
Future<String?> showFileFolderTreeSheet(
  BuildContext context, {
  required String title,
  required String rootUrl,
  String username = '',
  String secret = '',
  String? currentUrl,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Text(
                title,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  ListTile(
                    leading: const Icon(Icons.folder_open_outlined),
                    title: const Text('All folders'),
                    selected: currentUrl == null || currentUrl == rootUrl,
                    onTap: () => Navigator.of(context).pop(rootUrl),
                  ),
                  _FolderTreeNode(
                    name: Uri.tryParse(rootUrl)?.host ?? 'Root',
                    url: rootUrl,
                    depth: 0,
                    username: username,
                    secret: secret,
                    currentUrl: currentUrl,
                    initiallyExpanded: true,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _FolderTreeNode extends StatefulWidget {
  const _FolderTreeNode({
    required this.name,
    required this.url,
    required this.depth,
    required this.username,
    required this.secret,
    required this.currentUrl,
    this.initiallyExpanded = false,
  });

  final String name;
  final String url;
  final int depth;
  final String username;
  final String secret;
  final String? currentUrl;
  final bool initiallyExpanded;

  @override
  State<_FolderTreeNode> createState() => _FolderTreeNodeState();
}

class _FolderTreeNodeState extends State<_FolderTreeNode> {
  late bool _expanded = widget.initiallyExpanded;
  Future<List<FileListingEntry>>? _children;

  Future<List<FileListingEntry>> _load() async {
    final List<FileListingEntry> entries = await fetchFileListing(
      Dio(),
      widget.url,
      username: widget.username,
      secret: widget.secret,
    );
    return [
      for (final FileListingEntry entry in entries)
        if (entry.isFolder) entry,
    ];
  }

  void _toggle() {
    setState(() {
      _expanded = !_expanded;
      if (_expanded) _children ??= _load();
    });
  }

  @override
  void initState() {
    super.initState();
    if (_expanded) _children = _load();
  }

  @override
  Widget build(BuildContext context) {
    final bool selected = widget.currentUrl == widget.url;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          contentPadding: EdgeInsets.only(
            left: 16 + widget.depth * 24,
            right: 8,
          ),
          leading: Icon(_expanded ? Icons.folder_open : Icons.folder_outlined),
          title: Text(widget.name, overflow: TextOverflow.ellipsis),
          selected: selected,
          trailing: IconButton(
            icon: Icon(_expanded ? Icons.expand_less : Icons.expand_more),
            tooltip: _expanded ? 'Collapse' : 'Expand',
            onPressed: _toggle,
          ),
          onTap: () => Navigator.of(context).pop(widget.url),
        ),
        if (_expanded)
          FutureBuilder<List<FileListingEntry>>(
            future: _children,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Padding(
                  padding: EdgeInsets.only(
                    left: 40 + widget.depth * 24,
                    right: 16,
                    bottom: 8,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${snapshot.error}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      TextButton(
                        onPressed: () => setState(() => _children = _load()),
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                );
              }
              if (!snapshot.hasData) {
                return const Padding(
                  padding: EdgeInsets.all(12),
                  child: Center(child: HexagonalLoadingIndicator(size: 28)),
                );
              }
              if (snapshot.data!.isEmpty) {
                return Padding(
                  padding: EdgeInsets.only(
                    left: 40 + widget.depth * 24,
                    bottom: 8,
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'No subfolders',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                );
              }
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final FileListingEntry entry in snapshot.data!)
                    _FolderTreeNode(
                      name: entry.name,
                      url: entry.url,
                      depth: widget.depth + 1,
                      username: widget.username,
                      secret: widget.secret,
                      currentUrl: widget.currentUrl,
                    ),
                ],
              );
            },
          ),
      ],
    );
  }
}
