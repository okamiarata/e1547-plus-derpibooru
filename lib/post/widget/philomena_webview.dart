import 'package:e1547/client/client.dart';
import 'package:e1547/post/data/furaffinity_web.dart';
import 'package:e1547/post/data/philomena_web.dart';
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
    if (!philomenaWebViewSupported || philomenaDesktopWebView) return child;
    final String host = context.watch<Client>().host;
    final bool philomena = isPhilomenaHost(host) || isFurAffinityHost(host);
    return Stack(
      children: [
        child,
        if (philomena) Offstage(child: PhilomenaWebView(host: host)),
      ],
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
          onPageFinished: (_) => PhilomenaWebExecutor.markReady(),
        ),
      );
    controller.loadRequest(Uri.parse(widget.host));
    return controller;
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
