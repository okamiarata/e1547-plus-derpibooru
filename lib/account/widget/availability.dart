import 'dart:async';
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

  @visibleForTesting
  static void resetProbeCacheForTest() =>
      _AvailabilityCheckState.resetProbeCache();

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
  Timer? _deferred;

  /// Last successful probe per host, and probes in flight: the
  /// check remounts on navigation and client rebuilds, and every
  /// re-probe competed with the home search for bandwidth and
  /// pacing slots (Derpibooru first open: probe + account pull +
  /// home search at once). A host that just answered is not
  /// re-probed for [availabilityProbeFreshness], and concurrent
  /// checks share one probe.
  static final Map<String, DateTime> _lastSuccess = {};
  static final Map<String, Future<void>> _inFlight = {};

  static void resetProbeCache() {
    _lastSuccess.clear();
    _inFlight.clear();
  }

  @override
  void initState() {
    super.initState();
    // Defer the probe so the first post page gets the connection
    // (and the Philomena pacing slot) first; availability only
    // drives the dot and the Resolve offer.
    _deferred = Timer(availabilityProbeDelay, () {
      if (mounted) check(context);
    });
  }

  @override
  void dispose() {
    _deferred?.cancel();
    super.dispose();
  }

  /// Runs the availability probe for the active client, offering
  /// the Resolve flow when the host needs a fresh sign-in.
  ///
  /// Automatic re-checks (every remount) are gated by
  /// [AvailabilityResolveGuard]: a page already open for this host
  /// is never stacked, and a page the user just closed is not
  /// re-pushed for [availabilityResolveCooldown]. A user-initiated
  /// re-check ([userInitiated]) bypasses the cooldown — tapping
  /// Resolve re-probes through [HostUnavailablePage] directly and
  /// never waits on it.
  Future<void> check(BuildContext context, {bool userInitiated = false}) {
    final String host = context.read<Client>().host;
    if (!userInitiated) {
      final DateTime? last = _lastSuccess[host];
      if (last != null &&
          DateTime.now().difference(last) < availabilityProbeFreshness) {
        return Future.value();
      }
      final Future<void>? running = _inFlight[host];
      if (running != null) return running;
    }
    final Future<void> probe = _checkOnce(context, userInitiated: userInitiated)
        .then((_) {
          // Only a probe that did not offer Resolve counts as fresh;
          // _checkOnce records success itself via _lastSuccess.
        });
    if (!userInitiated) {
      _inFlight[host] = probe;
      probe.whenComplete(() => _inFlight.remove(host)).ignore();
    }
    return probe;
  }

  Future<void> _checkOnce(
    BuildContext context, {
    bool userInitiated = false,
  }) async {
    bool? offerResolve;
    final client = context.read<Client>();
    final identities = context.read<IdentityClient>();
    final Logger scope = logger.child({'host': client.host});
    try {
      await client.accounts.available();
      _lastSuccess[client.host] = DateTime.now();
      scope.info('Client is available');
    } on TwitterNitterUnavailableException catch (e) {
      // The Nitter instances are down, but the source itself is
      // not: trends and profiles may still load through FxTwitter,
      // and search already explains itself with a readable error.
      // No blocking page — the yellow dot and drawer warning carry
      // this (see `AccountClient.nitterAvailable`).
      scope.warn('Nitter search unavailable', {'instance': e.instance});
    } on BlueskySessionExpiredException catch (_) {
      // The session is dead but guest browsing still works: no
      // blocking Resolve page (there is no website session to
      // capture — re-login is an app password in Edit account).
      // The amber dot and drawer warning carry this.
      scope.warn('Bluesky session expired, guest mode still works');
    } on BlueskyException catch (_) {
      scope.warn('Bluesky API did not answer the availability check');
    } on PixivSessionExpiredException catch (_) {
      scope.warn('Pixiv session expired, guest mode still works');
    } on PixivException catch (_) {
      scope.warn('Pixiv did not answer the availability check');
    } on RedditSessionExpiredException catch (_) {
      // Guest fallback may still read: no blocking Resolve page,
      // the amber dot and drawer warning carry this.
      scope.warn('Reddit session expired or missing, guest may still work');
    } on RedditChallengeException catch (_) {
      scope.warn('Reddit answered with a bot check');
    } on RedditRateLimitException catch (_) {
      scope.warn('Reddit rate-limited the availability check');
    } on RedditException catch (_) {
      scope.warn('Reddit did not answer the availability check');
    } on AnthroArtException catch (_) {
      scope.warn('anthro.art did not answer the availability check');
    } on FursuitDbException catch (_) {
      scope.warn('db.fursuit.me did not answer the availability check');
    } on TailspaceException catch (_) {
      scope.warn('Tailspace did not answer the availability check');
    } on WildDreamException catch (_) {
      scope.warn('WildDream did not answer the availability check');
    } on TwitterFxUnavailableException catch (_) {
      // FxTwitter is down/empty, but Nitter search was still
      // probed separately. No blocking page — the yellow dot and
      // drawer warning carry this too.
      scope.warn('FxTwitter unavailable, profiles/trends may fail');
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
        if (statusCode == null) {
          scope.warn('Availability probe failed ({type}), not blocking', {
            'type': e.type.name,
          });
          return;
        }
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
            // Transient server/challenge answer (Derpibooru 501
            // on first open while the home search then loads):
            // never block with Host unavailable for a probe the
            // post load may outlive. Log the exact status; the
            // post list surfaces its own exact error if it fails.
            scope.warn(
              'Availability probe transient failure ({status}), '
              'not blocking',
              {'status': statusCode},
            );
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
      final String host = client.host;
      if (!AvailabilityResolveGuard.shouldPush(
        host,
        userInitiated: userInitiated,
      )) {
        return;
      }
      final Future<Object?>? pushed = widget.navigatorKey.currentState?.push(
        MaterialPageRoute(
          builder: (context) => HostUnavailablePage(
            offerResolve: offerResolve,
            resolvePage: (context) =>
                hostSessionCapturePage(context, identities.identity),
          ),
        ),
      );
      if (pushed == null) return;
      AvailabilityResolveGuard.markPushed(host);
      // Clears when the page is popped (CloseButton, or a
      // successful Resolve), so a later expiry can push again.
      pushed.then((_) => AvailabilityResolveGuard.markClosed(host));
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Cooldown between automatic [HostUnavailablePage] pushes for the
/// same host: the check re-runs on every remount, and without it a
/// failing probe would re-push a page the user just closed every
/// few seconds. User-initiated re-checks bypass it (see
/// [AvailabilityResolveGuard.shouldPush]).
const Duration availabilityResolveCooldown = Duration(seconds: 30);

/// Delay before the automatic probe so the first post page loads
/// first (see [_AvailabilityCheckState.initState]).
const Duration availabilityProbeDelay = Duration(milliseconds: 2500);

/// How long a successful probe stays fresh per host.
const Duration availabilityProbeFreshness = Duration(minutes: 5);

/// Guard for [_AvailabilityCheckState]'s resolve push.
///
/// Static so a remount — which resets the widget state — cannot
/// forget an open page or a recent push: that forgetting is what
/// stacked the page once per loop cycle while the client kept
/// rebuilding. A page already open for `host` blocks another push
/// for it; otherwise a push is allowed at most once per
/// [availabilityResolveCooldown] unless the re-check is
/// user-initiated.
class AvailabilityResolveGuard {
  static String? _openHost;
  static final Map<String, DateTime> _lastPush = {};

  @visibleForTesting
  static void reset() {
    _openHost = null;
    _lastPush.clear();
  }

  static bool shouldPush(String host, {bool userInitiated = false}) {
    if (_openHost == host) return false;
    if (userInitiated) return true;
    final DateTime? last = _lastPush[host];
    if (last == null) return true;
    return DateTime.now().difference(last) >= availabilityResolveCooldown;
  }

  static void markPushed(String host) {
    _openHost = host;
    _lastPush[host] = DateTime.now();
  }

  static void markClosed(String host) {
    if (_openHost == host) _openHost = null;
  }

  /// Test-only: pretend the last push for [host] happened a full
  /// cooldown ago, so the cooldown is expired without waiting in
  /// real time. `DateTime.now()` is real time in widget tests — a
  /// fake `tester.pump` never advances it — so a widget test cannot
  /// expire the cooldown by pumping.
  @visibleForTesting
  static void debugExpireCooldown(String host) {
    final DateTime? last = _lastPush[host];
    if (last != null) {
      _lastPush[host] = last.subtract(availabilityResolveCooldown);
    }
  }
}
