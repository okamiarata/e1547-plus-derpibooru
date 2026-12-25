import 'package:e1547/post/data/tumblr.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§985 timeline as bare list and post without objectType', () {
    final parsed = tumblrPostsFromApiJson({
      'response': {
        'timeline': [
          {'objectType': 'client_side_ad_waterfall'},
          {
            'idString': '456',
            'blogName': 'someblog',
            'timestamp': 1700000000,
            'content': [
              {
                'type': 'image',
                'media': [
                  {
                    'url': 'https://64.media.tumblr.com/a/s1280/x.jpg',
                    'width': 1280,
                    'height': 960,
                    'type': 'image/jpeg',
                  },
                ],
              },
            ],
          },
        ],
      },
    });
    expect(parsed.posts, hasLength(1));
    expect(parsed.posts.single.uploaderName, 'someblog');
    expect(parsed.posts.single.file, contains('s1280'));
  });

  test('§985 response.elements shape parses, ads stay out', () {
    final parsed = tumblrPostsFromApiJson({
      'response': {
        'elements': [
          {'objectType': 'carousel', 'blogName': 'adblog'},
          {
            'objectType': 'post',
            'idString': '789',
            'blogName': 'otherblog',
            'content': [
              {'type': 'text', 'text': 'hola'},
            ],
          },
        ],
      },
    });
    expect(parsed.posts, hasLength(1));
    expect(parsed.posts.single.description, contains('hola'));
  });
}
