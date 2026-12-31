import 'dart:async';

import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

const String _page = '''
<a class="card" href="/games/204"><h3>Ancient Mind</h3></a>
<a class="card" href="/games/205"><h3>Second Game</h3></a>
''';

void main() {
  test('§1269 concurrent seed calls fetch once, bump once', () async {
    final AppDatabase db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    int fetches = 0;
    final Completer<String> gate = Completer<String>();
    Future<String> fetch() {
      fetches++;
      return gate.future;
    }

    final int before = Task6Repository.version.value;
    final List<Future<void>> calls = [
      ensureGoFurryGames1264(db, fetchPage: fetch),
      ensureGoFurryGames1264(db, fetchPage: fetch),
      ensureGoFurryGames1264(db, fetchPage: fetch),
    ];
    gate.complete(_page);
    await Future.wait(calls);
    expect(fetches, 1);
    expect((await Task6Repository(database: db).allResources()).length, 2);
    // One version bump for the whole seed, not one per game:
    // per-game bumps relaunching _load froze PC Resources.
    expect(Task6Repository.version.value - before, 1);
  });
}
