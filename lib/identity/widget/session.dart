import 'dart:convert';
import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/account/account.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart' as urls;

/// The WebView page that captures a Philomena website session
/// (used both by [PhilomenaWebSessionSection] on the Edit account
/// page and right after a new Philomena account is added, where the
/// option would otherwise only appear once the account is edited).
/// The user signs in on the website for real — the only way past
/// the site's Anubis bot challenge and the hCaptcha on the login
/// form — and tapping ✓ saves all of the site's cookies into the
/// identity's headers, next to the API key — active or not.
CookieCapturePage philomenaWebSessionCapturePage(
  BuildContext context,
  Identity identity,
) {
  final String host = linkToDisplay(identity.host);
  return CookieCapturePage(
    title: Text('Sign in on $host'),
    initialUrl: '${normalizeHostUrl(identity.host)}/sessions/new',
    captureAllCookies: true,
    // Native browser agent: Anubis denies the app's agent on HTML
    // pages outright.
    useDefaultUserAgent: true,
    sessionCookieNames: philomenaSessionCookieNames,
    targetIdentity: identity,
    instructions: Text(
      context.tr(
        'Sign in with your email and password (solve the bot check if it appears) and tick "Remember me" so the session lasts. When the check button lights up, tap it to save the session in the app.',
      ),
      style: Theme.of(context).textTheme.bodySmall,
    ),
  );
}

/// Builds a website-session section from the edited
/// identity's stored row, refreshed from storage on entry
/// and whenever a refresh runs (after a capture or
/// disconnect returns). The edited identity need not be the
/// active Gallery source — F-List is edited from Characters
/// and never activated — so its status cannot follow the
/// active identity; when it IS active, the watched active
/// identity is the freshest copy and wins.
class _StoredIdentityBuilder extends StatefulWidget {
  const _StoredIdentityBuilder({required this.identity, required this.builder});

  final Identity identity;
  final Widget Function(
    BuildContext context,
    Identity shown,
    Future<void> Function() refresh,
  )
  builder;

  @override
  State<_StoredIdentityBuilder> createState() => _StoredIdentityBuilderState();
}

class _StoredIdentityBuilderState extends State<_StoredIdentityBuilder> {
  Identity? _stored;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  @override
  void didUpdateWidget(_StoredIdentityBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.identity.id != widget.identity.id) {
      _stored = null;
      unawaited(_refresh());
    }
  }

  Future<void> _refresh() async {
    try {
      final Identity? stored = await context
          .read<IdentityClient>()
          .storedIdentity(widget.identity.id);
      if (mounted && stored != null) {
        setState(() => _stored = stored);
      }
    } on Object catch (_) {
      // Keep showing the snapshot; the next refresh retries.
    }
  }

  @override
  Widget build(BuildContext context) {
    final Identity active = context.watch<IdentityClient>().identity;
    final Identity shown = active.id == widget.identity.id
        ? active
        : (_stored ?? widget.identity);
    return widget.builder(context, shown, _refresh);
  }
}

/// Website session for a signed-in Philomena identity (Derpibooru,
/// Furbooru, Ponybooru, Tantabus), shown on its Edit account page.
///
/// Likes and votes on Philomena hosts do not go through the JSON API
/// (it has no fave/vote endpoints); they use the website's HTML
/// endpoints, which need a signed-in website session. The session is
/// captured from an in-app WebView where the user signs in on the
/// website for real — the only way past the site's Anubis bot
/// challenge and the hCaptcha on the login form — and stored in the
/// identity's headers as a `Cookie` header, next to the API key.

/// The capture page works on this identity whether or not it
/// is the active Gallery source, so the connect button is
/// always offered here.
class PhilomenaWebSessionSection extends StatelessWidget {
  const PhilomenaWebSessionSection({super.key, required this.identity});

  final Identity identity;

  Future<void> disconnect(BuildContext context, Identity shown) async {
    final IdentityClient client = context.read<IdentityClient>();
    final Map<String, String> headers = Map.of(shown.headers ?? {});
    final String? cookie = headers[HttpHeaders.cookieHeader];
    if (cookie == null) return;
    final Map<String, String> cookies = parseCookieHeader(
      cookie,
    )..removeWhere((name, value) => philomenaSessionCookieNames.contains(name));
    if (cookies.isEmpty) {
      headers.remove(HttpHeaders.cookieHeader);
      headers.remove(customHostWebStorageSessionHeader);
    } else {
      headers[HttpHeaders.cookieHeader] = cookies.entries
          .map((entry) => '${entry.key}=${entry.value}')
          .join('; ');
    }
    await client.replace(shown.copyWith(headers: headers));
  }

  @override
  Widget build(BuildContext context) {
    return _StoredIdentityBuilder(
      identity: identity,
      builder: (context, shown, refresh) {
        final bool connected = hasPhilomenaWebSession(shown.headers);
        final String host = linkToDisplay(shown.host);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 24),
            Text(
              context.tr('Website session'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              philomenaDesktopWebView
                  ? 'Likes and votes on $host need a website session, not '
                        'just an API key. Tap the button below to sign in '
                        'on the website inside FluffyHoofs; the app saves '
                        'the session, so the heart and vote buttons work '
                        'like on e621.'
                  : 'Likes and votes on $host need a website session, not just '
                        'an API key. Sign in on the website below and the app saves '
                        'the session, so the heart and vote buttons work like on e621.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  connected ? Icons.check_circle : Icons.warning_amber,
                  size: 18,
                  color: connected
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.error,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    connected
                        ? 'Website session connected'
                        : 'No website session connected',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            OutlinedButton(
              onPressed: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) => philomenaDesktopWebView
                        ? PhilomenaDesktopSessionCapturePage(identity: shown)
                        : philomenaWebSessionCapturePage(context, shown),
                  ),
                );
                await refresh();
              },
              child: Text(
                connected
                    ? 'Reconnect website session'
                    : 'Sign in on the website',
              ),
            ),
            if (connected) ...[
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () async {
                  await disconnect(context, shown);
                  await refresh();
                },
                child: Text(context.tr('Disconnect website session')),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// The WebView page that captures a FurAffinity website session
/// (used both by [FurAffinityWebSessionSection] on the Edit account
/// page and right after a new FurAffinity account is added, where
/// the option would otherwise only appear once the account is
/// edited). The user signs in on the website for real — the only way
/// past the site's Cloudflare bot challenge — and tapping ✓ saves
/// all of the site's cookies (`a` + `b`, plus `cf_clearance` when
/// present) into that identity's headers, active or not. FurAffinity has no
/// API key: this session IS the login.
CookieCapturePage furAffinityWebSessionCapturePage(
  BuildContext context,
  Identity identity,
) {
  final String host = linkToDisplay(identity.host);
  return CookieCapturePage(
    title: Text('Sign in on $host'),
    // §1167: seeded home with a stored session (desktop twin).
    initialUrl:
        '${normalizeHostUrl(identity.host)}'
        '${furAffinityCaptureInitialPath(hasStoredSession: hasStoredWebsiteSession(identity))}',
    captureAllCookies: true,
    // Native browser agent: Cloudflare binds its clearance to the
    // agent it was solved under.
    useDefaultUserAgent: true,
    sessionCookieNames: furAffinitySessionCookieNames,
    targetIdentity: identity,
    instructions: Text(
      context.tr(
        'Sign in with your username and password (solve the bot check if it appears) and tick "Remember me" so the session lasts. When the check button lights up, tap it to save the session.',
      ),
      style: Theme.of(context).textTheme.bodySmall,
    ),
  );
}

/// The WebView page that captures one Pixiv-family website
/// session. Each service has its OWN link (Okami 2026-12-11):
/// FANBOX starts on fanbox.cc and BOOTH on booth.pm, not on
/// Pixiv — same Pixiv account, distinct session per service.
/// Shortcuts to the other two stay for convenience, and the
/// family jar still saves together on the identity.
CookieCapturePage pixivWebSessionCapturePage(
  BuildContext context,
  Identity identity, {
  String service = 'pixiv',
}) {
  final ({String label, String url}) own = switch (service) {
    'fanbox' => (label: 'FANBOX', url: fanboxHomeUrl),
    'booth' => (label: 'BOOTH', url: boothHomeUrl),
    _ => (label: 'Pixiv', url: pixivLoginUrl),
  };
  final List<({String label, String url})> shortcuts = [
    own,
    if (service != 'pixiv') (label: 'Pixiv', url: pixivLoginUrl),
    if (service != 'fanbox') (label: 'FANBOX', url: fanboxHomeUrl),
    if (service != 'booth') (label: 'BOOTH', url: boothHomeUrl),
  ];
  return CookieCapturePage(
    title: Text('Sign in on ${own.label}'),
    initialUrl: own.url,
    captureAllCookies: true,
    useDefaultUserAgent: true,
    // §137: replace only this service's session on save;
    // a sibling cookie the harvest missed must survive.
    sessionCookieNames: pixivFamilyServiceSessionCookieNames(service),
    targetIdentity: identity,
    pixivFamilyService: service,
    navigationShortcuts: shortcuts,
    instructions: Text(
      service == 'pixiv'
          ? 'Same Pixiv account, separate sign-ins: sign in '
                'on Pixiv here (solve the bot check if it '
                'appears). FANBOX and BOOTH each have their '
                'own website-session link in Edit account — '
                'signing in on Pixiv alone does not sign you '
                'in there. When Pixiv shows signed in, tap '
                'the check button to save.'
          : 'Sign in on ${own.label} itself with your Pixiv '
                'account (same account, distinct session: '
                'signing in on Pixiv alone does not sign you '
                'in on ${own.label}). When ${own.label} shows '
                'signed in, tap the check button to save its '
                'own session.',
      style: Theme.of(context).textTheme.bodySmall,
    ),
  );
}

/// Website session for a Pixiv identity, shown on its Edit
/// account page. Guest is a complete setup; the session only
/// unlocks R18 and bookmarks.
class PixivWebSessionSection extends StatelessWidget {
  const PixivWebSessionSection({super.key, required this.identity});

  final Identity identity;

  Future<void> disconnect(BuildContext context, Identity shown) async {
    final IdentityClient client = context.read<IdentityClient>();
    final Map<String, String> headers = Map.of(shown.headers ?? {});
    final String? cookie = headers[HttpHeaders.cookieHeader];
    if (cookie == null) return;
    final Map<String, String> cookies = parseCookieHeader(cookie)
      ..removeWhere(
        // §1329: family by predicate, plaza by prefix.
        (name, value) => isPixivFamilySessionCookieName(name),
      );
    if (cookies.isEmpty) {
      headers.remove(HttpHeaders.cookieHeader);
      headers.remove(customHostWebStorageSessionHeader);
    } else {
      headers[HttpHeaders.cookieHeader] = cookies.entries
          .map((entry) => '${entry.key}=${entry.value}')
          .join('; ');
    }
    await client.replace(shown.copyWith(headers: headers));
  }

  @override
  Widget build(BuildContext context) {
    return _StoredIdentityBuilder(
      identity: identity,
      builder: (context, shown, refresh) {
        final bool connected = hasPixivSession(shown.headers);
        final bool guest = shown.username == null;
        // Per-service truth (phone 2026-12-11): the Pixiv
        // cookie alone said "connected" on BOOTH while BOOTH
        // and FANBOX had no cookie of their own.
        final bool fanboxConnected = hasPixivFamilySession(
          shown.headers,
          'fanbox.cc',
        );
        final bool boothConnected = hasPixivFamilySession(
          shown.headers,
          'booth.pm',
        );
        final bool familyIncomplete =
            connected && (!fanboxConnected || !boothConnected);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 24),
            Text(
              context.tr('Website session'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              guest
                  ? 'Guest browsing reads public works. Sign in above '
                        'first, then connect the website session to '
                        'unlock R18 works and bookmarks.'
                  : 'Pixiv has no API key: R18 works and bookmarks '
                        'need a website session. FANBOX and BOOTH '
                        'use the same Pixiv account but each has '
                        'its own website-session link below — '
                        'same account, distinct session.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  connected || guest ? Icons.check_circle : Icons.warning_amber,
                  size: 18,
                  color: connected || guest
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.error,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    connected
                        ? 'Website session connected'
                        : guest
                        ? 'Guest — public works only'
                        : 'No website session connected',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
            if (connected) ...[
              const SizedBox(height: 4),
              Text(
                'Pixiv: ${context.tr('connected')} · FANBOX: ${fanboxConnected ? context.tr('connected') : context.tr('use its own link below')}'
                ' · BOOTH: '
                '${boothConnected ? context.tr('connected') : context.tr('use its own link below')}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 12),
            if (!guest || familyIncomplete || isBoothHost(shown.host)) ...[
              // One own link per service (Okami 2026-12-11):
              // FANBOX/BOOTH start on their own site, never
              // through the Pixiv capture.
              for (final (service, label, done) in [
                ('pixiv', 'Pixiv', connected),
                ('fanbox', 'FANBOX', fanboxConnected),
                ('booth', 'BOOTH', boothConnected),
              ]) ...[
                OutlinedButton(
                  onPressed: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (context) => philomenaDesktopWebView
                            ? PixivDesktopSessionCapturePage(
                                identity: shown,
                                service: service,
                              )
                            : pixivWebSessionCapturePage(
                                context,
                                shown,
                                service: service,
                              ),
                      ),
                    );
                    await refresh();
                  },
                  child: Text(
                    done
                        ? 'Reconnect $label website session'
                        : 'Sign in on $label (website session)',
                  ),
                ),
                const SizedBox(height: 8),
              ],
              if (connected || fanboxConnected || boothConnected)
                OutlinedButton(
                  onPressed: () async {
                    await disconnect(context, shown);
                    await refresh();
                  },
                  child: Text(context.tr('Disconnect website session')),
                ),
            ],
          ],
        );
      },
    );
  }
}

