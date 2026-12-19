import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter/material.dart';

class TagCard extends StatelessWidget {
  const TagCard({
    super.key,
    required this.tag,
    this.category,
    this.icon,
    this.label,
    this.searchTag,
    this.aboutOnTap = false,
    this.onTapOverride,
  });

  final String tag;
  final String? category;
  final IconData? icon;

  /// Display label override (e.g. a WildDream Chinese tag
  /// glossed in Spanish). The searchable value stays [tag].
  final String? label;

  /// Query sent on tap when it must differ from the default
  /// underscore form (WildDream keyword search is verbatim,
  /// spaces included).
  final String? searchTag;

  /// Fiction character kink/gender/sexuality chips only
  /// (Okami 2026-12-12 §126/§134): tapping opens the tag
  /// About with Search in Gallery (source selector). In
  /// Gallery this stays false: a tag tap searches directly
  /// in the current source, About on long-press.
  final bool aboutOnTap;

  /// §698: origin route instead of a Gallery tag search
  /// (synthetic Streaming detail: the artist tag opens
  /// the channel profile; kind tags do nothing). When
  /// set, long-press About is also suppressed — the tag
  /// is not a Gallery tag at all.
  final VoidCallback? onTapOverride;

  @override
  Widget build(BuildContext context) {
    final Client? client = context.read<Client?>();
    return ColoredCard(
      color:
          (category != null
              ? TagCategory.byName(
                  category!,
                )?.colorFor(Theme.of(context).brightness)
              : null) ??
          Colors.grey,
      onTap: onTapOverride != null
          ? onTapOverride
          : aboutOnTap
          ? () => showTagSearchPrompt(context: context, tag: searchTag ?? tag)
          : () => Navigator.of(context).push(
              MaterialPageRoute(
                // Philomena tag names hold spaces (`twilight sparkle`);
                // searches split on whitespace, so the query uses
                // underscores, which Philomena reads as spaces in tag
                // names. e621 names never hold spaces, so this is a no-op
                // there.
                builder: (context) => client == null
                    ? PostsPage(
                        params: PostParams(
                          tags: searchTag ?? tag.replaceAll(' ', '_'),
                        ),
                      )
                    : Provider<Client>.value(
                        value: client,
                        child: PostsPage(
                          params: PostParams(
                            tags: searchTag ?? tag.replaceAll(' ', '_'),
                          ),
                        ),
                      ),
              ),
            ),
      onLongPress: onTapOverride != null
          ? null
          : () => showTagSearchPrompt(context: context, tag: searchTag ?? tag),
      onSecondaryTap: onTapOverride != null
          ? null
          : () => showTagSearchPrompt(context: context, tag: searchTag ?? tag),
      icon: icon,
      child: Text(label ?? tagToTitle(tag), overflow: TextOverflow.ellipsis),
    );
  }
}

class TagCounterCard extends StatelessWidget {
  const TagCounterCard({
    super.key,
    required this.tag,
    required this.count,
    this.category,
  });

  final String tag;
  final int count;
  final String? category;

  @override
  Widget build(BuildContext context) {
    return ColoredCard(
      onTap: () => showTagSearchPrompt(context: context, tag: tag),
      onLongPress: () => showTagSearchPrompt(context: context, tag: tag),
      onSecondaryTap: () => showTagSearchPrompt(context: context, tag: tag),
      color: (category != null
          ? TagCategory.byName(
              category!,
            )?.colorFor(Theme.of(context).brightness)
          : null),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 2,
            height: 18,
            color: Theme.of(context).dividerColor,
          ),
          Flexible(
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Text(count.toString()),
            ),
          ),
        ],
      ),
      child: Text(tagToTitle(tag), overflow: TextOverflow.ellipsis),
    );
  }
}

class DenyListTagCard extends StatelessWidget {
  const DenyListTagCard(this.tag, {super.key});

  final String tag;

  Color? getTagColor(String tag) {
    String prefix = tag[0];
    switch (prefix) {
      case '-':
        return Colors.green[300];
      case '~':
        return Colors.orange[300];
      case '#':
        return Colors.blue[300];
      default:
        return Colors.red[300];
    }
  }

  @override
  Widget build(BuildContext context) {
    return ColoredCard(
      color: getTagColor(tag),
      onTap: () => showTagSearchPrompt(context: context, tag: tag),
      onLongPress: () => showTagSearchPrompt(context: context, tag: tag),
      onSecondaryTap: () => showTagSearchPrompt(context: context, tag: tag),
      child: Text(tagToTitle(tag), overflow: TextOverflow.ellipsis),
    );
  }
}
