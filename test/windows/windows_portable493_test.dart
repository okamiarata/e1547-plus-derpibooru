import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§493 Windows portable ZIP ships next to the installer', () {
    final script = File('tool/windows_package.ps1').readAsStringSync();
    expect(script, contains("'Portable'"));
    expect(script, contains('FluffyHoofs-windows-portable.zip'));
    expect(script, contains('Compress-Archive'));
    // Top folder FluffyHoofs/ like the Linux tarball, exe + plugin DLL inside.
    expect(script, contains('FluffyHoofs/FluffyHoofs.exe'));
    expect(script, contains('FluffyHoofs/desktop_webview_window_plugin.dll'));

    for (final path in [
      '.github/workflows/philomena-desktop.yml',
      '.github/workflows/philomena-release.yml',
    ]) {
      final workflow = File(path).readAsStringSync();
      final bundle = workflow.indexOf('windows_package.ps1 -Mode Bundle');
      final portable = workflow.indexOf('windows_package.ps1 -Mode Portable');
      // Portable zips the bundle after §492 verify/sign, never before.
      expect(bundle, greaterThanOrEqualTo(0), reason: path);
      expect(portable, greaterThan(bundle), reason: path);
      expect(
        workflow,
        contains('name: FluffyHoofs-windows-portable'),
        reason: path,
      );
      expect(
        workflow,
        contains('path: FluffyHoofs-windows-portable.zip'),
        reason: path,
      );
      // Installer artifact stays: portable is an addition, not a swap.
      expect(workflow, contains('name: FluffyHoofs-windows-exe'), reason: path);
    }

    final release = File(
      '.github/workflows/philomena-release.yml',
    ).readAsStringSync();
    expect(release, contains('download Windows portable ZIP'));
    expect(
      release,
      contains(
        'mv desktop/FluffyHoofs-windows-portable.zip '
        'FluffyHoofs-\${{ github.ref_name }}-windows-portable.zip',
      ),
    );
    expect(
      release,
      contains('FluffyHoofs-\${{ github.ref_name }}-windows-portable.zip'),
    );
  });
}
