import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§468 restore last screen', () {
    const Set<String> routes = {'/', '/multimedia/video', '/artworks'};

    test('clean close restores the last screen', () {
      expect(
        restoredInitialRoute(
          endedCleanly: true,
          lastRoute: '/multimedia/video',
          routes: routes,
        ),
        '/multimedia/video',
      );
    });

    test('error close / crash starts Home, never the crashed screen', () {
      expect(
        restoredInitialRoute(
          endedCleanly: false,
          lastRoute: '/multimedia/video',
          routes: routes,
        ),
        '/',
      );
    });

    test('first run and vanished routes start Home', () {
      expect(
        restoredInitialRoute(endedCleanly: true, lastRoute: '', routes: routes),
        '/',
      );
      expect(
        restoredInitialRoute(
          endedCleanly: true,
          lastRoute: '/gone',
          routes: routes,
        ),
        '/',
      );
    });

    test('uncaught error marks the session unrestorable', () {
      lastScreenErrorClose = false;
      markLastScreenErrorClose();
      expect(lastScreenErrorClose, isTrue);
      lastScreenErrorClose = false;
    });
  });
}
