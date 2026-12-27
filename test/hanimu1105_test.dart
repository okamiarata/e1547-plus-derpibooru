import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// §1105 Hanimu Manga Categories showed the foreign
/// notice (Okami 2026-12-27 02:26 CST PC capture:
/// «Aparece asi las categorias en hanimu» — Tags
/// button on top, then "Genres and Themes are
/// ToonKotsu and MangaDex categories…"). §1097 wired
/// the load (site tags from /api/manga/tags) and the
/// Tags group, but the body gate listing supported
/// sources omitted Hanimu, so the page never reached
/// its own FutureBuilder. The gate now includes it;
/// the notice stays only for sources with no
/// categories of their own here.
void main() {
  test('§1105 categories gate includes Hanimu', () {
    final String page = File(
      'lib/pool/widget/manga_categories.dart',
    ).readAsStringSync();
    // Load and group were already wired §1097.
    expect(page, contains('client.posts.hanimuCategoryList()'));
    expect(page, contains("hanimu\n        ? const ['Tags']"));
    // The body gate must let Hanimu through to the
    // list instead of the foreign notice.
    final int gate = page.indexOf('!toonkotsu &&');
    expect(gate, greaterThanOrEqualTo(0));
    final String gateBody = page.substring(
      gate,
      page.indexOf('? Center(', gate),
    );
    expect(gateBody, contains('!tmoHentai &&'));
    expect(gateBody, contains('!hanimu'));
  });
}
