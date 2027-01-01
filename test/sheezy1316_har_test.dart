import 'dart:convert';

import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

// §1316 HAR amendment (Okami 2026-12-31 15:37 CST,
// Drive sheezy.zip home+hot, sanitized): Remix _data
// browse JSON {artworks, infinite, limit, page, query}.
void main() {
  final CustomHostSource source = customHostGallerySources.firstWhere(
    (s) => s.id == CustomHostSourceId.sheezy,
  );

  test('§1316 data url keeps q and paginates', () {
    final String url = sheezyBrowseDataUrl(
      'https://sheezy.art/browse?q=%3Etrending',
      2,
    );
    final Uri uri = Uri.parse(url);
    expect(uri.path, '/browse');
    expect(uri.queryParameters['q'], '>trending');
    expect(uri.queryParameters['page'], '2');
    expect(uri.queryParameters['_data'], sheezyBrowseDataRoute);
  });

  test('§1316 artworks parse HAR shape', () {
    final String body = jsonEncode({
      'artworks': [
        {
          '_id': {r'$oid': '6b36b30a086739f9d16198b4'},
          'status': 'visible',
          'thumbnail': {r'$oid': '6b36b483594cbe732c689a4d'},
          'thumbnail_nsfw': {r'$oid': '6b36b483594cbe732c689a4e'},
          'title': 'virizion and keldeo doodle',
          'type': 'image',
          'slug': 'virizion-and-keldeo-doodle',
          'rating': 1024,
          'userData': {'username': 'thefizz17'},
          'content_warnings': <String>[],
        },
        {
          '_id': {r'$oid': '6b2328f51990ab51eb6b1bcb'},
          'status': 'login',
          'thumbnail': {r'$oid': '6b2329284826e83de963adbc'},
          'title': 'zzz',
          'type': 'image',
          'slug': 'zzz',
          'rating': 1048576,
          'userData': {'username': 'zelleya'},
          'personaData': {'username': 'rift'},
          'content_warnings': ['nudity'],
        },
        {'title': 'broken row'},
      ],
      'infinite': false,
      'limit': 30,
      'page': 1,
      'query': '',
    });
    final List<Post> posts = sheezyArtworksFromRemixData(source, body);
    expect(posts.length, 2);
    expect(
      posts.first.sources.first,
      'https://sheezy.art/thefizz17/gallery/virizion-and-keldeo-doodle',
    );
    expect(
      posts.first.preview,
      'https://cdn.sheezy.art/6b36b483594cbe732c689a4d',
    );
    expect(posts.first.rating, Rating.s);
    expect(posts.first.tags['artist'], ['thefizz17']);
    expect(
      posts.last.sources.first,
      'https://sheezy.art/zelleya/persona/rift/gallery/zzz',
    );
    expect(posts.last.rating, Rating.q);
    expect(posts.last.tags['general'], contains('nudity'));
  });

  test('§1316 non-json shell parses empty', () {
    expect(sheezyArtworksFromRemixData(source, '<html>wall</html>'), isEmpty);
    expect(sheezyArtworksFromRemixData(source, '{"artworks":[]}'), isEmpty);
  });
}