/// The WebView page that captures a Reddit website session
/// (`reddit_session` + `token_v2`). Guest browsing needs no
/// session where Reddit serves guest JSON; sign-in is for the
/// connections where it walls guest JSON off while the signed-in
/// browser loads it fine.
CookieCapturePage redditWebSessionCapturePage(
  BuildContext context,
  Identity identity,
) {
  final String host = linkToDisplay(identity.host);
  return CookieCapturePage(
    title: Text('Sign in on $host'),
    initialUrl: 'https://www.reddit.com/login/',
    captureAllCookies: true,
    useDefaultUserAgent: true,
    sessionCookieNames: redditSessionCookieNames,
    targetIdentity: identity,
    instructions: Text(
      context.tr(
        'Sign in with your Reddit account (solve the bot check if it appears). When the check button lights up, tap it to save the session.',
      ),
      style: Theme.of(context).textTheme.bodySmall,
    ),
  );
}

/// Website session for a Reddit identity, shown on its Edit
/// account page. Guest is a complete setup; the session only
/// proves the JSON reads where guest JSON is walled off. The
/// source stays read-only either way.
class RedditWebSessionSection extends StatelessWidget {
  const RedditWebSessionSection({super.key, required this.identity});

  final Identity identity;

  Future<void> disconnect(BuildContext context, Identity shown) async {
    final IdentityClient client = context.read<IdentityClient>();
    await client.replace(
      shown.copyWith(headers: clearRedditSessionHeaders(shown.headers)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return _StoredIdentityBuilder(
      identity: identity,
      builder: (context, shown, refresh) {
        final bool connected = hasRedditSession(shown.headers);
        final bool guest = shown.username == null;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 24),
            Text(
              context.tr('Website session'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              guest
                  ? 'Guest browsing reads public JSON where Reddit '
                        'serves it. Sign in above first, then connect '
                        'the website session if Reddit blocks guest '
                        'reading on this connection.'
                  : 'Reddit has no API key: when Reddit walls off '
                        'guest JSON, the website session is what '
                        'proves the reads. Sign in on the website and '
                        'the app saves the session. Votes and saves '
                        'stay unavailable — the source is read-only.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  connected || guest ? Icons.check_circle : Icons.warning_amber,
                  size: 18,
                  color: connected || guest
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.error,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    connected
                        ? 'Website session connected'
                        : guest
                        ? 'Guest — public JSON only'
                        : 'No website session connected',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (!guest) ...[
              OutlinedButton(
                onPressed: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) => philomenaDesktopWebView
                          ? RedditDesktopSessionCapturePage(identity: shown)
                          : redditWebSessionCapturePage(context, shown),
                    ),
                  );
                  await refresh();
                },
                child: Text(
                  connected
                      ? 'Reconnect website session'
                      : 'Sign in on the website',
                ),
              ),
              if (connected) ...[
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: () async {
                    await disconnect(context, shown);
                    await refresh();
                  },
                  child: Text(context.tr('Disconnect website session')),
                ),
              ],
            ],
          ],
        );
      },
    );
  }
}

/// Visible WebView resolver for a Nitter instance bot challenge
/// (human captcha / Anubis / checking-browser). The user solves
/// it themselves — captchas are never automated — then taps the
/// check button; the captured instance cookies are folded into
/// the per-instance jar by the caller.
CookieCapturePage twitterNitterChallengeCapturePage(
  BuildContext context,
  String instance,
) {
  final String host = Uri.parse(instance).host;
  return CookieCapturePage(
    title: Text('Bot check on $host'),
    initialUrl: '$instance/search?f=tweets&q=furry',
    captureAllCookies: true,
    useDefaultUserAgent: true,
    captureUrls: [instance],
    instructions: Text(
      context.tr(
        'This Nitter instance asked for a bot check. Solve it here yourself; when results load and the check button lights up, tap it and the app keeps the cookie for this instance.',
      ),
      style: Theme.of(context).textTheme.bodySmall,
    ),
  );
}

/// Amber warning under the drawer profile when the active Pixiv
/// identity failed its availability check (expired session or
/// Pixiv not answering). Guest browsing still works.
class PixivSessionWarning extends StatelessWidget {
  const PixivSessionWarning({super.key});

