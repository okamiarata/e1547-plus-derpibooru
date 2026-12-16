import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart' show itchHtmlGet;
import 'package:e1547/shared/shared.dart';
import 'package:e1547/topic/topic.dart';
import 'package:flutter/material.dart';

/// itch.io Community in Gallery's Forum button (§480):
/// https://itch.io/community boards → topics → posts,
/// read in-app as guest (website session rides along
/// when connected). Posting stays manual on itch.io
/// until a sanitized HAR proves the write routes.
class ItchForumPage extends StatefulWidget {
  const ItchForumPage({super.key});

  @override
  State<ItchForumPage> createState() => _ItchForumPageState();
}

class _ItchForumPageState extends State<ItchForumPage> {
  final TextEditingController _controller = TextEditingController();
  bool _busy = false;
  String? _error;
  List<ItchForumBoard> _boards = const [];
  ItchForumBoard? _board;
  List<ItchForumTopicSummary> _topics = const [];
  String? _topicsNextUrl;
  ItchForumTopic? _topic;
  String _filter = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadBoards());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<String> _get(String url) =>
      itchHtmlGet(context.read<Client>().dio, url);

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on Object catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadBoards() => _run(() async {
    final String html = await _get(itchCommunityUrl);
    final List<ItchForumBoard> boards = itchForumBoardsFromHtml(html);
    if (!mounted) return;
    setState(() {
      _boards = boards;
      _board = null;
      _topic = null;
      if (boards.isEmpty) {
        _error = 'itch.io Community served no boards. Try again.';
      }
    });
  });

  Future<void> _openBoard(ItchForumBoard board) => _run(() async {
    final String html = await _get(board.url);
    if (!mounted) return;
    setState(() {
      _board = board;
      _topic = null;
      _topics = itchForumTopicsFromHtml(html);
      _topicsNextUrl = itchForumNextUrl(html, currentUrl: board.url);
      if (_topics.isEmpty) {
        _error = 'No topics served on this board yet.';
      }
    });
  });

  Future<void> _openTopic(String url) => _run(() async {
    final String html = await _get(url);
    if (!mounted) return;
    setState(() => _topic = itchForumTopicFromHtml(html, url: url));
  });

  Future<void> _loadMore() => _run(() async {
    final ItchForumTopic? topic = _topic;
    if (topic != null && topic.nextUrl != null) {
      final String html = await _get(topic.nextUrl!);
      if (!mounted) return;
      final ItchForumTopic more = itchForumTopicFromHtml(
        html,
        url: topic.nextUrl!,
      );
      setState(
        () => _topic = ItchForumTopic(
          title: topic.title,
          url: topic.url,
          posts: [...topic.posts, ...more.posts],
          nextUrl: more.nextUrl == topic.nextUrl ? null : more.nextUrl,
        ),
      );
      return;
    }
    final String? next = _topicsNextUrl;
    if (next == null) return;
    final String html = await _get(next);
    if (!mounted) return;
    final Set<String> seen = _topics.map((t) => t.url).toSet();
    setState(() {
      _topics = [
        ..._topics,
        ...itchForumTopicsFromHtml(html).where((t) => seen.add(t.url)),
      ];
      final String? following = itchForumNextUrl(html, currentUrl: next);
      _topicsNextUrl = following == next ? null : following;
    });
  });

  Future<void> _openInput(String input) async {
    final String? url = itchForumUrlFromInput(input);
    if (url == null) {
      setState(
        () => _error =
            'Paste an itch.io Community, board or topic link '
            '(itch.io/community, /board/… or /t/…).',
      );
      return;
    }
    if (url == itchCommunityUrl) {
      await _loadBoards();
    } else if (url.contains('/board/')) {
      await _openBoard(ItchForumBoard(name: 'Board', url: url));
    } else {
      await _openTopic(url);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ItchForumTopic? topic = _topic;
    final ItchForumBoard? board = _board;
    return AdaptiveScaffold(
      appBar: DefaultAppBar(
        title: Text(context.tr('itch.io Community')),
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
                labelText: 'Filter boards, or community/board/topic link',
                hintText: context.tr('Filter, or https://itch.io/community'),
                border: OutlineInputBorder(),
              ),
              onChanged: (value) => setState(() => _filter = value.trim()),
              onSubmitted: _openInput,
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                onPressed: _busy ? null : () => _openInput(_controller.text),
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
            if (topic != null) ..._topicView(topic),
            if (topic == null && board != null) ..._boardView(board),
            if (topic == null && board == null) ..._boardsView(),
          ],
        ),
      ),
    );
  }

  List<Widget> _backButton(String label, VoidCallback onPressed) => [
    const SizedBox(height: 8),
    Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: _busy ? null : onPressed,
        icon: const Icon(Icons.arrow_back),
        label: Text(label),
      ),
    ),
  ];

  List<Widget> _boardsView() {
    final String needle = _filter.toLowerCase();
    final List<ItchForumBoard> shown = [
      for (final ItchForumBoard board in _boards)
        if (needle.isEmpty ||
            board.name.toLowerCase().contains(needle) ||
            board.description.toLowerCase().contains(needle) ||
            board.category.toLowerCase().contains(needle))
          board,
    ];
    final List<Widget> widgets = [];
    String category = '';
    for (final ItchForumBoard board in shown) {
      if (board.category.isNotEmpty && board.category != category) {
        category = board.category;
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(top: 16, bottom: 4),
            child: Text(
              category,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
        );
      }
      widgets.add(
        ListTile(
          leading: const Icon(Icons.forum_outlined),
          title: Text(board.name),
          subtitle: Text(
            [
              if (board.description.isNotEmpty) board.description,
              if (board.lastTopicTitle.isNotEmpty)
                'Last: ${board.lastTopicTitle}',
            ].join('\n'),
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
          onTap: _busy ? null : () => _openBoard(board),
        ),
      );
    }
    return widgets;
  }

  List<Widget> _boardView(ItchForumBoard board) => [
    ..._backButton(
      'All boards',
      () => setState(() {
        _board = null;
        _topics = const [];
        _topicsNextUrl = null;
      }),
    ),
    const SizedBox(height: 8),
    Text(board.name, style: Theme.of(context).textTheme.titleLarge),
    if (board.description.isNotEmpty) ...[
      const SizedBox(height: 4),
      Dimmed(child: Text(board.description)),
    ],
    const SizedBox(height: 8),
    for (final ItchForumTopicSummary summary in _topics)
      ListTile(
        leading: const Icon(Icons.topic_outlined),
        title: Text(summary.title),
        subtitle: summary.meta.isEmpty
            ? null
            : Text(summary.meta, maxLines: 2, overflow: TextOverflow.ellipsis),
        onTap: _busy ? null : () => _openTopic(summary.url),
      ),
    if (_topicsNextUrl != null)
      Center(
        child: OutlinedButton(
          onPressed: _busy ? null : _loadMore,
          child: Text(context.tr('Load older topics')),
        ),
      ),
  ];

  List<Widget> _topicView(ItchForumTopic topic) => [
    ..._backButton(
      _board == null ? 'All boards' : _board!.name,
      () => setState(() => _topic = null),
    ),
    const SizedBox(height: 8),
    Text(topic.title, style: Theme.of(context).textTheme.titleLarge),
    const Divider(height: 32),
    for (final ItchForumPost post in topic.posts) ...[
      Row(
        children: [
          if (post.avatarUrl != null)
            CircleAvatar(backgroundImage: NetworkImage(post.avatarUrl!)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              post.author,
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          if (post.dateText.isNotEmpty) Dimmed(child: Text(post.dateText)),
        ],
      ),
      const SizedBox(height: 8),
      SelectableText(post.body),
      const Divider(height: 32),
    ],
    if (topic.nextUrl != null)
      Center(
        child: OutlinedButton(
          onPressed: _busy ? null : _loadMore,
          child: Text(context.tr('Load more posts')),
        ),
      ),
  ];
}
