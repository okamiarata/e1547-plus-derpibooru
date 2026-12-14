import 'dart:io';

import 'package:e1547/settings/data/google_calendar_tasks.dart';
import 'package:e1547/settings/data/webdav_sync.dart';
import 'package:flutter_test/flutter_test.dart';

/// §328: visible name FluffyHoofs; internal compatibility
/// identifiers (package, backup folder/extension, legacy
/// Google name) stay unchanged so installs update in place.
void main() {
  test('visible labels say FluffyHoofs, internals stay', () {
    final String manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    expect(manifest, contains('android:label="FluffyHoofs"'));
    expect(
      File('android/app/build.gradle.kts').readAsStringSync(),
      contains('applicationId = "net.e1547"'),
    );
    expect(
      File('linux/packaging/net.e1547.desktop').readAsStringSync(),
      contains('Name=FluffyHoofs'),
    );
    expect(
      File('windows/runner/main.cpp').readAsStringSync(),
      contains('L"FluffyHoofs"'),
    );
    expect(googleSyncCalendarName, 'FluffyHoofs');
    expect(googleSyncTaskListName, 'FluffyHoofs');
    expect(googleSyncLegacyName, 'FluffyHoof');
    expect(webDavRemoteFolder, 'FluffyHoof');
  });
}
