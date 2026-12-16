import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/images.dart';

/// Widget tests for the FurryAPI random photo body, driven by
/// a fake fetcher: no test ever touches the real api.furry.ist
/// and the image cache never yields a photo (the placeholder
/// stands in; the tap target is what matters here).
void main() {
  Widget wrap(Widget child) => MultiProvider(
    providers: [
      Provider<BaseCacheManager>.value(value: const NoImageCacheManager()),
    ],
    child: MaterialApp(home: Scaffold(body: child)),
  );

  Map<String, String> answer(String type, String filename) => {
    'url': 'https://api.furry.ist/$type/$filename',
    'type': type,
    'filename': filename,
  };

  testWidgets('shows the photo, credit and thank link; refresh '
      'fetches another; tap opens the viewer handler', (tester) async {
    final List<Uri> requested = [];
    int call = 0;
    final FurryIstRandomImageService service = FurryIstRandomImageService(
      fetcher: (uri) async {
        requested.add(uri);
        call++;
        return (statusCode: 200, data: answer('large', '0000000$call.webp'));
      },
    );
    FurryIstRandomImage? tapped;
    bool creditOpened = false;
    await tester.pumpWidget(
      wrap(
        RandomImageBody(
          service: service,
          onTapImage: (context, image) => tapped = image,
          onOpenCredit: (context) => creditOpened = true,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    // One explicit-mode request, the credit and its link visible.
    expect(requested, hasLength(1));
    expect(requested.single.queryParameters['format'], 'json');
    expect(requested.single.queryParameters['mode'], 'large');
    expect(find.textContaining(furryIstCredit), findsOneWidget);
    expect(find.text(furryIstThankUrl), findsOneWidget);

    // Tapping the photo hands the current photo to the viewer.
    await tester.tap(find.byType(GestureDetector).first);
    expect(tapped?.filename, '00000001.webp');

    // Refresh asks for another photo.
    await tester.tap(find.text('Another photo'));
    await tester.pump();
    await tester.pump();
    expect(requested, hasLength(2));
    await tester.tap(find.byType(GestureDetector).first);
    expect(tapped?.filename, '00000002.webp');

    // The credit link is tappable.
    await tester.tap(find.text(furryIstThankUrl));
    expect(creditOpened, isTrue);
  });

  testWidgets('portrait asks for box mode', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Uri? requested;
    final FurryIstRandomImageService service = FurryIstRandomImageService(
      fetcher: (uri) async {
        requested = uri;
        return (statusCode: 200, data: answer('box', '00002200.webp'));
      },
    );
    await tester.pumpWidget(wrap(RandomImageBody(service: service)));
    await tester.pump();
    await tester.pump();
    expect(requested?.queryParameters['mode'], 'box');
  });

  testWidgets('exact error is shown and Try again recovers', (tester) async {
    int call = 0;
    final FurryIstRandomImageService service = FurryIstRandomImageService(
      fetcher: (uri) async {
        call++;
        if (call == 1) {
          return (statusCode: 503, data: 'down for now');
        }
        return (statusCode: 200, data: answer('large', '00001055.webp'));
      },
    );
    FurryIstRandomImage? tapped;
    await tester.pumpWidget(
      wrap(
        RandomImageBody(
          service: service,
          onTapImage: (context, image) => tapped = image,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(
      find.textContaining('FurryAPI request failed (HTTP 503): down for now'),
      findsOneWidget,
    );
    // The credit stays visible in the error state too.
    expect(find.text(furryIstThankUrl), findsOneWidget);

    await tester.tap(find.text('Try again'));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('HTTP 503'), findsNothing);
    await tester.tap(find.byType(GestureDetector).first);
    expect(tapped?.filename, '00001055.webp');
  });

  testWidgets('§550 download button downloads the photo on screen', (
    tester,
  ) async {
    int call = 0;
    final FurryIstRandomImageService service = FurryIstRandomImageService(
      fetcher: (uri) async {
        call++;
        return (statusCode: 200, data: answer('box', '0000000$call.webp'));
      },
    );
    final List<String> downloaded = [];
    await tester.pumpWidget(
      wrap(
        RandomImageBody(
          service: service,
          onDownload: (context, image) async => downloaded.add(image.filename),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('Download'), findsOneWidget);
    expect(find.byIcon(Icons.download), findsOneWidget);
    await tester.tap(find.text('Download'));
    await tester.pump();
    expect(downloaded, ['00000001.webp']);

    // After Another photo, Download targets the new photo.
    await tester.tap(find.text('Another photo'));
    await tester.pump();
    await tester.pump();
    await tester.tap(find.text('Download'));
    await tester.pump();
    expect(downloaded, ['00000001.webp', '00000002.webp']);
  });

  testWidgets('§550 download is disabled with no photo (error state)', (
    tester,
  ) async {
    final FurryIstRandomImageService service = FurryIstRandomImageService(
      fetcher: (uri) async => (statusCode: 503, data: 'down for now'),
    );
    await tester.pumpWidget(
      wrap(
        RandomImageBody(
          service: service,
          onDownload: (context, image) async => fail('no photo to download'),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    final FilledButton button = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Download'),
        matching: find.byType(FilledButton),
      ),
    );
    expect(button.onPressed, isNull);
  });
}
