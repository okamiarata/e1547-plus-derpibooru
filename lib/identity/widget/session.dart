import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/account/account.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// The WebView page that captures a Philomena website session
/// (used both by [PhilomenaWebSessionSection] on the Edit account
/// page and right after a new Philomena account is added, where the
/// option would otherwise only appear once the account is edited).
/// The user signs in on the website for real — the only way past
/// the site's Anubis bot challenge and the hCaptcha on the login
/// form — and tapping ✓ saves all of the site's cookies into the
/// active identity's headers, next to the API key.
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
    instructions: Text(
      'Sign in with your email and password (solve the bot check if '
      'it appears) and tick "Remember me" so the session lasts. '
      'When the check button lights up, tap it to save the '
      'session in the app.',
      style: Theme.of(context).textTheme.bodySmall,
    ),
  );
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
///
/// The capture page always works on the *active* identity, so the
/// connect button is only offered when this identity is active.
class PhilomenaWebSessionSection extends StatelessWidget {
  const PhilomenaWebSessionSection({super.key, required this.identity});

  final Identity identity;

  Future<void> disconnect(BuildContext context) async {
    final IdentityClient client = context.read<IdentityClient>();
    final Map<String, String> headers = Map.of(identity.headers ?? {});
    final String? cookie = headers[HttpHeaders.cookieHeader];
    if (cookie == null) return;
    final Map<String, String> cookies = parseCookieHeader(
      cookie,
    )..removeWhere((name, value) => philomenaSessionCookieNames.contains(name));
    if (cookies.isEmpty) {
      headers.remove(HttpHeaders.cookieHeader);
    } else {
      headers[HttpHeaders.cookieHeader] = cookies.entries
          .map((entry) => '${entry.key}=${entry.value}')
          .join('; ');
    }
    await client.replace(identity.copyWith(headers: headers));
  }

  @override
  Widget build(BuildContext context) {
    final Identity active = context.watch<IdentityClient>().identity;
    final bool isActive = active.id == identity.id;
    // Status follows the active identity's stored headers, which is
    // what the capture page updates.
    final Identity shown = isActive ? active : identity;
    final bool connected = hasPhilomenaWebSession(shown.headers);
    final String host = linkToDisplay(identity.host);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 24),
        Text('Website session', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Text(
          philomenaDesktopWebView
              ? 'Likes and votes on $host need a website session, not '
                    'just an API key. Tap the button below to sign in '
                    'on the website in a browser window; the app saves '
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
        if (isActive) ...[
          OutlinedButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (context) => philomenaDesktopWebView
                    ? PhilomenaDesktopSessionCapturePage(identity: identity)
                    : philomenaWebSessionCapturePage(context, identity),
              ),
            ),
            child: Text(
              connected
                  ? 'Reconnect website session'
                  : 'Sign in on the website',
            ),
          ),
          if (connected) ...[
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () => disconnect(context),
              child: const Text('Disconnect website session'),
            ),
          ],
        ] else
          Text(
            'Activate this account first, then come back here to '
            'connect its website session.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
      ],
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
/// present) into the active identity's headers. FurAffinity has no
/// API key: this session IS the login.
CookieCapturePage furAffinityWebSessionCapturePage(
  BuildContext context,
  Identity identity,
) {
  final String host = linkToDisplay(identity.host);
  return CookieCapturePage(
    title: Text('Sign in on $host'),
    initialUrl: '${normalizeHostUrl(identity.host)}/login/',
    captureAllCookies: true,
    // Native browser agent: Cloudflare binds its clearance to the
    // agent it was solved under.
    useDefaultUserAgent: true,
    sessionCookieNames: furAffinitySessionCookieNames,
    instructions: Text(
      'Sign in with your username and password (solve the bot check '
      'if it appears) and tick "Remember me" so the session lasts. '
      'When the check button lights up, tap it to save the '
      'session.',
      style: Theme.of(context).textTheme.bodySmall,
    ),
  );
}

