import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('§1398 empezado/terminado/resume', () {
    expect(
      mediaProgressFinished(
        const Duration(seconds: 96),
        const Duration(seconds: 100),
      ),
      isTrue,
    );
    expect(
      mediaProgressFinished(
        const Duration(seconds: 50),
        const Duration(seconds: 100),
      ),
      isFalse,
    );
    final MediaProgressEntry e = MediaProgressEntry(
      key: 'h|post:1',
      host: 'h',
      kind: 'audio',
      position: const Duration(seconds: 30),
      furthest: const Duration(seconds: 40),
      duration: const Duration(seconds: 100),
      updatedAt: DateTime(2027),
    );
    expect(e.resumable, isTrue);
    expect(mediaCoverProgress(e), closeTo(0.4, 1e-9));
    expect(mediaCoverProgress(null), isNull);
  });

  test('§1398 store: preview no crea marca; avance sí y persiste', () async {
    SharedPreferences.setMockInitialValues({});
    MediaProgressStore.resetCacheForTest();
    expect(
      await MediaProgressStore.record(
        key: 'h|post:2',
        host: 'h',
        kind: 'video',
        position: const Duration(seconds: 3),
        duration: const Duration(seconds: 100),
      ),
      isNull,
    );
    await MediaProgressStore.record(
      key: 'h|post:2',
      host: 'h',
      kind: 'video',
      position: const Duration(seconds: 60),
      duration: const Duration(seconds: 100),
    );
    // Releer atrás no retrocede la barra; resume = última.
    await MediaProgressStore.record(
      key: 'h|post:2',
      host: 'h',
      kind: 'video',
      position: const Duration(seconds: 20),
      duration: const Duration(seconds: 100),
    );
    final MediaProgressEntry? e = await MediaProgressStore.get('h|post:2');
    expect(e!.furthest, const Duration(seconds: 60));
    expect(e.position, const Duration(seconds: 20));
    expect(e.finished, isFalse);
    // Prohibido nunca se registra.
    expect(
      await MediaProgressStore.record(
        key: 'h|post:3',
        host: 'h',
        kind: 'video',
        position: const Duration(seconds: 60),
        duration: const Duration(seconds: 100),
        prohibited: true,
      ),
      isNull,
    );
    expect(await MediaProgressStore.get('h|post:3'), isNull);
  });
}
