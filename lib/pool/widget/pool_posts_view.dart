import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;

/// The three pool view modes for a loaded post list (the
/// synthetic folder/character/artist pools): grid, downward
/// reading with every page in order at natural aspect, and
/// sideways page-by-page with counter. Same selector and
/// preference as Creator/Fiction Comics and Gallery pools.
///
/// §1085 propuesta B: en vertical/lateral se registra la
/// marca de progreso local y se puede regresar a la página
/// exacta; en grid no se crea ni se mueve la marca.
class PoolPostsView extends StatefulWidget {
  const PoolPostsView({
    super.key,
    required this.posts,
    required this.mode,
    required this.onTapPost,
    this.shrinkWrap = false,
    this.progressKey,
    this.progressTitle,
    this.progressHost,
    this.autoResume = false,
  });

  final List<Post> posts;
  final ComicViewMode mode;
  final ValueChanged<int> onTapPost;

  /// Inside an outer scroll view (Pixiv collection info below
  /// the works, §102): grid/vertical size to content and the
  /// sideways reader takes a fixed page height.
  final bool shrinkWrap;

  /// Identidad §1085; por defecto se deriva de la primera
  /// página/pool compartido.
  final String? progressKey;
  final String? progressTitle;
  final String? progressHost;
  final bool autoResume;

  @override
  State<PoolPostsView> createState() => _PoolPostsViewState();
}

class _PoolPostsViewState extends State<PoolPostsView> {
  final PageController _controller = PageController();
  final ScrollController _scroll = ScrollController();
  int _index = 0;
  ReadingProgressEntry? _entry;
  bool _banner = false;
  bool _resumed = false;

  String get _host =>
      widget.progressHost ?? ReadingProgressScope.maybeOf(context)?.host ?? '';
  String get _key {
    final ReadingProgressScope? scope = ReadingProgressScope.maybeOf(context);
    if (widget.progressKey != null) return widget.progressKey!;
    if (scope != null) return scope.progressKey;
    final Post? first = widget.posts.firstOrNull;
    final int? pool = first?.pools?.firstOrNull;
    return '$_host|${pool != null ? 'pool:$pool' : 'post:${first?.id ?? 0}'}';
  }

  String get _title =>
      widget.progressTitle ??
      ReadingProgressScope.maybeOf(context)?.title ??
      (widget.posts.firstOrNull?.description.split('\n').first.trim() ?? '');

