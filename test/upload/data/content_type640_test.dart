import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/upload/upload.dart';
import 'package:e1547/upload/widget/draft_form.dart';
import 'package:flutter_test/flutter_test.dart';

Identity _identity(String host, [Map<String, String>? headers]) =>
    Identity(id: 1, host: host, username: 'okamiarata', headers: headers);

void main() {
  group('§640 content type capability matrix', () {
    final Identity derpibooru = _identity('https://derpibooru.org', {
      philomenaApiKeyHeader: 'test-key',
    });
    final Identity e621 = _identity('https://e621.net', {
      'authorization': encodeBasicAuth('okamiarata', 'test-key'),
    });
    final Identity furAffinity = _identity('https://furaffinity.net', {
      'cookie': 'a=1; b=2',
    });
    final Identity bluesky = _identity('https://bsky.app', {
      blueskyDidHeader: 'did:plc:testdid',
      blueskyHandleHeader: 'okamiarata.bsky.social',
      blueskyAccessTokenHeader: 'access-jwt',
      blueskyRefreshTokenHeader: 'refresh-jwt',
    });

    test('video disables image-only targets with a reason', () {
      for (final Identity target in [derpibooru, e621]) {
        expect(
          isEligibleUploadTarget(target, contentType: UploadContentType.video),
          isTrue,
          reason: target.host,
        );
      }
      for (final Identity target in [furAffinity, bluesky]) {
        final UploadTargetGuard guard = uploadTargetGuard(
          target,
          contentType: UploadContentType.video,
        );
        expect(guard.eligible, isFalse, reason: target.host);
        expect(guard.reason, isNotNull, reason: target.host);
      }
    });

    test('music/writing/comic disable every wired route honestly', () {
      for (final UploadContentType type in [
        UploadContentType.music,
        UploadContentType.writing,
        UploadContentType.comic,
      ]) {
        for (final Identity target in [
          derpibooru,
          e621,
          furAffinity,
          bluesky,
        ]) {
          final UploadTargetGuard guard = uploadTargetGuard(
            target,
            contentType: type,
          );
          expect(guard.eligible, isFalse, reason: '${target.host} $type');
          expect(guard.reason, isNotEmpty, reason: '${target.host} $type');
        }
      }
      // FurAffinity's reason says the route is not wired, not
      // that the site lacks music.
      expect(
        uploadTargetGuard(
          furAffinity,
          contentType: UploadContentType.music,
        ).reason,
        contains('not wired'),
      );
    });

    test('artwork stays the default and animation fits image routes', () {
      expect(isEligibleUploadTarget(derpibooru), isTrue);
      expect(
        isEligibleUploadTarget(
          furAffinity,
          contentType: UploadContentType.animation,
        ),
        isTrue,
      );
      expect(
        isEligibleUploadTarget(
          bluesky,
          contentType: UploadContentType.animation,
        ),
        isFalse,
      );
    });

    test('file validation is per type, format and size', () {
      // MP4 video: fine on e621, refused on Derpibooru.
      expect(
        validateUploadFileForTarget(
          identity: e621,
          type: UploadContentType.video,
          fileName: 'clip.mp4',
          fileSize: 1024,
        ),
        isNull,
      );
      expect(
        validateUploadFileForTarget(
          identity: derpibooru,
          type: UploadContentType.video,
          fileName: 'clip.mp4',
          fileSize: 1024,
        ),
        contains('does not accept'),
      );
      // A PNG is not a video file.
      expect(
        validateUploadFileForTarget(
          identity: e621,
          type: UploadContentType.video,
          fileName: 'art.png',
          fileSize: 1024,
        ),
        contains('not video'),
      );
      // Size caps per source.
      expect(
        validateUploadFileForTarget(
          identity: furAffinity,
          type: UploadContentType.artwork,
          fileName: 'art.png',
          fileSize: 11 * 1024 * 1024,
        ),
        isNotNull,
      );
      expect(
        validateUploadFileForTarget(
          identity: bluesky,
          type: UploadContentType.artwork,
          fileName: 'art.png',
          fileSize: 1000001,
        ),
        contains('1 MB'),
      );
      // Music file on a music type still has no wired route.
      expect(
        validateUploadFileForTarget(
          identity: furAffinity,
          type: UploadContentType.music,
          fileName: 'song.mp3',
          fileSize: 1024,
        ),
        contains('not wired'),
      );
    });

    test('picker extensions and type inference', () {
      expect(uploadPickerExtensions(UploadContentType.video), ['mp4', 'webm']);
      expect(
        uploadPickerExtensions(UploadContentType.artwork),
        isNot(contains('webm')),
      );
      expect(
        uploadContentTypeForFileName('song.flac'),
        UploadContentType.music,
      );
      expect(
        uploadContentTypeForFileName('story.txt'),
        UploadContentType.writing,
      );
      expect(
        uploadContentTypeForFileName('clip.webm'),
        UploadContentType.video,
      );
      expect(
        uploadContentTypeForFileName('anim.gif'),
        UploadContentType.animation,
      );
      expect(
        uploadContentTypeForFileName('art.png'),
        UploadContentType.artwork,
      );
    });

    test('tag reminders carry the real per-source format', () {
      expect(
        uploadTagReminder('https://derpibooru.org'),
        contains('artist:name'),
      );
      expect(uploadTagReminder('https://e621.net'), contains('character:name'));
      expect(
        uploadTagReminder('https://furaffinity.net'),
        contains('No artist: prefix'),
      );
      expect(uploadTagReminder('https://bsky.app'), contains('hashtags'));
      expect(
        uploadTagReminder('https://deviantart.com'),
        contains('plain words'),
      );
      expect(uploadTagReminder('https://pixiv.net'), isNull);
    });

    test('draft round-trips tag mode and per-source tags', () {
      const UploadFormData data = UploadFormData(
        title: 'Art',
        tags: ['shared'],
        tagMode: UploadTagMode.perSource,
        perSourceTags: {7: 'artist:me derpibooru_only', 9: 'e621_only'},
      );
      final UploadFormData back = formDataFromDraft(draftFromFormData(data));
      expect(back.tagMode, UploadTagMode.perSource);
      expect(back.perSourceTags[7], 'artist:me derpibooru_only');
      expect(back.perSourceTags[9], 'e621_only');
      expect(back.tags, ['shared']);
    });

    test('draft round-trips content type and thumbnail', () {
      final UploadFormData data = UploadFormData(
        title: 'Song',
        contentType: UploadContentType.music,
        thumbnail: NoteImage.url('https://example.com/cover.png'),
      );
      final UploadDraft draft = draftFromFormData(data);
      expect(draft.contentType, 'music');
      final UploadFormData back = formDataFromDraft(draft);
      expect(back.contentType, UploadContentType.music);
      expect(back.thumbnail?.kind, 'url');
      expect(back.thumbnail?.value, 'https://example.com/cover.png');
      // Old drafts default to artwork, no thumbnail.
      final UploadFormData old = formDataFromDraft(UploadDraft(title: 'Old'));
      expect(old.contentType, UploadContentType.artwork);
      expect(old.thumbnail, isNull);
    });
  });
}
