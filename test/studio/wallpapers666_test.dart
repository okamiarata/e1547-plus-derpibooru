import 'dart:convert';

import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// §666 Wallpapers short rotation intervals.
void main() {
  test('options start 30s then 1/2/5/10/15 min and keep larger', () {
    expect(wallpaperRotationIntervalSeconds.take(6), [
      30,
      60,
      120,
      300,
      600,
      900,
    ]);
    expect(
      wallpaperRotationIntervalSeconds,
      containsAll([1800, 3600, 10800, 21600, 43200, 86400]),
    );
  });

  test('labels EN/ES', () {
    expect(wallpaperIntervalLabel(30, spanish: false), '30 sec');
    expect(wallpaperIntervalLabel(30, spanish: true), '30 s');
    expect(wallpaperIntervalLabel(60, spanish: false), '1 min');
    expect(wallpaperIntervalLabel(600, spanish: true), '10 min');
    expect(wallpaperIntervalLabel(900, spanish: false), '15 min');
    expect(wallpaperIntervalLabel(3600, spanish: true), '1 h');
  });

  test('old minutes migrate to seconds, seconds win', () {
    expect(
      WallpapersState.fromJson({'intervalMinutes': 15}).intervalSeconds,
      900,
    );
    expect(
      WallpapersState.fromJson({
        'intervalMinutes': 15,
        'intervalSeconds': 30,
      }).intervalSeconds,
      30,
    );
    final WallpapersState restored = WallpapersState.fromJson(
      jsonDecode(
        jsonEncode(const WallpapersState(intervalSeconds: 120).toJson()),
      ),
    );
    expect(restored.intervalSeconds, 120);
  });

  test('background interval clamps to Android 15 min minimum', () {
    expect(wallpaperBackgroundInterval(30), const Duration(minutes: 15));
    expect(wallpaperBackgroundInterval(600), const Duration(minutes: 15));
    expect(wallpaperBackgroundInterval(1800), const Duration(minutes: 30));
  });

  test('due respects short foreground interval', () {
    final DateTime now = DateTime(2026, 12, 17, 18, 18);
    WallpapersState state(int secondsAgo) => WallpapersState(
      intervalSeconds: 30,
      lastAppliedAt: now.subtract(Duration(seconds: secondsAgo)),
    );
    expect(wallpaperRotationDue(state(10), now), isFalse);
    expect(wallpaperRotationDue(state(30), now), isTrue);
    expect(
      wallpaperRotationDue(const WallpapersState(intervalSeconds: 30), now),
      isTrue,
    );
  });
}
