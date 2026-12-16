import 'dart:io';

import 'package:e1547/account/account.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

class HostUnavailablePage extends StatelessWidget {
  const HostUnavailablePage({
    super.key,
    this.offerResolve = false,
    this.resolvePage,
  });

  final bool offerResolve;

  /// The sign-in page Resolve opens. When null, the generic
  /// Cloudflare-only capture page is used — fine for plain Danbooru
  /// hosts, but not a login on FurAffinity or Philomena (see
  /// `hostSessionCapturePage`, which the availability check passes).
  final WidgetBuilder? resolvePage;

  /// Opens the sign-in page and, when it returns, leaves this page
  /// when the host is usable now — so a successful Resolve lands the
  /// user back in the app instead of on this page.
  Future<void> _resolve(BuildContext context) async {
    final NavigatorState navigator = Navigator.of(context);
    await navigator.push(
      MaterialPageRoute(
        builder: (context) =>
            resolvePage?.call(context) ?? const CookieCapturePage(),
      ),
    );
    if (!context.mounted) return;
    if (await _isResolved(context)) {
      await navigator.maybePop();
    }
  }

  /// Whether the host is usable now. FurAffinity used to be
  /// checked by stored headers alone (`a` + `b` present), but that
  /// passes with an expired session or an expired Cloudflare
  /// clearance — the user would land back in the app with the same
  /// broken feed (round 24). Every host now re-runs the
  /// availability check, which for FurAffinity proves the session
  /// is really signed in (see `AccountClient.available`).
  Future<bool> _isResolved(BuildContext context) async {
    final Client client = context.read<Client>();
    try {
      await client.accounts.available();
      return true;
    } on Object catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TransparentAppBar(
        child: AppBar(leading: const PageCloseButton()),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off, size: 60),
              const SizedBox(height: 8),
              Text(
                context.tr('Host unavailable'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 20),
              Text(
                'It appears that ${linkToDisplay(context.watch<Client>().host)} is not available!',
              ),
              const SizedBox(height: 16),
              if (offerResolve && (Platform.isAndroid || Platform.isIOS)) ...[
                Text(
                  context.tr(
                    'Please resolve the issue in the following browser window. \n\nCloudflare captcha cookies will be saved. ',
                  ),
                ),
                const SizedBox(height: 16),
                TextButton(
                  onPressed: () => _resolve(context),
                  child: Text(context.tr('Resolve')),
                ),
              ] else
                Dimmed(
                  child: Text(
                    '\nPlease wait for ${linkToDisplay(context.watch<Client>().host)} to resolve the situation on their end.',
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
