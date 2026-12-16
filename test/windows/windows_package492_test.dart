import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§492 Windows bundle is verified x64 and signed before packaging', () {
    final script = File('tool/windows_package.ps1').readAsStringSync();
    expect(script, contains('0xc0e90002'));
    expect(script, contains('desktop_webview_window_plugin.dll'));
    expect(script, contains('0x8664'));
    expect(script, contains('WINDOWS_CODE_SIGNING_CERTIFICATE_BASE64'));
    expect(script, contains('signtool'));
    expect(script, contains('Smart App Control'));

    for (final path in [
      '.github/workflows/philomena-desktop.yml',
      '.github/workflows/philomena-release.yml',
    ]) {
      final workflow = File(path).readAsStringSync();
      final build = workflow.indexOf('flutter build windows --release');
      final bundle = workflow.indexOf('windows_package.ps1 -Mode Bundle');
      final pack = workflow.indexOf('bundle exec fastlane windows build');
      final installer = workflow.indexOf('windows_package.ps1 -Mode Installer');
      expect(build, greaterThanOrEqualTo(0), reason: path);
      expect(bundle, greaterThan(build), reason: path);
      expect(pack, greaterThan(bundle), reason: path);
      expect(installer, greaterThan(pack), reason: path);
    }

    final fastfile = File('fastlane/Fastfile').readAsStringSync();
    expect(fastfile, contains('-Mode Package'));
    expect(fastfile, isNot(contains('--skip-build')));
    expect(script, contains('ISCC'));
    expect(script, contains('FluffyHoofs-windows-setup'));

    final config = File(
      'windows/packaging/exe/make_config.yaml',
    ).readAsStringSync();
    expect(config, contains('architectures_allowed: x64'));
    expect(config, contains('architectures_install_in_64bit_mode: x64'));
  });
}