  @override
  Widget build(BuildContext context) {
    Client? client;
    try {
      client = context.watch<Client?>();
    } on Object catch (_) {
      client = null;
    }
    if (client == null || !isPixivHost(client.identity.host)) {
      return const SizedBox.shrink();
    }
    final Client activeClient = client;
    return ValueListenableBuilder<bool?>(
      valueListenable: activeClient.accounts.pixivAvailable,
      builder: (context, available, child) {
        if (available != false) return const SizedBox.shrink();
        return ValueListenableBuilder<bool>(
          valueListenable: activeClient.accounts.pixivSessionExpired,
          builder: (context, expired, child) {
            final String message = expired
                ? 'Pixiv session expired — R18 and bookmarks need '
                      'sign-in again. Guest browsing still works. '
                      'Tap to sign in.'
                : 'Pixiv did not answer — reads may not load. '
                      'Tap to check the account.';
            return InkWell(
              onTap: () => MenuNavigatorScope.maybeOf(context)?.push(
                MaterialPageRoute(
                  builder: (context) =>
                      IdentityPage(identity: activeClient.identity),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.warning_amber,
                      size: 20,
                      color: Colors.amber[700],
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        message,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// Amber warning under the drawer profile when the active
/// Reddit identity failed its availability check. The message
/// tells the states apart — session missing/expired, bot check,
/// rate limit, guest wall — because each has a different fix.
/// Tapping opens Edit account, where the website session is
/// connected. Guest fallback may still read.
class RedditAvailabilityWarning extends StatelessWidget {
  const RedditAvailabilityWarning({super.key});

  @override
  Widget build(BuildContext context) {
    Client? client;
    try {
      client = context.watch<Client?>();
    } on Object catch (_) {
      client = null;
    }
    if (client == null || !isRedditHost(client.identity.host)) {
      return const SizedBox.shrink();
    }
    final Client activeClient = client;
    return ValueListenableBuilder<bool?>(
      valueListenable: activeClient.accounts.redditAvailable,
      builder: (context, available, child) {
        if (available != false) return const SizedBox.shrink();
        return ValueListenableBuilder<bool>(
          valueListenable: activeClient.accounts.redditSessionExpired,
          builder: (context, expired, child) => ValueListenableBuilder<bool>(
            valueListenable: activeClient.accounts.redditChallenge,
            builder: (context, challenge, child) =>
                ValueListenableBuilder<bool>(
                  valueListenable: activeClient.accounts.redditRateLimited,
                  builder: (context, rateLimited, child) {
                    final bool guest = activeClient.identity.username == null;
                    final String message = expired
                        ? 'Reddit session expired or not connected '
                              '— sign in again on the website. '
                              'Guest browsing may still work. '
                              'Tap to sign in.'
                        : challenge
                        ? 'Reddit answered with a bot check — '
                              'sign in on the website or wait '
                              'and try again. Tap to check '
                              'the account.'
                        : rateLimited
                        ? 'Reddit rate-limited the check — '
                              'wait a bit and try again.'
                        : guest
                        ? 'Reddit blocked guest reading on '
                              'this connection — sign in on '
                              'the website or try another '
                              'connection. Tap to sign in.'
                        : 'Reddit did not answer — reads may '
                              'not load. Tap to check the '
                              'account.';
                    return InkWell(
                      onTap: () => MenuNavigatorScope.maybeOf(context)?.push(
                        MaterialPageRoute(
                          builder: (context) =>
                              IdentityPage(identity: activeClient.identity),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.warning_amber,
                              size: 20,
                              color: Colors.amber[700],
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                message,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
          ),
        );
      },
    );
  }
}

/// The website sign-in page for an identity's host, used by the
/// "Host unavailable" Resolve flow (see [HostUnavailablePage]).
///
/// FurAffinity and Philomena need their full-session capture pages:
/// the generic page only saves Cloudflare cookies, which is not a
/// login on those hosts — FurAffinity's login IS its `a` + `b`
/// cookies, and Philomena likes/votes need the website session
/// (the generic page was what Resolve opened before, so signing in
/// and tapping ✓ saved nothing usable and the host stayed
/// unavailable). Other hosts keep the generic Cloudflare-only page.
/// On desktop the capture runs in the inline WebView (§1074).
Widget hostSessionCapturePage(BuildContext context, Identity identity) {
  if (philomenaDesktopWebView) {
    if (isFurAffinityHost(identity.host)) {
      return FurAffinityDesktopSessionCapturePage(identity: identity);
    }
    if (isPhilomenaHost(identity.host)) {
      return PhilomenaDesktopSessionCapturePage(identity: identity);
    }
    if (isPixivHost(identity.host) ||
        isBoothHost(identity.host) ||
        isFanboxHost(identity.host)) {
      return PixivDesktopSessionCapturePage(
        identity: identity,
        service: isBoothHost(identity.host)
            ? 'booth'
            : isFanboxHost(identity.host)
            ? 'fanbox'
            : 'pixiv',
      );
    }
    // §1135: SoFurry and sisters had no desktop route and
    // fell through to the mobile CookieCapturePage, whose
    // webview_flutter platform is null on PC (null check).
    if (isSoFurryHost(identity.host)) {
      return SoFurryDesktopSessionCapturePage(identity: identity);
    }
    if (isWildDreamHost(identity.host)) {
      return WildDreamDesktopSessionCapturePage(identity: identity);
    }
    if (isInkbunnyHost(identity.host) ||
        isWeasylHost(identity.host) ||
        isItchHost(identity.host) ||
        isDanbooruUploadHost(identity.host) ||
        isFListHost(identity.host) ||
        isItakuHost(identity.host)) {
      return CustomHostDesktopSessionCapturePage(identity: identity);
    }
    if (isRedditHost(identity.host)) {
      return RedditDesktopSessionCapturePage(identity: identity);
    }
    if (isTailspaceHost(identity.host)) {
      return TailspaceDesktopSessionCapturePage(identity: identity);
    }
    if (sourceWebsiteSessionOnly(identity.host) &&
        !isFurAffinityHost(identity.host) &&
        !isPixivHost(identity.host) &&
        !isBoothHost(identity.host) &&
        !isFanboxHost(identity.host) &&
        !isRedditHost(identity.host)) {
      return CustomHostDesktopSessionCapturePage(identity: identity);
    }
    if (isRule34Host(identity.host)) {
      return Rule34DesktopSessionCapturePage(identity: identity);
    }
  }
  if (isFurAffinityHost(identity.host)) {
    return furAffinityWebSessionCapturePage(context, identity);
  }
  if (isPhilomenaHost(identity.host)) {
    return philomenaWebSessionCapturePage(context, identity);
  }
  if (isPixivHost(identity.host) ||
      isBoothHost(identity.host) ||
      isFanboxHost(identity.host)) {
    return pixivWebSessionCapturePage(
      context,
      identity,
      service: isBoothHost(identity.host)
          ? 'booth'
          : isFanboxHost(identity.host)
          ? 'fanbox'
          : 'pixiv',
    );
  }
  // §699: API-key sources also resolve to their website
  // session capture, never the generic Cloudflare page.
  if (isInkbunnyHost(identity.host)) {
    return inkbunnyWebSessionCapturePage(context, identity);
  }
  if (isWeasylHost(identity.host)) {
    return weasylWebSessionCapturePage(context, identity);
  }
  if (isItchHost(identity.host)) {
    return itchWebSessionCapturePage(context, identity);
  }
  if (isDanbooruUploadHost(identity.host)) {
    return customHostWebSessionCapturePage(context, identity);
  }
  if (isRedditHost(identity.host)) {
    return redditWebSessionCapturePage(context, identity);
  }
  if (isTailspaceHost(identity.host)) {
    return tailspaceWebSessionCapturePage(context, identity);
  }
  if (sourceWebsiteSessionOnly(identity.host) &&
      !isFurAffinityHost(identity.host) &&
      !isPixivHost(identity.host) &&
      !isBoothHost(identity.host) &&
      !isFanboxHost(identity.host) &&
      !isRedditHost(identity.host) &&
      !isFListHost(identity.host)) {
    return customHostWebSessionCapturePage(context, identity);
  }
  if (isFListHost(identity.host)) {
    return fListWebSessionCapturePage(context, identity);
  }
  if (isSoFurryHost(identity.host)) {
    return soFurryWebSessionCapturePage(context, identity);
  }
  if (isRule34Host(identity.host)) {
    return rule34WebSessionCapturePage(context, identity);
  }
  return const CookieCapturePage();
}

/// Website session for a signed-in FurAffinity identity, shown on
/// its Edit account page.
///
/// FurAffinity has no API at all: the home feed, search, favorites
/// and profiles are all HTML pages that only exist for a signed-in
/// user, so the website session is the whole login. The session is
/// captured from an in-app WebView where the user signs in on the
/// website for real — the only way past the site's Cloudflare bot
/// challenge — and stored in the identity's headers as a `Cookie`
/// header.

/// The capture page works on this identity whether or not it
/// is the active Gallery source, so the connect button is
/// always offered here.
class FurAffinityWebSessionSection extends StatelessWidget {
  const FurAffinityWebSessionSection({super.key, required this.identity});

  final Identity identity;

  Future<void> disconnect(BuildContext context, Identity shown) async {
    final IdentityClient client = context.read<IdentityClient>();
    final Map<String, String> headers = Map.of(shown.headers ?? {});
    final String? cookie = headers[HttpHeaders.cookieHeader];
    if (cookie == null) return;
    final Map<String, String> cookies = parseCookieHeader(cookie)
      ..removeWhere(
        (name, value) => furAffinitySessionCookieNames.contains(name),
      );
    if (cookies.isEmpty) {
      headers.remove(HttpHeaders.cookieHeader);
      headers.remove(customHostWebStorageSessionHeader);
    } else {
      headers[HttpHeaders.cookieHeader] = cookies.entries
          .map((entry) => '${entry.key}=${entry.value}')
          .join('; ');
    }
    await client.replace(shown.copyWith(headers: headers));
  }

  @override
  Widget build(BuildContext context) {
    return _StoredIdentityBuilder(
      identity: identity,
      builder: (context, shown, refresh) {
        final bool connected = hasFurAffinitySession(shown.headers);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 24),
            Text(
              context.tr('Website session'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              philomenaDesktopWebView
                  ? 'FurAffinity has no API: the home feed, search and '
                        'favorites all need a website session. Tap the '
                        'button below to sign in on the website in a '
                        'inside FluffyHoofs; the app saves the session, so '
                        'it can browse like the website.'
                  : 'FurAffinity has no API: the home feed, search and '
                        'favorites all need a website session. Sign in '
                        'on the website below and the app saves the '
                        'session, so it can browse like the website.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  connected ? Icons.check_circle : Icons.warning_amber,
                  size: 18,
                  color: connected
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.error,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    connected
                        ? 'Website session connected'
                        : 'No website session connected',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            OutlinedButton(
              onPressed: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) => philomenaDesktopWebView
                        ? FurAffinityDesktopSessionCapturePage(identity: shown)
                        : furAffinityWebSessionCapturePage(context, shown),
                  ),
                );
                await refresh();
              },
              child: Text(
                connected
                    ? 'Reconnect website session'
                    : 'Sign in on the website',
              ),
            ),
            if (connected) ...[
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () async {
                  await disconnect(context, shown);
                  await refresh();
                },
                child: Text(context.tr('Disconnect website session')),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// Amber warning shown under the profile in the drawer when the
/// active Twitter identity's Nitter instance did not answer the
/// last availability check: search is dead even though the trends
/// home still loads (FxTwitter is up), so the dot alone would not
/// say why. Twitter/Nitter are not offered for now (2026-12-07),
/// so there is no instance field to change: the warning only
/// explains the failure and names Bluesky as the alternative,
/// while the existing identity and its stored instance stay
/// untouched. Hidden on other hosts, and
/// until the first check has run (or the instance answers again).
class TwitterNitterInstanceWarning extends StatelessWidget {
  const TwitterNitterInstanceWarning({super.key});

  @override
  Widget build(BuildContext context) {
    Client? client;
    try {
      client = context.watch<Client?>();
    } on Object catch (_) {
      client = null;
    }
    if (client == null || !isTwitterHost(client.identity.host)) {
      return const SizedBox.shrink();
    }
    final Client activeClient = client;
    return ValueListenableBuilder<bool?>(
      valueListenable: activeClient.accounts.nitterAvailable,
      builder: (context, nitterAvailable, child) =>
          ValueListenableBuilder<bool?>(
            valueListenable: activeClient.accounts.fxTwitterAvailable,
            builder: (context, fxTwitterAvailable, child) {
              if (nitterAvailable != false && fxTwitterAvailable != false) {
                return const SizedBox.shrink();
              }
              final Identity identity = activeClient.identity;
              final String message = switch ((
                nitterAvailable == false,
                fxTwitterAvailable == false,
              )) {
                (true, true) =>
                  'Nitter search and FxTwitter did not answer — '
                      'Twitter reads may not load. Bluesky is '
                      'the offered alternative.',
                (true, false) =>
                  'No Nitter instance answered search — search '
                      'will not load. Bluesky is the offered '
                      'alternative.',
                _ =>
                  'FxTwitter did not answer — profiles, tweets '
                      'and trends may not load. Search is checked '
                      'separately.',
              };
              return InkWell(
                onTap: () => MenuNavigatorScope.maybeOf(context)?.push(
                  MaterialPageRoute(
                    builder: (context) => IdentityPage(identity: identity),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.warning_amber,
                        size: 20,
                        color: Colors.amber[700],
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          message,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
    );
  }
}

/// Amber warning shown under the profile in the drawer when the
/// active FurAffinity identity has no website session: without one
/// nothing loads at all (FurAffinity has no guest browsing).
/// Tapping it opens the website sign-in. Hidden on other hosts,
/// for anonymous (Guest) identities, and once the session is
/// connected.
class FurAffinityWebSessionWarning extends StatelessWidget {
  const FurAffinityWebSessionWarning({super.key});

  @override
  Widget build(BuildContext context) {
    final Identity identity = context.watch<IdentityClient>().identity;
    if (!isFurAffinityHost(identity.host)) return const SizedBox.shrink();
    if (identity.username == null) {
      return const SizedBox.shrink();
    }
    if (hasFurAffinitySession(identity.headers)) {
      return const SizedBox.shrink();
    }
    final String host = linkToDisplay(identity.host);
    return InkWell(
      onTap: () => MenuNavigatorScope.maybeOf(context)?.push(
        MaterialPageRoute(
          builder: (context) => philomenaDesktopWebView
              ? FurAffinityDesktopSessionCapturePage(identity: identity)
              : furAffinityWebSessionCapturePage(context, identity),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Icon(Icons.warning_amber, size: 20, color: Colors.amber[700]),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                context.tr(
                  'No website session — sign in to browse FurAffinity. Tap to sign in on $host.',
                ),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Amber warning shown under the profile in the drawer when the
/// active Philomena identity has no website session: likes and votes
/// cannot sync without one. Tapping it opens the website sign-in.
/// Hidden on other hosts, for anonymous (Guest) identities (which
/// need an API key first), and once the session is connected.
class PhilomenaWebSessionWarning extends StatelessWidget {
  const PhilomenaWebSessionWarning({super.key});

  @override
  Widget build(BuildContext context) {
    final Identity identity = context.watch<IdentityClient>().identity;
    if (!isPhilomenaHost(identity.host)) return const SizedBox.shrink();
    if (philomenaApiKey(identity.headers) == null) {
      return const SizedBox.shrink();
    }
    if (hasPhilomenaWebSession(identity.headers)) {
      return const SizedBox.shrink();
    }
    final String host = linkToDisplay(identity.host);
    return InkWell(
      onTap: () => MenuNavigatorScope.maybeOf(context)?.push(
        MaterialPageRoute(
          builder: (context) => philomenaDesktopWebView
              ? PhilomenaDesktopSessionCapturePage(identity: identity)
              : philomenaWebSessionCapturePage(context, identity),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Icon(Icons.warning_amber, size: 20, color: Colors.amber[700]),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                context.tr(
                  'No website session — likes won\'t sync. Tap to sign in on $host.',
                ),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The WebView page that captures a manually added Custom
/// Host website session. Sign-in starts on the site's home
/// page (login paths are not guessed); the user signs in on
/// the site itself and taps the lit check to save. Nothing
/// auto-saves or auto-closes, and no password is entered in
/// the app.
CookieCapturePage customHostWebSessionCapturePage(
  BuildContext context,
  Identity identity,
) {
  // §680: website-session presets that are not Custom
  // Hosts (PawPalz, Hanime, Sheezy, Tumblr, Newgrounds)
  // reach this page too; the old `!` crashed Sign in
  // with a Null check on PawPalz. Fall back to the
  // identity's own host/name, embedded and manual.
  final CustomHostSource? source = customHostGallerySourceForHost(
    identity.host,
  );
  final String sourceName =
      source?.name ?? customHostDisplayName(identity.host);
  final String sourceBase = source?.baseUrl ?? normalizeHostUrl(identity.host);
  final bool ehentai = isEhentaiFamilyHost(identity.host);
  // §278: a JSON gallery with likes declares its login page.
  final String loginUrl =
      JsonGallerySpecs.instance.forHost(identity.host)?.loginUrl ?? '';
  return CookieCapturePage(
    title: Text('Sign in on $sourceName'),
    initialUrl: ehentai
        ? ehentaiCaptureInitialUrl()
        : loginUrl.isNotEmpty
        ? loginUrl
        : '$sourceBase/',
    captureAllCookies: true,
    useDefaultUserAgent: true,
    sessionCookieNames: const {},
    expectedUsername: identity.username,
    targetIdentity: identity,
    navigationShortcuts: ehentai
        ? [
            (label: context.tr('Sign in'), url: ehentaiLoginUrl),
            (label: context.tr('Home'), url: '$sourceBase/'),
          ]
        : const [],
    instructions: Text(
      ehentai
          ? 'Sign in on the E-Hentai forum itself (no '
                'password is entered in the app), then tap '
                'Home above. ExHentai also needs an account '
                'approved for ExHentai access. When the '
                'check button lights up, tap it to save the '
                'session; cookies stay on this host only. '
                'Nothing saves itself.'
          : source?.id == CustomHostSourceId.furTrack
          ? 'Tap the profile icon at the top right of '
                'FurTrack and choose Log In. When the check '
                'button lights up, tap it to save the session. '
                'Guest browsing keeps working without it.'
          : 'Sign in on $sourceName itself (solve the bot '
                'check if it appears). When the check button '
                'lights up, tap it to save the session. Guest '
                'browsing keeps working without it.',
      style: Theme.of(context).textTheme.bodySmall,
    ),
  );
}

/// SoFurry website-session complement capture: manual save,
/// check opaque until login proof + expected account match.
CookieCapturePage soFurryWebSessionCapturePage(
  BuildContext context,
  Identity identity,
) {
  final String? expected =
      soFurrySessionFromHeaders(identity.headers)?.username ??
      identity.username;
  return CookieCapturePage(
    title: Text(context.tr('Sign in on SoFurry')),
    initialUrl: 'https://sofurry.com/',
    captureAllCookies: true,
    useDefaultUserAgent: true,
    sessionCookieNames: const {},
    expectedUsername: expected,
    targetIdentity: identity,
    instructions: Text(
      context.tr(
            'Optional complement to PAT/OAuth for Adult content and likes. Sign in as',
          ) +
          ' ${expected ?? context.tr('your SoFurry account')} ' +
          context.tr(
            'itself; when the check button lights up, tap it to save. Nothing saves itself.',
          ),
      style: Theme.of(context).textTheme.bodySmall,
    ),
  );
}

final Set<int> _soFurryAutoSessionAttempted = {};

/// Opens the SoFurry website-session capture automatically
/// once per identity/run when a like/Adult action needs it.
/// Saving inside stays manual.
Future<bool> maybeOpenSoFurryWebsiteSession(
  BuildContext context,
  Identity identity,
) async {
  if (hasSoFurryWebsiteSession(identity.headers)) return false;
  if (!_soFurryAutoSessionAttempted.add(identity.id)) return false;
  await Navigator.of(context).push(
    MaterialPageRoute(
      builder: (context) => hostSessionCapturePage(context, identity),
    ),
  );
  return true;
}

/// F-List website session capture: sign in on f-list.net
/// itself; cookies are stored only for that host and saving
/// stays manual (check lights up when ready).
CookieCapturePage fListWebSessionCapturePage(
  BuildContext context,
  Identity identity,
) {
  return CookieCapturePage(
    title: Text(context.tr('Sign in on F-List')),
    initialUrl: 'https://www.f-list.net/',
    captureAllCookies: true,
    useDefaultUserAgent: true,
    sessionCookieNames: const {},
    expectedUsername: identity.username,
    targetIdentity: identity,
    instructions: Text(
      context.tr(
        'Sign in on F-List itself. When the check button lights up, tap it to save the session for character search. Import by public profile link works without it.',
      ),
      style: Theme.of(context).textTheme.bodySmall,
    ),
  );
}

/// Website session for a manually added Custom Host identity,
/// shown on its Edit account page. Guest is a complete setup;
/// the session only unlocks account/mature content the site
/// itself gates behind sign-in.
class CustomHostWebSessionSection extends StatelessWidget {
  const CustomHostWebSessionSection({super.key, required this.identity});

  final Identity identity;

  Future<void> disconnect(BuildContext context, Identity shown) async {
    final IdentityClient client = context.read<IdentityClient>();
    final Map<String, String> headers = Map.of(shown.headers ?? {});
    headers.remove(HttpHeaders.cookieHeader);
    headers.remove(customHostWebStorageSessionHeader);
    await client.replace(shown.copyWith(headers: headers));
  }

  @override
  Widget build(BuildContext context) {
    return _StoredIdentityBuilder(
      identity: identity,
      builder: (context, shown, refresh) {
        final bool connected = isFListHost(shown.host)
            ? hasFListSession(shown.headers)
            : hasCustomHostSession(shown.headers);
        final bool guest = shown.username == null;
        final String name = isFListHost(shown.host)
            ? 'F-List'
            : customHostDisplayName(shown.host);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 24),
            Text(
              context.tr('Website session'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              guest
                  ? 'Guest browsing reads public content on $name. '
                        'Sign in above first, then connect the '
                        'website session for account/mature content '
                        'the site gates behind sign-in.'
                  : sourceOffersApiKeyField(shown.host)
                  ? 'Sign-in in the app is your username + API '
                        'key, never your password. You can also '
                        'connect the website session here: sign '
                        'in on the website itself and tap the '
                        'checkmark to save it.'
                  : '$name has no API key in the app: account and '
                        'mature content need a website session. '
                        'Sign in on the website and the app saves '
                        'the session; reading stays read-only.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  connected || guest ? Icons.check_circle : Icons.warning_amber,
                  size: 18,
                  color: connected || guest
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.error,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    connected
                        ? 'Website session connected'
                        : guest
                        ? 'Guest — public content only'
                        : 'No website session connected',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (!guest) ...[
              OutlinedButton(
                onPressed: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) => philomenaDesktopWebView
                          ? isTailspaceHost(shown.host)
                                ? TailspaceDesktopSessionCapturePage(
                                    identity: shown,
                                  )
                                : CustomHostDesktopSessionCapturePage(
                                    identity: shown,
                                  )
                          : isTailspaceHost(shown.host)
                          ? tailspaceWebSessionCapturePage(context, shown)
                          : isFListHost(shown.host)
                          ? fListWebSessionCapturePage(context, shown)
                          : customHostWebSessionCapturePage(context, shown),
                    ),
                  );
                  await refresh();
                },
                child: Text(
                  connected
                      ? 'Reconnect website session'
                      : 'Sign in on the website',
                ),
              ),
              if (connected) ...[
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: () async {
                    await disconnect(context, shown);
                    await refresh();
                  },
                  child: Text(context.tr('Disconnect website session')),
                ),
              ],
            ],
          ],
        );
      },
    );
  }
}

/// Rule34 capture (§686/§687): opens Kurosearch Account
/// only. Check lights on the complete API pair; only the
/// manual tap saves.
CookieCapturePage rule34WebSessionCapturePage(
  BuildContext context,
  Identity identity,
) {
  return CookieCapturePage(
    title: Text(context.tr('Sign in on Rule34 (Kurosearch)')),
    initialUrl: rule34LoginUrl,
    captureAllCookies: true,
    useDefaultUserAgent: true,
    sessionCookieNames: {},
    targetIdentity: identity,
    navigationShortcuts: [
      (label: context.tr('Account'), url: rule34KurosearchAccountUrl),
      (label: context.tr('Favourites'), url: rule34KurosearchFavouritesUrl),
    ],
    instructions: Text(
      context.tr(
        'Save your user_id + api_key on Kurosearch Account, or enter the pair manually below. Favourites stay local in the app, like Kurosearch favourites. Tap the lit check to save. Nothing is saved automatically.',
      ),
      style: Theme.of(context).textTheme.bodySmall,
    ),
  );
}

/// Credentials for a Rule34 identity (§686/§687).
/// Connected means the reading pair is stored;
/// disconnecting clears it. Favourites are local.
class Rule34WebSessionSection extends StatelessWidget {
  const Rule34WebSessionSection({super.key, required this.identity});

  final Identity identity;

  Future<void> disconnect(BuildContext context, Identity shown) async {
    final IdentityClient client = context.read<IdentityClient>();
    final Map<String, String> headers = Map.of(shown.headers ?? {});
    headers.remove(HttpHeaders.cookieHeader);
    headers.remove(rule34ApiKeyHeader);
    await client.replace(shown.copyWith(headers: headers));
  }

  @override
  Widget build(BuildContext context) {
    return _StoredIdentityBuilder(
      identity: identity,
      builder: (context, shown, refresh) {
        final bool hasPair =
            shown.username != null &&
            (shown.headers?[rule34ApiKeyHeader]?.isNotEmpty ?? false);
        final bool connected = hasPair;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 24),
            Text(
              context.tr('Website session'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              context.tr(
                'Kurosearch only: save your user_id + api_key from Kurosearch Account or paste the pair above. Favourites stay local in the app, like Kurosearch favourites.',
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  connected ? Icons.check_circle : Icons.warning_amber,
                  size: 18,
                  color: connected
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.error,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    connected
                        ? 'Rule34 saved: reading pair '
                              '(user_id ${shown.username})'
                        : 'No Rule34 credentials saved yet',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) => philomenaDesktopWebView
                        ? Rule34DesktopSessionCapturePage(identity: shown)
                        : rule34WebSessionCapturePage(context, shown),
                  ),
                );
                await refresh();
              },
              child: Text(
                connected
                    ? 'Reconnect website session'
                    : 'Sign in on Kurosearch',
              ),
            ),
            if (connected) ...[
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () async {
                  await disconnect(context, shown);
                  await refresh();
                },
                child: Text(context.tr('Disconnect and remove credentials')),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// The WebView page that captures a WildDream website
/// session. §504: capture starts on the www home (opening
/// `link.wilddream.net/wdlogin` cold answers 500) and the
/// user taps the site's own "Log in or Register"; saving
/// stays manual — the check stays opaque until the
/// signed-in nav's logout entry proves the login (see
/// [wildDreamCaptureSessionReady]) — and nothing auto-saves
/// or auto-closes. Guest browsing is complete without it;
/// the session only unlocks favorites.
CookieCapturePage wildDreamWebSessionCapturePage(
  BuildContext context,
  Identity identity,
) {
  return CookieCapturePage(
    title: Text(context.tr('Sign in on WildDream')),
    initialUrl: wildDreamHomeUrl,
    captureAllCookies: true,
    useDefaultUserAgent: true,
    sessionCookieNames: const {},
    expectedUsername: identity.username,
    targetIdentity: identity,
    navigationShortcuts: const [
      (label: 'WildDream Home', url: wildDreamHomeUrl),
      (label: 'Log in', url: wildDreamLoginUrl),
    ],
    instructions: Text(
      context.tr(
        'Tap Log in or Register on WildDream itself and sign in there. When the check button lights up, tap it to save the session for favorites. Guest browsing keeps working without it.',
      ),
      style: Theme.of(context).textTheme.bodySmall,
    ),
  );
}

/// Website session for a WildDream identity, shown on its
/// Edit account page. Guest is a complete setup; the session
/// only unlocks favorites (reading them and the heart).
/// Disconnecting clears the stored cookies; switching the
/// form to Guest and saving does the same.
class WildDreamWebSessionSection extends StatelessWidget {
  const WildDreamWebSessionSection({super.key, required this.identity});

  final Identity identity;

  Future<void> disconnect(BuildContext context, Identity shown) async {
    final IdentityClient client = context.read<IdentityClient>();
    final Map<String, String> headers = Map.of(shown.headers ?? {});
    headers.remove(HttpHeaders.cookieHeader);
    headers.remove(customHostWebStorageSessionHeader);
    await client.replace(shown.copyWith(headers: headers));
  }

  @override
  Widget build(BuildContext context) {
    return _StoredIdentityBuilder(
      identity: identity,
      builder: (context, shown, refresh) {
        final bool connected = hasWildDreamSession(shown.headers);
        final bool guest = shown.username == null;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 24),
            Text(
              context.tr('Website session'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              guest
                  ? 'Guest browsing reads public content on '
                        'WildDream. Sign in above first, then '
                        'connect the website session for '
                        'favorites.'
                  : 'WildDream has no API key in the app: '
                        'favorites need a website session. Sign '
                        'in on the website and the app saves the '
                        'session; it only ever travels to '
                        'www.wilddream.net.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  connected || guest ? Icons.check_circle : Icons.warning_amber,
                  size: 18,
                  color: connected || guest
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.error,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    connected
                        ? 'Website session connected'
                        : guest
                        ? 'Guest — public content only'
                        : 'No website session connected',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (!guest) ...[
              OutlinedButton(
                onPressed: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) => philomenaDesktopWebView
                          ? WildDreamDesktopSessionCapturePage(identity: shown)
                          : wildDreamWebSessionCapturePage(context, shown),
                    ),
                  );
                  await refresh();
                },
                child: Text(
                  connected
                      ? 'Reconnect website session'
                      : 'Sign in on the website',
                ),
              ),
              if (connected) ...[
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: () async {
                    await disconnect(context, shown);
                    await refresh();
                  },
                  child: Text(context.tr('Disconnect website session')),
                ),
              ],
            ],
          ],
        );
      },
    );
  }
}

/// Itch website-session capture (§287): sign in on
/// itch.io itself; manual checkmark save, guest complete.
CookieCapturePage itchWebSessionCapturePage(
  BuildContext context,
  Identity identity,
) {
  return CookieCapturePage(
    title: Text(context.tr('Sign in on itch.io')),
    initialUrl: itchLoginUrl,
    captureAllCookies: true,
    useDefaultUserAgent: true,
    sessionCookieNames: const {},
    expectedUsername: identity.username,
    targetIdentity: identity,
    instructions: Text(
      context.tr(
        'Sign in on Itch itself. When the check button lights up, tap it to save the session for account/mature content. Guest browsing keeps working without it; nothing saves itself.',
      ),
      style: Theme.of(context).textTheme.bodySmall,
    ),
  );
}

class ItchWebSessionSection extends StatelessWidget {
  const ItchWebSessionSection({super.key, required this.identity});

  final Identity identity;

  Future<void> disconnect(BuildContext context, Identity shown) async {
    final IdentityClient client = context.read<IdentityClient>();
    final Map<String, String> headers = Map.of(shown.headers ?? {});
    headers.remove(HttpHeaders.cookieHeader);
    headers.remove(customHostWebStorageSessionHeader);
    await client.replace(shown.copyWith(headers: headers));
  }

  @override
  Widget build(BuildContext context) {
    return _StoredIdentityBuilder(
      identity: identity,
      builder: (context, shown, refresh) {
        final bool connected = hasItchSession(shown.headers);
        final bool guest = shown.username == null;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 24),
            Text(
              context.tr('Website session'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              guest
                  ? 'Guest browsing reads public content on '
                        'Itch. Sign in above first, then '
                        'connect the website session for '
                        'follows/feed.'
                  : 'Collections/favorites sync with your '
                        'API key above; follows/feed have no '
                        'API endpoint and need the website '
                        'session. Sign in on the website and '
                        'the app saves the session; it only '
                        'ever travels to itch.io.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  connected || guest ? Icons.check_circle : Icons.warning_amber,
                  size: 18,
                  color: connected || guest
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.error,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    connected
                        ? 'Website session connected'
                        : guest
                        ? 'Guest — public content only'
                        : 'No website session connected',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (!guest) ...[
              OutlinedButton(
                onPressed: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) =>
                          hostSessionCapturePage(context, shown),
                    ),
                  );
                  await refresh();
                },
                child: Text(
                  connected
                      ? 'Reconnect website session'
                      : 'Sign in on the website',
                ),
              ),
              if (connected) ...[
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: () async {
                    await disconnect(context, shown);
                    await refresh();
                  },
                  child: Text(context.tr('Disconnect website session')),
                ),
              ],
            ],
          ],
        );
      },
    );
  }
}

/// Itaku website-session capture (§287): sign in on
/// itaku.ee itself; manual checkmark save, guest complete.
CookieCapturePage itakuWebSessionCapturePage(
  BuildContext context,
  Identity identity,
) {
  return CookieCapturePage(
    title: Text(context.tr('Sign in on Itaku')),
    initialUrl: itakuLoginUrl,
    captureAllCookies: true,
    useDefaultUserAgent: true,
    sessionCookieNames: const {},
    expectedUsername: identity.username,
    targetIdentity: identity,
    instructions: Text(
      context.tr(
        'Sign in on Itaku itself. When the check button lights up, tap it to save the session for account/mature content. Guest browsing keeps working without it; nothing saves itself.',
      ),
      style: Theme.of(context).textTheme.bodySmall,
    ),
  );
}

class ItakuWebSessionSection extends StatelessWidget {
  const ItakuWebSessionSection({super.key, required this.identity});

  final Identity identity;

  Future<void> disconnect(BuildContext context, Identity shown) async {
    final IdentityClient client = context.read<IdentityClient>();
    final Map<String, String> headers = Map.of(shown.headers ?? {});
    headers.remove(HttpHeaders.cookieHeader);
    headers.remove(customHostWebStorageSessionHeader);
    await client.replace(shown.copyWith(headers: headers));
  }

  @override
  Widget build(BuildContext context) {
    return _StoredIdentityBuilder(
      identity: identity,
      builder: (context, shown, refresh) {
        final bool connected = hasItakuSession(shown.headers);
        final bool guest = shown.username == null;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 24),
            Text(
              context.tr('Website session'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              guest
                  ? 'Guest browsing reads public content on '
                        'Itaku. Sign in above first, then '
                        'connect the website session for '
                        'account/mature content.'
                  : 'Itaku has no API key in the app: '
                        'account/mature content needs a '
                        'website session. Sign in on the '
                        'website and the app saves the '
                        'session; it only ever travels to '
                        'itaku.ee. Reading stays read-only.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  connected || guest ? Icons.check_circle : Icons.warning_amber,
                  size: 18,
                  color: connected || guest
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.error,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    connected
                        ? 'Website session connected'
                        : guest
                        ? 'Guest — public content only'
                        : 'No website session connected',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (!guest) ...[
              OutlinedButton(
                onPressed: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) =>
                          hostSessionCapturePage(context, shown),
                    ),
                  );
                  await refresh();
                },
                child: Text(
                  connected
                      ? 'Reconnect website session'
                      : 'Sign in on the website',
                ),
              ),
              if (connected) ...[
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: () async {
                    await disconnect(context, shown);
                    await refresh();
                  },
                  child: Text(context.tr('Disconnect website session')),
                ),
              ],
            ],
          ],
        );
      },
    );
  }
}

/// Weasyl website-session capture (§287): sign in on
/// weasyl.ee itself; manual checkmark save, guest complete.
CookieCapturePage weasylWebSessionCapturePage(
  BuildContext context,
  Identity identity,
) {
  return CookieCapturePage(
    title: Text(context.tr('Sign in on Weasyl')),
    initialUrl: weasylLoginUrl,
    captureAllCookies: true,
    useDefaultUserAgent: true,
    sessionCookieNames: const {},
    expectedUsername: identity.username,
    targetIdentity: identity,
    instructions: Text(
      context.tr(
        'Sign in on Weasyl itself. When the check button lights up, tap it to save the session for Follow/Follows. Guest browsing keeps working without it; nothing saves itself.',
      ),
      style: Theme.of(context).textTheme.bodySmall,
    ),
  );
}

class WeasylWebSessionSection extends StatelessWidget {
  const WeasylWebSessionSection({super.key, required this.identity});

  final Identity identity;

  Future<void> disconnect(BuildContext context, Identity shown) async {
    final IdentityClient client = context.read<IdentityClient>();
    final Map<String, String> headers = Map.of(shown.headers ?? {});
    headers.remove(HttpHeaders.cookieHeader);
    headers.remove(customHostWebStorageSessionHeader);
    await client.replace(shown.copyWith(headers: headers));
  }

  @override
  Widget build(BuildContext context) {
    return _StoredIdentityBuilder(
      identity: identity,
      builder: (context, shown, refresh) {
        final bool connected = hasWeasylSession(shown.headers);
        final bool guest = shown.username == null;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 24),
            Text(
              context.tr('Website session'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              guest
                  ? 'Guest browsing reads public content on '
                        'Weasyl. Sign in above first, then '
                        'connect the website session for '
                        'Follow/Follows.'
                  : 'Weasyl has no API key in the app: '
                        'Follow/Follows needs a '
                        'website session. Sign in on the '
                        'website and the app saves the '
                        'session; it only ever travels to '
                        'weasyl.ee. Reading stays read-only.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  connected || guest ? Icons.check_circle : Icons.warning_amber,
                  size: 18,
                  color: connected || guest
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.error,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    connected
                        ? 'Website session connected'
                        : guest
                        ? 'Guest — public content only'
                        : 'No website session connected',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (!guest) ...[
              OutlinedButton(
                onPressed: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) =>
                          hostSessionCapturePage(context, shown),
                    ),
                  );
                  await refresh();
                },
                child: Text(
                  connected
                      ? 'Reconnect website session'
                      : 'Sign in on the website',
                ),
              ),
              if (connected) ...[
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: () async {
                    await disconnect(context, shown);
                    await refresh();
                  },
                  child: Text(context.tr('Disconnect website session')),
                ),
              ],
            ],
          ],
        );
      },
    );
  }
}

/// Inkbunny website-session capture (§335): sign in on
/// inkbunny.net itself; manual checkmark save, guest and
/// API-key reading keep working without it.
CookieCapturePage inkbunnyWebSessionCapturePage(
  BuildContext context,
  Identity identity,
) {
  return CookieCapturePage(
    title: Text(context.tr('Sign in on Inkbunny')),
    // §1166: seeded home when a session is stored.
    initialUrl: inkbunnyCaptureInitialUrl(
      hasStoredSession: hasStoredWebsiteSession(identity),
    ),
    captureAllCookies: true,
    useDefaultUserAgent: true,
    sessionCookieNames: const {},
    expectedUsername: identity.username,
    targetIdentity: identity,
    instructions: Text(
      context.tr(
        'Sign in on Inkbunny itself. When the check button lights up, tap it to save the session for Follow, Follows and favorites. Guest/password sign-in browsing keeps working without it; nothing saves itself.',
      ),
      style: Theme.of(context).textTheme.bodySmall,
    ),
  );
}

class InkbunnyWebSessionSection extends StatelessWidget {
  const InkbunnyWebSessionSection({super.key, required this.identity});

  final Identity identity;

  Future<void> disconnect(BuildContext context, Identity shown) async {
    final IdentityClient client = context.read<IdentityClient>();
    final Map<String, String> headers = Map.of(shown.headers ?? {});
    headers.remove(HttpHeaders.cookieHeader);
    headers.remove(customHostWebStorageSessionHeader);
    await client.replace(shown.copyWith(headers: headers));
  }

  @override
  Widget build(BuildContext context) {
    return _StoredIdentityBuilder(
      identity: identity,
      builder: (context, shown, refresh) {
        final bool connected = hasInkbunnySession(shown.headers);
        final bool guest = shown.username == null;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 24),
            Text(
              context.tr('Website session'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              guest
                  ? 'Guest browsing reads public content on '
                        'Inkbunny. Sign in above first, then '
                        'connect the website session for '
                        'Follow/Follows/favorites.'
                  : 'Follow, Follows and favorites are website '
                        'actions on Inkbunny: sign in on the '
                        'website and save the session with the '
                        'checkmark; it only ever travels to '
                        'inkbunny.net. Post Updates uses your '
                        'API key sign-in.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  connected || guest ? Icons.check_circle : Icons.warning_amber,
                  size: 18,
                  color: connected || guest
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.error,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    connected
                        ? 'Website session connected'
                        : guest
                        ? 'Guest — public content only'
                        : 'No website session connected',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (!guest) ...[
              OutlinedButton(
                onPressed: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) =>
                          hostSessionCapturePage(context, shown),
                    ),
                  );
                  await refresh();
                },
                child: Text(
                  connected
                      ? 'Reconnect website session'
                      : 'Sign in on the website',
                ),
              ),
              if (connected) ...[
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: () async {
                    await disconnect(context, shown);
                    await refresh();
                  },
                  child: Text(context.tr('Disconnect website session')),
                ),
              ],
            ],
          ],
        );
      },
    );
  }
}

