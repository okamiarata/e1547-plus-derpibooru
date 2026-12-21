import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:desktop_webview_window/desktop_webview_window.dart';
import 'package:flutter/material.dart' show Color;
import 'package:window_manager/window_manager.dart';

/// §853: the bar inside the desktop sign-in window.
///
/// The native browser window opens on top of the app
/// (Okami 2026-12-21 14:34 CST, ToonKotsu): the Confirm
/// button lived only in the app page behind it, and the
/// window itself offered no way back to FluffyHoofs, so
/// confirming meant arranging both windows side by side.
/// Every desktop capture surface (Gallery/Manga session,
/// Streaming session, OAuth) installs this same floating
/// pill in the sign-in window: «Back to FluffyHoofs»
/// always, and Confirm opaque until the session proof
/// lights it, exactly like the app page behind.
///
/// Saving stays manual-only. The page itself could call
/// the JS bridge or click a DOM button, so a Confirm
/// message is honored only with this capture's random
/// token — held in the injected script's closure, never
/// in the DOM — and the script forwards only trusted
/// (real user) clicks. Dart still re-verifies the
/// session on Confirm, as before.
class DesktopCaptureBar {
  DesktopCaptureBar({
    required this.onConfirm,
    required this.confirmLabel,
    required this.backLabel,
    required this.waitingLabel,
    required this.readyLabel,
    this.background = const Color(0xFF18181C),
    this.foreground = const Color(0xFFFFFFFF),
    this.accent = const Color(0xFFFCB328),
    String? token,
  }) : token = token ?? _newToken();

  final void Function() onConfirm;
  final String confirmLabel;
  final String backLabel;
  final String waitingLabel;
  final String readyLabel;

  /// §853: the app theme's colors, so the window reads
  /// as FluffyHoofs, not as a stray browser (Okami
  /// 2026-12-21 14:36 CST). The native title bar itself
  /// cannot be recolored from Dart; the window title
  /// carries the brand instead (see call sites).
  final Color background;
  final Color foreground;
  final Color accent;
  final String token;

  bool _ready = false;

  static String _newToken() {
    final Random random = Random.secure();
    return List<int>.generate(
      18,
      (_) => random.nextInt(256),
    ).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  }

  /// Installs the handler + document-created script.
  /// Call before `launch` so the first page already
  /// carries the bar.
  Future<void> install(Webview webview) async {
    webview.addJavaScriptHandler('fluffyCaptureBar', (data, origin) {
      switch (desktopCaptureBarAction(data, token: token)) {
        case 'confirm':
          onConfirm();
        case 'back':
          bringFluffyHoofsToFront();
      }
    });
    await webview.addScriptToExecuteOnDocumentCreated(
      desktopCaptureBarScript(
        token: token,
        confirmLabel: confirmLabel,
        backLabel: backLabel,
        waitingLabel: waitingLabel,
        readyLabel: readyLabel,
        background: background,
        foreground: foreground,
        accent: accent,
      ),
    );
  }

  /// Pushes the readiness state into the window. Called
  /// on every poll: a fresh document starts opaque, so
  /// re-sending keeps its bar honest after navigation.
  /// The first ready transition also brings the app
  /// window forward once — Confirm is lit there too,
  /// and the user no longer has to hunt for it behind
  /// the browser window.
  Future<void> setReady(Webview? webview, bool ready) async {
    final bool becameReady = ready && !_ready;
    _ready = ready;
    if (webview != null) {
      try {
        await webview.postMessage('fluffyCaptureBarState', ready);
      } on Object {
        // Window closed between polls; onClose deals.
      }
    }
    if (becameReady) bringFluffyHoofsToFront();
  }
}

/// The action a bar message asks for, or null when the
/// message does not carry this capture's token (page
/// script calling the bridge on its own).
String? desktopCaptureBarAction(Object? data, {required String token}) {
  if (data is! Map) return null;
  if (data['token'] != token) return null;
  final Object? action = data['action'];
  return action == 'confirm' || action == 'back' ? action as String : null;
}

/// Raises the app window above the sign-in window.
void bringFluffyHoofsToFront() {
  if (!Platform.isWindows && !Platform.isLinux && !Platform.isMacOS) return;
  () async {
    try {
      await WindowManager.instance.show();
      await WindowManager.instance.focus();
    } on Object {
      // No window manager (tests/unsupported): the bar
      // Confirm still works inside the sign-in window.
    }
  }();
}

