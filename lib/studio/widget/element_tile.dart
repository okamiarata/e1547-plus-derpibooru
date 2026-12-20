import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/data/l10n.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

/// §414: the unified element tile, Creator-style, for Homes
/// and element grids (Characters, Stories, Lore, Comics,
/// Multimedia, References… — everything except the Card
/// surfaces: Feeds/Journals/Stories cards keep their Cards).
///
/// Layout, identical everywhere:
/// - cover fills the tile;
/// - title/subtitle on a semi-transparent strip at the
///   bottom (the Creator caption), never a solid block below;
/// - like heart in the top-left corner (when the element
///   can be liked);
/// - section/kind icon in the top-right corner;
/// - play affordance in a corner (bottom-right, above the
///   strip), never dead-center over the cover;
/// - optional ⋮ menu at the right end of the strip.
class ElementTile extends StatelessWidget {
  const ElementTile({
    super.key,
    required this.cover,
    required this.title,
    this.subtitle = '',
    this.sectionIcon,
    this.sectionIconWidget,
    this.liked = false,
    this.onLike,
    this.onBookmark,
    this.playable = false,
    this.playing = false,
    this.onTap,
    this.onLongPress,
    this.onMenu,
    this.menuWidget,
    this.onSubtitleTap,
    this.sourceIcon,
    this.subtitleWidget,
    this.topLeftAction,
  });

  final Widget cover;
  final String title;
  final String subtitle;
  final IconData? sectionIcon;

  /// §517: hand-painted section glyph (character type
  /// horseshoe/d20 sentinels have no font glyph — rendering
  /// them as [Icon] showed a tofu box). Wins over
  /// [sectionIcon]; same black circle, same corner.
  final Widget? sectionIconWidget;
  final bool liked;
  final VoidCallback? onLike;

  /// §800: bookmark bubble in the same top-left corner,
  /// for elements with no account-synced like (anime
  /// series): bookmarks are the local save, never a
  /// local-only heart.
  final VoidCallback? onBookmark;
  final bool playable;
  final bool playing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onMenu;
  final Widget? menuWidget;
  final VoidCallback? onSubtitleTap;

  /// §498: source favicon at the bottom, in the strip
  /// (never a header above the tile).
  final Widget? sourceIcon;

  /// §588: rich subtitle in the strip (folder counts in
  /// the theme accent); wins over [subtitle].
  final Widget? subtitleWidget;

  /// §638: extra bubble action top-left (pool Subscribe),
  /// beside the like heart when both show.
  final Widget? topLeftAction;

  @override
  Widget build(BuildContext context) {
    // §650: clean post tiles — same switch as Gallery
    // post tiles; hide strip/bubbles, image only.
    Settings? settings;
    try {
      settings = context.read<Settings?>();
    } on Object catch (_) {
      settings = null;
    }
    if (settings == null) return _build(context, false);
    return ValueListenableBuilder<bool>(
      valueListenable: settings.cleanPostTiles,
      builder: (context, clean, _) => _build(context, clean),
    );
  }

