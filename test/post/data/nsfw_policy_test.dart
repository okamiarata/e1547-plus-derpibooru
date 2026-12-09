import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/posts.dart';

void main() {
  bool hidden(String host, Post post) =>
      postHiddenWhenNsfwOff(host: host, post: post);

  Post rated(Rating rating, {List<String> tags = const []}) =>
      samplePost(rating: rating, tags: {'general': tags});

  test('e621 and blep.art hide questionable and explicit', () {
    for (final host in ['https://e621.net', 'https://blep.art']) {
      expect(hidden(host, rated(Rating.s)), isFalse);
      expect(hidden(host, rated(Rating.q)), isTrue);
      expect(hidden(host, rated(Rating.e)), isTrue);
    }
  });

  test('Philomena hides explicit and grotesque tags only', () {
    for (final host in [
      'https://derpibooru.org',
      'https://tantabus.ai',
      'https://furbooru.org',
    ]) {
      expect(hidden(host, rated(Rating.e, tags: ['explicit'])), isTrue);
      expect(hidden(host, rated(Rating.s, tags: ['Grotesque'])), isTrue);
      expect(hidden(host, rated(Rating.q, tags: ['suggestive'])), isFalse);
      expect(hidden(host, rated(Rating.s, tags: ['safe'])), isFalse);
    }
  });

  test('Bluesky hides adult hashtags normalized, not substrings', () {
    const host = 'https://bsky.app';
    expect(hidden(host, rated(Rating.s, tags: ['#NSFW'])), isTrue);
    expect(hidden(host, rated(Rating.s, tags: ['nsfw_art'])), isTrue);
    expect(hidden(host, rated(Rating.s, tags: ['#yiff'])), isTrue);
    expect(hidden(host, rated(Rating.s, tags: ['porn'])), isTrue);
    expect(hidden(host, rated(Rating.e)), isTrue);
    expect(hidden(host, rated(Rating.s, tags: ['nsfwfree'])), isFalse);
    expect(hidden(host, rated(Rating.q, tags: ['furry'])), isFalse);
  });

  test('DeviantArt hides adult safety and nude tags', () {
    const host = 'https://www.deviantart.com';
    expect(hidden(host, rated(Rating.e)), isTrue);
    expect(hidden(host, rated(Rating.q, tags: ['nude'])), isTrue);
    expect(hidden(host, rated(Rating.q, tags: ['landscape'])), isFalse);
    expect(hidden(host, rated(Rating.s)), isFalse);
  });

  test('FurAffinity, Pixiv, Tailspace, SoFurry hide adult tier only', () {
    for (final host in [
      'https://www.furaffinity.net',
      'https://www.pixiv.net',
      'https://tailspace.com',
      'https://sofurry.com',
    ]) {
      expect(hidden(host, rated(Rating.e)), isTrue, reason: host);
      expect(hidden(host, rated(Rating.q)), isFalse, reason: host);
      expect(hidden(host, rated(Rating.s)), isFalse, reason: host);
    }
  });

  test('VGen hides only the 18+ sensitive categories', () {
    const host = 'https://vgen.co';
    Post described(String text, Rating rating) =>
        rated(rating).copyWith(description: text);
    expect(
      hidden(host, described('Sexually suggestive (18+)', Rating.q)),
      isTrue,
    );
    expect(hidden(host, described('Sexual nudity (18+)', Rating.q)), isTrue);
    expect(
      hidden(host, described('Gore / heavy violence (18+)', Rating.q)),
      isTrue,
    );
    expect(hidden(host, described('Revealing clothes', Rating.q)), isFalse);
    expect(hidden(host, described('Artistic nudity', Rating.q)), isFalse);
    expect(hidden(host, described('Blood', Rating.q)), isFalse);
    expect(hidden(host, described('Other', Rating.s)), isFalse);
    expect(hidden(host, described('None', Rating.s)), isFalse);
  });

  test('YCH.art hides the nsfw tag, normalized', () {
    const host = 'https://ych.art';
    expect(hidden(host, rated(Rating.s, tags: ['NSFW'])), isTrue);
    expect(hidden(host, rated(Rating.s, tags: ['nsfw-free'])), isFalse);
    expect(hidden(host, rated(Rating.s, tags: ['ych'])), isFalse);
  });

  test('ych.commishes.com hides explicit and shock marks', () {
    const host = 'https://ych.commishes.com';
    expect(hidden(host, rated(Rating.s, tags: ['Explicit'])), isTrue);
    expect(hidden(host, rated(Rating.s, tags: ['shock'])), isTrue);
    expect(hidden(host, rated(Rating.s, tags: ['shocking'])), isFalse);
    expect(hidden(host, rated(Rating.s, tags: ['cute'])), isFalse);
  });

  test('Yerf is the honest exception', () {
    expect(
      hidden('https://yerf.metafur.org', rated(Rating.e, tags: ['nsfw'])),
      isFalse,
    );
  });

  test('Danbooru NSFW-off search is ephemeral rating:s', () {
    expect(danbooruSafeOnlyTags(''), 'rating:s');
    expect(
      danbooruSafeOnlyTags('wolf order:score'),
      'wolf order:score rating:s',
    );
    expect(danbooruSafeOnlyTags('wolf rating:e'), 'wolf rating:s');
    expect(danbooruSafeOnlyTags('wolf -rating:safe'), 'wolf rating:s');
    expect(danbooruSafeOnlyTags('wolf ~rating:questionable'), 'wolf rating:s');
  });

  test('Philomena NSFW-off search excludes explicit and grotesque', () {
    expect(philomenaNsfwOffTags(''), '-explicit -grotesque');
    expect(philomenaNsfwOffTags('pony'), 'pony -explicit -grotesque');
  });

  test('normalization folds accents and punctuation', () {
    expect(normalizeNsfwToken('#Nsfw-Art!'), 'nsfwart');
    expect(normalizeNsfwToken('explícit'), 'explicit');
  });
}
