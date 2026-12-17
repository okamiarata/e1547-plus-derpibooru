import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/post/post.dart';
import 'package:file/memory.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import '../../_support/images.dart';
import '../../_support/posts.dart';

void main() {
  Future<Uint8List> pngOf(WidgetTester tester) async =>
      (await tester.runAsync(() async {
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

  test('read down tier is sample, cropped mini keeps file (§141)', () {
    expect(
      postComicReadDownSize(
        samplePost(
          file: 'https://x/full.jpg',
          sample: 'https://x/sample.jpg',
          preview: 'https://x/preview.jpg',
        ),
      ),
      PostImageSize.sample,
    );
    // sample == file (F-List) still reads the real page.
    expect(
      postComicReadDownSize(
        samplePost(
          file: 'https://x/charimage.jpg',
          sample: 'https://x/charimage.jpg',
          preview: 'https://x/charthumb.jpg',
        ),
      ),
      PostImageSize.sample,
    );
    // A cropped -mini sample is a thumbnail, not a page.
    expect(
      postComicReadDownSize(
        samplePost(
          file: 'https://x/page.jpg',
          sample: 'https://x/page-mini.jpg',
          preview: 'https://x/page-mini.jpg',
        ),
      ),
      PostImageSize.file,
    );
    expect(
      postComicReadDownSize(samplePost(file: 'https://x/full.jpg')),
      PostImageSize.file,
    );
  });

  testWidgets('a post image under a page is drawn at once by a hero flight '
      'back after the app was hidden through memory pressure', (tester) async {
    final Uint8List png = await pngOf(tester);
    const String url = 'http://example.invalid/post.png';
    final ServedImageCacheManager images = ServedImageCacheManager(png);
    final ValueNotifier<bool> hidden = ValueNotifier(false);
    addTearDown(hidden.dispose);
    final GlobalKey<NavigatorState> navigator = GlobalKey();

    await tester.pumpWidget(
      Provider<BaseCacheManager>.value(
        value: images,
        child: MaterialApp(
          navigatorKey: navigator,
          builder: (context, child) => ValueListenableBuilder<bool>(
            valueListenable: hidden,
            builder: (context, hidden, _) => Visibility(
              visible: !hidden,
              maintainState: true,
              child: child!,
            ),
          ),
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox.square(
                dimension: 100,
                child: Hero(
                  tag: 'post',
                  child: RawPostImageWidget(
                    post: samplePost(file: url, preview: url),
                    size: PostImageSize.preview,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => precacheImage(
        CachedNetworkImageProvider(url, cacheManager: images),
        tester.element(find.byType(RawPostImageWidget)),
      ),
    );
    await tester.pumpAndSettle();
    navigator.currentState!.push(
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          body: Center(
            child: SizedBox.square(
              dimension: 300,
              child: Hero(tag: 'post', child: Image.memory(png)),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    hidden.value = true;
    await tester.pump();
    tester.binding.handleMemoryPressure();
    hidden.value = false;
    await tester.pump();
    navigator.currentState!.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));

    final RawImage flight = tester.widget<RawImage>(
      find
          .descendant(
            of: find.byType(RawPostImageWidget),
            matching: find.byType(RawImage),
          )
          .first,
    );
    expect(flight.image, isNotNull);
    await tester.pumpAndSettle();
  });

  testWidgets('a failed thumb evicts and retries instead of staying '
      'black until the post is opened', (tester) async {
    final Uint8List png = await pngOf(tester);
    const String url = 'https://t.furaffinity.net/1@400-1.jpg';
    final FlakyImageCacheManager images = FlakyImageCacheManager(png);

    await tester.pumpWidget(
      Provider<BaseCacheManager>.value(
        value: images,
        child: MaterialApp(
          home: RawPostImageWidget(
            post: samplePost(file: url, preview: url),
            size: PostImageSize.preview,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    // First load failed: a visible failure, not a black tile.
    expect(find.byIcon(Icons.warning_amber_outlined), findsOneWidget);
    expect(images.calls, 1);

    // The scheduled retry evicts and reloads; now it succeeds.
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(images.calls, greaterThan(1));
    expect(images.evicted, contains(url));
    expect(find.byIcon(Icons.warning_amber_outlined), findsNothing);
    expect(find.byType(RawImage), findsWidgets);
  });

  testWidgets('a detail preview that will not load falls back to the '
      'real file instead of a dead warning', (tester) async {
    final Uint8List png = await pngOf(tester);
    const String preview = 'https://t.furaffinity.net/67176439@600-1.jpg';
    const String file =
        'https://d.furaffinity.net/art/anhes/1/1.anhes_lion.jpg';
    final SelectiveImageCacheManager images = SelectiveImageCacheManager(png, {
      preview,
    });

    await tester.pumpWidget(
      Provider<BaseCacheManager>.value(
        value: images,
        child: MaterialApp(
          home: RawPostImageWidget(
            post: samplePost(file: file, sample: preview, preview: preview),
            size: PostImageSize.sample,
          ),
        ),
      ),
    );
    // Retries of the preview (0.9s + 1.8s + 2.7s), then the
    // fallback to the real file URL the page carries.
    for (int i = 0; i < 8; i++) {
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
    }
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(images.requested, contains(file));
    expect(find.byIcon(Icons.warning_amber_outlined), findsNothing);
    expect(find.byType(RawImage), findsWidgets);
  });

  testWidgets('a file that will not load falls back to the preview', (
    tester,
  ) async {
    final Uint8List png = await pngOf(tester);
    // Different URLs from the test above: the global image
    // cache would otherwise serve its successful load and
    // this failure would never happen.
    const String preview = 'https://t.furaffinity.net/67176440@600-1.jpg';
    const String file =
        'https://d.furaffinity.net/art/anhes/2/2.anhes_lion.jpg';
    final SelectiveImageCacheManager images = SelectiveImageCacheManager(png, {
      file,
    });

    await tester.pumpWidget(
      Provider<BaseCacheManager>.value(
        value: images,
        child: MaterialApp(
          home: RawPostImageWidget(
            post: samplePost(file: file, sample: preview, preview: preview),
            size: PostImageSize.file,
          ),
        ),
      ),
    );
    for (int i = 0; i < 8; i++) {
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
    }
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(images.requested, contains(preview));
    expect(find.byIcon(Icons.warning_amber_outlined), findsNothing);
    expect(find.byType(RawImage), findsWidgets);
  });

  testWidgets('a FurAffinity list thumb that will not load falls back '
      'to the same thumb at the detail size', (tester) async {
    final Uint8List png = await pngOf(tester);
    // List shape: sample == preview == thumb, no file.
    const String thumb = 'https://t.furaffinity.net/62865919@400-1.jpg';
    const String detail = 'https://t.furaffinity.net/62865919@600-1.jpg';
    final SelectiveImageCacheManager images = SelectiveImageCacheManager(png, {
      thumb,
    });

    await tester.pumpWidget(
      Provider<BaseCacheManager>.value(
        value: images,
        child: MaterialApp(
          home: RawPostImageWidget(
            post: samplePost(sample: thumb, preview: thumb),
            size: PostImageSize.preview,
          ),
        ),
      ),
    );
    for (int i = 0; i < 8; i++) {
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
    }
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(images.requested, contains(detail));
    expect(find.byIcon(Icons.warning_amber_outlined), findsNothing);
    expect(find.byType(RawImage), findsWidgets);
  });

  testWidgets('pool reader file size on a FurAffinity list post loads '
      'the @600 thumb instead of a black page (§121)', (tester) async {
    final Uint8List png = await pngOf(tester);
    // List shape: file null, sample == preview == @200 thumb.
    const String thumb = 'https://t.furaffinity.net/62865920@200-1.jpg';
    const String detail = 'https://t.furaffinity.net/62865920@600-1.jpg';
    final SelectiveImageCacheManager images = SelectiveImageCacheManager(
      png,
      const {},
    );

    await tester.pumpWidget(
      Provider<BaseCacheManager>.value(
        value: images,
        child: MaterialApp(
          home: RawPostImageWidget(
            post: samplePost(sample: thumb, preview: thumb),
            size: PostImageSize.file,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
    expect(images.requested, contains(detail));
    expect(find.byType(RawImage), findsWidgets);
    expect(find.byIcon(Icons.warning_amber_outlined), findsNothing);
  });

  testWidgets('reader @600 thumb that will not load falls back to the '
      'served thumb (§121)', (tester) async {
    final Uint8List png = await pngOf(tester);
    const String thumb = 'https://t.furaffinity.net/62865921@200-1.jpg';
    const String detail = 'https://t.furaffinity.net/62865921@600-1.jpg';
    final SelectiveImageCacheManager images = SelectiveImageCacheManager(png, {
      detail,
    });

    await tester.pumpWidget(
      Provider<BaseCacheManager>.value(
        value: images,
        child: MaterialApp(
          home: RawPostImageWidget(
            post: samplePost(sample: thumb, preview: thumb),
            size: PostImageSize.file,
          ),
        ),
      ),
    );
    for (int i = 0; i < 8; i++) {
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
    }
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(images.requested, contains(thumb));
    expect(find.byIcon(Icons.warning_amber_outlined), findsNothing);
    expect(find.byType(RawImage), findsWidgets);
  });

  testWidgets('§658 e926 tiers failing mirror to e621 CDN', (tester) async {
    final Uint8List png = await pngOf(tester);
    const String preview = 'https://static1.e926.net/data/preview/ab/cd/x.jpg';
    const String sample = 'https://static1.e926.net/data/sample/ab/cd/x.jpg';
    const String file = 'https://static1.e926.net/data/ab/cd/x.png';
    final SelectiveImageCacheManager images = SelectiveImageCacheManager(png, {
      preview,
      sample,
      file,
    });
    await tester.pumpWidget(
      Provider<BaseCacheManager>.value(
        value: images,
        child: MaterialApp(
          home: RawPostImageWidget(
            post: samplePost(file: file, sample: sample, preview: preview),
            size: PostImageSize.sample,
          ),
        ),
      ),
    );
    for (int i = 0; i < 24; i++) {
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
    }
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(images.requested, containsAll([sample, preview, file]));
    expect(
      images.requested,
      contains('https://static1.e621.net/data/preview/ab/cd/x.jpg'),
    );
    expect(find.byIcon(Icons.warning_amber_outlined), findsNothing);
    expect(find.byType(RawImage), findsWidgets);
  });

  testWidgets('shows no image for a post without files', (tester) async {
    await tester.pumpWidget(
      Provider<BaseCacheManager>.value(
        value: ServedImageCacheManager(Uint8List(0)),
        child: MaterialApp(
          home: PostImageWidget(post: samplePost(), size: PostImageSize.sample),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.byType(CachedNetworkImage), findsNothing);
    // §499: honest placeholder, never a silent black tile.
    expect(find.byIcon(Icons.image_not_supported_outlined), findsOneWidget);
  });

  testWidgets('releases the image of a post whose files are removed', (
    tester,
  ) async {
    const String url = 'http://example.invalid/post.png';
    final ServedImageCacheManager images = ServedImageCacheManager(
      await pngOf(tester),
    );
    Future<void> show(Post post) async {
      await tester.pumpWidget(
        Provider<BaseCacheManager>.value(
          value: images,
          child: MaterialApp(
            home: RawPostImageWidget(post: post, size: PostImageSize.file),
          ),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
    }

    await show(samplePost(file: url));
    expect(imageCache.liveImageCount, greaterThan(0));

    await show(samplePost());

    expect(imageCache.liveImageCount, 0);
  });
}

/// Fails the first load, then serves [bytes]: the grid-burst
/// 403/429 shape.
class FlakyImageCacheManager implements BaseCacheManager {
  FlakyImageCacheManager(this.bytes);

  final Uint8List bytes;
  int calls = 0;
  final List<String> evicted = [];

  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool? withProgress,
  }) {
    calls++;
    if (calls == 1) {
      return Stream<FileResponse>.error(
        HttpException('429', uri: Uri.parse(url)),
      );
    }
    final file = MemoryFileSystem().file('flaky-${url.hashCode}.png')
      ..writeAsBytesSync(bytes);
    return Stream<FileResponse>.value(
      FileInfo(file, FileSource.Cache, DateTime(9999), url),
    );
  }

  @override
  Future<void> removeFile(String url, {String? key}) async {
    evicted.add(url);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} only serves images');
}

/// Serves [bytes] for every URL except [failing], which always
/// errors: one size's URL is dead while the other size serves
/// (the FurAffinity detail preview vs the real file).
class SelectiveImageCacheManager implements BaseCacheManager {
  SelectiveImageCacheManager(this.bytes, this.failing);

  final Uint8List bytes;
  final Set<String> failing;
  final List<String> requested = [];
  final List<String> evicted = [];

  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool? withProgress,
  }) {
    requested.add(url);
    if (failing.contains(url)) {
      return Stream<FileResponse>.error(
        HttpException('404', uri: Uri.parse(url)),
      );
    }
    final file = MemoryFileSystem().file('sel-${url.hashCode}.png')
      ..writeAsBytesSync(bytes);
    return Stream<FileResponse>.value(
      FileInfo(file, FileSource.Cache, DateTime(9999), url),
    );
  }

  @override
  Future<void> removeFile(String url, {String? key}) async {
    evicted.add(url);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} only serves images');
}
