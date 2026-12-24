import 'dart:io';

import 'package:e1547/studio/data/wiki.dart';
import 'package:e1547/studio/data/wiki_source.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter_test/flutter_test.dart';

/// §960 (Okami 2026-12-24): «recuerda que rule34 si tiene
/// wiki», «Para que salga la info de sus tags» — the tag
/// sheet for `big_butt` and `crilix` said "No wiki entry".
/// Rule34 stays Kurosearch only (no rule34.xxx preset or
/// split); its tag wiki renders inside the app like
/// Philomena tag info (§942), and entries already read
/// keep working offline from the on-device cache.
void main() {
  const String entryHtml = '''
<html><head><title>big_butt - Wiki</title>
<script>var x = 1;</script></head>
<body>
<nav><a href="index.php?page=post&s=list">Posts</a></nav>
<div id="content">
<h2>big_butt</h2>
<p>Characters with a <b>large butt</b> &amp; wide hips.</p>
<p>See also <a href="index.php?page=wiki&s=view&title=wide_hips">wide hips</a>
and <a href="index.php?page=post&s=list&tags=thick_thighs">thick thighs</a>.</p>
</div>
<div id="footer">Recent Changes</div>
</body></html>
''';

  test('§960 wiki entry body parses without site chrome', () {
    final String body = parseRule34WikiBody(entryHtml, tag: 'big_butt');
    expect(body, contains('large butt & wide hips'));
    expect(body, contains('See also wide hips'));
    expect(body, isNot(contains('Recent Changes')));
    expect(body, isNot(contains('Posts')));
    expect(rule34WikiRelatedTags(entryHtml, tag: 'big_butt'), [
      'wide_hips',
      'thick_thighs',
    ]);
    expect(
      parseRule34WikiBody(
        '<html><body>No wiki entry for crilix.</body></html>',
        tag: 'crilix',
      ),
      '',
    );
    expect(rule34WikiUrl('big butt'), contains('page=wiki&s=view'));
    expect(rule34WikiUrl('big butt'), contains('title=big_butt'));
  });

  test('§960 wiki list titles parse for the Wikis tab', () {
    const String listHtml = '''
<a href="index.php?page=wiki&s=view&title=big_butt">big_butt</a>
<a href="index.php?page=wiki&amp;s=view&amp;title=crilix">crilix</a>
<a href="index.php?page=wiki&s=view&title=big_butt">again</a>
''';
    expect(parseRule34WikiListTitles(listHtml), ['big_butt', 'crilix']);
    final WikiSite site = galleryWikiSites.firstWhere(
      (site) => site.id == 'rule34-tags',
    );
    expect(site.kind, WikiSiteKind.rule34);
    // The Gallery source stays Kurosearch only: no split.
    expect(site.sourceHost, 'kurosearch.com');
    expect(site.articleLink('big butt'), contains('title=big_butt'));
  });

  test('§960 tag sheet and wiki client no longer say no wiki', () {
    final String prompt = File('lib/tag/widget/prompt.dart').readAsStringSync();
    expect(prompt, contains('Rule34TagWikiDisplay'));
    final String wikiClient = File(
      'lib/wiki/data/client.dart',
    ).readAsStringSync();
    expect(wikiClient, isNot(contains('Rule34 (Kurosearch) has no wiki')));
    expect(wikiClient, contains('parseRule34WikiBody'));
    // Offline copy: entries already read are cached.
    final String cache = File(
      'lib/tag/data/rule34_wiki.dart',
    ).readAsStringSync();
    expect(cache, contains('Rule34TagWikiCache'));
    expect(cache, contains('rule34TagWiki.v1'));
  });
}
