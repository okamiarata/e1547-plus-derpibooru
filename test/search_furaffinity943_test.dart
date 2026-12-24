import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter_test/flutter_test.dart';

/// §943 (Okami 2026-12-23): FurAffinity has its own
/// advanced search — order-by relevancy/date/popularity,
/// rating-general/mature/adult checkboxes, type
/// checkboxes (the Gallery chips) and the range date
/// select. The bubble offers only what the translator
/// really sends.
void main() {
  test('§943 FA bubble offers its own Sort, Rating, Upload date', () {
    final NestedFilterTag filter = PostParams.tagsFilterFor(
      'https://www.furaffinity.net',
    )!;
    expect(filter.filters.whereType<FilterTag>().map((f) => f.name), [
      'Sort by',
      'Rating',
      'Upload date',
    ]);
    final ChoiceFilterTag sort = filter.filters[0] as ChoiceFilterTag;
    expect(sort.options.map((o) => o.value), [
      null,
      'relevancy',
      'new',
      'id',
      'rank',
    ]);
    final ChoiceFilterTag rating = filter.filters[1] as ChoiceFilterTag;
    expect(rating.options.map((o) => o.name), [
      'All',
      'General',
      'Mature',
      'Adult',
    ]);
  });

  test('§943 sort choices reach order-by/direction', () {
    expect(
      furAffinitySearchParams('dragon order:relevancy')['order-by'],
      'relevancy',
    );
    expect(furAffinitySearchParams('dragon order:new')['order-by'], 'date');
    expect(
      furAffinitySearchParams('dragon order:id')['order-direction'],
      'asc',
    );
    expect(
      furAffinitySearchParams('dragon order:rank')['order-by'],
      'popularity',
    );
  });

  test('§943 rating choices reach the rating checkboxes', () {
    final Map<String, String> mature = furAffinitySearchParams(
      'dragon rating:q',
    );
    expect(mature['rating-mature'], '1');
    expect(mature, isNot(contains('rating-general')));
    expect(mature, isNot(contains('rating-adult')));
  });

  test('§943 upload date reaches the range select, default all', () {
    expect(furAffinitySearchParams('dragon')['range'], 'all');
    expect(furAffinitySearchParams('dragon date:day')['range'], '1day');
    expect(furAffinitySearchParams('dragon date:week')['range'], '7days');
    expect(furAffinitySearchParams('dragon date:month')['range'], '30days');
    expect(furAffinitySearchParams('dragon date:year')['range'], '1year');
    expect(furAffinitySearchParams('dragon date:bogus')['range'], 'all');
    // The date token never leaks into the keyword query.
    expect(
      furAffinitySearchParams('dragon date:week')['q'],
      '@keywords dragon',
    );
  });
}
