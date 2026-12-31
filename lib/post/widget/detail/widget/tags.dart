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
      if (!seen.add('${tag.category}:${tag.tag.toLowerCase()}')) {
        // §101: the enriched post already carries the kink/
        // gender/sexuality tag; the deferred profile read
        // upgrades it in place with its Fave/Yes/Maybe/No
        // (or original-case) label instead of being deduped
        // away.
        if (tag.label == null) return;
        final List<_DetailTag>? list = byCategory[tag.category];
        if (list == null) return;
        final int index = list.indexWhere(
          (e) => e.tag.toLowerCase() == tag.tag.toLowerCase(),
        );
        if (index >= 0) list[index] = tag;
        return;
      }
      (byCategory[tag.category] ??= []).add(tag);
    }

    final bool isFList = isFListHost(host);
    for (final MapEntry<String, List<String>> entry in post.tags.entries) {
      for (final String tag in entry.value) {
        // §134: in Gallery a tag tap searches directly in
        // the current source as always; the About (Block/
        // Subscribe/Save) stays on long-press, with the
        // searchable field form as the About tag. Search
        // in Gallery with source selector is Fiction-only
        // (§126).
        final bool fListProfileTag =
            isFList &&
            (entry.key == TagCategory.general.name ||
                entry.key == TagCategory.gender.name ||
                entry.key == TagCategory.sexuality.name);
        add(
          _DetailTag(
            tag: tag,
            category: entry.key,
            label: isWildDream ? wildDreamTagLabel(tag) : null,
            searchTag: fListProfileTag
                ? entry.key == TagCategory.general.name
                      ? 'custom_fetish:($tag)'
                      : '${entry.key}:$tag'
                : isWildDream
                ? tag
                : isFurPic
                ? furPicTagSearchTag(entry.key, tag)
                : isSoFurryHost(host)
                // §423: the artist tag is the handle; a plain
                // text search for it returned 1 post. The
                // author gallery (user:) lists every upload,
                // paginated.
                ? entry.key == TagCategory.artist.name
                      ? 'user:$tag'
                      : tag
                : isEhentaiFamilyHost(host)
                ? entry.key == TagCategory.artist.name
                      ? 'artist:$tag'
                      : tag
                : isMyGalleryHost(host)
                // §1051: tap sends tag:<name> (§1048),
                // never the bare title-matching word.
                ? myGalleryTagSearchTag(entry.key, tag)
                : isNhentaiHost(host)
                // §1050: tap searches the site field
                // (tag:/artist:/parody:/character:/
                // group:/language:/category:), §1013.
                ? nhentaiTagSearchTag(entry.key, tag)
                : isHanimuHost(host)
                // §1097: tap searches tag=/q= routes.
                ? hanimuTagSearchTag(entry.key, tag)
                : isPawchiveHost(host)
                // §872: a Pawchive general tag opens the
                // site tag page; the artist tag is the
                // service:id creator token.
                ? entry.key == TagCategory.artist.name
                      ? 'creator:$tag'
                      : tag == 'pawchive'
                      ? ''
                      : const {
                          'patreon',
                          'fanbox',
                          'subscribestar',
                        }.contains(tag)
                      ? 'service:$tag'
                      : 'tag:${tag.replaceAll(' ', '_')}'
                : isYiffPartyHost(host)
                // §1280: tap searches the genre page.
                ? yiffPartyTagSearchTag(entry.key, tag)
                : isLionWebsiteHost(host)
                // §1280: tap searches the exact
                // namespaced site tag.
                ? lionWebsiteTagSearchTag(entry.key, tag)
                : isNyiffHost(host)
                // §1188: every category lives under
                // /tag/<tag> on the site.
                ? nyiffTagSearchTag(entry.key, tag)
                : isVerComicsPornoHost(host) || isVerMangaPornoHost(host)
                // §1151: tap searches the site tag/artist
                // page, never the bare title word.
                ? verTagSearchTag(host, entry.key, tag)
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
      final Set<String> seenKinks = {};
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

    // §698: synthetic Multimedia detail tags are not
    // Gallery tags. The artist tag opens the origin
    // channel profile; kind tags (streaming/video/live)
    // never search the ambient Gallery source (No posts).
    final bool synthetic = MultimediaDetailScope.isSynthetic(context);
    final VoidCallback? onOpenArtist = MultimediaDetailScope.onOpenArtistOf(
      context,
    );
    Widget tagCategory(String category) {
      return Wrap(
        children: [
          for (final _DetailTag tag in byCategory[category]!)
            TagCard(
              tag: tag.tag,
              label: tag.label,
              searchTag: tag.searchTag,
              category: category,
              onTapOverride: !synthetic
                  ? null
                  : category == TagCategory.artist.name && onOpenArtist != null
                  ? onOpenArtist
                  : () {},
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