/// The WebView page that captures a Pixiv website session
/// (PHPSESSID). Guest browsing needs no session; sign-in unlocks
/// R18 works and bookmarks.
CookieCapturePage pixivWebSessionCapturePage(
  BuildContext context,
  Identity identity,
) {
  final String host = linkToDisplay(identity.host);
  return CookieCapturePage(
    title: Text('Sign in on $host'),
    initialUrl: pixivLoginUrl,
    captureAllCookies: true,
    useDefaultUserAgent: true,
    sessionCookieNames: pixivSessionCookieNames,
    instructions: Text(
      'Sign in with your Pixiv account (solve the bot check if '
      'it appears). When the check button lights up, tap it to '
      'save the session.',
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

  Future<void> disconnect(BuildContext context) async {
    final IdentityClient client = context.read<IdentityClient>();
    final Map<String, String> headers = Map.of(identity.headers ?? {});
    final String? cookie = headers[HttpHeaders.cookieHeader];
    if (cookie == null) return;
    final Map<String, String> cookies = parseCookieHeader(cookie)
      ..removeWhere((name, value) => pixivSessionCookieNames.contains(name));
    if (cookies.isEmpty) {
      headers.remove(HttpHeaders.cookieHeader);
    } else {
      headers[HttpHeaders.cookieHeader] = cookies.entries
          .map((entry) => '${entry.key}=${entry.value}')
          .join('; ');
    }
    await client.replace(identity.copyWith(headers: headers));
  }

  @override
  Widget build(BuildContext context) {
    final Identity active = context.watch<IdentityClient>().identity;
    final bool isActive = active.id == identity.id;
    final Identity shown = isActive ? active : identity;
    final bool connected = hasPixivSession(shown.headers);
    final bool guest = shown.username == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 24),
        Text('Website session', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Text(
          guest
              ? 'Guest browsing reads public works. Sign in above '
                    'first, then connect the website session to '
                    'unlock R18 works and bookmarks.'
              : 'Pixiv has no API key: R18 works and bookmarks '
                    'need a website session. Sign in on the '
                    'website and the app saves the session.',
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
        const SizedBox(height: 12),
        if (isActive && !guest) ...[
          OutlinedButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (context) => philomenaDesktopWebView
                    ? PixivDesktopSessionCapturePage(identity: identity)
                    : pixivWebSessionCapturePage(context, identity),
              ),
            ),
            child: Text(
              connected
                  ? 'Reconnect website session'
                  : 'Sign in on the website',
            ),
          ),
          if (connected) ...[
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () => disconnect(context),
              child: const Text('Disconnect website session'),
            ),
          ],
        ] else if (!guest)
          Text(
            'Activate this account first, then come back here to '
            'connect its website session.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
      ],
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
    instructions: Text(
      'Sign in with your Reddit account (solve the bot check if '
      'it appears). When the check button lights up, tap it to '
      'save the session.',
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

  Future<void> disconnect(BuildContext context) async {
    final IdentityClient client = context.read<IdentityClient>();
    await client.replace(
      identity.copyWith(headers: clearRedditSessionHeaders(identity.headers)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final Identity active = context.watch<IdentityClient>().identity;
    final bool isActive = active.id == identity.id;
    final Identity shown = isActive ? active : identity;
    final bool connected = hasRedditSession(shown.headers);
    final bool guest = shown.username == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 24),
        Text('Website session', style: Theme.of(context).textTheme.titleMedium),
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
        if (isActive && !guest) ...[
          OutlinedButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (context) => philomenaDesktopWebView
                    ? RedditDesktopSessionCapturePage(identity: identity)
                    : redditWebSessionCapturePage(context, identity),
              ),
            ),
            child: Text(
              connected
                  ? 'Reconnect website session'
                  : 'Sign in on the website',
            ),
          ),
          if (connected) ...[
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () => disconnect(context),
              child: const Text('Disconnect website session'),
            ),
          ],
        ] else if (!guest)
          Text(
            'Activate this account first, then come back here to '
            'connect its website session.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
      ],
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
      'This Nitter instance asked for a bot check. Solve it here '
      'yourself; when results load and the check button lights '
      'up, tap it and the '
      'app keeps the cookie for this instance.',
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
              onTap: () => Navigator.of(context).push(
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
                      onTap: () => Navigator.of(context).push(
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
/// On desktop the capture runs in a separate native browser window
/// instead of a WebView, which has no desktop implementation.
Widget hostSessionCapturePage(BuildContext context, Identity identity) {
  if (philomenaDesktopWebView) {
    if (isFurAffinityHost(identity.host)) {
      return FurAffinityDesktopSessionCapturePage(identity: identity);
    }
    if (isPhilomenaHost(identity.host)) {
      return PhilomenaDesktopSessionCapturePage(identity: identity);
    }
    if (isPixivHost(identity.host)) {
      return PixivDesktopSessionCapturePage(identity: identity);
    }
    if (isRedditHost(identity.host)) {
      return RedditDesktopSessionCapturePage(identity: identity);
    }
    if (isCustomHostWebsiteSessionHost(identity.host) ||
        isFListHost(identity.host)) {
      return CustomHostDesktopSessionCapturePage(identity: identity);
    }
  }
  if (isFurAffinityHost(identity.host)) {
    return furAffinityWebSessionCapturePage(context, identity);
  }
  if (isPhilomenaHost(identity.host)) {
    return philomenaWebSessionCapturePage(context, identity);
  }
  if (isPixivHost(identity.host)) {
    return pixivWebSessionCapturePage(context, identity);
  }
  if (isRedditHost(identity.host)) {
    return redditWebSessionCapturePage(context, identity);
  }
  if (isCustomHostWebsiteSessionHost(identity.host)) {
    return customHostWebSessionCapturePage(context, identity);
  }
  if (isFListHost(identity.host)) {
    return fListWebSessionCapturePage(context, identity);
  }
  if (isSoFurryHost(identity.host)) {
    return soFurryWebSessionCapturePage(context, identity);
  }
  if (isTailspaceHost(identity.host)) {
    return tailspaceWebSessionCapturePage(context, identity);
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
///
/// The capture page always works on the *active* identity, so the
/// connect button is only offered when this identity is active.
class FurAffinityWebSessionSection extends StatelessWidget {
  const FurAffinityWebSessionSection({super.key, required this.identity});

  final Identity identity;

  Future<void> disconnect(BuildContext context) async {
    final IdentityClient client = context.read<IdentityClient>();
    final Map<String, String> headers = Map.of(identity.headers ?? {});
    final String? cookie = headers[HttpHeaders.cookieHeader];
    if (cookie == null) return;
    final Map<String, String> cookies = parseCookieHeader(cookie)
      ..removeWhere(
        (name, value) => furAffinitySessionCookieNames.contains(name),
      );
    if (cookies.isEmpty) {
      headers.remove(HttpHeaders.cookieHeader);
    } else {
      headers[HttpHeaders.cookieHeader] = cookies.entries
          .map((entry) => '${entry.key}=${entry.value}')
          .join('; ');
    }
    await client.replace(identity.copyWith(headers: headers));
  }

  @override
  Widget build(BuildContext context) {
    final Identity active = context.watch<IdentityClient>().identity;
    final bool isActive = active.id == identity.id;
    // Status follows the active identity's stored headers, which is
    // what the capture page updates.
    final Identity shown = isActive ? active : identity;
    final bool connected = hasFurAffinitySession(shown.headers);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 24),
        Text('Website session', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Text(
          philomenaDesktopWebView
              ? 'FurAffinity has no API: the home feed, search and '
                    'favorites all need a website session. Tap the '
                    'button below to sign in on the website in a '
                    'browser window; the app saves the session, so '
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
        if (isActive) ...[
          OutlinedButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (context) => philomenaDesktopWebView
                    ? FurAffinityDesktopSessionCapturePage(identity: identity)
                    : furAffinityWebSessionCapturePage(context, identity),
              ),
            ),
            child: Text(
              connected
                  ? 'Reconnect website session'
                  : 'Sign in on the website',
            ),
          ),
          if (connected) ...[
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () => disconnect(context),
              child: const Text('Disconnect website session'),
            ),
          ],
        ] else
          Text(
            'Activate this account first, then come back here to '
            'connect its website session.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
      ],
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
                onTap: () => Navigator.of(context).push(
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
      onTap: () => Navigator.of(context).push(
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
                'No website session — sign in to browse FurAffinity. '
                'Tap to sign in on $host.',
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
      onTap: () => Navigator.of(context).push(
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
                'No website session — likes won\'t sync. '
                'Tap to sign in on $host.',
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
  final CustomHostSource source = customHostGallerySourceForHost(
    identity.host,
  )!;
  return CookieCapturePage(
    title: Text('Sign in on ${source.name}'),
    initialUrl: '${source.baseUrl}/',
    captureAllCookies: true,
    useDefaultUserAgent: true,
    sessionCookieNames: const {},
    expectedUsername: identity.username,
    instructions: Text(
      'Sign in on ${source.name} itself (solve the bot check '
      'if it appears). When the check button lights up, tap '
      'it to save the session. Guest browsing keeps working '
      'without it.',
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
    title: const Text('Sign in on SoFurry'),
    initialUrl: 'https://www.sofurry.com/',
    captureAllCookies: true,
    useDefaultUserAgent: true,
    sessionCookieNames: const {},
    expectedUsername: expected,
    instructions: Text(
      'Optional complement to PAT/OAuth for Adult content and '
      'likes. Sign in as ${expected ?? 'your SoFurry account'} '
      'itself; when the check button lights up, tap it to save. '
      'Nothing saves itself.',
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
      builder: (context) => soFurryWebSessionCapturePage(context, identity),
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
    title: const Text('Sign in on F-List'),
    initialUrl: 'https://www.f-list.net/',
    captureAllCookies: true,
    useDefaultUserAgent: true,
    sessionCookieNames: const {},
    expectedUsername: identity.username,
    instructions: Text(
      'Sign in on F-List itself. When the check button '
      'lights up, tap it to save the session for character '
      'search. Import by public profile link works without it.',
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

  Future<void> disconnect(BuildContext context) async {
    final IdentityClient client = context.read<IdentityClient>();
    final Map<String, String> headers = Map.of(identity.headers ?? {});
    headers.remove(HttpHeaders.cookieHeader);
    await client.replace(identity.copyWith(headers: headers));
  }

  @override
  Widget build(BuildContext context) {
    final Identity active = context.watch<IdentityClient>().identity;
    final bool isActive = active.id == identity.id;
    final Identity shown = isActive ? active : identity;
    final bool connected = hasCustomHostSession(shown.headers);
    final bool guest = shown.username == null;
    final String name = isFListHost(identity.host)
        ? 'F-List'
        : customHostDisplayName(identity.host);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 24),
        Text('Website session', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Text(
          guest
              ? 'Guest browsing reads public content on $name. '
                    'Sign in above first, then connect the '
                    'website session for account/mature content '
                    'the site gates behind sign-in.'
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
        if (isActive && !guest) ...[
          OutlinedButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (context) => philomenaDesktopWebView
                    ? CustomHostDesktopSessionCapturePage(identity: identity)
                    : isFListHost(identity.host)
                    ? fListWebSessionCapturePage(context, identity)
                    : customHostWebSessionCapturePage(context, identity),
              ),
            ),
            child: Text(
              connected
                  ? 'Reconnect website session'
                  : 'Sign in on the website',
            ),
          ),
          if (connected) ...[
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () => disconnect(context),
              child: const Text('Disconnect website session'),
            ),
          ],
        ] else if (!guest)
          Text(
            'Activate this account first, then come back here to '
            'connect its website session.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
      ],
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
    final Identity active = context.watch<IdentityClient>().identity;
    final Identity shown = active.id == identity.id ? active : identity;
    final BlueskySession? session = blueskySessionFromHeaders(shown.headers);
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
        Text('Bluesky session', style: Theme.of(context).textTheme.titleMedium),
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
          'To disconnect, switch the form above to Guest and save. '
          'Post ratings come from content labels and are approximate.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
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
              onTap: () => Navigator.of(context).push(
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
    title: 'Sign in with DeviantArt',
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

  Future<void> _connect(List<String> scopes) async {
    setState(() {
      _connecting = true;
      _error = null;
    });
    try {
      await connectDeviantArt(
        context,
        identity: widget.identity,
        scopes: scopes,
      );
    } on Object catch (e) {
      if (mounted) setState(() => _error = redactError(e));
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final Identity active = context.watch<IdentityClient>().identity;
    final Identity shown = active.id == widget.identity.id
        ? active
        : widget.identity;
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
          'DeviantArt session',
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
          'Sign-in opens DeviantArt inside the app (OAuth; '
          'your password stays on DeviantArt\'s page). To '
          'disconnect, switch the form above to Guest and save.',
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
                : () => _connect(deviantArtReadScopes),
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
                : () =>
                      _connect([...deviantArtReadScopes, deviantArtStashScope]),
            child: Text(
              _connecting
                  ? 'Waiting for DeviantArt…'
                  : 'Reconnect with upload permission',
            ),
          ),
      ],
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
    title: 'Sign in with SoFurry',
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
    final Identity active = context.watch<IdentityClient>().identity;
    final Identity shown = active.id == identity.id ? active : identity;
    final SoFurrySession? session = soFurrySessionFromHeaders(shown.headers);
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
        Text('SoFurry session', style: Theme.of(context).textTheme.titleMedium),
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
          'Choose one mode above: PAT, OAuth or Guest. '
          'Credentials never mix between modes. OAuth opens '
          'SoFurry inside the app and may use your own local '
          'client secret, stored only on this device. To '
          'disconnect, switch to Guest and save.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 16),
        Text(
          'Website session (optional)',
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
        if (active.id == identity.id && !guest)
          OutlinedButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (context) =>
                    soFurryWebSessionCapturePage(context, shown),
              ),
            ),
            child: Text(
              hasSoFurryWebsiteSession(shown.headers)
                  ? 'Reconnect website session'
                  : 'Connect website session',
            ),
          ),
      ],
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
    title: const Text('Sign in on Tailspace'),
    initialUrl: 'https://tailspace.com/browse-feed',
    captureAllCookies: true,
    useDefaultUserAgent: true,
    sessionCookieNames: const {},
    expectedUsername: identity.username,
    instructions: Text(
      'Sign in on Tailspace itself for your personal feed. '
      'When the check button lights up, tap it to save. '
      'Nothing saves or closes itself.',
      style: Theme.of(context).textTheme.bodySmall,
    ),
  );
}
