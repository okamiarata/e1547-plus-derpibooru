import 'dart:async';

import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §734 (Okami 2026-12-19 20:24 CST): opening a
/// MangaDex genre sat on grey skeletons — the search
/// queued behind background category-cover loads in
/// the shared rate limiter.
void main() {
  test('§734 priority read jumps background cover queue', () async {
    final MangaDexRateLimiter limiter = MangaDexRateLimiter(
      minGap: Duration.zero,
    );
    final List<String> order = [];
    final Completer<void> gate = Completer<void>();
    final Future<void> first = limiter.run(() async {
      await gate.future;
      order.add('first');
    });
    final Future<void> cover1 = limiter.run(() async => order.add('cover1'));
    final Future<void> cover2 = limiter.run(() async => order.add('cover2'));
    final Future<void> genre = limiter.run(
      () async => order.add('genre'),
      priority: true,
    );
    gate.complete();
    await Future.wait([first, cover1, cover2, genre]);
    expect(order, ['first', 'genre', 'cover1', 'cover2']);
  });
}
