import 'dart:io';

import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

// §853 (Okami 2026-12-21 14:34 CST): the desktop
// sign-in window opens on top of the app with no
// Confirm button and no way back to FluffyHoofs in
// the window itself; confirming meant arranging both
// windows side by side.
void main() {
  test('§853 bar script carries Back + opaque Confirm', () {
    final String script = desktopCaptureBarScript(
      token: 'tok123',
      confirmLabel: 'Confirmar sesión',
      backLabel: 'Volver a FluffyHoofs',
      waitingLabel: 'Inicia sesión aquí y confirma',
      readyLabel: 'Sesión detectada',
    );
    expect(script, contains('Volver a FluffyHoofs'));
    expect(script, contains('Confirmar sesión'));
    expect(script, contains('fluffyCaptureBarState'));
    // Confirm starts disabled/opaque, lights on ready.
    expect(script, contains('confirm.disabled = !ready'));
    expect(script, contains("ready ? '1' : '0.35'"));
    // Only real user clicks are forwarded: page script
    // clicking the button must not save the session.
    expect(script, contains('event.isTrusted'));
    // Raised above a site bottom nav on narrow windows.
    expect(script, contains('76px'));
    // §853: branded + app accent, so the window reads
    // as FluffyHoofs, not a stray browser.
    expect(script, contains('FluffyHoofs'));
    expect(script, contains('rgba(252,179,40'));
  });

  test('§853 bridge messages need this capture token', () {
    expect(
      desktopCaptureBarAction({
        'token': 'tok',
        'action': 'confirm',
      }, token: 'tok'),
      'confirm',
    );
    expect(
      desktopCaptureBarAction({'token': 'tok', 'action': 'back'}, token: 'tok'),
      'back',
    );
    // Page script calling the bridge on its own, or a
    // stale capture's token, saves nothing.
    expect(
      desktopCaptureBarAction({'action': 'confirm'}, token: 'tok'),
      isNull,
    );
    expect(
      desktopCaptureBarAction({
        'token': 'other',
        'action': 'confirm',
      }, token: 'tok'),
      isNull,
    );
    expect(desktopCaptureBarAction('confirm', token: 'tok'), isNull);
  });

  test('§853 every desktop capture installs the bar', () {
    for (final String path in [
      'lib/identity/widget/desktop_session.dart',
      'lib/studio/widget/streaming_sources.dart',
      'lib/identity/widget/oauth_webview.dart',
    ]) {
      final String source = File(path).readAsStringSync();
      expect(source, contains('DesktopCaptureBar('), reason: path);
      expect(source, contains('_captureBar!.install(webview)'), reason: path);
      expect(source, contains('setReady('), reason: path);
    }
    // Install happens before launch so the first page
    // already carries the bar.
    final String session = File(
      'lib/identity/widget/desktop_session.dart',
    ).readAsStringSync();
    expect(
      session.indexOf('_captureBar!.install(webview)'),
      lessThan(session.indexOf('webview.launch(_signInUrl)')),
    );
    // Branded window title + app brightness.
    expect(session, contains('FluffyHoofs — Sign in on'));
    expect(session, contains('brightness: theme.brightness'));
  });
}
