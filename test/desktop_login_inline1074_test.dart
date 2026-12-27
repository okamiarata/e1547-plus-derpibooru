import 'dart:io';

import 'package:e1547/shared/widget/inline_desktop_webview.dart';
import 'package:flutter_test/flutter_test.dart';

String slice(String path, String start, [String? end]) {
  final String source = File(path).readAsStringSync();
  final int from = source.indexOf(start);
  expect(from, isNonNegative, reason: '$path missing $start');
  if (end == null) return source.substring(from);
  final int to = source.indexOf(end, from);
  expect(to, isNonNegative, reason: '$path missing $end');
  return source.substring(from, to);
}

void main() {
  test('§1074 all desktop sign-in surfaces are inline', () {
    final String gallery = slice(
      'lib/identity/widget/desktop_session.dart',
      'class _DesktopSessionCapturePageState',
      'Map<String, String> selectDesktopSessionCookies',
    );
    final String streaming = slice(
      'lib/studio/widget/streaming_sources.dart',
      'class StreamingDesktopWebSessionPage',
      '/// §698 Kick capture',
    );
    final String oauth = File(
      'lib/identity/widget/oauth_webview.dart',
    ).readAsStringSync();

    for (final String surface in [gallery, streaming, oauth]) {
      expect(desktopSignInUsesInlineWebView(surface), isTrue);
      expect(surface, isNot(contains('DesktopCaptureBar(')));
      expect(surface, isNot(contains('sign-in window')));
    }
    expect(gallery, contains('DesktopSessionConfirmBar('));
    expect(gallery, contains('Nothing is saved until you tap Confirm'));
    expect(streaming, contains('is saved until you tap it'));
    expect(oauth, contains("Text(context.tr('Confirm session'))"));
    expect(
      File('pubspec.yaml').readAsStringSync(),
      contains('telosnex_inappwebview:'),
    );
  });

  test('§1074 inline guard rejects a native-window relapse', () {
    expect(
      desktopSignInUsesInlineWebView(
        'InlineDesktopWebView WebviewWindow.create',
      ),
      isFalse,
    );
    expect(desktopSignInUsesInlineWebView('InlineDesktopWebView'), isTrue);
  });
}
