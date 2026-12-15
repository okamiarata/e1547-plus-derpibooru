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

  test('Multimedia excludes sources without audio/video', () {
    expect(sourceHasAudioVideoContent('https://exhentai.org'), isFalse);
    expect(sourceHasAudioVideoContent('https://e-hentai.org'), isFalse);
    expect(sourceHasAudioVideoContent('https://booth.pm'), isFalse);
    expect(sourceHasAudioVideoContent('https://www.furaffinity.net'), isTrue);
    expect(sourceHasAudioVideoContent('https://derpibooru.org'), isTrue);
    expect(sourceHasAudioVideoContent('https://e621.net'), isTrue);
  });
}
