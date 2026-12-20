import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/images.dart';
import '../../_support/posts.dart';

/// §709 EH pool thumbs rotos (Okami 2026-12-18 23:32 CST,
/// after §704 sprite parser): lazy placeholders shadowed
/// the real thumb, http sheets were cleartext-blocked,
/// direct preview paints squeezed the whole sprite sheet,
/// and a grid rebuild re-armed the image timeout so the
/// sprite thumb turned into the warning icon.
void main() {
  test('empty/data lazy attrs never shadow src, srcset or sprite', () {
    const String html =
        '<a href="/s/aaa111/4319496-1">'
        '<img data-src="" src="https://ehgt.org/p1.jpg"></a>'
        '<a href="/s/bbb222/4319496-2">'
        '<img data-src="data:image/gif;base64,R0lGOD" '
        'srcset="https://ehgt.org/p2-small.jpg 200w, '
        'https://ehgt.org/p2.jpg 400w"></a>'
        '<a href="/s/ccc333/4319496-3">'
        '<img data-lazy-src="" data-srcset="" '
        'src="https://e-hentai.org/g/blank.gif">'
        '<div style="width:200px;height:277px;'
        'background:transparent url(https://x.hath.network/s.webp) '
        '-400px 0 no-repeat"></div></a>'
        '<a href="/s/ddd444/4319496-4">'
        '<img data-srcset="https://ehgt.org/p4.jpg 2x, '
        'https://ehgt.org/p4-1x.jpg 1x" src=""></a>';
    final links = ehentaiGalleryPageLinks(
      'https://e-hentai.org',
      4319496,
      html,
    );
    expect(links[1]?.thumb, 'https://ehgt.org/p1.jpg');
    expect(links[2]?.thumb, 'https://ehgt.org/p2.jpg');
    expect(
      links[3]?.thumb,
      'https://x.hath.network/s.webp#ehcrop=400-0-200-277',
    );
    expect(links[4]?.thumb, 'https://ehgt.org/p4.jpg');
  });

  test('http ehgt/hath thumbs and sheets upgrade to https', () {
    const String html =
        '<a href="/s/aaa111/4319496-1">'
        '<img src="http://ehgt.org/p1.jpg"></a>'
        '<a href="/s/bbb222/4319496-2">'
        '<div style="width:200px;height:277px;'
        'background-position:-200px 0;'
        'background-image:url(http://x.hath.network/s.webp)"></div></a>';
    final links = ehentaiGalleryPageLinks(
      'https://exhentai.org',
      4319496,
      html,
    );
    expect(links[1]?.thumb, 'https://ehgt.org/p1.jpg');
    expect(
      links[2]?.thumb,
      'https://x.hath.network/s.webp#ehcrop=200-0-200-277',
    );
    expect(
      ehentaiImageUrlFromPage(
        '<div id="i3"><img id="img" src="http://hath.network/f.jpg"></div>',
      ),
      'https://hath.network/f.jpg',
    );
    final EhentaiGallery? gallery = ehentaiGalleryFromMetadata(
      'https://e-hentai.org',
      {
        'gid': 4319496,
        'token': 'token',
        'title': 'Pool',
        'category': 'doujinshi',
        'thumb': 'http://ehgt.org/cover.jpg',
        'posted': 1700000000,
        'filecount': 3,
        'tags': ['artist:artist'],
      },
    );
    expect(gallery?.thumb, 'https://ehgt.org/cover.jpg');
  });

  test('sprite sheet referer resolves bare and with fragment', () {
    registerMediaReferer(
      'https://x.hath.network/s709.webp#ehcrop=0-0-200-277',
      'https://exhentai.org/g/4319496/token/',
    );
    expect(
      mediaRefererForUrl('https://x.hath.network/s709.webp'),
      'https://exhentai.org/g/4319496/token/',
    );
    expect(
      mediaRefererForUrl(
        'https://x.hath.network/s709.webp#ehcrop=200-0-200-277',
      ),
      'https://exhentai.org/g/4319496/token/',
    );
  });

  testWidgets('sprite thumb survives a rebuild past the load timeout', (
    tester,
  ) async {
    final Uint8List png = (await tester.runAsync(() async {
      final ui.PictureRecorder recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(
        const Rect.fromLTWH(0, 0, 4, 4),
        Paint()..color = const Color(0xFFFF0000),
      );
      final ui.Image image = await recorder.endRecording().toImage(4, 4);
      final ByteData? data = await image.toByteData(
        format: ui.ImageByteFormat.png,
      );
      return data!.buffer.asUint8List();
    }))!;
    const String sprite = 'https://x.hath.network/s709.webp#ehcrop=0-0-2-2';
    final Post post = samplePost(
      sample: sprite,
      preview: sprite,
      width: 2,
      height: 2,
    );
    Widget tree() => Provider<BaseCacheManager>.value(
      value: ServedImageCacheManager(png),
      child: MaterialApp(
        home: Scaffold(
          body: SizedBox.square(
            dimension: 100,
            child: RawPostImageWidget(
              post: post,
              size: PostImageSize.sample,
              fit: BoxFit.cover,
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(tree());
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(MediaSpriteCropImage), findsOneWidget);
    // Unrelated rebuild, then past the 15s load timeout:
    // the loaded crop must stay, never the warning icon.
    await tester.pumpWidget(tree());
    await tester.pump(const Duration(seconds: 16));
    expect(find.byIcon(Icons.warning_amber_outlined), findsNothing);
    expect(find.byType(MediaSpriteCropImage), findsOneWidget);
  });

  testWidgets('MediaThumbImage paints the crop, not the whole sheet', (
    tester,
  ) async {
    final Uint8List png = (await tester.runAsync(() async {
      final ui.PictureRecorder recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(
        const Rect.fromLTWH(0, 0, 4, 4),
        Paint()..color = const Color(0xFFFF0000),
      );
      final ui.Image image = await recorder.endRecording().toImage(4, 4);
      final ByteData? data = await image.toByteData(
        format: ui.ImageByteFormat.png,
      );
      return data!.buffer.asUint8List();
    }))!;
    await tester.pumpWidget(
      Provider<BaseCacheManager>.value(
        value: ServedImageCacheManager(png),
        child: const MaterialApp(
          home: Scaffold(
            body: MediaThumbImage(
              url: 'https://x.hath.network/s709.webp#ehcrop=0-0-2-2',
              errorIcon: Icons.auto_stories,
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(MediaSpriteCropImage), findsOneWidget);
    expect(find.byType(CustomPaint), findsWidgets);
    expect(find.byIcon(Icons.auto_stories), findsNothing);
  });
}
