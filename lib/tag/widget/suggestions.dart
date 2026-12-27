import 'package:e1547/client/client.dart';
// ignore: feature_layering
import 'package:e1547/pool/pool.dart';
// ignore: feature_layering
// ignore: feature_layering
import 'package:e1547/post/data/hanimu.dart';
import 'package:e1547/post/data/mygallery.dart';
// ignore: feature_layering
import 'package:e1547/post/data/nhentai.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
// ignore: feature_layering
import 'package:e1547/user/user.dart';

Future<List<TagSuggestion>> suggestTerm(
  Client client,
  String term, {
  int? category,
}) async {
  final MetatagTerm typed = splitMetatagTerm(term);
  final String prefix = typed.prefix;
  if (category != null) {
    return [
      for (final Tag tag in await client.tags.autocomplete(
        search: tagToRaw(term),
        category: category,
        limit: 3,
      ))
        TagSuggestion(
          name: '$prefix${tag.name}',
          category: tag.category,
          count: tag.count,
        ),
    ];
  }
  final String value = typed.value;
  final bool searchable =
      value.replaceAll('*', '').trim().length >= suggestionMinLength;
  TagSuggestion named(String name, {bool complete = true}) => TagSuggestion(
    name: '$prefix$name',
    category: TagCategory.meta.id,
    complete: complete,
  );
  Future<List<TagSuggestion>> found() async => [
    for (final Tag tag in await client.tags.autocomplete(search: value))
      TagSuggestion(
        name: '$prefix${tag.name}',
        category: tag.category,
        count: tag.count,
      ),
  ];
  // §1013 nhentai: the site's own search functions
  // (tag:/artist:/pages:N/title:"..." …) suggested by
  // name while typing. §1014 (HAR tags/search): field
  // values autocomplete from the site's own endpoint,
  // written back in the applied quoted form
  // (`tag:"furry"`); prohibited names never suggest.
  if (isNhentaiHost(client.identity.host)) {
    final RegExpMatch? field = RegExp(
      r'^(tag|artist|parody|character|group|language|category):"?([^"]*)$',
    ).firstMatch(value.toLowerCase());
    if (field != null) {
      final String type = field.group(1)!;
      final String typedValue = field.group(2)!.trim();
      if (typedValue.length < 2) return const [];
      final rows = await nhentaiTagSearch(
        client.dio,
        type: type,
        query: typedValue,
        cookie: nhentaiSessionCookie(client.identity.headers),
      );
      return [
        for (final row in rows)
          TagSuggestion(
            name: '$prefix$type:"${row.name}"',
            category: TagCategory.meta.id,
            count: row.count,
          ),
      ];
    }
    if (typed.metatag != null || value.contains(':')) return const [];
    return [
      for (final String match in nhentaiSearchFunctionMatches(value))
        named(match, complete: false),
    ];
  }
  // §1097 Hanimu: typing a word that matches a
  // site tag suggests it in the `tag:<name>` form
  // that really tag-searches, from the site's own
  // /api/manga/tags index. Prohibited never suggest.
  if (isHanimuHost(client.identity.host)) {
    final String lower = value.toLowerCase();
    final String typed = lower.startsWith('tag:')
        ? value.substring(4).replaceAll('"', '').trim()
        : value.trim();
    if (typed.length < 2) {
      return [
        if ('tag:'.startsWith(lower) && lower.isNotEmpty)
          named('tag:', complete: false),
      ];
    }
    if (typed.contains(':')) return const [];
    final List<String> rows = await hanimuTagSuggestions(client.dio, typed);
    return [
      for (final String row in rows)
        TagSuggestion(name: '$prefix$row', category: TagCategory.meta.id),
    ];
  }
  // §1048 MyGallery (Okami 2026-12-25 21:41 CST):
  // typing a word that matches a site tag suggests
  // it in the `tag:<name>` form that actually
  // tag-searches (plain words title-match), from
  // the site's own `/tags?suggest=1` route only.
  // Prohibited names never suggest.
  if (isMyGalleryHost(client.identity.host)) {
    final String lower = value.toLowerCase();
    final String typed = lower.startsWith('tag:')
        ? value.substring(4).replaceAll('"', '').trim()
        : value.trim();
    if (typed.length < 2) {
      return [
        if ('tag:'.startsWith(lower) && lower.isNotEmpty)
          named('tag:', complete: false),
      ];
    }
    if (typed.contains(':')) return const [];
    final List<String> rows = await myGalleryTagSuggestions(
      client.dio,
      client.identity.host,
      typed,
    );
    return [
      for (final String row in rows)
        TagSuggestion(name: '$prefix$row', category: TagCategory.meta.id),
    ];
  }
  // §688 Kurosearch supertags: `super:<name>` (count =
  // member tags, per help), suggested by name too.
  if (isRule34Host(client.identity.host)) {
    final Map<String, List<String>> supertags = await KurosearchSupertags
        .instance
        .all();
    List<TagSuggestion> superMatches(String typedName) => [
      for (final MapEntry<String, List<String>> entry in supertags.entries)
        if (entry.key.startsWith(typedName.toLowerCase()))
          TagSuggestion(
            name: '${typed.prefix}super:${entry.key}',
            category: TagCategory.meta.id,
            count: entry.value.length,
          ),
    ];
    final String rest = term.substring(typed.prefix.length);
    if (rest.toLowerCase().startsWith('super:')) {
      return superMatches(rest.substring(6));
    }
    if (typed.metatag == null && value.length >= suggestionMinLength) {
      return [
        ...superMatches(value),
        for (final String match in staticMetatagMatches('type', value))
          named(match),
        ...await found(),
        for (final String match in metatagNameMatches(value).take(3))
          named(match, complete: false),
      ];
    }
  }
  switch (typed.metatag) {
    case null:
      if (value.length < suggestionMinLength) return const [];
      return [
        for (final String match in staticMetatagMatches('type', value))
          named(match),
        ...await found(),
        for (final String match in metatagNameMatches(value).take(3))
          named(match, complete: false),
      ];
    case final String metatag when staticMetatagValues.containsKey(metatag):
      return staticMetatagMatches(metatag, value).map(named).toList();
    case final String metatag when userMetatagNames.contains(metatag):
      if (!searchable) return const [];
      final List<PartialUser> users = await client.users.search(
        name: value.trim(),
        limit: metatagSuggestionLimit,
      );
      return [
        for (final PartialUser user in users) named('$metatag:${user.name}'),
      ];
    case 'pool':
      if (!searchable) return const [];
      final List<Pool> pools = await client.pools.page(
        limit: metatagSuggestionLimit,
        query: {
          'search[name_matches]': value.trim(),
          'search[order]': 'post_count',
        },
      );
      return [for (final Pool pool in pools) named('pool:${pool.name}')];
    case final String metatag when tagCategoryNames.contains(metatag):
      if (!searchable) return const [];
      return found();
    default:
      return const [];
  }
}
