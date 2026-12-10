import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('mark/unmark per host, persisted locally', () async {
    SharedPreferences.setMockInitialValues({});
    final ContentMarks marks = ContentMarks.instance;
    await marks.load();

    await marks.toggleTag(host: 'https://e621.net', tag: 'Some Tag', ai: false);
    expect(
      marks.isTagMarked(host: 'e621.net', tag: 'some_tag', ai: false),
      isTrue,
    );
    // Homonym on another source is not blocked.
    expect(
      marks.isTagMarked(host: 'derpibooru.org', tag: 'some_tag', ai: false),
      isFalse,
    );
    // NSFW mark is not an AI mark.
    expect(
      marks.isTagMarked(host: 'e621.net', tag: 'some_tag', ai: true),
      isFalse,
    );

    await marks.toggleArtist(
      host: 'https://www.deviantart.com',
      artist: 'SomeArtist',
      ai: true,
    );
    expect(
      marks.postMarked(
        host: 'deviantart.com',
        tags: const [],
        artist: 'someartist',
        ai: true,
      ),
      isTrue,
    );

    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getStringList('marks.nsfwTags'),
      contains('e621.net|some_tag'),
    );
    expect(
      prefs.getStringList('marks.aiArtists'),
      contains('deviantart.com|someartist'),
    );

    await marks.toggleTag(host: 'e621.net', tag: 'some_tag', ai: false);
    expect(
      marks.isTagMarked(host: 'e621.net', tag: 'some_tag', ai: false),
      isFalse,
    );
    await marks.toggleArtist(
      host: 'deviantart.com',
      artist: 'someartist',
      ai: true,
    );
  });

  test('pool NSFW/AI marks and local subscribe per host', () async {
    final ContentMarks marks = ContentMarks.instance;
    await marks.togglePool(
      host: 'tailspace.com',
      poolKey: 'tailspace:7',
      ai: false,
    );
    expect(
      marks.isPoolMarked(
        host: 'tailspace.com',
        poolKey: 'tailspace:7',
        ai: false,
      ),
      isTrue,
    );
    expect(
      marks.isPoolMarked(host: 'e621.net', poolKey: 'tailspace:7', ai: false),
      isFalse,
    );
    expect(
      marks.postPoolMarked(
        host: 'tailspace.com',
        poolKeys: ['tailspace:7'],
        ai: false,
      ),
      isTrue,
    );
    await marks.togglePoolSubscription(
      host: 'tailspace.com',
      poolKey: 'tailspace:7',
      cover: 'https://cdn.example/cover.jpg',
      coverExt: 'mp4',
    );
    expect(
      marks.isPoolSubscribed(host: 'tailspace.com', poolKey: 'tailspace:7'),
      isTrue,
    );
    expect(
      marks
          .poolSubscription(host: 'tailspace.com', poolKey: 'tailspace:7')
          ?.coverExt,
      'mp4',
    );
    expect(
      PoolSubscriptionRecord.fromJson(
        marks
            .poolSubscription(host: 'tailspace.com', poolKey: 'tailspace:7')!
            .toJson(),
      )?.coverExt,
      'mp4',
    );
    await marks.togglePool(
      host: 'tailspace.com',
      poolKey: 'tailspace:7',
      ai: false,
    );
    await marks.togglePoolSubscription(
      host: 'tailspace.com',
      poolKey: 'tailspace:7',
    );
  });
}
