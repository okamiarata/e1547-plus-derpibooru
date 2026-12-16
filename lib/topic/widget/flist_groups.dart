import 'package:dio/dio.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/flist_groups.dart';
import 'package:e1547/studio/widget/fanfics.dart';
import 'package:flutter/material.dart';

/// F-List Groups in Gallery's Forum button (Okami,
/// 2026-12-10): the group_browse.php index loads on open
/// (405 groups on one page in the HAR, filtered locally);
/// tapping a group, or pasting a group/forum/thread link or
/// group name, browses its threads in-app, and a story
/// thread imports as a fanfic. Same shared parser as the
/// Feeds subscription and fanfic import.
class FListGroupsPage extends StatefulWidget {
  const FListGroupsPage({super.key});

  @override
  State<FListGroupsPage> createState() => _FListGroupsPageState();
}

class _FListGroupsPageState extends State<FListGroupsPage> {
  final TextEditingController _controller = TextEditingController();
  final Dio _dio = Dio();
  bool _busy = false;
  String? _error;
  FListGroupListing? _listing;
  FListGroupThread? _thread;
  List<FListGroupSummary> _index = const [];
  String _filter = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadIndex());
  }

  Future<void> _loadIndex() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final List<FListGroupSummary> groups = await fetchFListGroupsIndex(
        _dio,
        headers: _headers,
      );
      if (mounted) setState(() => _index = groups);
    } on Object catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _dio.close();
    super.dispose();
  }

  Map<String, String>? get _headers => context.read<Client>().identity.headers;

  Future<void> _load(String input) async {
    final String? url = fListGroupUrlFromInput(input);
    if (url == null) {
      setState(
        () => _error =
            'Paste an F-List group, forum or thread link, '
            'or type a group name.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final String? threadId = parseFListThreadId(url);
      if (threadId != null) {
        final FListGroupThread thread = await fetchFListGroupThread(
          _dio,
          threadId,
          headers: _headers,
        );
        if (!mounted) return;
        setState(() {
          _thread = thread;
          _listing = null;
        });
      } else {
        final FListGroupListing listing = await fetchFListGroupListing(
          _dio,
          url,
          headers: _headers,
        );
        if (!mounted) return;
        setState(() {
          _listing = listing;
          _thread = null;
          if (listing.threads.isEmpty && listing.forums.isEmpty) {
            _error =
                'No discussions or threads served on that page. '
                'Paste a forum or thread link.';
          }
        });
      }
    } on Object catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final FListGroupThread? thread = _thread;
    final FListGroupListing? listing = _listing;
    return AdaptiveScaffold(
      appBar: DefaultAppBar(
        title: Text(context.tr('F-List Groups')),
        actions: [ContextDrawerButton()],
      ),
      drawer: routerDrawerFor(context),
      body: LimitedWidthLayout(
        child: ListView(
          padding: defaultActionListPadding,
          children: [
            TextField(
              controller: _controller,
              decoration: InputDecoration(
                labelText: 'Filter groups, or group/forum/thread link',
                hintText: context.tr(
                  'Filter, group name or https://www.f-list.net/group.php?…',
                ),
                border: OutlineInputBorder(),
              ),
              onChanged: (value) => setState(() => _filter = value.trim()),
              onSubmitted: _load,
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                onPressed: _busy ? null : () => _load(_controller.text),
                icon: const Icon(Icons.forum_outlined),
                label: Text(context.tr('Open')),
              ),
            ),
            if (_busy) const LinearProgressIndicator(),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            if (listing == null && thread == null && _index.isNotEmpty) ...[
              const SizedBox(height: 16),
              Builder(
                builder: (context) {
                  final String needle = _filter.toLowerCase();
                  final List<FListGroupSummary> shown = [
                    for (final FListGroupSummary group in _index)
                      if (needle.isEmpty ||
                          group.name.toLowerCase().contains(needle) ||
                          group.description.toLowerCase().contains(needle))
                        group,
                  ];
                  final List<FListGroupSummary> capped = shown
                      .take(60)
                      .toList();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '${shown.length} groups'
                        '${shown.length > capped.length ? ' — showing first ${capped.length}, filter to narrow' : ''}',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      for (final FListGroupSummary group in capped)
                        ListTile(
                          leading: SizedBox(
                            width: 48,
                            height: 48,
                            child: group.avatarUrl == null
                                ? const Icon(Icons.forum_outlined)
                                : ClipOval(
                                    child: Image.network(
                                      group.avatarUrl!,
                                      fit: BoxFit.cover,
                                      errorBuilder: (context, error, stack) =>
                                          const Icon(Icons.forum_outlined),
                                    ),
                                  ),
                          ),
                          title: Text(group.name),
                          subtitle: Text(
                            [
                              if (group.joined) 'Joined',
                              if (group.section.isNotEmpty) group.section,
                              if (group.description.isNotEmpty)
                                group.description,
                              if (group.stats.isNotEmpty) group.stats,
                            ].join(' · '),
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: _busy ? null : () => _load(group.url),
                        ),
                    ],
                  );
                },
              ),
            ],
            if (listing != null || thread != null) ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _busy
                      ? null
                      : () => setState(() {
                          _listing = null;
                          _thread = null;
                          _error = null;
                        }),
                  icon: const Icon(Icons.arrow_back),
                  label: Text(context.tr('All groups')),
                ),
              ),
            ],
            if (listing != null) ...[
              const SizedBox(height: 16),
              Text(
                listing.title,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              if (listing.groupUrl.isNotEmpty && listing.forumName.isNotEmpty)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _busy ? null : () => _load(listing.groupUrl),
                    icon: const Icon(Icons.arrow_back),
                    label: Text(listing.groupName),
                  ),
                ),
              // Group page: discussions first (General, Stories,
              // …); topics live inside each forum, like the site.
              for (final FListForumSummary forum in listing.forums)
                ListTile(
                  leading: const Icon(Icons.forum_outlined),
                  title: Text(forum.name),
                  subtitle: Text(
                    [
                      if (forum.description.isNotEmpty) forum.description,
                      if (forum.stats.isNotEmpty) forum.stats,
                    ].join(' · '),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: _busy ? null : () => _load(forum.url),
                ),
              if (listing.forums.isEmpty)
                for (final FListThreadSummary summary in listing.threads)
                  ListTile(
                    leading: const Icon(Icons.topic_outlined),
                    title: Text(summary.title),
                    onTap: _busy ? null : () => _load(summary.url),
                  ),
            ],
            if (thread != null) ...[
              const SizedBox(height: 16),
              Text(thread.title, style: Theme.of(context).textTheme.titleLarge),
              if (thread.groupName.isNotEmpty || thread.forumName.isNotEmpty)
                Dimmed(
                  child: Text(
                    [
                      thread.groupName,
                      thread.forumName,
                    ].where((part) => part.isNotEmpty).join(' — '),
                  ),
                ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: () => showFanficImportDialog(
                      context,
                      initialInput: thread.url,
                    ),
                    icon: const Icon(Icons.menu_book_outlined),
                    label: Text(context.tr('Read / Import fanfic')),
                  ),
                  if (thread.groupUrl.isNotEmpty)
                    OutlinedButton(
                      onPressed: () => _load(thread.groupUrl),
                      child: Text(context.tr('Group')),
                    ),
                  if (thread.forumUrl.isNotEmpty)
                    OutlinedButton(
                      onPressed: () => _load(thread.forumUrl),
                      child: Text(context.tr('Forum')),
                    ),
                ],
              ),
              const Divider(height: 32),
              for (final FListGroupPost post in thread.posts) ...[
                Row(
                  children: [
                    if (post.avatarUrl != null)
                      CircleAvatar(
                        backgroundImage: NetworkImage(post.avatarUrl!),
                      ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        post.author,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                    if (post.dateText.isNotEmpty)
                      Dimmed(child: Text(post.dateText)),
                  ],
                ),
                const SizedBox(height: 8),
                SelectableText(post.bodyText),
                const Divider(height: 32),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
