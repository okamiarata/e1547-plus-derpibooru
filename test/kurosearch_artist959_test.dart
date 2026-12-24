import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

/// §959: Kurosearch detail header said "bot" (uploader)
/// while Artist said crilix. Booru author = artist tag,
/// uploader apart; author-is-artist sources keep uploader.
void main() {
  Post post({String? uploaderName = 'bot'}) => Post(
    id: 14593919,
    file: null,
    sample: null,
    preview: null,
    width: 100,
    height: 100,
    ext: 'jpg',
    size: 1,
    variants: null,
    tags: const {
      'artist': ['crilix'],
      'character': ['jack_(beastars)', 'legoshi_(beastars)'],
    },
    uploaderId: 0,
    uploaderName: uploaderName,
    createdAt: DateTime(2026),
    updatedAt: null,
    score: 188,
    vote: null,
    isDeleted: false,
    rating: Rating.e,
    favCount: 0,
    isFavorited: false,
    commentCount: 0,
    description: '',
    sources: const [],
    pools: null,
    relationships: const Relationships(
      parentId: null,
      hasChildren: false,
      hasActiveChildren: false,
      children: [],
    ),
  );

  test('§959 booru author is the artist tag, not the bot uploader', () {
    for (final host in [
      'https://kurosearch.com',
      'https://rule34.xxx',
      'https://derpibooru.org',
      'https://e621.net',
      'https://gelbooru.com',
    ]) {
      expect(isBooruArtistTagHost(host), isTrue, reason: host);
      expect(artistHandleFor(post(), host: host), 'crilix', reason: host);
    }
  });

  test('§959 author-is-artist sources keep the uploader', () {
    for (final host in [
      'https://furaffinity.net',
      'https://sofurry.com',
      'https://pixiv.net',
    ]) {
      expect(isBooruArtistTagHost(host), isFalse, reason: host);
      expect(artistHandleFor(post(), host: host), 'bot', reason: host);
    }
    // No host (legacy callers) keeps §423 behaviour.
    expect(artistHandleFor(post()), 'bot');
    expect(artistHandleFor(post(uploaderName: null)), 'crilix');
  });
}
