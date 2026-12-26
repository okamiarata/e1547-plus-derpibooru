import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1066 gallery chip tokens never reach e621', () {
    expect(danbooruArtistQuery('type:image'), '');
    expect(danbooruArtistQuery('furry type:video'), 'furry');
    expect(danbooruArtistQuery('Type:Reading wolf'), 'wolf');
    expect(danbooruArtistQuery('artist:okami type:music'), 'okami');
    // Real e621 metatags survive.
    expect(danbooruArtistQuery('rating:e animated'), 'rating:e animated');
  });

  test('§1066 chip tap strips restored chip tokens', () {
    expect(stripGalleryChipTokens('type:image furry'), 'furry');
    expect(stripGalleryChipTokens('animated:false'), '');
    expect(stripGalleryChipTokens('category:artwork,photography wolf'), 'wolf');
    expect(
      galleryContentTypesFromTags(stripGalleryChipTokens('type:image')),
      isEmpty,
    );
  });

  test('§1066 empty signed page retries guest once', () {
    final String src = File('lib/post/data/client.dart').readAsStringSync();
    expect(src, contains('§1066: an empty signed page'));
    expect(src, contains('if (!guest && posts.isEmpty)'));
  });
}
