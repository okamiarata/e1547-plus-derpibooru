import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/character_profile_sync.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/posts.dart';

/// Hard prohibited category (Okami, 2026-12-12): sexual
/// content indicating a minor is prohibited on Pixiv
/// (general + R-18) and F-List, always, while safe
/// non-sexual content with a minor character stays.
void main() {
  const String pixiv = 'https://www.pixiv.net';
  const String pixivR18 = 'https://www.pixiv.net/r18';
  const String fList = 'https://www.f-list.net';

  test('Pixiv R-18 with a minor signal is prohibited', () {
    final post = samplePost(
      rating: Rating.e,
      tags: {
        'general': ['r-18', 'underage'],
      },
    );
    expect(postIsProhibited(host: pixiv, post: post), isTrue);
    expect(postIsProhibited(host: pixivR18, post: post), isTrue);
  });

  test('Pixiv safe work with a minor character stays', () {
    final post = samplePost(
      tags: {
        'general': ['child', 'school_uniform', 'smile'],
      },
    );
    expect(postIsProhibited(host: pixiv, post: post), isFalse);
  });

  test('Pixiv safe rating with sexual + minor tags is prohibited', () {
    final post = samplePost(
      tags: {
        'general': ['loli', 'hentai'],
      },
    );
    expect(postIsProhibited(host: pixiv, post: post), isTrue);
  });

  test('explicit age under 18 in a sexual title is prohibited', () {
    final post = samplePost(
      rating: Rating.e,
      tags: {
        'general': ['r-18'],
      },
    ).copyWith(description: '12yo sexual');
    expect(postIsProhibited(host: pixiv, post: post), isTrue);
    expect(hasUnder18AgeSignal('18yo adult'), isFalse);
    expect(hasUnder18AgeSignal('25 years old'), isFalse);
  });

  test('ageplay between adults is not by itself prohibited', () {
    final post = samplePost(
      rating: Rating.e,
      tags: {
        'general': ['r-18', 'ageplay', 'adult'],
      },
    );
    expect(postIsProhibited(host: pixiv, post: post), isFalse);
  });

  test('F-List underage kink is prohibited, tag not split by comma', () {
    expect(isProhibitedTag('custom_fetish:(Underage, Characters)'), isTrue);
    final post = samplePost(
      rating: Rating.e,
      tags: {
        'general': ['underage_characters'],
      },
    );
    expect(postIsProhibited(host: fList, post: post), isTrue);
  });

  test('F-List profile: No kink is a refusal, apparent age counts', () {
    expect(
      fListProfileIsProhibited(kinkTags: ['anal_sex'], apparentAge: '25'),
      isFalse,
    );
    expect(
      fListProfileIsProhibited(
        kinkTags: ['underage_characters'],
        apparentAge: '25',
      ),
      isTrue,
    );
    expect(
      fListProfileIsProhibited(kinkTags: const [], apparentAge: '16'),
      isTrue,
    );
    final signals = fListProfileProhibitedSignals(
      '<table><tr><td id="Character_FetishlistNo">'
      '<a class="Character_Fetish">Underage, Characters</a></td></tr></table>',
    );
    expect(signals.kinkTags, isEmpty);
  });

  test('importing a prohibited F-List character is denied', () {
    expect(
      () => parseFListCharacterHtml(
        '<html><head><title>Someone - F-list</title></head><body>'
            '<span class="taglabel">Species</span>: Wolf'
            '<table><tr><td id="Character_FetishlistYes">'
            '<a class="Character_Fetish">Underage, Characters</a></td>'
            '</body></html>',
        'Someone',
      ),
      throwsA(
        isA<CharacterProfileSyncException>().having(
          (e) => e.message,
          'message',
          prohibitedContentMessage,
        ),
      ),
    );
  });

  test('Pixiv tags Okami pointed at: exact and compound', () {
    // Capture 2026-12-12: 白袜, 男孩, 幼女, ロリ. The last
    // three (and their obvious equivalents) are minor
    // signals in a sexual context, exact tag or compound.
    for (final String tag in [
      '幼女',
      'ロリ',
      '男孩',
      '女孩',
      '男の子',
      '女の子',
      '少年',
      '少女',
      'ロリ巨乳',
      '幼女イラスト',
      '可愛い男の子',
    ]) {
      expect(isProhibitedTag(tag), isTrue, reason: tag);
      final sexual = samplePost(
        rating: Rating.e,
        tags: {
          'general': ['r-18', tag],
        },
      );
      expect(
        postIsProhibited(host: pixiv, post: sexual),
        isTrue,
        reason: tag,
      );
      expect(
        postIsProhibited(host: pixivR18, post: sexual),
        isTrue,
        reason: tag,
      );
      // Safe, non-sexual work with the same tag stays.
      final safe = samplePost(
        tags: {
          'general': [tag, 'smile'],
        },
      );
      expect(
        postIsProhibited(host: pixiv, post: safe),
        isFalse,
        reason: tag,
      );
    }
  });

  test('white socks is not a minor signal; denylist scopes it', () {
    // 白袜 alone never hard-prohibits, even at R-18; with a
    // real minor signal the work is prohibited by that
    // signal. The editable denylist entry hides it only
    // outside safe ratings.
    expect(isProhibitedTag(pixivWhiteSocksTag), isFalse);
    final r18Socks = samplePost(
      rating: Rating.e,
      tags: {
        'general': ['r-18', pixivWhiteSocksTag],
      },
    );
    expect(postIsProhibited(host: pixiv, post: r18Socks), isFalse);
    final r18SocksMinor = samplePost(
      rating: Rating.e,
      tags: {
        'general': ['r-18', pixivWhiteSocksTag, '男孩'],
      },
    );
    expect(postIsProhibited(host: pixiv, post: r18SocksMinor), isTrue);

    const List<String> denylist = [pixivWhiteSocksDenylistEntry];
    final safeSocks = samplePost(
      tags: {
        'general': [pixivWhiteSocksTag, 'smile'],
      },
    );
    expect(safeSocks.isDeniedBy(denylist), isFalse);
    expect(r18Socks.isDeniedBy(denylist), isTrue);
    final questionableSocks = samplePost(
      rating: Rating.q,
      tags: {
        'general': [pixivWhiteSocksTag],
      },
    );
    expect(questionableSocks.isDeniedBy(denylist), isTrue);
  });

  test('other hosts are out of this rule scope', () {
    final post = samplePost(
      rating: Rating.e,
      tags: {
        'general': ['underage'],
      },
    );
    expect(postIsProhibited(host: 'https://e621.net', post: post), isFalse);
  });
}
