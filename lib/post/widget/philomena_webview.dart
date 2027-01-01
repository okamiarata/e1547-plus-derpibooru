import 'dart:async';
import 'dart:io';

import 'package:e1547/account/account.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/data/furaffinity_web.dart';
import 'package:e1547/post/data/philomena_web.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// Mounts the hidden WebView website writes run in (see
/// [PhilomenaWebExecutor] / [FurAffinityWebExecutor]) whenever the
/// active identity is a Philomena host (Derpibooru, Furbooru,
/// Ponybooru, Tantabus) or FurAffinity — on mobile only.
/// `webview_flutter` has no Windows or Linux implementation, so
/// mounting it there throws `UnimplementedError` while building the
/// app and, in a profile/release build, the whole app goes blank
/// the moment a Philomena identity becomes active (verified
/// 2026-12-02: the AppImage went blank right after signing in with
/// Derpibooru). On desktop the writes run in a separate native
/// browser window instead (see `PhilomenaDesktopWebExecutor`),
/// which is not a widget, so the child is returned alone there.
/// The WebView stays offstage: it never paints, it only loads the
/// site's home page once so its cookies and session are live, and
/// the fave/vote `fetch` calls run inside it as the real browser.
class PhilomenaWebViewHost extends StatelessWidget {
  const PhilomenaWebViewHost({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    websiteDocumentReader ??= FurAffinityWebExecutor.readDocument;
    websiteJsonFetcher ??= FurAffinityWebExecutor.fetchJson;
    websitePageScriptRunner ??= FurAffinityWebExecutor.runPageScript;
    websiteStandingPageScriptRunner ??=
        FurAffinityWebExecutor.runStandingPageScript;
    websiteJsonPoster ??= FurAffinityWebExecutor.postJson;
    if (!philomenaWebViewSupported || philomenaDesktopWebView) return child;
    final String host = context.watch<Client>().host;
    // Characters/Feeds also mount it: fanfic HTML (Fimfiction
    // tags/chapter text/search) reads through the same hidden
    // WebView document reader when plain HTTP is refused.
    // Pixiv-family hosts too: the BOOTH wish-list (§95) and
    // Pixiv feed (§90) WebView fallbacks read through this
    // hidden browser, and in Gallery (viewer mode) it never
    // mounted for BOOTH, so the fallback threw unmounted and
    // Favorites kept the Dio 401 (phone 2026-12-12).
    final bool sourceHost =
        isPhilomenaHost(host) ||
        isFurAffinityHost(host) ||
        isFursuitDbHost(host) ||
        isRedditHost(host) ||
        // §925 (Okami 2026-12-22 11:49 CST, Gallery
        // All on the phone: «Toonkotsu no me carga»,
        // 403 bot check): the hidden WebView only
        // mounted in Manga mode (§811), so in Gallery
        // the ToonKotsu fallback leg never existed.
        // Mount whenever ToonKotsu is the active
        // source, any mode.
        isToonkotsuHost(host) ||
        isPixivFamilyHost(host);
    return ValueListenableBuilder<DrawerMode>(
      valueListenable: context.read<Settings>().drawerMode,
      builder: (context, mode, _) {
        // Creator too: published-works sections read every
        // configured source through its own client, and the
        // FurAffinity section's WebView fallback (live
        // cf_clearance bridge, same as Gallery) needs the
        // hidden browser mounted even when the active
        // Gallery source is not FurAffinity (phone
        // 2026-12-12: Creator Commissions FA section fell
        // into the browser check while Gallery FA worked).
        final bool mount =
            sourceHost ||
            mode == DrawerMode.characters ||
            mode == DrawerMode.feeds ||
            mode == DrawerMode.creator ||
            // §808: Streaming adult sources (Hentai
            // Haven) read through the hidden WebView
            // when Cloudflare walls plain HTTP; without
            // mounting here the fallback never existed
            // in the mode that needs it.
            mode == DrawerMode.streaming ||
            // §811: Manga mode too (ToonKotsu Home bot
            // check guest; its reads fall back to the
            // hidden WebView like FurAffinity).
            mode == DrawerMode.manga;
        return Stack(
          children: [
            child,
            if (mount) Offstage(child: PhilomenaWebView(host: host)),
          ],
        );
      },
    );
  }
}

class PhilomenaWebView extends StatefulWidget {
  const PhilomenaWebView({required this.host, super.key});

  final String host;

  @override
  State<PhilomenaWebView> createState() => _PhilomenaWebViewState();
}

class _PhilomenaWebViewState extends State<PhilomenaWebView> {
  late final WebViewController controller = _createController();

  static final Logger _logger = Logger('FurAffinityClearance');

  WebViewController _createController() {
    final WebViewController controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel(
        PhilomenaWebExecutor.channelName,
        onMessageReceived: (JavaScriptMessage message) {
          PhilomenaWebExecutor.deliverResult(message.message);
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) => PhilomenaWebExecutor.markLoading(),
          onPageFinished: (_) async {
            // FurAffinity only: the hidden WebView just loaded a
            // page through the live browser session, so its
            // Cloudflare clearance is fresh by construction — copy
            // it into the stored identity headers AND the live Dio,
            // where Dio's frozen copy would otherwise go stale on
            // its own (see [syncFurAffinityCloudflareCookiesFromWebView]).
            // The sync runs BEFORE marking ready: a fallback
            // navigation that resumes on ready must find Dio
            // already cured.
            if (isFurAffinityHost(widget.host)) {
              await _syncCloudflareCookies();
            }
            PhilomenaWebExecutor.markReady();
          },
        ),
      );
    controller.loadRequest(Uri.parse(widget.host));
    return controller;
  }

  /// Best-effort sync of the hidden WebView's live Cloudflare
  /// cookies into the stored headers and the live Dio. A failure
  /// here must never break the WebView host itself.
  Future<void> _syncCloudflareCookies() async {
    if (!mounted) return;
    try {
      final IdentityClient identities = context.read<IdentityClient>();
      final String? before =
          identities.identity.headers?[HttpHeaders.cookieHeader];
      String? userAgent;
      try {
        userAgent = decodeJavaScriptString(
          await controller.runJavaScriptReturningResult('navigator.userAgent'),
        );
      } on Object catch (_) {
        userAgent = null;
      }
      if (!mounted) return;
      await syncFurAffinityCloudflareCookiesFromWebView(
        identities,
        userAgent: userAgent,
      );
      if (!mounted) return;
      final String? stored =
          identities.identity.headers?[HttpHeaders.cookieHeader];
      // The sync only wrote storage: the live Dio froze its Cookie
      // header at construction, so apply the stored header to it
      // in memory too (see [applyStoredCookieHeaderToDio]).
      final bool liveDioUpdated = applyStoredCookieHeaderToDio(
        context.read<Client>().dio,
        stored,
      );
      if (userAgent != null && userAgent.isNotEmpty) {
        context
                .read<Client>()
                .dio
                .options
                .headers[HttpHeaders.userAgentHeader] =
            userAgent;
      }
      _logger.debug('FurAffinity clearance sync', {
        'storedChanged': before != stored,
        'liveDioUpdated': liveDioUpdated,
      });
    } on Object catch (_) {
      // The sync is best-effort.
    }
  }

  @override
  void initState() {
    super.initState();
    PhilomenaWebExecutor.attach(controller);
  }

  @override
  void didUpdateWidget(PhilomenaWebView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.host != widget.host) {
      controller.loadRequest(Uri.parse(widget.host));
    }
  }

  @override
  void dispose() {
    PhilomenaWebExecutor.detach(controller);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return WebViewWidget(controller: controller);
  }
}
