import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§324 Followed only where the source has artist follow', () {
    for (final String host in [
      'https://www.pixiv.net',
      'https://www.deviantart.com',
      'https://bsky.app',
      'https://www.furaffinity.net',
      'https://booth.pm',
    ]) {
      expect(
        followedSectionForHost(host).kind,
        FollowedSectionKind.listing,
        reason: host,
      );
    }
    for (final String host in [
      'https://sofurry.com',
      'https://www.wilddream.net',
      'https://www.weasyl.com',
      'https://inkbunny.net',
      'https://itaku.ee',
    ]) {
      final FollowedSection section = followedSectionForHost(host);
      expect(section.kind, FollowedSectionKind.pendingHar, reason: host);
      expect(section.visible, isTrue, reason: host);
    }
    // Tag boards and watched-tag sources never get Followed.
    for (final String host in [
      'https://e621.net',
      'https://e926.net',
      'https://derpibooru.org',
      'https://tantabus.ai',
      'https://danbooru.donmai.us',
      'https://blep.art',
      'https://rule34.xxx',
      'https://e-hentai.org',
      'https://exhentai.org',
      'https://tailspace.com',
      'https://www.fanbox.cc',
    ]) {
      expect(
        followedSectionForHost(host).kind,
        FollowedSectionKind.none,
        reason: host,
      );
    }
  });
}
