import 'package:e1547/post/data/params.dart';
import 'package:e1547/post/data/rule34.dart';
import 'package:e1547/post/widget/detail/widget/likes.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

/// §687 (Okami 2026-12-18): forget the official split —
/// Kurosearch only. Favourites are local like
/// kurosearch.com/favourites; the advanced-search select
/// (Date/Score/Updated + score filter + modifiers) is
/// integrated.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('§687 Kurosearch only, favourites page named', () {
    expect(rule34LoginUrl, rule34KurosearchAccountUrl);
    expect(rule34KurosearchFavouritesUrl, 'https://kurosearch.com/favourites');
    expect(
      isRule34CapturePageUrl(Uri.parse('https://rule34.xxx/index.php')),
      isFalse,
    );
    expect(supportsPostFavorite('https://rule34.xxx'), isTrue);
  });

  test('§687 select: sort Date/Score/Updated/Random', () {
    expect(rule34SearchSelect('cat order:new').apiTags, ['cat']);
    expect(rule34SearchSelect('cat order:score').apiTags, [
      'cat',
      'sort:score:desc',
    ]);
    expect(rule34SearchSelect('cat order:updated').apiTags, [
      'cat',
      'sort:updated:desc',
    ]);
    expect(rule34SearchSelect('cat order:random').apiTags, [
      'cat',
      'sort:random:desc',
    ]);
    expect(PostOrder.updated.value, 'updated');
  });

  test('§687 filters: score, rating, date, modifiers', () {
    final select = rule34SearchSelect(
      '+cat -dog ~fox ~wolf score:>=50 rating:explicit '
      'date:week type:video favcount:>=10',
    );
    expect(select.apiTags, [
      'cat',
      '-dog',
      'score:>=50',
      'rating:explicit',
      'video',
      '( fox ~ wolf )',
    ]);
    expect(select.rating, 'explicit');
    expect(select.date, 'week');
    expect(select.contentType, 'video');
    expect(rule34SearchSelect('~cat').apiTags, ['cat']);
  });

  test('§687 local favourites newest first, per user', () async {
    SharedPreferences.setMockInitialValues({});
    final favourites = KurosearchFavourites.instance;
    await favourites.setFavourite('42', 1, favourite: true);
    await favourites.setFavourite('42', 2, favourite: true);
    await favourites.setFavourite('42', 1, favourite: true);
    expect(await favourites.ids('42'), [1, 2]);
    expect(await favourites.contains('42', 2), isTrue);
    await favourites.setFavourite('42', 1, favourite: false);
    expect(await favourites.ids('42'), [2]);
    expect(await favourites.ids('7'), isEmpty);
  });
}
