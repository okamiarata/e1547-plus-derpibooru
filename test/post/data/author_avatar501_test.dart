import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§501 avatar never leaks across sources with same username', () {
    registerAuthorAvatar(
      host: 'deviantart.com',
      username: 'sameartist501',
      avatarUrl: 'https://example.com/da.png',
    );
    expect(
      authorAvatarFor(host: 'deviantart.com', username: 'sameartist501'),
      'https://example.com/da.png',
    );
    // DevTools/custom source, same username: no DA image.
    expect(
      authorAvatarFor(host: 'okamiarata.xyz', username: 'sameartist501'),
      isNull,
    );
    // No host at all keeps the legacy any-host lookup.
    expect(
      authorAvatarFor(username: 'sameartist501'),
      'https://example.com/da.png',
    );
  });
}
