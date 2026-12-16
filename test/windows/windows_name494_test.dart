import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§494 Windows app is named FluffyHoofs everywhere visible', () {
    expect(
      File('windows/CMakeLists.txt').readAsStringSync(),
      contains('set(BINARY_NAME "FluffyHoofs")'),
    );
    expect(
      File('windows/packaging/exe/make_config.yaml').readAsStringSync(),
      contains('display_name: FluffyHoofs'),
    );
    final rc = File('windows/runner/Runner.rc').readAsStringSync();
    expect(rc, contains('"OriginalFilename", "FluffyHoofs.exe"'));
    expect(rc, contains('"ProductName", "FluffyHoofs"'));
    final script = File('tool/windows_package.ps1').readAsStringSync();
    expect(script, contains('FluffyHoofs/FluffyHoofs.exe'));
    expect(script, isNot(contains('e1547.exe')));
    for (final path in [
      '.github/workflows/philomena-desktop.yml',
      '.github/workflows/philomena-release.yml',
    ]) {
      final w = File(path).readAsStringSync();
      expect(w, contains('FluffyHoofs-windows-setup.exe'), reason: path);
      expect(w, contains('FluffyHoofs-windows-portable.zip'), reason: path);
      expect(w, isNot(contains('e1547-philomena-windows')), reason: path);
    }
  });
}
