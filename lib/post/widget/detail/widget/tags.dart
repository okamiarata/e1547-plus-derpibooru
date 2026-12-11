import 'package:collection/collection.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/tag/tag.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/material.dart';

class _DetailTag {
  const _DetailTag({
    required this.tag,
    required this.category,
    this.label,
    this.searchTag,
  });

  final String tag;
  final String category;
  final String? label;
  final String? searchTag;
}

class TagDisplay extends StatefulWidget {
  const TagDisplay({super.key, required this.post});

  final Post post;

  @override
  State<TagDisplay> createState() => _TagDisplayState();
}

class _TagDisplayState extends State<TagDisplay> {
  Future<CharacterProfileSyncResult?>? _fListProfile;

  Post get post => widget.post;

  @override
  void initState() {
    super.initState();
    _loadFListProfile();
  }

  @override
  void didUpdateWidget(TagDisplay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (post.sources.join('|') != oldWidget.post.sources.join('|')) {
      _loadFListProfile();
    }
  }

  void _loadFListProfile() {
    final Client client = context.read<Client>();
    _fListProfile = isFListHost(client.identity.host) && post.sources.isNotEmpty
        ? fetchFListCharacterProfileCached(
            post.sources.first,
            dio: client.dio,
            identityId: client.identity.id,
          )
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final Client client = context.watch<Client>();
    return QueryBuilder(
      query: client.follows.useAll(),
      builder: (context, follows) => ValueListenableBuilder<Traits>(
        valueListenable: client.traits,
        builder: (context, traits, child) {
          Widget build(CharacterProfileSyncResult? profile) => buildTags(
            context,
            follows: follows.data ?? const [],
            denylist: traits.denylist,
            profile: profile,
          );
          final Future<CharacterProfileSyncResult?>? future = _fListProfile;
          if (future == null) return build(null);
          // Existing Artist/Character tags render immediately;
          // gender/sexuality/kinks join when the deferred
          // profile read lands, and never block on failure.
          return FutureBuilder<CharacterProfileSyncResult?>(
            future: future,
            builder: (context, snapshot) => build(snapshot.data),
          );
        },
      ),
    );
  }

  Widget buildTags(
    BuildContext context, {
    required List<Follow> follows,
    required List<String> denylist,
    CharacterProfileSyncResult? profile,
  }) {
    final String host = context.read<Client>().identity.host;
    final bool isWildDream = isWildDreamHost(host);
    final bool isFurPic = isFurPicHost(host);
    final bool isCustomHost = isCustomHostGalleryHost(host);

    final Map<String, List<_DetailTag>> byCategory = {};
    final Set<String> seen = {};
    void add(_DetailTag tag) {
      if (tag.tag.isEmpty) return;
      if (!seen.add('${tag.category}:${tag.tag.toLowerCase()}')) return;
      (byCategory[tag.category] ??= []).add(tag);
    }

    for (final MapEntry<String, List<String>> entry in post.tags.entries) {
      for (final String tag in entry.value) {
        add(
          _DetailTag(
            tag: tag,
            category: entry.key,
            label: isWildDream ? wildDreamTagLabel(tag) : null,
            searchTag: isWildDream
                ? tag
                : isFurPic
                ? furPicTagSearchTag(entry.key, tag)
                : isCustomHost
                ? customHostTagSearchTag(entry.key, tag)
                : null,
          ),
        );
      }
    }

    if (profile != null && isFListHost(host)) {
      final String gender = profile.genderIdentity.trim();
      if (gender.isNotEmpty) {
        final String tag = customHostNormalizeTag(gender);
        add(
          _DetailTag(
            tag: tag,
            category: TagCategory.gender.name,
            label: gender,
            searchTag: 'gender:$tag',
          ),
        );
      }
      final String sexuality = profile.sexuality.trim();
      if (sexuality.isNotEmpty) {
        final String tag = customHostNormalizeTag(sexuality);
        add(
          _DetailTag(
            tag: tag,
            category: TagCategory.sexuality.name,
            label: sexuality,
            searchTag: 'sexuality:$tag',
          ),
        );
      }
      // Kinks are the character's general tags; the
      // Fave/Yes/Maybe/No distinction stays on the chip label
      // instead of inventing Gallery categories. Strongest
      // list wins when a kink repeats across lists.
      final Set<String> seenKinks = {
        for (final _DetailTag tag
            in byCategory[TagCategory.general.name] ?? const <_DetailTag>[])
          tag.tag.toLowerCase(),
      };
      for (final String list in const ['Fave', 'Yes', 'Maybe', 'No']) {
        for (final String kink in profile.kinks[list] ?? const <String>[]) {
          final String tag = customHostNormalizeTag(kink);
          if (tag.isEmpty || !seenKinks.add(tag.toLowerCase())) continue;
          add(
            _DetailTag(
              tag: tag,
              category: TagCategory.general.name,
              label: '$list: $kink',
              searchTag: 'custom_fetish:($kink)',
            ),
          );
        }
      }
    }

    Widget tagCategory(String category) {
      return Wrap(
        children: [
          for (final _DetailTag tag in byCategory[category]!)
            TagCard(
              tag: tag.tag,
              label: tag.label,
              searchTag: tag.searchTag,
              category: category,
              icon: denylist.contains(tag.tag)
                  ? Icons.block
                  : follows
                        .firstWhereOrNull((e) => e.tags == tag.tag)
                        ?.type
                        .icon,
            ),
        ],
      );
    }

    Widget categoryTile(String category) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: Text(
              '${category[0].toUpperCase()}${category.substring(1)}',
              style: const TextStyle(fontSize: 16),
            ),
          ),
          Row(children: [Expanded(child: tagCategory(category))]),
          const Divider(),
        ],
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: byCategory.keys
          .where((category) => byCategory[category]?.isNotEmpty ?? false)
          .map(categoryTile)
          .toList(),
    );
  }
}
