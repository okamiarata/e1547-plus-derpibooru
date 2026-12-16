import 'dart:async';

import 'package:e1547/app/app.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_sub/flutter_sub.dart';

typedef _AppInitData = ({Logs logs, AppStorage storage, VoidCallback dispose});

class AppInit extends StatefulWidget {
  const AppInit({super.key, required this.child});

  final Widget child;

  static AppInitState of(BuildContext context) =>
      context.findAncestorStateOfType<AppInitState>()!;
  static AppInitState? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<AppInitState>();

  @override
  State<AppInit> createState() => AppInitState();
}

class AppInitState extends State<AppInit> {
  Key _key = UniqueKey();

  void reinitialize() => setState(() => _key = UniqueKey());

  Future<_AppInitData> _init() async {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    await DateFormatting.ensureInitialized();
    await initializeAppInfo();
    final logs = await initializeLogger();
    final storage = await initializeAppStorage();
    await backfillOnboardingSeen(storage);
    // Task 14: no background worker at startup. It initializes
    // lazily when a task is registered (follow notifications);
    // sessions are foreground and do not need it.
    try {
      VideoService.ensureInitialized();
    } on Object catch (e, s) {
      // Video needs the system libmpv, and media_kit rethrows when
      // it cannot load it. On its own this catch does NOT save an
      // install without libmpv: the video plugin links libmpv.so.2
      // at load time, so the process dies in the loader before any
      // Dart runs (the Flatpak ships a stub plugin instead — see
      // linux/packaging/flatpak-video-stub.c). With the loader
      // satisfied, this is what keeps the failed init from killing
      // startup: the app opens and everything but video works.
      Logger('AppInit').warn(
        'Video playback unavailable: media_kit could not load libmpv',
        null,
        e,
        s,
      );
    }
    return (
      logs: logs,
      storage: storage,
      dispose: () {
        logs.close();
        storage.close();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return SubFuture<_AppInitData>(
      create: _init,
      keys: [_key],
      dispose: (future) => future.then((data) => data.dispose()).ignore(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return MaterialApp(
            key: const Key('loading'),
            theme: AppTheme.dark.data,
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: DefaultTextStyle.merge(
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const AppIcon(radius: 64),
                        if (snapshot.error != null) ...[
                          const SizedBox(height: 16),
                          Text(context.tr('Failed to initialize')),
                          if (kDebugMode) ...[
                            const SizedBox(height: 8),
                            Text(snapshot.error.toString()),
                          ],
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        final (:logs, :storage, dispose: _) = snapshot.data!;
        return MultiProvider(
          providers: [
            Provider.value(value: logs),
            Provider.value(value: storage),
            ChangeNotifierProvider(create: (context) => LogErrors(logs)),
          ],
          child: widget.child,
        );
      },
    );
  }
}