  Widget _build(BuildContext context, bool clean) {
    final Color accent = Theme.of(context).colorScheme.primary;
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Stack(
          fit: StackFit.expand,
          children: [
            cover,
            if (!clean &&
                (onLike != null || onBookmark != null || topLeftAction != null))
              Positioned(
                top: 4,
                left: 4,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (topLeftAction != null) topLeftAction!,
                    if (topLeftAction != null &&
                        (onLike != null || onBookmark != null))
                      const SizedBox(width: 6),
                    if (onBookmark != null)
                      Material(
                        color: Colors.black45,
                        shape: const CircleBorder(),
                        child: IconButton(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints.tightFor(
                            width: 36,
                            height: 36,
                          ),
                          icon: const Icon(
                            Icons.bookmark_border,
                            color: Colors.white,
                            size: 20,
                          ),
                          tooltip: 'Add to Bookmarks',
                          onPressed: onBookmark,
                        ),
                      ),
                    if (onBookmark != null && onLike != null)
                      const SizedBox(width: 6),
                    if (onLike != null)
                      Material(
                        color: Colors.black45,
                        shape: const CircleBorder(),
                        child: IconButton(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints.tightFor(
                            width: 36,
                            height: 36,
                          ),
                          icon: Icon(
                            liked ? Icons.favorite : Icons.favorite_border,
                            color: liked ? accent : Colors.white,
                            size: 20,
                          ),
                          tooltip: liked ? 'Remove from favorites' : 'Like',
                          onPressed: onLike,
                        ),
                      ),
                  ],
                ),
              ),
            if (!clean && (sectionIcon != null || sectionIconWidget != null))
              Positioned(
                top: 4,
                right: 4,
                child: IgnorePointer(
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: const BoxDecoration(
                      color: Colors.black45,
                      shape: BoxShape.circle,
                    ),
                    child:
                        sectionIconWidget ??
                        Icon(sectionIcon, color: Colors.white, size: 18),
                  ),
                ),
              ),
            if (!clean && playable)
              Positioned(
                right: 8,
                bottom: subtitle.isEmpty ? 52 : 68,
                child: IgnorePointer(
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: const BoxDecoration(
                      color: Colors.black54,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      playing ? Icons.graphic_eq : Icons.play_arrow,
                      color: Colors.white,
                      size: 22,
                    ),
                  ),
                ),
              ),
            if (!clean)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  color: Colors.black54,
                  padding: EdgeInsets.fromLTRB(
                    8,
                    6,
                    onMenu == null && menuWidget == null ? 8 : 0,
                    6,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      if (sourceIcon != null) ...[
                        Padding(
                          padding: const EdgeInsets.only(right: 6, bottom: 2),
                          child: sourceIcon,
                        ),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white),
                            ),
                            if (subtitleWidget != null)
                              subtitleWidget!
                            else if (subtitle.isNotEmpty)
                              GestureDetector(
                                onTap: onSubtitleTap,
                                child: Text(
                                  subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (menuWidget != null) menuWidget!,
                      if (onMenu != null)
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints.tightFor(
                            width: 36,
                            height: 36,
                          ),
                          icon: const Icon(
                            Icons.more_vert,
                            color: Colors.white,
                          ),
                          tooltip: context.tr('Options'),
                          onPressed: onMenu,
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// §414 corner play badge for tiles that keep their own
/// Creator strip/badge (manual/source Creator tiles): play
/// sits in the bottom-right corner above the strip, never
/// centered over the cover.
class ElementPlayCorner extends StatelessWidget {
  const ElementPlayCorner({super.key, this.bottom = 64});

  final double bottom;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      right: 8,
      bottom: bottom,
      child: const IgnorePointer(
        child: CircleAvatar(
          radius: 18,
          backgroundColor: Colors.black54,
          child: Icon(Icons.play_arrow, color: Colors.white, size: 22),
        ),
      ),
    );
  }
}

/// §577: bubble corner icon (journal/post/kind) over a
/// cover, same black circle as [ElementTile]'s section
/// icon — for Cards whose cover is not an ElementTile.
class CornerBubbleIcon extends StatelessWidget {
  const CornerBubbleIcon({super.key, required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: const BoxDecoration(
          color: Colors.black45,
          shape: BoxShape.circle,
        ),
        child: Icon(icon, color: Colors.white, size: 18),
      ),
    );
  }
}

/// §577/§596: translucent grey box over the bottom of a
/// cover/hover (Cards, Tasks, ShopList) — the same strip
/// [ElementTile] paints. §596: the card's info (preview,
/// tags, date) rides INSIDE this box as [details], never in
/// a solid block below the cover. Text never swallows taps;
/// an optional [trailing] (checkbox, menu, actions) stays
/// tappable.
class TranslucentCoverStrip extends StatelessWidget {
  const TranslucentCoverStrip({
    super.key,
    required this.title,
    this.subtitle = '',
    this.trailing,
    this.titleStyle,
    this.details,
  });

  final String title;
  final String subtitle;
  final Widget? trailing;
  final TextStyle? titleStyle;

  /// §596: extra card info inside the translucent box.
  final Widget? details;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.black54,
      padding: EdgeInsets.fromLTRB(8, 4, trailing == null ? 8 : 0, 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                IgnorePointer(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style:
                            titleStyle ?? const TextStyle(color: Colors.white),
                      ),
                      if (subtitle.isNotEmpty)
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                          ),
                        ),
                    ],
                  ),
                ),
                if (details != null) ...[
                  const SizedBox(height: 4),
                  DefaultTextStyle(
                    style: const TextStyle(color: Colors.white70, fontSize: 13),
                    child: details!,
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}
