import 'package:e1547/shared/data/l10n.dart';
import 'package:flutter/material.dart';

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
    this.playable = false,
    this.playing = false,
    this.onTap,
    this.onLongPress,
    this.onMenu,
    this.menuWidget,
    this.onSubtitleTap,
    this.sourceIcon,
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

  @override
  Widget build(BuildContext context) {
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
            if (onLike != null)
              Positioned(
                top: 4,
                left: 4,
                child: Material(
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
              ),
            if (sectionIcon != null || sectionIconWidget != null)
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
            if (playable)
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
                  crossAxisAlignment: CrossAxisAlignment.end,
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
                          if (subtitle.isNotEmpty)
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
                        icon: const Icon(Icons.more_vert, color: Colors.white),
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

/// §577: translucent title strip over the bottom of a
/// cover/hover (Cards, Tasks, ShopList) — the same strip
/// [ElementTile] paints, for surfaces that keep their own
/// body below the cover. Text never swallows taps; an
/// optional [trailing] (checkbox, menu) stays tappable.
class TranslucentCoverStrip extends StatelessWidget {
  const TranslucentCoverStrip({
    super.key,
    required this.title,
    this.subtitle = '',
    this.trailing,
    this.titleStyle,
  });

  final String title;
  final String subtitle;
  final Widget? trailing;
  final TextStyle? titleStyle;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.black54,
      padding: EdgeInsets.fromLTRB(8, 6, trailing == null ? 8 : 0, 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: IgnorePointer(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: titleStyle ?? const TextStyle(color: Colors.white),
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
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}
