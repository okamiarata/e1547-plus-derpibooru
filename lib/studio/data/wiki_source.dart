import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/e621_wiki.dart';
import 'package:e1547/studio/data/journal_block.dart';
import 'package:e1547/studio/data/wiki.dart';
import 'package:e1547/studio/data/wiki_article.dart';
import 'package:e1547/tag/tag.dart';
import 'package:e1547/wiki/wiki.dart' as e621;

/// Which wiki a Gallery tag resolves to (Part C, item 4b):
///
/// - **e621 / e926 / blep.art** (Danbooru-family hosts): the
///   e621 wiki, resolved by tag name through
///   [fetchE621WikiArticle] (`wiki_pages.json?search[title]`).
/// - **Philomena hosts** (Derpibooru, Tantabus, …): the
///   Philomena API DOES expose tag descriptions — see
///   [TagClient.philomenaTagInfo] (`/api/v1/json/search/tags`),
///   which the tag prompt already uses — so the tag's "about"
///   comes from its description, aliases and implications,
///   as text blocks. Only when the tag has no usable info does
///   the lookup fall back to searching WikiFur + Wikipedia
///   scoped to the tag (same fallback as the hosts below).
/// - **Any other host**: no source wiki of its own, so the
///   fallback search (WikiFur EN, then Wikipedia EN) scoped to
///   the tag — the first hit opens as the article.
///
/// Returns null when the tag has no wiki page anywhere: a
/// missing page is a normal result (the caller shows "No wiki
/// page for this tag"), never an error.
Future<WikiArticle?> resolveTagWikiArticle({
  required String host,
  required String tag,
  required TagClient tagClient,
  WikiClient? wikiClient,
  e621.WikiClient? e621Client,
}) async {
  final String trimmed = tag.trim();
  if (trimmed.isEmpty) return null;

  if (isDanbooruUploadHost(host)) {
    final e621.WikiClient? client = e621Client;
    if (client != null) {
      return fetchE621WikiArticle(client: client, tag: trimmed);
    }
    return null;
  }

  if (isPhilomenaHost(host)) {
    final WikiArticle? fromTag = await _philomenaTagArticle(
      host: host,
      tag: trimmed,
      tagClient: tagClient,
    );
    if (fromTag != null) return fromTag;
  }

  return _fallbackWikiArticle(tag: trimmed, wikiClient: wikiClient);
}

/// A Philomena tag as a wiki article: its description (plus
/// aliases and implications, when any) as text blocks. The
/// article URL is the tag's page on the host. Null when the tag
/// has no info worth showing — the caller falls back to the
/// general wikis then.
Future<WikiArticle?> _philomenaTagArticle({
  required String host,
  required String tag,
  required TagClient tagClient,
}) async {
  final PhilomenaTagInfo? info;
  try {
    info = await tagClient.philomenaTagInfo(name: tag);
  } on Object catch (_) {
    return null;
  }
  if (info == null || !info.hasInfo) return null;
  final List<JournalBlock> blocks = [];
  final String description = info.displayDescription;
  if (description.isNotEmpty) {
    for (final String paragraph in description.split(RegExp(r'\n\s*\n'))) {
      final String text = paragraph.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (text.isNotEmpty) blocks.add(JournalBlock.text(text));
    }
  }
  if (info.aliasedTag != null) {
    blocks.add(JournalBlock.text('Aliased to ${info.aliasedTag}.'));
  }
  if (info.aliases.isNotEmpty) {
    blocks.add(JournalBlock.text('Aliases: ${info.aliases.join(', ')}.'));
  }
  if (info.impliedTags.isNotEmpty) {
    blocks.add(JournalBlock.text('Implies: ${info.impliedTags.join(', ')}.'));
  }
  if (blocks.isEmpty) return null;
  final String hostName = _wikiHostName(host);
  final String slug = info.slug;
  return WikiArticle(
    title: info.name,
    wikiName: hostName,
    articleUrl: 'https://$hostName/tags/$slug',
    blocks: blocks,
  );
}

/// The fallback search: WikiFur (English), then Wikipedia
/// (English), scoped to the tag — the first hit opens as the
/// article. Null when neither wiki has the tag.
Future<WikiArticle?> _fallbackWikiArticle({
  required String tag,
  WikiClient? wikiClient,
}) async {
  final WikiClient client = wikiClient ?? WikiClient();
  const List<WikiSite> fallbacks = [
    WikiSite(
      id: 'wikifur-en',
      name: 'WikiFur (English)',
      apiUrl: 'https://en.wikifur.com/w/api.php',
      articleUrl: 'https://en.wikifur.com/wiki/',
    ),
    WikiSite(
      id: 'wikipedia-en',
      name: 'Wikipedia (English)',
      apiUrl: 'https://en.wikipedia.org/w/api.php',
      articleUrl: 'https://en.wikipedia.org/wiki/',
    ),
  ];
  for (final WikiSite site in fallbacks) {
    final List<WikiSearchResult> results;
    try {
      results = await client.search(site, tag);
    } on Object catch (_) {
      continue;
    }
    if (results.isEmpty) continue;
    try {
      return await client.fetchArticle(site, results.first.title);
    } on Object catch (_) {
      continue;
    }
  }
  return null;
}

/// A host as a bare hostname (`https://derpibooru.org` →
/// `derpibooru.org`): the Philomena tag article's wiki name and
/// URL host.
String _wikiHostName(String host) {
  final String trimmed = host.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(trimmed);
  if (uri != null && uri.host.isNotEmpty) {
    return uri.host.replaceFirst(RegExp(r'^www\.'), '');
  }
  return trimmed.split('/').first.replaceFirst(RegExp(r'^www\.'), '');
}
