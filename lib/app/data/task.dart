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

Timer? _wallpaperForegroundTimer;

/// §653/§666 Wallpapers rotation. Foreground timer
/// (Android + desktop) respects the exact interval from
/// 30 seconds. Android WorkManager background periodic
/// work is system-limited to at least 15 minutes, so it
/// is only a background fallback and never promised as
/// 30s. Desktop rotates while FluffyHoofs runs. iOS
/// cannot set wallpapers.
Future<void> registerWallpaperRotationTask() async {
  final WallpapersState state = await WallpapersStore.instance.load(
    force: true,
  );
  _wallpaperForegroundTimer?.cancel();
  _wallpaperForegroundTimer = null;
  final bool ready =
      state.autoplay && state.itemsIn(state.activeFolder).length >= 2;
  final bool foregroundPlatform =
      Platform.isAndroid ||
      Platform.isLinux ||
      Platform.isWindows ||
      Platform.isMacOS;
  if (ready && foregroundPlatform) {
    _wallpaperForegroundTimer = Timer.periodic(
      Duration(seconds: state.intervalSeconds),
      (_) async {
        try {
          await WallpapersStore.instance.load(force: true);
          final WallpapersState current = WallpapersStore.instance.state;
          if (current.autoplay &&
              wallpaperRotationDue(current, DateTime.now())) {
            await WallpapersStore.instance.applyNext();
          }
        } on Object {
          // Next tick / manual Next can retry.
        }
      },
    );
  }
  if (!Platform.isAndroid) return;
  await initializeBackgroundTasks();
  if (!ready) {
    return Workmanager().cancelByUniqueName(WallpapersStore.rotationTaskKey);
  }
  final Duration background = wallpaperBackgroundInterval(
    state.intervalSeconds,
  );
  await Workmanager().registerPeriodicTask(
    WallpapersStore.rotationTaskKey,
    WallpapersStore.rotationTaskKey,
    initialDelay: background,
    frequency: background,
    existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
  );
}
