import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class AppLinkHandler extends StatefulWidget {
  const AppLinkHandler({
    super.key,
    required this.child,
    required this.navigatorKey,
  });

  final Widget child;
  final GlobalKey<NavigatorState> navigatorKey;

  @override
  State<AppLinkHandler> createState() => _AppLinkHandlerState();
}

class _AppLinkHandlerState extends State<AppLinkHandler> {
  late AppLinks appLinks;
  StreamSubscription<Uri>? linkListener;
  static const MethodChannel _shareChannel = MethodChannel('fluffyhoof/share');
  bool initialLinkHandled = false;

  /// A supported-source link opened from outside must resolve
  /// in-app even when another source is active: switch to a
  /// saved identity for that host, or create the preset guest
  /// identity. Returns false when no preset matches (the link
  /// then opens in the browser).
  Future<bool> _ensureIdentityFor(Uri url) async {
    // §289: Komga links only parse on a registered server
    // base; register every saved Komga identity first.
    final BuildContext? earlyContext = widget.navigatorKey.currentContext;
    final IdentityClient? earlyIdentities = earlyContext
        ?.read<IdentityClient?>();
    if (earlyIdentities != null) {
      try {
        for (final Identity identity in await earlyIdentities.page(
          page: 1,
          limit: 9999,
        )) {
          if (isKomgaIdentity(identity.headers)) {
            registerKomgaBase(identity.host);
          }
        }
      } on Object {
        // Link handling below still runs for other sources.
      }
    }
    final Link? parsed = const E621LinkParser().parse(url.toString());
    final String? host = parsed?.host;
    if (host == null) return true;
    final BuildContext? context = widget.navigatorKey.currentContext;
    if (context == null) return false;
    final IdentityClient? identities = context.read<IdentityClient?>();
    if (identities == null) return false;
    try {
      if (normalizeHostUrl(identities.identity.host) ==
          normalizeHostUrl(host)) {
        return true;
      }
    } on Object catch (_) {
      return false;
    }
    final List<Identity> all = await identities.page(page: 1, limit: 9999);
    for (final Identity identity in all) {
      if (normalizeHostUrl(identity.host) == normalizeHostUrl(host)) {
        await identities.activate(identity.id);
        await WidgetsBinding.instance.endOfFrame;
        return true;
      }
    }
    final SourcePreset? preset = sourcePresetForHost(host);
    if (preset == null) return false;
    final Identity created = await identities.add(
      IdentityRequest(host: preset.host),
    );
    await identities.activate(created.id);
    await WidgetsBinding.instance.endOfFrame;
    return true;
  }

  /// §363: fluffyhoof://source/<id> selects that exact
  /// account (host fallback if the id moved) and lands on
  /// Gallery home.
  Future<bool> _handleSourceShortcut(Uri url) async {
    if (!isSourceShortcutUri(url)) return false;
    final BuildContext? context = widget.navigatorKey.currentContext;
    final IdentityClient? identities = context?.read<IdentityClient?>();
    if (identities == null) return true;
    final int? id = sourceShortcutIdentityId(url);
    final List<Identity> all = await identities.page(page: 1, limit: 9999);
    Identity? target;
    for (final Identity identity in all) {
      if (identity.id == id) target = identity;
    }
    if (target == null) {
      final String? host = url.queryParameters['host'];
      for (final Identity identity in all) {
        if (host != null &&
            normalizeHostUrl(identity.host) == normalizeHostUrl(host)) {
          target = identity;
          break;
        }
      }
    }
    if (target != null) {
      await identities.activate(target.id);
      await WidgetsBinding.instance.endOfFrame;
    }
    final NavigatorState? navigator = widget.navigatorKey.currentState;
    if (navigator != null) resetNavigatorTo(navigator, '/');
    return true;
  }

  Future<void> onInitialLink(Uri? url) async {
    if (url != null && await _handleSourceShortcut(url)) return;
    if (url != null &&
        philomenaDesktopWebView &&
        notifyDesktopOAuthCallback(url)) {
      // Desktop: the open sign-in page lights its Confirm
      // button; nothing completes until the user taps it.
      return;
    }
    if (url != null && DeviantArtOAuthFlow.instance.handleCallback(url)) {
      // DeviantArt OAuth callback: consumed by the pending
      // sign-in flow, never navigated or launched.
      return;
    }
    if (url != null && SoFurryOAuthFlow.instance.handleCallback(url)) {
      // SoFurry OAuth callback: same contract.
      return;
    }
    if (url != null) {
      await _ensureIdentityFor(url);
      VoidCallback? action = const E621LinkParser().parseOnTap(
        widget.navigatorKey.currentContext!,
        url.toString(),
      );
      if (action != null) {
        resetNavigatorTo(widget.navigatorKey.currentState!, '/');
        action();
      } else {
        await launch(url.toString());
      }
    }
  }

  Future<void> onLink(Uri? url) async {
    if (url != null && await _handleSourceShortcut(url)) return;
    if (url != null &&
        philomenaDesktopWebView &&
        notifyDesktopOAuthCallback(url)) {
      return;
    }
    if (url != null && DeviantArtOAuthFlow.instance.handleCallback(url)) {
      return;
    }
    if (url != null && SoFurryOAuthFlow.instance.handleCallback(url)) {
      return;
    }
    if (url != null) {
      await _ensureIdentityFor(url);
      if (!const E621LinkParser().open(
        widget.navigatorKey.currentContext!,
        url.toString(),
      )) {
        await launch(url.toString());
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _shareChannel.setMethodCallHandler((call) async {
      if (call.method == 'sharedText' && call.arguments is String) {
        await _onSharedText(call.arguments as String);
      }
    });
    _shareChannel
        .invokeMethod<String>('getInitialSharedText')
        .then((text) {
          if (text != null) _onSharedText(text);
        })
        .catchError((_) {});
    if (PlatformCapabilities.hasDeepLinks) {
      appLinks = AppLinks();
      final Future<Uri?> initialLink = appLinks.getInitialLink();
      linkListener = appLinks.uriLinkStream.listen((url) async {
        if (!initialLinkHandled && url == await initialLink) {
          initialLinkHandled = true;
          return onInitialLink(url);
        }
        return onLink(url);
      });
    }
  }

  Future<void> _onSharedText(String text) async {
    final RegExpMatch? match = RegExp(r'https?://[^\s]+').firstMatch(text);
    final BuildContext? context = widget.navigatorKey.currentContext;
    if (context == null) return;
    await showSharedLinkOptions(
      context,
      url: match?.group(0) ?? text.trim(),
      ensureIdentity: _ensureIdentityFor,
    );
  }

  @override
  void dispose() {
    linkListener?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
