import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter_test/flutter_test.dart';

/// §942 (Okami 2026-12-23): Derpibooru has its own
/// advanced tools — Philomena search syntax fields, tag
/// info (its tag wiki), galleries and custom filters.
/// The bubble shows the Philomena options the translator
/// really sends; galleries/tag info already exist.
void main() {
  test('§942 Philomena bubble shows its own advanced set', () {
    for (final String host in [
      'https://derpibooru.org',
      'https://tantabus.ai',
      'https://furbooru.org',
    ]) {
      final List<String?> names = PostParams.tagsFilterFor(
        host,
      )!.filters.whereType<FilterTag>().map((f) => f.name).toList();
      expect(names, [
        'Score',
        'Favorite count',
        'Sort by',
        'Rating',
        'Upload date',
      ], reason: host);
    }
    final ChoiceFilterTag sort =
        PostParams.tagsFilterFor('https://derpibooru.org')!.filters[2]
            as ChoiceFilterTag;
    expect(sort.options.map((o) => o.value), [
      null,
      'id_desc',
      'score',
      'favcount',
      'rank',
      'commentcount',
    ]);
    // Every offered sort really becomes sf/sd.
    for (final String value in [
      'id_desc',
      'score',
      'favcount',
      'rank',
      'commentcount',
    ]) {
      expect(philomenaSortFromQuery('order:$value'), isNotEmpty);
      expect(translateE621QueryToPhilomena('order:$value safe'), 'safe');
    }
  });

  test('§942 ranges and date translate to Philomena fields', () {
    expect(
      translateE621QueryToPhilomena('score:>=100 favcount:>=50'),
      'score.gte:100,faves.gte:50',
    );
    expect(translateE621QueryToPhilomena('-favcount:<5'), '-faves.lt:5');
    expect(
      translateE621QueryToPhilomena('date:week safe'),
      'created_at.gt:1 weeks ago,safe',
    );
    expect(translateE621QueryToPhilomena('rating:e'), 'explicit');
  });

  test('§942 tag info and galleries already wired', () {
    final String prompt = File('lib/tag/widget/prompt.dart').readAsStringSync();
    expect(prompt, contains('PhilomenaTagInfoDisplay'));
    final String pools = File('lib/pool/widget/pools.dart').readAsStringSync();
    expect(pools, contains('isPhilomenaHost'));
    expect(pools, contains('Galleries'));
  });
}
