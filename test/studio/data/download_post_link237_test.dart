import 'package:e1547/studio/data/links.dart';
import 'package:flutter_test/flutter_test.dart';

/// §237: opening a downloaded post landed in the article
/// reader ("Could not load this article") because the row
/// stored `https://https://<host>/posts/<id>`. Legacy rows
/// are repaired to the source's canonical post page.
void main() {
  test('doubled scheme + Philomena /posts/ repairs to /images/', () {
    expect(
      repairedDownloadPostLink(
        postUrl: 'https://https://derpibooru.org/posts/3942850',
        source: 'https://derpibooru.org',
        postId: 3942850,
      ),
      'https://derpibooru.org/images/3942850',
    );
  });

  test('FurAffinity never opens /posts/', () {
    expect(
      repairedDownloadPostLink(
        postUrl: 'https://https://www.furaffinity.net/posts/12345',
        source: 'https://www.furaffinity.net',
        postId: 12345,
      ),
      'https://www.furaffinity.net/view/12345',
    );
  });

  test('Danbooru keeps /posts/, empty url rebuilds from source+id', () {
    expect(
      repairedDownloadPostLink(
        postUrl: 'https://https://e621.net/posts/777',
        source: 'https://e621.net',
        postId: 777,
      ),
      'https://e621.net/posts/777',
    );
    expect(
      repairedDownloadPostLink(
        postUrl: '',
        source: 'https://derpibooru.org',
        postId: 3942850,
      ),
      'https://derpibooru.org/images/3942850',
    );
  });
}
