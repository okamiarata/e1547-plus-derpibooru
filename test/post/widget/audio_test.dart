import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/reference.dart';
import 'package:e1547/studio/widget/media_viewer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/posts.dart';

void main() {
  test('audio extensions are PostType.audio', () {
    for (final String ext in ['mp3', 'ogg', 'opus', 'wav', 'flac', 'm4a']) {
      expect(samplePost(ext: ext).type, PostType.audio, reason: ext);
    }
    expect(samplePost(ext: 'mp4').type, PostType.video);
    expect(isDirectAudioUrl('https://example.com/song.mp3?x=1'), isTrue);
    expect(isDirectAudioUrl('https://example.com/cover.jpg'), isFalse);
    for (final String ext in ['swf', 'glb', 'gltf', 'obj', 'pdf']) {
      expect(samplePost(ext: ext).type, PostType.unsupported, reason: ext);
    }
    expect(samplePost(ext: 'png').type, PostType.image);
    expect(
      isExternalOnlyUrl('https://example.com/doc.pdf'),
      isFalse,
    ); // §298 in-app PDF viewer
    expect(isExternalOnlyUrl('https://example.com/model.glb'), isTrue);
  });

  testWidgets('music sign in the thumbnail corner, source icon cover', (
    tester,
  ) async {
    final Post post = samplePost(
      ext: 'mp3',
      file: 'https://sofurryfiles.com/song.mp3',
    ).copyWith(sources: ['https://sofurry.com/s/abc123']);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              PostImageTag(post: post),
              SizedBox(
                width: 120,
                height: 120,
                child: PostAudioCover(post: post),
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.byIcon(Icons.music_note), findsOneWidget);
    expect(find.byType(SiteFavicon), findsOneWidget);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PostImageTag(post: samplePost(ext: 'swf')),
        ),
      ),
    );
    expect(find.byIcon(Icons.public), findsOneWidget);
  });

  test('media kind from bare extension, URL query and candidates', () {
    expect(mediaKindForName('mov'), MediaKind.video);
    expect(mediaKindForName('MKV'), MediaKind.video);
    expect(
      mediaKindForName('https://cdn.example/a/clip.webm?token=x#t=1'),
      MediaKind.video,
    );
    expect(mediaKindForName('opus'), MediaKind.audio);
    expect(mediaKindForName('swf'), MediaKind.web);
    expect(mediaKindForName('pdf'), MediaKind.book);
    // A JPG thumbnail must not hide that the full file is video.
    expect(
      mediaKindForNames(['jpg', 'https://cdn.example/full.mp4']),
      MediaKind.video,
    );
    expect(postMediaKind(samplePost(ext: 'mov')), MediaKind.video);
    expect(postMediaKind(samplePost(ext: 'gif')), MediaKind.video);
    final Post yerfGif = samplePost(
      ext: 'gif',
      file: 'https://yerf.metafur.org/grotabe/work.gif',
    );
    expect(postMediaKind(yerfGif), MediaKind.image);
    expect(yerfGif.contentType, GalleryContentType.image);
  });

  testWidgets('video containers show play before selection', (tester) async {
    for (final String ext in ['mp4', 'webm', 'mov', 'mkv', 'avi']) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PostImageTag(post: samplePost(ext: ext)),
          ),
        ),
      );
      expect(find.byIcon(Icons.play_arrow), findsOneWidget, reason: ext);
    }
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PostImageTag(post: samplePost(ext: 'pdf')),
        ),
      ),
    );
    expect(find.byIcon(Icons.menu_book), findsOneWidget);
  });

  testWidgets('reading cover falls back to author profile, book badge', (
    tester,
  ) async {
    registerAuthorAvatar(
      host: 'deviantart.com',
      username: 'someauthor',
      avatarUrl: 'https://a.deviantart.net/avatars/s/o/someauthor.png',
    );
    final Post post = samplePost(ext: 'txt').copyWith(
      sample: null,
      preview: null,
      uploaderName: 'SomeAuthor',
      sources: ['https://www.deviantart.com/someauthor/art/Chapter-1'],
    );
    expect(postMediaKind(post), MediaKind.book);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              PostImageTag(post: post),
              SizedBox(
                width: 120,
                height: 120,
                child: PostAudioCover(
                  post: post,
                  fallbackIcon: Icons.menu_book,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.byIcon(Icons.menu_book), findsOneWidget);
    final Image image = tester.widget<Image>(find.byType(Image));
    expect(
      (image.image as NetworkImage).url,
      'https://a.deviantart.net/avatars/s/o/someauthor.png',
    );
    expect(find.byIcon(Icons.broken_image), findsNothing);
    expect(find.byIcon(Icons.warning_amber_outlined), findsNothing);
  });

  test('reference thumbnail round-trips and clears', () {
    final StudioReference reference = StudioReference(
      title: 'Song',
      kind: StudioReferenceKind.file,
      path: 'song.mp3',
      thumbnailPath: 'cover.png',
    );
    expect(
      StudioReference.fromRow(reference.toJson()).thumbnailPath,
      'cover.png',
    );
    expect(reference.copyWith(clearThumbnail: true).thumbnailPath, isNull);
  });
}
