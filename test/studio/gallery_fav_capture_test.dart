import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('FA/BOOTH website-session errors offer Sign in', () {
    expect(
      sessionErrorNeedsSignIn(
        'Server-side favorites needs a website session. Connect '
        'the website session: open this account, tap Edit, then '
        '"Website session", and sign in on the website.',
      ),
      isTrue,
    );
    expect(
      sessionErrorNeedsSignIn(
        'BOOTH wish list needs sign-in: connect the BOOTH '
        'website session (its own link in Edit account).',
      ),
      isTrue,
    );
    expect(sessionErrorNeedsSignIn('Took too long to answer.'), isFalse);
  });

  test('ExHentai error is honest, never raw unsupported', () {
    expect(
      friendlySourceError(
        'Unsupported operation: Favorites on ExHentai need your '
        'website session.',
      ),
      'Favorites on ExHentai need your website session.',
    );
    expect(
      friendlySourceError('PixivException: Pixiv bookmarks need sign-in.'),
      'Pixiv bookmarks need sign-in.',
    );
  });

  test('§430 Multimedia excludes sources without audio/video', () {
    expect(sourceHasAudioVideoContent('https://exhentai.org'), isFalse);
    expect(sourceHasAudioVideoContent('https://e-hentai.org'), isFalse);
    expect(sourceHasAudioVideoContent('https://tailspace.com'), isFalse);
    expect(sourceHasAudioVideoContent('https://www.tailspace.com'), isFalse);
    expect(sourceHasAudioVideoContent('https://booth.pm'), isFalse);
    expect(sourceHasAudioVideoContent('https://www.f-list.net'), isFalse);
    expect(sourceHasAudioVideoContent('https://artistalley.org'), isFalse);
    expect(sourceHasAudioVideoContent('https://commissions.gg'), isFalse);
    expect(sourceHasAudioVideoContent('https://ych.commishes.com'), isFalse);
    expect(sourceHasAudioVideoContent('https://www.furaffinity.net'), isTrue);
    expect(sourceHasAudioVideoContent('https://sofurry.com'), isTrue);
    expect(sourceHasAudioVideoContent('https://derpibooru.org'), isTrue);
    expect(sourceHasAudioVideoContent('https://e621.net'), isTrue);
  });

  test('§430 exact Music/Video label per Gallery source', () {
    // Music + Video sources.
    for (final String host in [
      'https://www.furaffinity.net',
      'https://sofurry.com',
      'https://inkbunny.net',
      'https://www.weasyl.com',
    ]) {
      expect(sourceMultimediaLabels(host), [
        'Music source',
        'Video source',
      ], reason: host);
    }
    // Video-only sources.
    for (final String host in [
      'https://e621.net',
      'https://e926.net',
      'https://blep.art',
      'https://derpibooru.org',
      'https://tantabus.ai',
      'https://deviantart.com',
      'https://bsky.app',
      'https://www.pixiv.net',
      'https://rule34.xxx',
      'https://itaku.ee',
      'https://www.wilddream.net',
    ]) {
      expect(sourceMultimediaLabels(host), ['Video source'], reason: host);
    }
    // Not Multimedia sources at all.
    for (final String host in [
      'https://e-hentai.org',
      'https://exhentai.org',
      'https://tailspace.com',
      'https://www.f-list.net',
      'https://booth.pm',
      'https://artistalley.org',
    ]) {
      expect(sourceMultimediaLabels(host), isEmpty, reason: host);
    }
  });
}
