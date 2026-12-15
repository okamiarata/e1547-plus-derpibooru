import 'dart:convert';
import 'dart:io';

import 'package:e1547/app/app.dart';
import 'package:e1547/studio/data/notification_image.dart';
import 'package:e1547/studio/data/studio_task.dart';
import 'package:e1547/studio/data/task11.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// Task 11 notification delivery. Opt-in only: callers pass the
/// global switch; a task also needs its own Notify-me flag.
/// Scheduling uses the absolute UTC instant, so no local
/// timezone database lookup is needed. Android uses inexact
/// scheduling (no exact-alarm permission prompt).
class TaskNotificationService {
  TaskNotificationService(this._plugin);

  final FlutterLocalNotificationsPlugin _plugin;
  static bool _tzReady = false;

  static const String channelId = 'tasks_events';
  static const String channelName = 'Tasks / Events';

  /// Stable id space for task notifications, away from follow
  /// ids (small ints) and the follow group summary hash.
  static int notificationIdForTask(int taskId) => 700000000 + taskId;

  /// Android fixes a channel's sound at creation, so a custom
  /// sound needs its own channel or it is silently ignored
  /// (§186). Deterministic FNV-1a suffix, stable across runs.
  static String channelIdForSound(String soundPath) {
    if (soundPath.isEmpty) return channelId;
    int hash = 0x811c9dc5;
    for (final int unit in soundPath.codeUnits) {
      hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
    }
    return '${channelId}_${hash.toRadixString(16)}';
  }

  NotificationDetails _details({
    required NotificationStyle style,
    String soundPath = '',
    String imagePath = '',
    String body = '',
  }) {
    final bool large = style == NotificationStyle.large;
    final bool hasImage = large && imagePath.isNotEmpty;
    return NotificationDetails(
      android: AndroidNotificationDetails(
        channelIdForSound(soundPath),
        channelName,
        icon: displayAppIcon.value.androidResource,
        channelDescription: 'Reminders for tasks and events you marked',
        importance: Importance.high,
        priority: Priority.high,
        playSound: true,
        sound: soundPath.isNotEmpty
            ? UriAndroidNotificationSound(soundPath)
            : null,
        largeIcon: hasImage ? FilePathAndroidBitmap(imagePath) : null,
        styleInformation: hasImage
            ? BigPictureStyleInformation(
                FilePathAndroidBitmap(imagePath),
                hideExpandedLargeIcon: true,
              )
            : large
            ? BigTextStyleInformation(body)
            : null,
      ),
      iOS: DarwinNotificationDetails(
        // iOS only accepts a bundled sound name, not a file
        // path: custom audio is Android-only (honest limit).
        presentAlert: true,
        presentBadge: true,
        presentSound: true,
        attachments: [if (hasImage) DarwinNotificationAttachment(imagePath)],
      ),
    );
  }

  String _payload(StudioTask task, int identity) => json.encode(
    NotificationPayload(identity: identity, type: 'task', id: task.id).toJson(),
  );

  /// Schedules (or, if already due, shows) the reminder.
  /// Returns false when the opt-in gate blocks it.
  Future<bool> scheduleTask({
    required StudioTask task,
    required bool globalEnabled,
    required int identity,
    NotificationStyle style = NotificationStyle.small,
    String soundPath = '',
    NotificationContentImage? contentImage,
    bool hideNsfw = true,
  }) async {
    if (!shouldNotifyTask(globalEnabled: globalEnabled, task: task) ||
        task.id == null) {
      if (task.id != null) await cancelTask(task.id!);
      return false;
    }
    final DateTime at = task.remindAt!;
    final String body = [
      if (task.isEvent)
        task.eventTypeLabel.isEmpty ? 'Event' : 'Event · ${task.eventTypeLabel}'
      else
        'Task',
      if (task.location.isNotEmpty) task.location,
      if (task.attendees.isNotEmpty)
        'With ${task.attendees.map((a) => a.name).join(', ')}',
      if (task.notes.isNotEmpty) task.notes,
    ].join(' • ');
    final NotificationDetails details = _details(
      style: style,
      // Per-item custom audio wins over the global sound.
      soundPath: task.notificationSoundPath.isNotEmpty
          ? task.notificationSoundPath
          : soundPath,
      imagePath: await materializeNotificationImage(
        gatedNotificationImage(
          contentImage,
          large: style == NotificationStyle.large,
          hideNsfw: hideNsfw,
        ),
      ),
      body: body,
    );
    if (!at.isAfter(DateTime.now())) {
      await _plugin.show(
        id: notificationIdForTask(task.id!),
        title: task.title,
        body: body,
        notificationDetails: details,
        payload: _payload(task, identity),
      );
      return true;
    }
    if (!_tzReady) {
      tz_data.initializeTimeZones();
      _tzReady = true;
    }
    await _plugin.zonedSchedule(
      id: notificationIdForTask(task.id!),
      title: task.title,
      body: body,
      scheduledDate: tz.TZDateTime.from(at.toUtc(), tz.UTC),
      notificationDetails: details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      payload: _payload(task, identity),
    );
    return true;
  }

  Future<void> cancelTask(int taskId) =>
      _plugin.cancel(id: notificationIdForTask(taskId));

  /// Immediate centre/app notification (update, test, novedades).
  Future<void> showNow({
    required int id,
    required String title,
    required String body,
    required bool globalEnabled,
    required int identity,
    NotificationStyle style = NotificationStyle.small,
    String soundPath = '',
    NotificationContentImage? contentImage,
    bool hideNsfw = true,
  }) async {
    if (!globalEnabled) return;
    await _plugin.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: _details(
        style: style,
        soundPath: soundPath,
        imagePath: await materializeNotificationImage(
          gatedNotificationImage(
            contentImage,
            large: style == NotificationStyle.large,
            hideNsfw: hideNsfw,
          ),
        ),
        body: body,
      ),
      payload: json.encode(
        NotificationPayload(identity: identity, type: 'center').toJson(),
      ),
    );
  }

  /// Requests the OS permission; only call from an explicit
  /// opt-in action (turning the switch on), never on launch.
  Future<bool> requestPermission() async {
    bool? result = await _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >()
        ?.requestPermissions(alert: true, badge: true, sound: true);
    if (Platform.isAndroid) {
      result = await _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.requestNotificationsPermission();
    }
    return result ?? true;
  }
}
