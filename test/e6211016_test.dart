import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

import 'post/data/e621499_test.dart' as e621;

void main() {
  test('§1016 listing bare list and wrapped envelopes parse', () {
    final Map<String, dynamic> row = e621.e621Json();
    expect(E621Post.listFromJson([row]).single.id, 6931045);
    expect(
      E621Post.listFromJson({
        'posts': [row],
      }).single.file,
      isNotNull,
    );
    expect(
      E621Post.listFromJson({
        'data': [row],
      }).single.ext,
      'png',
    );
    expect(E621Post.listFromJson(const []), isEmpty);
    expect(E621Post.listFromJson(null), isEmpty);
  });

  test('§1016 all-hidden page is named, visible page is not', () {
    expect(danbooruAllFilesHidden([null, null]), isTrue);
    expect(danbooruAllFilesHidden([null, 'https://x/y.png']), isFalse);
    expect(danbooruAllFilesHidden(const []), isFalse);
    final Post hidden = E621Post.fromJson(e621.e621Json(file: null));
    expect(danbooruAllFilesHidden([hidden.file]), isTrue);
  });

  test('§1016 danbooru family hosts for dart:io transport', () {
    expect(isDanbooruUploadHost('https://e621.net'), isTrue);
    expect(isDanbooruUploadHost('https://e926.net'), isTrue);
    expect(isDanbooruUploadHost('https://blep.art'), isTrue);
    expect(isDanbooruUploadHost('https://derpibooru.org'), isFalse);
  });
}
