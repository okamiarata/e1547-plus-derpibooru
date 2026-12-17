import 'dart:async';
import 'dart:io';

import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/studio/data/wallpapers.dart';
import 'package:workmanager/workmanager.dart';

export 'package:flutter_local_notifications/flutter_local_notifications.dart';

final Logger _logger = Logger('BackgroundTasks');

bool _backgroundWorkerInitialized = false;

/// Registers background tasks for the app.
///
/// Task 14: non-global background services stay off unless
/// something actually needs them. The worker is initialized
/// lazily, only when a background task is registered or
/// cancelled (today: follow notifications, which the user
/// opts into per follow) — never unconditionally at startup.
/// Session work is foreground and unaffected.
Future<void> initializeBackgroundTasks() async {
  if (!PlatformCapabilities.hasBackgroundWorker) return;
  if (_backgroundWorkerInitialized) return;
  _backgroundWorkerInitialized = true;
  await Workmanager().initialize(executeBackgroundTasks);
  _logger.debug('Background worker initialized');
}

CancelToken createBackgroundCancelToken(String task) {
  final cancelToken = CancelToken();

  Timer(
    // Android forces a 10 minute timeout on background tasks.
    // We generally don't want to run for that long, so we'll
    // cancel any task that runs for more than 9 minutes.
    // This gives us enough time to shut down gracefully.
    const Duration(minutes: 9),
    () => cancelToken.cancel('Took too long to complete'),
  );

  return cancelToken;
}

Future<void> registerFollowBackgroundTask(FollowRepository follows) async {
  if (!PlatformCapabilities.hasBackgroundWorker) return;
  // Lazy init (task 14): registering or cancelling the one
  // background task is what turns the worker on.
  await initializeBackgroundTasks();
  if ((await follows.all(types: [FollowType.notify])).isEmpty) {
    _logger.debug('Unregistered {task}', {'task': followsBackgroundTaskKey});
    return Workmanager().cancelByUniqueName(followsBackgroundTaskKey);
  }
  if (Platform.isIOS) {
    _logger.debug('Registered {schedule} {task} on {platform}', {
      'task': followsBackgroundTaskKey,
      'platform': 'ios',
      'schedule': 'one_off',
    });
    Workmanager().registerProcessingTask(
      followsBackgroundTaskKey,
      followsBackgroundTaskKey,
      initialDelay: const Duration(hours: 1),
      constraints: Constraints(networkType: NetworkType.connected),
    );
  } else if (Platform.isAndroid) {
    _logger.debug('Registered {schedule} {task} on {platform}', {
      'task': followsBackgroundTaskKey,
      'platform': 'android',
      'schedule': 'periodic',
    });
    await Workmanager().registerPeriodicTask(
      followsBackgroundTaskKey,
      followsBackgroundTaskKey,
      initialDelay: const Duration(hours: 1),
      frequency: const Duration(hours: 1),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
      constraints: Constraints(networkType: NetworkType.connected),
    );
  }
}

Future<FlutterLocalNotificationsPlugin> initializeNotifications({
  DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
  DidReceiveBackgroundNotificationResponseCallback?
  onDidReceiveBackgroundNotificationResponse,
}) async {
  FlutterLocalNotificationsPlugin notifications =
      FlutterLocalNotificationsPlugin();
  await notifications.initialize(
    settings: const InitializationSettings(
      android: AndroidInitializationSettings('splash'),
      iOS: DarwinInitializationSettings(
        requestSoundPermission: false,
        requestBadgePermission: false,
        requestAlertPermission: false,
      ),
    ),
    onDidReceiveNotificationResponse: onDidReceiveNotificationResponse,
    onDidReceiveBackgroundNotificationResponse:
        onDidReceiveBackgroundNotificationResponse,
  );
  return notifications;
}

Timer? _wallpaperDesktopTimer;

/// §653 Wallpapers rotation: Android periodic background
/// work at the chosen interval (WorkManager minimum is
/// 15 minutes). Desktop has no equivalent guarantee in the
/// app, so rotation advances on a timer while FluffyHoofs
/// runs (still backgrounds; animated desktop wallpapers
/// need a per-desktop helper). iOS cannot set wallpapers.
Future<void> registerWallpaperRotationTask() async {
  final WallpapersState state = await WallpapersStore.instance.load(
    force: true,
  );
  _wallpaperDesktopTimer?.cancel();
  _wallpaperDesktopTimer = null;
  final bool ready =
      state.autoplay && state.itemsIn(state.activeFolder).length >= 2;
  if (Platform.isLinux || Platform.isWindows || Platform.isMacOS) {
    if (!ready) return;
    _wallpaperDesktopTimer = Timer.periodic(
      Duration(minutes: state.intervalMinutes),
      (_) async {
        try {
          await WallpapersStore.instance.load(force: true);
          if (WallpapersStore.instance.state.autoplay) {
            await WallpapersStore.instance.applyNext();
          }
        } on Object {
          // Next tick / manual Next can retry.
        }
      },
    );
    return;
  }
  if (!Platform.isAndroid) return;
  await initializeBackgroundTasks();
  if (!ready) {
    return Workmanager().cancelByUniqueName(WallpapersStore.rotationTaskKey);
  }
  await Workmanager().registerPeriodicTask(
    WallpapersStore.rotationTaskKey,
    WallpapersStore.rotationTaskKey,
    initialDelay: Duration(minutes: state.intervalMinutes),
    frequency: Duration(minutes: state.intervalMinutes.clamp(15, 10080)),
    existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
  );
}