/// Bluesky session status on the Edit account page: guest,
/// connected as a handle, or expired waiting for re-login.
/// Disconnect is the form's Guest + Save (the logout pattern);
/// this section only reports state so the form never goes stale.
class BlueskySessionSection extends StatelessWidget {
  const BlueskySessionSection({super.key, required this.identity});

  final Identity identity;

  @override
  Widget build(BuildContext context) {
    return _StoredIdentityBuilder(
      identity: identity,
      builder: (context, shown, refresh) {
        final BlueskySession? session = blueskySessionFromHeaders(
          shown.headers,
        );
        final bool guest = shown.username == null;
        final String status = guest
            ? 'Guest — public reads only. Sign in above to search and like.'
            : session != null
            ? 'Signed in as @${session.handle}'
            : 'Session expired — sign in again above with an app '
                  'password. Guest browsing still works.';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 24),
            Text(
              context.tr('Bluesky session'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  session != null || guest
                      ? Icons.check_circle
                      : Icons.warning_amber,
                  size: 18,
                  color: session != null || guest
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.error,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    status,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              context.tr(
                'To disconnect, switch the form above to Guest and save. Post ratings come from content labels and are approximate.',
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        );
      },
    );
  }
}

/// Amber warning under the drawer profile when the active Bluesky
/// identity failed its availability check: an expired session
/// (search/likes dead, guest reads fine) or the API not
/// answering. Tapping opens Edit account for re-login.
class BlueskySessionWarning extends StatelessWidget {
  const BlueskySessionWarning({super.key});

