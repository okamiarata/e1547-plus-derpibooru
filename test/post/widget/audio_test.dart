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
    expect(isExternalOnlyUrl('https://example.com/doc.pdf'), isTrue);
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
