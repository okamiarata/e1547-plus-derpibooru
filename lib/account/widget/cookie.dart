import 'dart:convert';
import 'dart:io';

import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:webview_cookie_manager_plus/webview_cookie_manager_plus.dart';
import 'package:webview_flutter/webview_flutter.dart';

class CookieCapturePage extends StatefulWidget {
  const CookieCapturePage({
    super.key,
    this.title,
    this.initialUrl,
    this.captureAllCookies = false,
    this.useDefaultUserAgent = false,
    this.instructions,
  });

  final Widget? title;

  /// URL the WebView opens. Defaults to the active host's root (the
  /// Cloudflare challenge flow).
  final String? initialUrl;

  /// When true, every cookie the WebView holds for the host is saved
  /// (used for Philomena website sessions, which need the session
  /// cookies plus whatever bot-check cookies the WebView solved).
  /// When false (the default), only Cloudflare cookies are saved.
  final bool captureAllCookies;

  /// When true, the WebView keeps its native default user agent
  /// (real Chrome on the device) instead of the app's agent. Used
  /// for Philomena website sessions: Anubis denies the app's agent
  /// on HTML pages outright, while a real browser agent gets the
  /// JavaScript challenge the WebView can solve. The agent is read
  /// back from the WebView and stored, so Dio presents the same one.
  final bool useDefaultUserAgent;

  /// Optional explanation shown above the WebView.
  final Widget? instructions;

  @override
  State<CookieCapturePage> createState() => _CookieCapturePageState();
}

class _CookieCapturePageState extends State<CookieCapturePage> {
  late final Logger logger = Logger('CookieCapture', {
    'host': context.read<Client>().host,
  });

  late final WebViewController controller = _createController();

  // Built lazily on first use in build(): Theme.of() (an inherited
  // widget lookup) is not allowed in initState(), and this keeps the
  // controller creation exactly where the original code had it.
  WebViewController _createController() {
    final WebViewController controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Theme.of(context).colorScheme.surface);
    if (!widget.useDefaultUserAgent) {
      controller.setUserAgent(AppInfo.instance.userAgent);
    }
    controller.loadRequest(
      Uri.parse(
        widget.initialUrl ?? normalizeHostUrl(context.read<Client>().host),
      ),
    );
    return controller;
  }

  Future<void> setCookies(BuildContext context) async {
    IdentityClient client = context.read<IdentityClient>();
    WebviewCookieManager cookieManager = WebviewCookieManager();
    List<Cookie> cookies = await cookieManager.getCookies(client.identity.host);

    bool keep(String name) =>
        widget.captureAllCookies || isCloudflareCookie(name);

    Map<String, String> headers = Map.of(client.identity.headers ?? {});
    // Drop cookies the old logic wrongly stored as top-level headers.
    // (Only cookie names are dropped here — never other headers such
    // as the stored API key.)
    Set<String> captured = cookies.map((cookie) => cookie.name).toSet();
    headers.removeWhere(
      (key, value) => isCloudflareCookie(key) || captured.contains(key),
    );

    Map<String, String> jar = {};
    String? existing = headers[HttpHeaders.cookieHeader];
    if (existing != null) {
      for (final pair in existing.split('; ')) {
        int split = pair.indexOf('=');
        if (split <= 0) continue;
        String name = pair.substring(0, split);
        if (keep(name)) jar[name] = pair.substring(split + 1);
      }
    }

    for (final cookie in cookies) {
      if (keep(cookie.name)) jar[cookie.name] = cookie.value;
    }

    if (jar.isEmpty) return;

    if (widget.captureAllCookies) {
      // The WebView's real browser user agent: Dio must present the
      // same agent the Anubis challenge was solved under, or the
      // HTML calls are denied too. Read back from the page; failure
      // here is not fatal (the cookies are what matter most).
      try {
        final Object result = await controller.runJavaScriptReturningResult(
          'navigator.userAgent',
        );
        final String? agent = _decodeJavaScriptString(result);
        if (agent != null && agent.isNotEmpty) {
          headers[philomenaBrowserUserAgentHeader] = agent;
        }
      } on Exception catch (e, stacktrace) {
        logger.warn('Failed to read WebView user agent', null, e, stacktrace);
      }
    }

    headers[HttpHeaders.cookieHeader] = jar.entries
        .map((entry) => '${entry.key}=${entry.value}')
        .join('; ');
    client.replace(client.identity.copyWith(headers: headers));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(leading: const CloseButton(), title: widget.title),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.instructions != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: widget.instructions!,
            ),
          Expanded(child: WebViewWidget(controller: controller)),
        ],
      ),
      floatingActionButtonLocation: Handedness.of(
        context,
      ).floatingActionButtonLocation,
      floatingActionButton: FloatingActionButton(
        child: const Icon(Icons.check),
        onPressed: () async {
          NavigatorState navigator = Navigator.of(context);
          try {
            await setCookies(context);
          } on Exception catch (e, stacktrace) {
            logger.error('Failed to capture cookies', null, e, stacktrace);
          }
          await navigator.maybePop();
        },
      ),
    );
  }
}

/// Discards stored Cloudflare cookies once the host has rejected them.
Future<void> dropCloudflareCookies(IdentityClient client) async {
  Map<String, String>? headers = withoutCloudflareCookies(
    client.identity.headers,
  );
  if (headers == null) return;
  await client.replace(client.identity.copyWith(headers: headers));
}

/// Strips Cloudflare cookies from [headers], or null when nothing changes.
Map<String, String>? withoutCloudflareCookies(Map<String, String>? headers) {
  String? existing = headers?[HttpHeaders.cookieHeader];
  if (existing == null) return null;

  List<String> pairs = existing.split('; ');
  List<String> kept = pairs
      .where((pair) => !isCloudflareCookie(pair.split('=').first))
      .toList();
  if (kept.length == pairs.length) return null;

  Map<String, String> result = Map.of(headers!);
  if (kept.isEmpty) {
    result.remove(HttpHeaders.cookieHeader);
  } else {
    result[HttpHeaders.cookieHeader] = kept.join('; ');
  }
  return result;
}

bool isCloudflareCookie(String name) {
  // Challenge state cookies are transient and pointless to persist.
  if (name.startsWith('cf_chl')) return false;
  return name.startsWith('cf_') || name.startsWith('__cf');
}

/// Decodes the result of `runJavaScriptReturningResult` for a string
/// expression (`navigator.userAgent`): on Android the value comes back
/// JSON-encoded (wrapped in quotes), on other platforms raw.
String? _decodeJavaScriptString(Object? result) {
  if (result is! String) return null;
  String value = result.trim();
  if (value.length >= 2 && value.startsWith('"') && value.endsWith('"')) {
    try {
      final Object? decoded = jsonDecode(value);
      if (decoded is String) return decoded;
    } on FormatException {
      // Fall through: use the raw value.
    }
  }
  return value.isEmpty ? null : value;
}
