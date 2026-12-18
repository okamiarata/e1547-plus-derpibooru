import 'package:dio/dio.dart';
import 'package:e1547/post/data/rule34.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

/// §688 (Okami 2026-12-18): Kurosearch help integrated —
/// sign-in opens account#api-key, tag suggestions carry
/// name/type/count, supertags group tags locally.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('§688 sign-in route and help url', () {
    expect(
      rule34KurosearchAccountUrl,
      'https://kurosearch.com/account#api-key',
    );
    expect(rule34LoginUrl, rule34KurosearchAccountUrl);
    expect(rule34KurosearchHelpUrl, 'https://kurosearch.com/help');
    expect(
      isRule34CapturePageUrl(Uri.parse(rule34KurosearchAccountUrl)),
      isTrue,
    );
  });

  test('§688 supertag expansion with modifiers', () {
    const Map<String, List<String>> supertags = {
      'princesses': ['celestia', 'luna'],
      'turnoffs': ['-gore', 'scat'],
    };
    expect(
      expandRule34Supertags('cat super:princesses', supertags).tags,
      'cat celestia luna',
    );
    expect(
      expandRule34Supertags('-super:turnoffs', supertags).tags,
      '-gore -scat',
    );
    expect(
      expandRule34Supertags('~super:princesses', supertags).tags,
      '~celestia ~luna',
    );
    expect(
      expandRule34Supertags('+super:princesses', supertags).tags,
      '+celestia +luna',
    );
    final unknown = expandRule34Supertags('super:nope cat', supertags);
    expect(unknown.tags, 'cat');
    expect(unknown.unknown, ['nope']);
  });

  test('§688 HAR sort syntax, video tag, tag_info categories', () {
    // kurosearch-best/random/play-video HARs (sanitized):
    // tags=sort:score:desc / sort:random:desc /
    // sort:id:desc video, limit=20, pid=0.
    expect(rule34SearchSelect('order:score').apiTags, ['sort:score:desc']);
    expect(rule34SearchSelect('order:random').apiTags, ['sort:random:desc']);
    expect(rule34SearchSelect('type:video').apiTags, ['video']);
    expect(rule34SearchSelect('ai:only').apiTags, ['ai_generated']);
    expect(rule34SearchSelect('ai:none').apiTags, ['-ai_generated']);
    expect(rule34SearchSelect('comic').apiTags, ['comic']);
    final post = rule34PostFromJson({
      'id': 9,
      'tags': 'cat some_artist hero series_name animated',
      'tag_info': [
        {'tag': 'cat', 'type': 'tag', 'count': 10},
        {'tag': 'some_artist', 'type': 'artist', 'count': 5},
        {'tag': 'hero', 'type': 'character', 'count': 4},
        {'tag': 'series_name', 'type': 'copyright', 'count': 3},
        {'tag': 'animated', 'type': 'metadata', 'count': 2},
      ],
    });
    expect(post.tags['general'], ['cat']);
    expect(post.tags['artist'], ['some_artist']);
    expect(post.tags['character'], ['hero']);
    expect(post.tags['copyright'], ['series_name']);
    expect(post.tags['meta'], ['animated']);
  });

  test('§688 supertags persist locally', () async {
    SharedPreferences.setMockInitialValues({});
    final KurosearchSupertags store = KurosearchSupertags.instance;
    await store.save('My Excludes', ['-gore', 'scat']);
    expect((await store.all())['my_excludes'], ['-gore', 'scat']);
    await store.remove('my_excludes');
    expect(await store.all(), isEmpty);
  });

  test('§688 tag autocomplete name/type/count via dapi', () async {
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://rule34.xxx'));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          expect(options.uri.host, 'api.rule34.xxx');
          expect(options.queryParameters['s'], 'tag');
          expect(options.queryParameters['name_pattern'], 'cel%');
          expect(options.queryParameters['orderby'], 'count');
          expect(options.queryParameters['user_id'], '42');
          expect(options.queryParameters['api_key'], 'secretkey');
          handler.resolve(
            Response(
              requestOptions: options,
              data: [
                {'id': 1, 'name': 'princess_celestia', 'count': 100, 'type': 4},
                {'id': 2, 'name': 'celestia_(artist)', 'count': 5, 'type': 1},
                {'id': 3, 'name': 'celestial', 'count': 3, 'type': 0},
              ],
            ),
          );
        },
      ),
    );
    final TagClient client = TagClient(
      dio: dio,
      rule34UserId: '42',
      rule34ApiKey: 'secretkey',
    );
    final List<Tag> tags = await client.autocomplete(search: 'cel');
    expect(tags.map((tag) => tag.name), [
      'princess_celestia',
      'celestia_(artist)',
      'celestial',
    ]);
    expect(tags.first.category, TagCategory.character.id);
    expect(tags.first.count, 100);
    expect(tags[1].category, TagCategory.artist.id);
    // No credentials: no suggestions, no failing call.
    expect(await TagClient(dio: dio).autocomplete(search: 'cel'), isEmpty);
  });
}
