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

  /// F-List kink/gender/sexuality chips (Okami 2026-12-12,
  /// §101): tapping opens the tag About — Block, Subscribe
  /// and Save live there, and the kinks are needed exactly
  /// for that — instead of searching. The About title still
  /// searches [searchTag], and Block canonicalizes it.
  final bool aboutOnTap;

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
      onTap: aboutOnTap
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
      onLongPress: () => showTagSearchPrompt(
        context: context,
        tag: aboutOnTap ? (searchTag ?? tag) : tag,
      ),
      onSecondaryTap: () => showTagSearchPrompt(
        context: context,
        tag: aboutOnTap ? (searchTag ?? tag) : tag,
      ),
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
