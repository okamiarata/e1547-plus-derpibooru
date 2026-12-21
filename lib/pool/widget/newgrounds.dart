import 'dart:async';

import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/widget/element_tile.dart';
import 'package:flutter/material.dart';

typedef NewgroundsComicsLoader =
    Future<List<Post>> Function({
      required bool hot,
      required int page,
      CancelToken? cancelToken,
    });

/// §875 (Okami 2026-12-21 17:09 CST): Newgrounds
/// Comics go to Pools — the art browse/popular
/// listing filtered type=comics (his home/hot comics
/// HARs), newest or hottest, as a grid of comic
/// covers. Tapping one opens its post detail (the
/// comic's pages live on that submission); the author
/// opens their art. Scroll pages by the site offset.
class NewgroundsComicsPoolsPage extends StatefulWidget {
  const NewgroundsComicsPoolsPage({super.key, this.loader});

  final NewgroundsComicsLoader? loader;

  @override
  State<NewgroundsComicsPoolsPage> createState() =>
      _NewgroundsComicsPoolsPageState();
}

class _NewgroundsComicsPoolsPageState extends State<NewgroundsComicsPoolsPage> {
  Client? _client;
  bool _hot = false;
  int _page = 1;
  bool _loadingMore = false;
  bool _ended = false;
  Object? _error;
  List<Post> _comics = const [];
  CancelToken? _cancelToken;

  @override
  void dispose() {
    _cancelToken?.cancel('Newgrounds comics closed.');
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.loader != null) {
      if (_comics.isEmpty && _error == null && !_loadingMore)
        _load(reset: true);
      return;
    }
    final Client client = context.read<Client>();
    if (_client != client) {
      _client = client;
      _load(reset: true);
    }
  }

  Future<void> _load({bool reset = false}) async {
    if (_loadingMore && !reset) return;
    _cancelToken?.cancel('Reloading Newgrounds comics.');
    final CancelToken token = CancelToken();
    _cancelToken = token;
    final int page = reset ? 1 : _page + 1;
    setState(() {
      _loadingMore = true;
      if (reset) {
        _error = null;
        _ended = false;
      }
    });
    try {
      final NewgroundsComicsLoader loader =
          widget.loader ??
          ({required hot, required page, cancelToken}) => context
              .read<Client>()
              .posts
              .newgroundsComics(hot: hot, page: page, cancelToken: cancelToken);
      final List<Post> posts = await loader(
        hot: _hot,
        page: page,
        cancelToken: token,
      );
      if (!mounted || token.isCancelled) return;
      setState(() {
        _page = page;
        _ended = posts.isEmpty;
        _comics = reset
            ? posts
            : [
                ..._comics,
                for (final Post post in posts)
                  if (!_comics.any(
                    (existing) =>
                        existing.sources.firstOrNull ==
                        post.sources.firstOrNull,
                  ))
                    post,
              ];
      });
    } catch (e) {
      if (!mounted || token.isCancelled) return;
      setState(() => _error = e);
    } finally {
      if (mounted && !token.isCancelled) {
        setState(() => _loadingMore = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: SegmentedButton<bool>(
            showSelectedIcon: false,
            expandedInsets: EdgeInsets.zero,
            segments: [
              ButtonSegment(value: false, label: Text(context.tr('New'))),
              ButtonSegment(value: true, label: Text(context.tr('Hot'))),
            ],
            selected: {_hot},
            onSelectionChanged: (selection) {
              if (selection.first == _hot) return;
              setState(() => _hot = selection.first);
              _load(reset: true);
            },
          ),
        ),
        Expanded(child: _body(context)),
      ],
    );
  }

  Widget _body(BuildContext context) {
    if (_comics.isEmpty && _loadingMore) {
      return const Center(child: HexagonalLoadingIndicator());
    }
    if (_comics.isEmpty && _error != null) {
      return IconMessage(
        title: Text(
          context.tr('Failed to load Newgrounds comics: $_error'),
          textAlign: TextAlign.center,
        ),
        icon: const Icon(Icons.warning_amber),
        action: FilledButton(
          onPressed: () => _load(reset: true),
          child: Text(context.tr('Try again')),
        ),
      );
    }
    if (_comics.isEmpty) {
      return IconMessage(
        title: Text(context.tr('No Newgrounds comics found')),
        icon: const Icon(Icons.auto_stories),
      );
    }
    return RefreshIndicator(
      onRefresh: () => _load(reset: true),
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (!_ended &&
              !_loadingMore &&
              notification.metrics.pixels >=
                  notification.metrics.maxScrollExtent - 600) {
            _load();
          }
          return false;
        },
        child: GridView.builder(
          padding: const EdgeInsets.all(12),
          gridDelegate: customGridDelegate(
            context,
            aspectRatio: 0.72,
            spacing: 12,
          ),
          itemCount: _comics.length + (_loadingMore ? 1 : 0),
          itemBuilder: (context, index) {
            if (index >= _comics.length) {
              return const Center(child: HexagonalLoadingIndicator());
            }
            final Post comic = _comics[index];
            return ElementTile(
              cover: comic.preview == null
                  ? const Center(child: Icon(Icons.auto_stories))
                  : Image.network(
                      comic.preview!,
                      fit: BoxFit.cover,
                      width: double.infinity,
                      height: double.infinity,
                      headers: mediaHttpHeaders(comic.preview!),
                      errorBuilder: (_, _, _) =>
                          const Center(child: Icon(Icons.auto_stories)),
                    ),
              title: comic.description.split('\n').first,
              subtitle: comic.uploaderName ?? 'Newgrounds',
              sectionIcon: Icons.auto_stories,
              onSubtitleTap: comic.uploaderName == null
                  ? null
                  : () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => preserveClientRoute(
                          context,
                          PostsPage(
                            params: PostParams(
                              tags: 'artist:${comic.uploaderName}',
                            ),
                          ),
                        ),
                      ),
                    ),
              onTap: () => defaultPushPostDetail(context, comic),
            );
          },
        ),
      ),
    );
  }
}
