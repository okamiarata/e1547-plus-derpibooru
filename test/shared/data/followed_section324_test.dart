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
      'https://itaku.ee', // §333 HAR listing
      'https://sofurry.com', // §338 HAR listing
      'https://inkbunny.net', // §335 HAR listing
      'https://tailspace.com', // §336 HAR listing (Custom Host)
      'https://www.wilddream.net', // §339 HAR listing
      'https://www.weasyl.com', // §341 aggregated from Follows
    ]) {
      expect(
        followedSectionForHost(host).kind,
        FollowedSectionKind.listing,
        reason: host,
      );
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
      'https://www.fanbox.cc',
    ]) {
      expect(
        followedSectionForHost(host).kind,
        FollowedSectionKind.none,
        reason: host,
      );
    }
    expect(
      followedSectionForHost('https://www.weasyl.com').tags,
      'weasyl:followed',
    );
  });
}