  bool get _autoResume =>
      widget.autoResume ||
      (ReadingProgressScope.maybeOf(context)?.autoResume ?? false);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadEntry());
  }

  @override
  void didUpdateWidget(PoolPostsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mode != widget.mode &&
        widget.mode != ComicViewMode.grid &&
        !_resumed) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeResume());
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _loadEntry() async {
    final ReadingProgressEntry? entry = await ReadingProgressStore.get(_key);
    if (!mounted || entry == null) return;
    setState(() {
      _entry = entry;
      _banner = entry.finished;
    });
    _maybeResume();
  }

  void _maybeResume() {
    final ReadingProgressEntry? entry = _entry;
    if (entry == null || _resumed || widget.mode == ComicViewMode.grid) {
      return;
    }
    // §1396: reabrir en lectura regresa directo (§1085
    // solo auto desde History; Okami pidió siempre).
    if (!_autoResume && !readingAutoResume(entry)) return;
    _resumed = true;
    _jumpToEntry(entry);
  }

  void _jumpToEntry(ReadingProgressEntry entry) {
    final int index = entry.finished
        ? 0
        : readingResumeIndex(entry, [for (final p in widget.posts) p.id]);
    setState(() {
      _index = index;
      _banner = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.mode == ComicViewMode.lateral && _controller.hasClients) {
        _controller.jumpToPage(index);
      } else if (widget.mode == ComicViewMode.vertical &&
          _scroll.hasClients &&
          _scroll.position.hasContentDimensions) {
        _scroll.jumpTo(
          (entry.finished ? 0 : entry.fraction) *
              _scroll.position.maxScrollExtent,
        );
      }
    });
  }

  void _record(int index, {double fraction = 0}) {
    if (widget.mode == ComicViewMode.grid || widget.posts.isEmpty) return;
    final Post post = widget.posts[index.clamp(0, widget.posts.length - 1)];
    ReadingProgressStore.record(
      key: _key,
      host: _host,
      title: _title,
      cover: widget.posts.first.preview ?? widget.posts.first.sample,
      poolId: ReadingProgressScope.maybeOf(context)?.poolId,
      poolTag: ReadingProgressScope.maybeOf(context)?.poolTag,
      pageId: post.id,
      pageIndex: index,
      total: widget.posts.length,
      fraction: fraction,
      nsfw: widget.posts.any((p) => p.rating != Rating.s),
      prohibited: postIsProhibited(host: _host, post: post),
    ).then((entry) {
      if (mounted && entry != null) _entry = entry;
    });
  }

  void _onScroll() {
    if (widget.mode != ComicViewMode.vertical ||
        !_scroll.hasClients ||
        widget.posts.isEmpty) {
      return;
    }
    final ScrollPosition position = _scroll.position;
    if (!position.hasContentDimensions || position.maxScrollExtent <= 0) {
      return;
    }
    final double fraction = (position.pixels / position.maxScrollExtent).clamp(
      0.0,
      1.0,
    );
    final int index = (fraction * (widget.posts.length - 1)).round().clamp(
      0,
      widget.posts.length - 1,
    );
    if (index != _index) setState(() => _index = index);
    _record(index, fraction: fraction);
  }

  Widget _withProgress(Widget view) {
    if (widget.mode == ComicViewMode.grid || widget.posts.isEmpty) {
      return view;
    }
    final ReadingProgressEntry? entry = _entry;
    return Stack(
      children: [
        Positioned.fill(child: view),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: ReadingProgressOverlay(
            index: _index.clamp(0, widget.posts.length - 1),
            total: widget.posts.length,
            finished: entry?.finished ?? false,
          ),
        ),
        if (_banner && entry != null)
          Positioned(
            left: 12,
            right: 12,
            top: 12,
            child: Material(
              elevation: 4,
              borderRadius: BorderRadius.circular(12),
              child: ListTile(
                dense: true,
                title: Text(
                  entry.finished
                      ? 'Ya lo terminaste'
                      : 'Te quedaste en la pág. ${entry.pageIndex + 1}',
                ),
                trailing: TextButton(
                  onPressed: () => _jumpToEntry(entry),
                  child: Text(entry.finished ? 'Releer' : 'Continuar'),
                ),
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<Post> posts = widget.posts;
    final Widget view = switch (widget.mode) {
      ComicViewMode.grid => GridView.builder(
        shrinkWrap: widget.shrinkWrap,
        physics: widget.shrinkWrap
            ? const NeverScrollableScrollPhysics()
            : null,
        padding: const EdgeInsets.all(12),
        gridDelegate: customGridDelegate(
          context,
          aspectRatio: 0.72,
          spacing: 12,
        ),
        itemCount: posts.length,
        itemBuilder: (context, i) =>
            PostTile(post: posts[i], onTap: () => widget.onTapPost(i)),
      ),
      ComicViewMode.vertical => ListView.builder(
        controller: widget.shrinkWrap ? null : _scroll,
        shrinkWrap: widget.shrinkWrap,
        physics: widget.shrinkWrap
            ? const NeverScrollableScrollPhysics()
            : null,
        scrollCacheExtent: const ScrollCacheExtent.pixels(2400),
        itemCount: posts.length,
        itemBuilder: (context, i) => InkWell(
          key: ValueKey('pool-page-$i-${posts[i].id}'),
          onTap: () => widget.onTapPost(i),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ImageCacheSizeProvider(
                size: 1200,
                child: PostComicTile(
                  post: posts[i],
                  onTap: () => widget.onTapPost(i),
                  size: postComicReadDownSize(posts[i]),
                  keepAlive: true,
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  '${i + 1} / ${posts.length} · '
                  '${posts[i].description.split('\n').first}',
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
      ComicViewMode.lateral => SizedBox(
        height: widget.shrinkWrap ? 560 : null,
        child: Stack(
          children: [
            SidewaysPageScope(
              controller: _controller,
              counterCount: posts.length,
              child: PageView.builder(
                controller: _controller,
                itemCount: posts.length,
                onPageChanged: (i) {
                  setState(() => _index = i);
                  _record(
                    i,
                    fraction: posts.length <= 1 ? 1 : i / (posts.length - 1),
                  );
                },
                itemBuilder: (context, i) => LateralComicPage(
                  pageKey: posts[i].id,
                  child: ImageCacheSizeProvider(
                    size: 1600,
                    child: PostComicTile(
                      post: posts[i],
                      onTap: () => widget.onTapPost(i),
                      keepAlive: true,
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              right: 12,
              bottom: 12,
              child: LayoutBuilder(
                builder: (context, constraints) => constraints.maxWidth >= 700
                    ? const SizedBox.shrink()
                    : LateralPageCounter(
                        index: _index.clamp(0, posts.length - 1),
                        count: posts.length,
                      ),
              ),
            ),
          ],
        ),
      ),
    };
    final Widget wrapped = _withProgress(view);
    return widget.shrinkWrap ? wrapped : PlaybackBodyPadding(child: wrapped);
  }
}
