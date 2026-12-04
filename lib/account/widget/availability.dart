import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/account/account.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

class AvailabilityCheck extends StatefulWidget {
  const AvailabilityCheck({
    super.key,
    required this.child,
    required this.navigatorKey,
  });

  final Widget child;
  final GlobalKey<NavigatorState> navigatorKey;

  @override
  State<AvailabilityCheck> createState() => _AvailabilityCheckState();
}

/// Whether a failed availability check should offer the Resolve
/// flow (visible WebView sign-in, then re-check).
///
/// FurAffinity's session-expired and challenge failures always
/// do: the site is up, only the stored session or its Cloudflare
/// clearance died, and only a fresh browser sign-in mints new
/// ones. A Cloudflare challenge on any host does too. And a plain
/// 403 on a FurAffinity host does as well: for a signed-in FA
/// identity a 403 on `/` is never "available" — it is a refused
/// clearance (or a refused session) with no challenge markers to
/// tell it apart, and silently failing leaves the app on a dead
/// client with no way back. Other hosts keep the old behavior: a
/// 403 there fails silently.
bool availabilityFailureNeedsResolve(Object error, String host) {
  if (error is FurAffinitySessionExpiredException ||
      error is FurAffinityChallengeException) {
    return true;
  }
  if (error is DioException) {
    if (isCloudflareChallenge(error.response)) return true;
    if (isFurAffinityHost(host) &&
        error.response?.statusCode == HttpStatus.forbidden) {
      return true;
    }
  }
  return false;
}

/// Whether a failed availability check should drop the stored
/// Cloudflare cookies first: the clearance they carry is what the
/// challenge (or the 403) just refused, so keeping it would make
/// the next check fail the same way. A merely expired session
/// keeps them — the sign-in re-mints what it needs.
bool availabilityFailureDropsCloudflareCookies(Object error, String host) {
  if (error is FurAffinityChallengeException) return true;
  if (error is DioException) {
    if (isCloudflareChallenge(error.response)) return true;
    if (isFurAffinityHost(host) &&
        error.response?.statusCode == HttpStatus.forbidden) {
      return true;
    }
  }
  return false;
}

class _AvailabilityCheckState extends State<AvailabilityCheck> {
  final Logger logger = Logger('ClientAvailability');

  @override
  void initState() {
    super.initState();
    check(context);
  }

  Future<void> check(BuildContext context) async {
    bool? offerResolve;
    final client = context.read<Client>();
    final identities = context.read<IdentityClient>();
    final Logger scope = logger.child({'host': client.host});
    try {
      await client.accounts.available();
      scope.info('Client is available');
    } on TwitterNitterUnavailableException catch (e) {
      // The Nitter instance is down, but the source itself is not:
      // trends and profiles still load through FxTwitter, and
      // search already explains itself with a readable error. No
      // blocking page — the yellow dot and the drawer warning
      // carry this (see `AccountClient.nitterAvailable`).
      scope.warn('Nitter instance did not answer, search unavailable', {
        'instance': e.instance,
      });
    } on FurAffinitySessionExpiredException catch (e) {
      // FurAffinity answers, but the stored session is not signed
      // in anymore: nothing on the source loads without it, so the
      // Resolve flow is offered — signing in on the website again
      // mints a fresh session.
      scope.warn('FurAffinity session expired, resolving', {
        'username': e.username,
      });
      offerResolve = true;
    } on FurAffinityChallengeException catch (_) {
      // FurAffinity answered with a Cloudflare challenge: the
      // stored clearance is stale. Drop it so the next check
      // cannot fail the same way, and offer Resolve — signing in
      // on the website again mints a fresh clearance in a real
      // browser, which Dio can never do itself.
      scope.warn('FurAffinity behind a Cloudflare challenge, resolving');
      await dropCloudflareCookies(identities);
      offerResolve = true;
    } on ClientException catch (e, stacktrace) {
      if (CancelToken.isCancel(e)) {
        scope.debug('Availability check cancelled');
        return;
      }
      if (availabilityFailureNeedsResolve(e, client.host)) {
        if (availabilityFailureDropsCloudflareCookies(e, client.host)) {
          scope.warn('Behind a Cloudflare challenge, resolving');
          await dropCloudflareCookies(identities);
        } else {
          scope.warn('Availability check failed, resolving');
        }
        offerResolve = true;
      } else {
        int? statusCode = e.response?.statusCode;
        if (statusCode == null) return;
        switch (statusCode) {
          case HttpStatus.forbidden:
            scope.warn('Client denied access ({status}), failing silently', {
              'status': statusCode,
            });
            // This could potentially logout the user.
            // However, it might be returned during Cloudflare API blockages.
            // Logout the user, and if theyre already logged out, trigger Resolver?
            break;
          case >= 500 && < 600:
            scope.warn('Client unavailable ({status}), cannot resolve', {
              'status': statusCode,
            });
            offerResolve = false;
            break;
          default:
            scope.warn(
              'Availability check failed ({status})',
              {'status': statusCode},
              e,
              stacktrace,
            );
        }
      }
    }

    if (offerResolve case final bool offerResolve) {
      widget.navigatorKey.currentState?.push(
        MaterialPageRoute(
          builder: (context) => HostUnavailablePage(
            offerResolve: offerResolve,
            resolvePage: (context) =>
                hostSessionCapturePage(context, identities.identity),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
