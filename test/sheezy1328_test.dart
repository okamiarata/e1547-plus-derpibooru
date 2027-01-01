import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

// §1328 (Okami 2026-12-31 19:10 CST, PC build
// §1310–§1321): «home y hot de sheezy son iguales».
// Hot sends order:rank; Sheezy plan must map it to the
// HAR-proven >trending, never fall through to >date.
void main() {
  final CustomHostSource source = customHostGallerySources.firstWhere(
    (s) => s.id == CustomHostSourceId.sheezy,
  );

  test('§1328 home newest, hot trending distinct', () {
    final home = customHostSearchPlan(source, '');
    final hot = customHostSearchPlan(source, 'order:rank');
    expect(Uri.parse(home.url).queryParameters['q'], '>date');
    expect(Uri.parse(hot.url).queryParameters['q'], '>trending');
    expect(hot.url, isNot(home.url));
  });

  test('§1328 hot aliases and score stay distinct', () {
    for (final String tags in ['order:hot', 'order:trending']) {
      expect(
        Uri.parse(customHostSearchPlan(source, tags).url)
            .queryParameters['q'],
        '>trending',
      );
    }
    expect(
      Uri.parse(customHostSearchPlan(source, 'order:score').url)
          .queryParameters['q'],
      '>likes',
    );
    expect(
      Uri.parse(customHostSearchPlan(source, 'furry order:rank').url)
          .queryParameters['q'],
      '#furry >trending',
    );
  });
}
