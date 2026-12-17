import 'package:e1547/upload/upload.dart';
import 'package:flutter_test/flutter_test.dart';

UploadAdaptation adapt(
  String host, {
  String rating = 'explicit',
  String title = 'My Title',
  String description = 'Hello',
  List<String> sources = const ['https://example.com/a'],
  String tagText = 'artist:okami_arata pinkie_pie r-18',
  bool anonymous = true,
  bool thumbnailChosen = true,
  UploadContentType type = UploadContentType.artwork,
  String fileName = 'my_file.png',
}) => adaptUploadForHost(
  host: host,
  contentType: type,
  rating: rating,
  title: title,
  description: description,
  sources: sources,
  tagText: tagText,
  anonymous: anonymous,
  thumbnailChosen: thumbnailChosen,
  fileName: fileName,
);

void main() {
  group('§641 rating equivalents', () {
    test('explicit is R-18 on Pixiv, e on e621, Adult on FA', () {
      expect(adapt('pixiv.net').ratingLabel, 'R-18');
      expect(adapt('pixiv.net').wired, isFalse);
      expect(adapt('e621.net').ratingLabel, 'Explicit (e)');
      expect(adapt('furaffinity.net').ratingLabel, 'Adult');
      expect(adapt('derpibooru.org').tags, contains('explicit'));
      expect(adapt('bsky.app').ratingLabel, 'Label: sexual');
      expect(adapt('deviantart.com').ratingLabel, contains('strict'));
    });

    test('safe/suggestive/questionable map per destination', () {
      expect(adapt('pixiv.net', rating: 'safe').ratingLabel, 'All ages');
      expect(adapt('pixiv.net', rating: 'suggestive').ratingLabel, 'All ages');
      expect(adapt('pixiv.net', rating: 'questionable').ratingLabel, 'R-18');
      expect(
        adapt('e621.net', rating: 'suggestive').ratingLabel,
        contains('(q)'),
      );
      expect(
        adapt('furaffinity.net', rating: 'questionable').ratingLabel,
        'Mature',
      );
      expect(
        adapt('bsky.app', rating: 'safe').ratingLabel,
        contains('No content label'),
      );
      expect(
        adapt('bsky.app', rating: 'questionable').ratingLabel,
        'Label: nudity',
      );
      expect(adapt('deviantart.com', rating: 'safe').ratingLabel, 'Not mature');
    });
  });

  group('§641 tags/title/description adaptation', () {
    test('typed rating synonyms never travel as tags', () {
      for (final String host in [
        'derpibooru.org',
        'e621.net',
        'furaffinity.net',
        'bsky.app',
        'deviantart.com',
        'pixiv.net',
      ]) {
        expect(adapt(host).tags, isNot(contains('r-18')), reason: host);
      }
    });

    test('tag format per destination', () {
      expect(adapt('derpibooru.org').tags, contains('pinkie pie'));
      expect(adapt('derpibooru.org').tags, contains('artist:okami arata'));
      expect(adapt('e621.net').tags, contains('artist:okami_arata'));
      expect(adapt('furaffinity.net').tags, contains('okami_arata'));
      expect(
        adapt('furaffinity.net').tags,
        isNot(contains('artist:okami_arata')),
      );
      expect(adapt('bsky.app').description, contains('#okami_arata'));
    });

    test('title fallback, truncation and no-title destinations', () {
      expect(adapt('furaffinity.net', title: '').title, 'my_file');
      expect(adapt('deviantart.com', title: '').title, 'my_file');
      expect(adapt('derpibooru.org').title, isNull);
      final UploadAdaptation fa = adapt('furaffinity.net', title: 'x' * 100);
      expect(fa.title!.length, 60);
      expect(fa.notes.join(' '), contains('shortened'));
    });

    test('sources append where there is no source field, cap elsewhere', () {
      expect(adapt('furaffinity.net').description, contains('Sources:'));
      expect(adapt('deviantart.com').description, contains('Sources:'));
      final List<String> many = [for (int i = 0; i < 20; i++) 'https://e/$i'];
      expect(adapt('derpibooru.org', sources: many).sources.length, 15);
      expect(adapt('e621.net', sources: many).sources.length, 10);
    });

    test('anonymity and thumbnail notes are honest', () {
      expect(adapt('derpibooru.org').anonymousLabel, contains('anonymously'));
      expect(adapt('e621.net').anonymousLabel, contains('your account'));
      expect(adapt('e621.net').notes.join(' '), contains('Anonymous'));
      expect(adapt('e621.net').thumbnailLabel, contains('generates'));
    });

    test('wiki namespaces convert across Derpibooru/e621', () {
      final UploadAdaptation derpi = adapt(
        'derpibooru.org',
        tagText: 'character:pinkie_pie species:pony oc:my_oc artist:okami',
      );
      expect(
        derpi.tags,
        containsAll(['pinkie pie', 'pony', 'oc:my oc', 'artist:okami']),
      );
      final UploadAdaptation e621 = adapt(
        'e621.net',
        tagText: 'oc:my_oc series:my_little_pony artist:okami',
      );
      expect(
        e621.tags,
        containsAll([
          'character:my_oc',
          'copyright:my_little_pony',
          'artist:okami',
        ]),
      );
      expect(
        adapt('tantabus.ai', tagText: 'artist:okami').tags,
        contains('creator:okami'),
      );
    });

    test('bluesky hashtags cap at 8', () {
      final UploadAdaptation bsky = adapt(
        'bsky.app',
        tagText: [for (int i = 0; i < 12; i++) 'tag$i'].join(' '),
      );
      expect(bsky.tags.length, 8);
      expect(bsky.notes.join(' '), contains('capped'));
    });
  });
}
