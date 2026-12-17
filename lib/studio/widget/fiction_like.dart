import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

/// §654: shared Fiction like state. Stories and lore
/// already carry FeedMark favourites in their sections
/// (`story:<id>` / `lore:<id>`); Fiction Home tiles and
/// detail pages read/write the same mark, so the heart
/// stays in sync everywhere. Missions/Quests do not use
/// likes and never get one here.
String storyMarkKey(int storyId) => 'story:$storyId';
String loreMarkKey(int loreId) => 'lore:$loreId';

/// Heart button bound to one FeedMark key: outline until
/// liked, filled when liked, refreshed live on every
/// mark change.
class FictionLikeButton extends StatefulWidget {
  const FictionLikeButton({
    super.key,
    required this.markKey,
    this.title,
    this.compact = false,
    this.color,
  });

  final String markKey;
  final String? title;
  final bool compact;
  final Color? color;

  @override
  State<FictionLikeButton> createState() => _FictionLikeButtonState();
}

class _FictionLikeButtonState extends State<FictionLikeButton> {
  StudioRepository? _marks;
  bool _liked = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    try {
      _marks = StudioRepository(database: context.read<AppStorage>().sqlite);
    } on Object {
      _marks = null;
    }
    StudioRepository.version.addListener(_reload);
    _reload();
  }

  @override
  void didUpdateWidget(FictionLikeButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.markKey != widget.markKey) _reload();
  }

  @override
  void dispose() {
    StudioRepository.version.removeListener(_reload);
    super.dispose();
  }

  Future<void> _reload() async {
    final StudioRepository? marks = _marks;
    if (marks == null) return;
    final FeedMark? mark = await marks.getFeedMark(widget.markKey);
    if (mounted) setState(() => _liked = mark?.favorite ?? false);
  }

  Future<void> _toggle() async {
    final StudioRepository? marks = _marks;
    if (marks == null || _busy) return;
    final bool liked = !_liked;
    setState(() {
      _liked = liked;
      _busy = true;
    });
    try {
      await marks.setFeedMarkFields(
        widget.markKey,
        favorite: liked,
        title: widget.title,
      );
    } on Object {
      if (mounted) setState(() => _liked = !liked);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      visualDensity: widget.compact ? VisualDensity.compact : null,
      padding: widget.compact ? EdgeInsets.zero : null,
      constraints: widget.compact
          ? const BoxConstraints(minWidth: 36, minHeight: 36)
          : null,
      icon: Icon(
        _liked ? Icons.favorite : Icons.favorite_border,
        color: _liked ? Theme.of(context).colorScheme.primary : widget.color,
      ),
      tooltip: _liked ? 'Remove from favourites' : 'Like',
      onPressed: _busy || _marks == null ? null : _toggle,
    );
  }
}

/// §654: wraps an [ElementTile] builder with the shared
/// like state for [markKey], so Home tiles show the same
/// outline/filled heart as their section.
class FictionLikeTile extends StatefulWidget {
  const FictionLikeTile({
    super.key,
    required this.markKey,
    this.title,
    required this.builder,
  });

  final String? markKey;
  final String? title;
  final Widget Function(bool liked, VoidCallback? onLike) builder;

  @override
  State<FictionLikeTile> createState() => _FictionLikeTileState();
}

class _FictionLikeTileState extends State<FictionLikeTile> {
  StudioRepository? _marks;
  bool _liked = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    try {
      _marks = StudioRepository(database: context.read<AppStorage>().sqlite);
    } on Object {
      _marks = null;
    }
    StudioRepository.version.addListener(_reload);
    _reload();
  }

  @override
  void didUpdateWidget(FictionLikeTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.markKey != widget.markKey) _reload();
  }

  @override
  void dispose() {
    StudioRepository.version.removeListener(_reload);
    super.dispose();
  }

  Future<void> _reload() async {
    final StudioRepository? marks = _marks;
    final String? key = widget.markKey;
    if (marks == null || key == null) return;
    final FeedMark? mark = await marks.getFeedMark(key);
    if (mounted) setState(() => _liked = mark?.favorite ?? false);
  }

  Future<void> _toggle() async {
    final StudioRepository? marks = _marks;
    final String? key = widget.markKey;
    if (marks == null || key == null || _busy) return;
    final bool liked = !_liked;
    setState(() {
      _liked = liked;
      _busy = true;
    });
    try {
      await marks.setFeedMarkFields(key, favorite: liked, title: widget.title);
    } on Object {
      if (mounted) setState(() => _liked = !liked);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return widget.builder(
      _liked,
      widget.markKey == null || _marks == null ? null : _toggle,
    );
  }
}
