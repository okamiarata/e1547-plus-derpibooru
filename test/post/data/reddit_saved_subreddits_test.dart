import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// Saved subreddits for the Reddit second dropdown: legacy
/// home-only identities, add/select/remove, the NSFW mark, and
/// the exact guards (invalid name, unknown entry, last entry).
void main() {
  test('a legacy identity reads as its one home subreddit', () {
    final List<RedditSavedSubreddit> saved = redditSavedSubreddits({
      redditSubredditHeader: 'furry',
    });
    expect(saved, [const RedditSavedSubreddit(name: 'furry')]);
    expect(redditSavedSubreddits(null), [
      const RedditSavedSubreddit(name: redditDefaultSubreddit),
    ]);
  });

  test('add saves, marks NSFW and selects; select switches back', () {
    Map<String, String> headers = {redditSubredditHeader: 'furry'};
    headers = redditAddSavedSubreddit(headers, name: 'r/yiff', nsfw: true);
    expect(redditConfiguredSubreddit(headers), 'yiff');
    expect(redditSavedSubreddits(headers), [
      const RedditSavedSubreddit(name: 'furry'),
      const RedditSavedSubreddit(name: 'yiff', nsfw: true),
    ]);
    expect(redditSubredditIsNsfw(headers, 'YIFF'), isTrue);
    expect(redditSubredditIsNsfw(headers, 'furry'), isFalse);

    headers = redditSelectSavedSubreddit(headers, 'furry');
    expect(redditConfiguredSubreddit(headers), 'furry');
    // The list survives a selection round-trip.
    expect(redditSavedSubreddits(headers), hasLength(2));
  });

  test('adding an already saved subreddit updates its mark', () {
    Map<String, String> headers = redditAddSavedSubreddit({
      redditSubredditHeader: 'furry',
    }, name: 'yiff');
    headers = redditAddSavedSubreddit(headers, name: 'Yiff', nsfw: true);
    expect(redditSavedSubreddits(headers), hasLength(2));
    expect(redditSubredditIsNsfw(headers, 'yiff'), isTrue);
  });

  test('remove deletes and reselects when the selected goes', () {
    Map<String, String> headers = redditAddSavedSubreddit(
      {redditSubredditHeader: 'furry'},
      name: 'yiff',
      nsfw: true,
    );
    headers = redditRemoveSavedSubreddit(headers, 'yiff');
    expect(redditConfiguredSubreddit(headers), 'furry');
    expect(redditSavedSubreddits(headers), [
      const RedditSavedSubreddit(name: 'furry'),
    ]);
  });

  test('guards are exact errors, never silent', () {
    final Map<String, String> headers = {redditSubredditHeader: 'furry'};
    expect(
      () => redditAddSavedSubreddit(headers, name: 'x'),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('Enter a subreddit name'),
        ),
      ),
    );
    expect(
      () => redditSelectSavedSubreddit(headers, 'yiff'),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('is not a saved subreddit'),
        ),
      ),
    );
    expect(
      () => redditRemoveSavedSubreddit(headers, 'furry'),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('Keep at least one saved subreddit'),
        ),
      ),
    );
    expect(
      () => redditRemoveSavedSubreddit(headers, 'yiff'),
      throwsA(isA<FormatException>()),
    );
  });

  test('a corrupt stored list falls back to the home subreddit', () {
    expect(
      redditSavedSubreddits({
        redditSubredditHeader: 'furry',
        redditSubredditsHeader: 'not json',
      }),
      [const RedditSavedSubreddit(name: 'furry')],
    );
  });
}