/// The injected pill. Fixed bottom-right, raised above
/// a site's own bottom nav on narrow windows (the
/// ToonKotsu capture was half-screen). Re-appends
/// itself if an SPA wipe removes it.
String _cssColor(Color color) =>
    'rgba(${(color.r * 255).round()},${(color.g * 255).round()},'
    '${(color.b * 255).round()},${color.a.toStringAsFixed(2)})';

String desktopCaptureBarScript({
  required String token,
  required String confirmLabel,
  required String backLabel,
  required String waitingLabel,
  required String readyLabel,
  Color background = const Color(0xFF18181C),
  Color foreground = const Color(0xFFFFFFFF),
  Color accent = const Color(0xFFFCB328),
}) =>
    '''
(() => {
  if (window.__fluffyCaptureBar) return;
  window.__fluffyCaptureBar = true;
  const token = ${jsonEncode(token)};
  let ready = false;
  let bar = null;
  let status = null;
  let confirm = null;
  const send = (action) => (event) => {
    if (!event.isTrusted) return;
    if (window.desktopWebview) {
      window.desktopWebview.postMessage('fluffyCaptureBar', {token, action});
    }
  };
  const paint = () => {
    if (!bar) return;
    status.textContent = ready ? ${jsonEncode(readyLabel)} : ${jsonEncode(waitingLabel)};
    confirm.disabled = !ready;
    confirm.style.opacity = ready ? '1' : '0.35';
    confirm.style.cursor = ready ? 'pointer' : 'default';
  };
  const build = () => {
    if (!document.body) return;
    if (bar && document.body.contains(bar)) { paint(); return; }
    bar = document.createElement('div');
    bar.id = 'fluffy-capture-bar';
    bar.style.cssText = 'position:fixed;right:16px;bottom:16px;'
      + 'z-index:2147483647;display:flex;align-items:center;gap:8px;'
      + 'background:${_cssColor(background)};color:${_cssColor(foreground)};'
      + 'border:1px solid ${_cssColor(accent)};border-radius:999px;'
      + 'padding:8px 10px;box-shadow:0 4px 24px rgba(0,0,0,0.45);'
      + 'font:13px system-ui,sans-serif;max-width:calc(100vw - 32px);';
    if (window.innerWidth < 900) bar.style.bottom = '76px';
    status = document.createElement('span');
    status.style.cssText = 'padding:0 4px;white-space:nowrap;'
      + 'overflow:hidden;text-overflow:ellipsis;';
    const back = document.createElement('button');
    back.type = 'button';
    back.textContent = '\\u2190 ' + ${jsonEncode(backLabel)};
    back.style.cssText = 'background:transparent;'
      + 'color:${_cssColor(foreground)};'
      + 'border:1px solid ${_cssColor(foreground)};border-radius:999px;'
      + 'padding:7px 12px;font:inherit;cursor:pointer;white-space:nowrap;';
    back.addEventListener('click', send('back'));
    confirm = document.createElement('button');
    confirm.type = 'button';
    confirm.textContent = '\\u2713 ' + ${jsonEncode(confirmLabel)};
    confirm.style.cssText = 'background:${_cssColor(accent)};'
      + 'color:${_cssColor(background)};border:0;'
      + 'border-radius:999px;padding:7px 14px;font:inherit;'
      + 'font-weight:600;white-space:nowrap;';
    confirm.addEventListener('click', send('confirm'));
    const brand = document.createElement('span');
    brand.textContent = '\uD83D\uDC3E FluffyHoofs';
    brand.style.cssText = 'font-weight:700;white-space:nowrap;'
      + 'color:${_cssColor(accent)};padding:0 2px 0 6px;';
    bar.append(brand, status, back, confirm);
    document.body.appendChild(bar);
    paint();
  };
  if (window.desktopWebview) {
    window.desktopWebview.addEventListener('fluffyCaptureBarState', (data) => {
      ready = data === true;
      paint();
    });
  }
  build();
  document.addEventListener('DOMContentLoaded', build);
  setInterval(build, 1000);
})();
''';
