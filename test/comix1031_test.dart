import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1031 genre category reads HAR list API genres_in[]', () {
    // Okami 2026-12-25 20:15 CST: genre Philosophical
    // Failed Cloudflare/token. HAR §1010 list shape.
    final String url = comixApiListUrl('genre:philosophical', 1);
    expect(url, startsWith('https://comix.ws/api/v1/manga?'));
    expect(url, contains('genres_in%5B%5D=21'));
    expect(url, contains('genres_mode=and'));
    expect(url, contains('order%5Bchapter_updated_at%5D=desc'));
    expect(url, contains('limit=28'));
    expect(url, contains('content_rating%5B%5D=safe'));
    expect(url, contains('content_rating%5B%5D=pornographic'));
    final String off = comixApiListUrl(
      'genre:philosophical',
      2,
      nsfwHidden: true,
    );
    expect(off, contains('page=2'));
    expect(off, isNot(contains('pornographic')));
    expect(comixApiListUrl('genres_in:98953', 1), contains('98953'));
  });

  test('§1031 API items parse, prohibited stays blocked', () {
    final List<Post> posts = parseComixApiList({
      'result': {
        'items': [
          {
            'hid': 'abc12',
            'title': 'Philosophical Title',
            'url': '/title/abc12-philosophical-title',
            'poster': {'large': '/images/covers/aa/bb/x.jpg'},
            'contentRating': 'safe',
            'synopsis': 'A story',
          },
          {
            'hid': 'zz999',
            'title': 'Blocked',
            'url': '/title/zz999-blocked',
            'poster': {'large': '/images/covers/cc/dd/y.jpg'},
            'contentRating': 'pornographic',
            'synopsis': 'pedophilia tag story',
          },
        ],
      },
    });
    expect(posts, hasLength(1));
    expect(posts.single.description, contains('Philosophical Title'));
  });

  test('§1031 api legs wired, no HAR re-asked', () {
    final String source = File('lib/post/data/comix.dart').readAsStringSync();
    expect(source, contains('leg=api-hidden'));
    expect(source, contains('leg=api-dio'));
    expect(source, contains('comixApiListScript(comixApiListUrl'));
    expect(source, isNot(contains('hace falta un HAR sanitizado de Home')));
    final String script = comixApiListScript(
      comixApiListUrl('genre:philosophical', 1),
    );
    expect(script, contains('credentials'));
    expect(script, contains('genres_in'));
  });
}
