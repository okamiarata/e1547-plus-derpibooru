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
    unawaited(initializeBackgroundTasks());
    try {
      VideoService.ensureInitialized();
    } on Object catch (e, s) {
      // Video needs the system libmpv, and media_kit rethrows when
      // it cannot load it — without this catch the whole app dies
      // before showing anything. The Flatpak's GNOME runtime has no
      // mpv (verified 2026-12-02: the Flatpak never opened at all),
      // and any Linux install without libmpv2 hits the same wall,
      // so video just stays unavailable and everything else works.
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
                          const Text('Failed to initialize'),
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