  @override
  Widget build(BuildContext context) {
    Client? client;
    try {
      client = context.watch<Client?>();
    } on Object catch (_) {
      client = null;
    }
    if (client == null || !isBlueskyHost(client.identity.host)) {
      return const SizedBox.shrink();
    }
    final Client activeClient = client;
    return ValueListenableBuilder<bool?>(
      valueListenable: activeClient.accounts.blueskyAvailable,
      builder: (context, available, child) {
        if (available != false) return const SizedBox.shrink();
        return ValueListenableBuilder<bool>(
          valueListenable: activeClient.accounts.blueskySessionExpired,
          builder: (context, expired, child) {
            final String message = expired
                ? 'Bluesky session expired — search and likes need '
                      'sign-in again. Guest browsing still works. '
                      'Tap to sign in.'
                : 'Bluesky did not answer — reads may not load. '
                      'Tap to check the account.';
            return InkWell(
              onTap: () => MenuNavigatorScope.maybeOf(context)?.push(
                MaterialPageRoute(
                  builder: (context) =>
                      IdentityPage(identity: activeClient.identity),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.warning_amber,
                      size: 20,
                      color: Colors.amber[700],
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        message,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// §354 OAuth for a Dev Tools JSON source: public client
/// + PKCE S256, redirect fluffyhoof://oauth/custom/<host>,
/// no client secret anywhere. Tokens store only on this
/// device's identity; the spec export never carries them.
Future<void> connectJsonGalleryOAuth(
  BuildContext context, {
  required Identity identity,
}) async {
  final JsonGallerySpec? spec = jsonGallerySpecForHost(identity.host);
  if (spec == null || !spec.authOAuth) {
    throw StateError('This source does not declare OAuth in Dev Tools.');
  }
  final IdentityClient identities = context.read<IdentityClient>();
  final pkce = jsonGalleryOAuthPkce();
  final Uri? callback = await showOAuthWebView(
    context,
    title: 'Sign in with ${spec.name}',
    authorizeUri: jsonGalleryOAuthAuthorizeUri(
      spec,
      state: pkce.state,
      challenge: pkce.challenge,
    ),
    isCallback: (uri) => isJsonGalleryOAuthCallback(spec, uri),
  );
  if (callback == null) {
    throw StateError('${spec.name} OAuth sign-in was cancelled.');
  }
  if (callback.queryParameters['state'] != pkce.state) {
    throw StateError(
      '${spec.name} OAuth callback did not match this '
      'sign-in attempt; nothing was saved.',
    );
  }
  final String code = callback.queryParameters['code'] ?? '';
  if (code.isEmpty) {
    throw StateError(
      '${spec.name} OAuth did not return a code; check '
      'the client ID, scopes and redirect '
      '${spec.oauthRedirectUri}.',
    );
  }
  final Dio dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 30),
      sendTimeout: const Duration(seconds: 30),
      receiveTimeout: const Duration(seconds: 30),
    ),
  );
  final result = await jsonGalleryOAuthExchange(
    dio,
    spec,
    code: code,
    verifier: pkce.verifier,
  );
  String? username = result.username ?? identity.username;
  if (spec.oauthUserinfoUrl.isNotEmpty) {
    try {
      final JsonGalleryAuth auth = jsonGalleryAuthFor(spec, {
        ...?identity.headers,
        ...result.headers,
      });
      final Response info = await dio.get(
        auth.applyToUrl(spec.oauthUserinfoUrl),
        options: Options(
          responseType: ResponseType.plain,
          headers: {'Accept': 'application/json', ...auth.headers},
          validateStatus: (s) => s != null && s < 500,
        ),
      );
      final Object? decoded = jsonDecode('${info.data ?? ''}');
      if (decoded is Map) {
        for (final String key in const [
          'username',
          'name',
          'login',
          'handle',
        ]) {
          final String value = '${decoded[key] ?? ''}'.trim();
          if (value.isNotEmpty) {
            username = value;
            break;
          }
        }
      }
    } on Object {
      // Userinfo is optional; the typed username stands.
    }
  }
  final Map<String, String> headers = {...?identity.headers}
    ..remove(jsonGalleryOAuthAccessHeader)
    ..remove(jsonGalleryOAuthRefreshHeader)
    ..remove(jsonGalleryOAuthExpiryHeader)
    ..addAll(result.headers);
  await identities.replace(
    identity.copyWith(username: username, headers: headers),
  );
}

class JsonGalleryOAuthSection extends StatefulWidget {
  const JsonGalleryOAuthSection({super.key, required this.identity});

  final Identity identity;

  @override
  State<JsonGalleryOAuthSection> createState() =>
      _JsonGalleryOAuthSectionState();
}

class _JsonGalleryOAuthSectionState extends State<JsonGalleryOAuthSection> {
  bool _connecting = false;
  String? _error;

  @override
  Widget build(BuildContext context) {
    return _StoredIdentityBuilder(
      identity: widget.identity,
      builder: (context, shown, refresh) {
        final JsonGallerySpec? spec = jsonGallerySpecForHost(shown.host);
        if (spec == null || !spec.authOAuth) {
          return const SizedBox.shrink();
        }
        final bool connected =
            shown.headers?[jsonGalleryOAuthAccessHeader]?.isNotEmpty ?? false;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 24),
            Text(
              '${spec.name} OAuth',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              connected
                  ? 'Signed in with OAuth as ${shown.username}. '
                        'Tokens stay on this device and are '
                        'never exported with the spec.'
                  : 'Sign in with OAuth (public client + PKCE, '
                        'no client secret). Register redirect '
                        '${spec.oauthRedirectUri} on the '
                        'provider. Your password stays on '
                        '${spec.name}\'s page.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _connecting || shown.username == null
                  ? null
                  : () async {
                      setState(() {
                        _connecting = true;
                        _error = null;
                      });
                      try {
                        await connectJsonGalleryOAuth(context, identity: shown);
                        await refresh();
                      } on Object catch (e) {
                        if (mounted) {
                          setState(() => _error = redactError(e));
                        }
                      } finally {
                        if (mounted) {
                          setState(() => _connecting = false);
                        }
                      }
                    },
              child: Text(
                _connecting
                    ? 'Waiting for ${spec.name}…'
                    : connected
                    ? 'Reconnect with OAuth'
                    : 'Sign in with ${spec.name}',
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Runs the DeviantArt OAuth sign-in: opens the authorize page
/// in the in-app WebView (public client + PKCE, no secret; the
/// password is typed on DeviantArt's page and never read by
/// the app), intercepts the
/// `fluffyhoof://oauth/deviantart` callback, exchanges the code
/// and stores the session on [identity] — or creates and
/// activates a new DeviantArt identity when [identity] is null
/// (adding the source). Returns the connected session.
///
/// [scopes] defaults to the read scopes; reconnecting with
/// upload permission passes read + `stash`.
Future<DeviantArtSession> connectDeviantArt(
  BuildContext context, {
  Identity? identity,
  List<String> scopes = deviantArtReadScopes,
  bool activateOnCreate = true,
}) async {
  final IdentityClient identities = context.read<IdentityClient>();
  final flow = DeviantArtOAuthFlow.instance.start(scopes: scopes);
  final Uri? callbackUri = await showOAuthWebView(
    context,
    title: context.tr('Sign in with DeviantArt'),
    authorizeUri: flow.authorizeUri,
    isCallback: isDeviantArtOAuthCallback,
  );
  if (callbackUri == null) {
    DeviantArtOAuthFlow.instance.cancel();
    try {
      await flow.callback;
    } on Object {
      // The cancellation error is replaced by the readable
      // one below; awaiting it here only keeps it handled.
    }
    throw const DeviantArtException('DeviantArt sign-in was cancelled.');
  }
  DeviantArtOAuthFlow.instance.handleCallback(callbackUri);
  final callback = await flow.callback;
  final DeviantArtSessionStore store = DeviantArtSessionStore(
    headers: identity?.headers,
  );
  final DeviantArtApiClient api = DeviantArtApiClient(
    dio: Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 30),
        sendTimeout: const Duration(seconds: 30),
        receiveTimeout: const Duration(seconds: 30),
      ),
    ),
    store: store,
  );
  final DeviantArtSession session = await api.exchangeCode(
    code: callback.code,
    verifier: callback.verifier,
    scopes: callback.scopes,
  );
  final Map<String, String> headers = clearDeviantArtSessionHeaders(
    identity?.headers,
  )..addAll(session.toHeaders());
  if (identity != null) {
    await identities.replace(
      identity.copyWith(username: session.username, headers: headers),
    );
  } else {
    final Identity created = await identities.add(
      IdentityRequest(
        host: 'https://deviantart.com',
        username: session.username,
        headers: headers,
      ),
    );
    if (activateOnCreate) await identities.activate(created.id);
  }
  return session;
}

/// DeviantArt OAuth session status on the Edit account page:
/// guest, connected as a username (with or without the upload
/// scope), or expired waiting for re-login. Sign-in/reconnect
/// runs the in-app OAuth flow; disconnect is the form's
/// Guest + Save (the logout pattern).
class DeviantArtSessionSection extends StatefulWidget {
  const DeviantArtSessionSection({super.key, required this.identity});

  final Identity identity;

  @override
  State<DeviantArtSessionSection> createState() =>
      _DeviantArtSessionSectionState();
}

class _DeviantArtSessionSectionState extends State<DeviantArtSessionSection> {
  bool _connecting = false;
  String? _error;

  Future<void> _connect(Identity shown, List<String> scopes) async {
    setState(() {
      _connecting = true;
      _error = null;
    });
    try {
      await connectDeviantArt(context, identity: shown, scopes: scopes);
    } on Object catch (e) {
      if (mounted) setState(() => _error = redactError(e));
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _StoredIdentityBuilder(
      identity: widget.identity,
      builder: (context, shown, refresh) {
        final DeviantArtSession? session = deviantArtSessionFromHeaders(
          shown.headers,
        );
        final bool guest = shown.username == null;
        final String status = guest
            ? 'Guest — RSS browsing and search only. Sign in for '
                  'galleries, collections, favourites and your '
                  'watched feed.'
            : session != null
            ? 'Signed in as ${session.username}'
                  '${session.canUpload ? ' (upload permission granted)' : ''}'
            : 'Session expired — sign in again. Guest browsing '
                  'still works.';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 24),
            Text(
              context.tr('DeviantArt session'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  session != null || guest
                      ? Icons.check_circle
                      : Icons.warning_amber,
                  size: 18,
                  color: session != null || guest
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.error,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    status,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              context.tr(
                'Sign-in opens DeviantArt inside the app (OAuth; your password stays on DeviantArt\'s page). To disconnect, switch the form above to Guest and save.',
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 12),
            if (session == null)
              FilledButton(
                onPressed: _connecting
                    ? null
                    : () async {
                        await _connect(shown, deviantArtReadScopes);
                        await refresh();
                      },
                child: Text(
                  _connecting
                      ? 'Waiting for DeviantArt…'
                      : 'Sign in with DeviantArt',
                ),
              )
            else if (!session.canUpload)
              OutlinedButton(
                onPressed: _connecting
                    ? null
                    : () async {
                        await _connect(shown, [
                          ...deviantArtReadScopes,
                          deviantArtStashScope,
                        ]);
                        await refresh();
                      },
                child: Text(
                  _connecting
                      ? 'Waiting for DeviantArt…'
                      : 'Reconnect with upload permission',
                ),
              ),
          ],
        );
      },
    );
  }
}

/// §1287 Runs Tumblr OAuth2 with the user's own registered
/// app credentials (entered masked in Edit account, stored
/// only on this device). Authorize opens inside the app;
/// Tumblr redirects to the registered localhost URL, which
/// the WebView intercepts — no server/page exists there and
/// okamiarata.xyz is never used. Website-session cookies in
/// the identity are preserved; only OAuth keys are replaced.
Future<TumblrOAuthSession> connectTumblrOAuth(
  BuildContext context, {
  Identity? identity,
  required String consumerKey,
  required String secretKey,
  String? username,
  bool activateOnCreate = true,
}) async {
  final IdentityClient identities = context.read<IdentityClient>();
  final String state = tumblrOAuthState();
  final Uri? callbackUri = await showOAuthWebView(
    context,
    title: context.tr('Sign in with Tumblr'),
    authorizeUri: tumblrAuthorizeUri(consumerKey: consumerKey, state: state),
    isCallback: isTumblrOAuthCallback,
  );
  if (callbackUri == null) {
    throw const TumblrOAuthException(
      'Tumblr OAuth sign-in was cancelled; nothing was saved.',
    );
  }
  final String? error = callbackUri.queryParameters['error'];
  if (error != null) {
    throw TumblrOAuthException(
      error == 'access_denied'
          ? 'Tumblr OAuth was cancelled on the authorize page.'
          : 'Tumblr OAuth failed ($error); nothing was saved.',
    );
  }
  if (callbackUri.queryParameters['state'] != state) {
    throw const TumblrOAuthException(
      'Tumblr OAuth callback did not match this sign-in '
      'attempt; nothing was saved.',
    );
  }
  final String code = callbackUri.queryParameters['code'] ?? '';
  if (code.isEmpty) {
    throw const TumblrOAuthException(
      'Tumblr OAuth did not return a code; check the '
      'Consumer Key and redirect '
      'http://localhost:3000/oauth/tumblr on your app.',
    );
  }
  final TumblrOAuthApi api = TumblrOAuthApi(
    Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 30),
        sendTimeout: const Duration(seconds: 30),
        receiveTimeout: const Duration(seconds: 30),
      ),
    ),
  );
  final TumblrOAuthSession session = await api.exchangeCode(
    consumerKey: consumerKey,
    secretKey: secretKey,
    code: code,
    username: username ?? identity?.username,
  );
  final Map<String, String> headers = clearTumblrOAuthHeaders(identity?.headers)
    ..addAll(session.toHeaders());
  final String? shownUsername = session.username ?? identity?.username;
  if (identity != null) {
    await identities.replace(
      identity.copyWith(username: shownUsername, headers: headers),
    );
  } else {
    final Identity created = await identities.add(
      IdentityRequest(
        host: 'https://www.tumblr.com',
        username: shownUsername,
        headers: headers,
      ),
    );
    if (activateOnCreate) await identities.activate(created.id);
  }
  return session;
}

/// §1287 Tumblr OAuth status on Edit account. Credentials are
/// entered in the form above; this only reports state.
class TumblrOAuthSection extends StatelessWidget {
  const TumblrOAuthSection({super.key, required this.identity});
  final Identity identity;
  @override
  Widget build(BuildContext context) {
    return _StoredIdentityBuilder(
      identity: identity,
      builder: (context, shown, refresh) {
        final TumblrOAuthSession? session = tumblrOAuthFromHeaders(
          shown.headers,
        );
        final String status = session == null
            ? 'No Tumblr app credentials stored. Enter your '
                  'Consumer Key and Secret Key above and save '
                  'to connect with OAuth; the website session '
                  'keeps working meanwhile.'
            : session.connected
            ? 'Connected with OAuth'
                  '${session.username != null ? ' as ${session.username}' : ''}'
                  '${session.accessTokenExpired ? ' (access token expired; refresh/reconnect on next use)' : ''}.'
            : 'App credentials stored; save above to connect.';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 24),
            Text(
              context.tr('Tumblr OAuth'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(status, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 8),
            Text(
              'Redirect on your Tumblr app: '
              'http://localhost:3000/oauth/tumblr '
              '(intercepted inside the app; no page needed). '
              'Credentials and tokens stay on this device.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => urls.launchUrl(
                  Uri.parse(tumblrOAuthRegisterAppUrl),
                  mode: urls.LaunchMode.externalApplication,
                ),
                icon: const Icon(Icons.open_in_browser),
                label: Text(
                  context.tr(
                    'Register your Tumblr app '
                    '(tumblr.com/oauth/apps)',
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Runs the SoFurry OAuth mode: opens the authorize page in
/// the in-app WebView (public app id + PKCE S256; the password
/// is typed on SoFurry's page and never read by the app),
/// intercepts the `fluffyhoof://oauth/sofurry` callback and
/// exchanges the code with the optional locally entered
/// [clientSecret] (`client_secret_post`). When
/// [clientSecretProvided] is false the stored secret is kept;
/// a provided blank clears it. No PAT is used or kept in this
/// mode. Stores the session on [identity], or creates and
/// activates a new SoFurry identity when [identity] is null.
Future<SoFurrySession> connectSoFurry(
  BuildContext context, {
  Identity? identity,
  String? clientSecret,
  bool clientSecretProvided = false,
  bool activateOnCreate = true,
}) async {
  final IdentityClient identities = context.read<IdentityClient>();
  final flow = SoFurryOAuthFlow.instance.start();
  final Uri? callbackUri = await showOAuthWebView(
    context,
    title: context.tr('Sign in with SoFurry'),
    authorizeUri: flow.authorizeUri,
    isCallback: isSoFurryOAuthCallback,
  );
  if (callbackUri == null) {
    SoFurryOAuthFlow.instance.cancel();
    try {
      await flow.callback;
    } on Object {
      // The cancellation error is replaced by the readable
      // one below; awaiting it here only keeps it handled.
    }
    throw const SoFurryException('SoFurry sign-in was cancelled.');
  }
  SoFurryOAuthFlow.instance.handleCallback(callbackUri);
  final callback = await flow.callback;
  final SoFurrySessionStore store = SoFurrySessionStore(
    headers: identity?.headers,
  );
  if (clientSecretProvided) store.setClientSecret(clientSecret);
  final SoFurryApiClient api = SoFurryApiClient(
    dio: Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 30),
        sendTimeout: const Duration(seconds: 30),
        receiveTimeout: const Duration(seconds: 30),
      ),
    ),
    store: store,
  );
  final SoFurrySession session = await api.exchangeCode(
    code: callback.code,
    verifier: callback.verifier,
    scopes: callback.scopes,
    clientSecret: store.clientSecret,
  );
  final Map<String, String> headers = clearSoFurrySessionHeaders(
    identity?.headers,
  )..addAll(session.toHeaders());
  if (identity != null) {
    await identities.replace(
      identity.copyWith(username: session.username, headers: headers),
    );
  } else {
    final Identity created = await identities.add(
      IdentityRequest(
        host: 'https://sofurry.com',
        username: session.username,
        headers: headers,
      ),
    );
    if (activateOnCreate) await identities.activate(created.id);
  }
  return session;
}

/// SoFurry session status on the Edit account page. The form
/// above owns the exclusive PAT / OAuth / Guest selector;
/// this section only reports the stored mode. Disconnect is
/// Guest + Save, which clears every credential.
class SoFurrySessionSection extends StatelessWidget {
  const SoFurrySessionSection({super.key, required this.identity});

  final Identity identity;

  @override
  Widget build(BuildContext context) {
    return _StoredIdentityBuilder(
      identity: identity,
      builder: (context, shown, refresh) {
        final SoFurrySession? session = soFurrySessionFromHeaders(
          shown.headers,
        );
        final bool guest = shown.username == null;
        final String status = guest
            ? 'Guest — global home, text search, authors, likes, '
                  'folders and submissions. Sign in for your own '
                  'gallery, likes and folders.'
            : session != null
            ? 'Signed in as ${session.username} '
                  '(${session.method == 'pat' ? 'Personal Access Token' : 'OAuth'})'
            : 'No stored credential — sign in again. Guest '
                  'browsing still works.';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 24),
            Text(
              context.tr('SoFurry session'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  session != null || guest
                      ? Icons.check_circle
                      : Icons.warning_amber,
                  size: 18,
                  color: session != null || guest
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.error,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    status,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              context.tr(
                'Choose one mode above: PAT, OAuth or Guest. Credentials never mix between modes. OAuth opens SoFurry inside the app and may use your own local client secret, stored only on this device. To disconnect, switch to Guest and save.',
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            Text(
              context.tr('Website session (optional)'),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            Text(
              hasSoFurryWebsiteSession(shown.headers)
                  ? 'Website session connected for Adult/likes. '
                        'Bearer stays on api.sofurry.com; the cookie '
                        'stays on sofurry.com, never both together.'
                  : 'Optional complement for Adult content and likes. '
                        'Manual save only; account must match '
                        '${session?.username ?? shown.username ?? 'your handle'}.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            if (!guest)
              OutlinedButton(
                onPressed: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) =>
                          hostSessionCapturePage(context, shown),
                    ),
                  );
                  await refresh();
                },
                child: Text(
                  hasSoFurryWebsiteSession(shown.headers)
                      ? 'Reconnect website session'
                      : 'Connect website session',
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Tailspace website session (Custom Host only): manual save,
/// check opaque until login proof, cookies only tailspace.com.
CookieCapturePage tailspaceWebSessionCapturePage(
  BuildContext context,
  Identity identity,
) {
  return CookieCapturePage(
    title: Text(context.tr('Sign in on Tailspace')),
    initialUrl: 'https://tailspace.com/browse-feed',
    captureAllCookies: true,
    useDefaultUserAgent: true,
    sessionCookieNames: const {},
    expectedUsername: identity.username,
    targetIdentity: identity,
    instructions: Text(
      context.tr(
        'Sign in on Tailspace itself for your personal feed. When the check button lights up, tap it to save. Nothing saves or closes itself.',
      ),
      style: Theme.of(context).textTheme.bodySmall,
    ),
  );
}

final Set<int> _tailspaceAutoSessionAttempted = {};

/// Opens Tailspace website-session capture automatically once
/// per identity/run when Feeds/New Comics needs it. Capture
/// saves into that identity, active or not. Dismissible;
/// saving inside stays manual.
Future<bool> maybeOpenTailspaceWebsiteSession(
  BuildContext context,
  Identity identity,
) async {
  if (identity.username == null) return false;
  if (!_tailspaceAutoSessionAttempted.add(identity.id)) return false;
  await Navigator.of(context).push(
    MaterialPageRoute(
      builder: (context) => hostSessionCapturePage(context, identity),
    ),
  );
  return true;
}
