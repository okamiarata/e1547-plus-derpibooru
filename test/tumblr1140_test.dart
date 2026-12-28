import 'dart:convert';

import 'package:e1547/post/data/tumblr.dart';
import 'package:e1547/shared/data/website_document.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1140 string body and wrapped post rows parse', () {
    final Map<String, Object?> body = {
      'meta': {'status': 200},
      'response': {
        'timeline': {
          'elements': [
            {
              'objectType': 'post',
              'post': {
                'idString': '123',
                'blogName': 'someblog',
                'timestamp': 1700000000,
                'content': [
                  {'type': 'text', 'text': 'hola'},
                ],
              },
            },
          ],
        },
      },
    };
    expect(tumblrPostsFromApiJson(jsonEncode(body)).posts, hasLength(1));
    expect(tumblrPostsFromApiJson(body).posts.single.uploaderName, 'someblog');
    expect(
      tumblrApiShape(body),
      'meta=200 responseKeys=timeline',
    );
  });

  test('§1140 hidden 401 names its status, not unsupported', () {
    expect(
      hiddenSessionFailureOutcome(
        UnsupportedError('Website JSON fetch failed (status:401).'),
      ),
      'failed-status-401',
    );
  });
}
