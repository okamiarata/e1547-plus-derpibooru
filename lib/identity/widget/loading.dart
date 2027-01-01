import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/isolate.dart';
import 'package:drift/native.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/data/itch.dart';
import 'package:e1547/post/data/rule34.dart';
import 'package:e1547/post/data/yerfvcl.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

class LoginLoadingDialog extends StatefulWidget {
  const LoginLoadingDialog({
    super.key,
    required this.identity,
    required this.host,
    required this.username,
    required this.apikey,
    this.extraHeaders,
    this.activate = false,
    this.onError,
    this.onDone,
    this.blueskyApiFactory,
  });

  final Identity? identity;
  final String host;
  final String? username;
  final String? apikey;

  /// Extra per-identity config stored in the headers map, merged
  /// over the existing headers (never sent as HTTP headers — see
  /// `createDefaultDio`). Used for the Twitter Nitter instance.
  /// When `null`, existing extra headers are left untouched.
  final Map<String, String>? extraHeaders;
  final bool activate;
  final ValueSetter<String?>? onError;

  /// Called with the saved (created or edited) identity, so
  /// the caller can offer its website sign-in even when it
  /// was not activated (Characters sources).
  final ValueSetter<Identity?>? onDone;

  /// Test seam for the Bluesky session calls. Production builds a
  /// plain Dio client; the app password only ever travels in the
  /// `createSession` body and is never stored.
  final BlueskyApiClient Function()? blueskyApiFactory;

  @override
  State<LoginLoadingDialog> createState() => _LoginLoadingDialogState();
}

class _LoginLoadingDialogState extends State<LoginLoadingDialog> {
  BlueskyApiClient _blueskyApi() =>
      widget.blueskyApiFactory?.call() ??
      BlueskyApiClient(
        dio: Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 30),
            sendTimeout: const Duration(seconds: 30),
            receiveTimeout: const Duration(seconds: 30),
          ),
        ),
      );

  @override
  void initState() {
    super.initState();
    login();
  }

  Future<void> login() async {
    NavigatorState navigator = Navigator.of(context);
    IdentityClient client = context.read<IdentityClient>();
    Identity? identity = widget.identity;
    String host = widget.host;
    String? username = widget.username;
    String? apikey = widget.apikey;
    // Re-read the stored row: the Edit form's snapshot can
    // predate a website-session capture saved from that same
    // page, and saving the form must not erase the session
    // the manual check just stored (F-List, 2026-12-09).
    final Identity? stored = identity == null
        ? null
        : await client.storedIdentity(identity.id);
    Map<String, String> headers = Map.of(
      stored?.headers ?? identity?.headers ?? {},
    );
    Identity? savedIdentity;
    try {
      if (widget.extraHeaders?[komgaSourceHeader] == 'komga' ||
          isKomgaIdentity(headers)) {
        // Komga self-hosted (§289): prove server + own API
        // key before saving; username from the key when the
        // field stayed empty. No password, no guest.
        final String? base = normalizeKomgaServerUrl(host);
        if (base == null) {
          throw KomgaException(komgaServerUrlError(host));
        }
        host = base;
        String? key = apikey?.trim();
        if (key == null ||
            key.isEmpty ||
            key == OmittedPasswordTextInputFormatter.passwordOmitted) {
          key = komgaApiKey(headers);
        }
        if (key == null || key.isEmpty) {
          throw const KomgaException(
            'Enter your Komga API key (Komga → Account → '
            'API keys).',
          );
        }
        final String? me = await komgaMe(
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 20),
              sendTimeout: const Duration(seconds: 20),
              receiveTimeout: const Duration(seconds: 20),
            ),
          ),
          base: base,
          apiKey: key,
        );
        username = (username?.trim().isNotEmpty ?? false)
            ? username!.trim()
            : (me ?? identity?.username ?? 'Komga');
        headers.remove(HttpHeaders.authorizationHeader);
        headers.remove(HttpHeaders.cookieHeader);
        headers.remove(philomenaApiKeyHeader);
        headers[komgaSourceHeader] = 'komga';
        headers[komgaApiKeyHeader] = key;
      } else if (sourceGuestOnly(host)) {
        // §1038 guest-only sources (HentaiDB and sisters):
        // no username, no API key, no website session, and
        // no stale auth/session header carried over — a
        // stored username saves back as guest, never into
        // API-key recovery.
        username = null;
        headers.remove(HttpHeaders.authorizationHeader);
        headers.remove(HttpHeaders.cookieHeader);
        headers.remove(philomenaApiKeyHeader);
        headers.remove(customHostWebStorageSessionHeader);
      } else if (jsonGallerySpecForHost(host) != null) {
        // §354 Dev Tools source: keep the configured
        // credential(s) while signed in (extraHeaders may
        // replace API key/PAT); Guest clears every secret.
        headers.remove(HttpHeaders.authorizationHeader);
        headers.remove(philomenaApiKeyHeader);
        if (username == null) {
          headers.remove(HttpHeaders.cookieHeader);
          headers.remove(customHostWebStorageSessionHeader);
          for (final String key in jsonGallerySecretHeaders) {
            headers.remove(key);
          }
        } else {
          username = username.trim().replaceFirst('@', '');
        }
      } else if (sourceWebsiteSessionOnly(host) &&
          !isPixivHost(host) &&
          !isBoothHost(host) &&
          !isFanboxHost(host) &&
          !isRedditHost(host) &&
          !isFurAffinityHost(host)) {
        // §673 Hanime/Sheezy/Tumblr/Newgrounds/PawPalz and
        // kin: guest + optional manual website session.
        // No API exists to store a key for, so stale
        // auth/API-key headers are dropped; Guest clears
        // the session cookies (logout).
        // Optional website session: keep stored cookies while
        // signed in, drop stale auth/API-key headers, and let
        // Guest act as logout by clearing the session cookies.
        headers.remove(HttpHeaders.authorizationHeader);
        headers.remove(philomenaApiKeyHeader);
        if (username == null) {
          headers.remove(HttpHeaders.cookieHeader);
          headers.remove(customHostWebStorageSessionHeader);
          // §1287 Guest is logout for Tumblr OAuth too.
          if (isTumblrHost(host)) {
            headers = clearTumblrOAuthHeaders(headers);
          }
        } else {
          username = username.trim().replaceFirst('@', '');
        }
      } else if (isRedditHost(host)) {
        // Reddit sign-in is the website session (reddit_session
        // from the WebView capture), not an API key: keep any
        // stored session cookies, drop stale auth headers.
        // Guest clears the session cookies (logout). The home
        // subreddit config rides in extraHeaders either way.
        headers.remove(HttpHeaders.authorizationHeader);
        headers.remove(philomenaApiKeyHeader);
        if (username == null) {
          headers = clearRedditSessionHeaders(headers);
        } else {
          username = username.trim().replaceFirst(
            RegExp(r'^(u/|@)', caseSensitive: false),
            '',
          );
        }
      } else if (isPixivHost(host) || isBoothHost(host) || isFanboxHost(host)) {
        // Pixiv-family sign-in is the website session (own
        // cookie from the WebView capture), not an API key:
        // keep the username the user put (§109 — BOOTH/FANBOX
        // were forced guest and lost their profile name) and
        // any stored session cookies. Guest clears only this
        // service's session cookie (logout).
        headers.remove(HttpHeaders.authorizationHeader);
        headers.remove(philomenaApiKeyHeader);
        if (username != null) {
          username = username.trim().replaceFirst('@', '');
          if (username.isEmpty) username = null;
        }
        if (username == null) {
          final Set<String> ownCookies = isBoothHost(host)
              ? boothSessionCookieNames
              : isFanboxHost(host)
              ? fanboxSessionCookieNames
              : pixivSessionCookieNames;
          final Map<String, String> cookies =
              parseCookieHeader(headers[HttpHeaders.cookieHeader])..removeWhere(
                // §1329: plaza by prefix, not the exact set.
                (name, value) =>
                    ownCookies.contains(name) ||
                    (isBoothHost(host) && isBoothSessionCookieName(name)),
              );
          if (cookies.isEmpty) {
            headers.remove(HttpHeaders.cookieHeader);
          } else {
            headers[HttpHeaders.cookieHeader] = cookies.entries
                .map((entry) => '${entry.key}=${entry.value}')
                .join('; ');
          }
        }
      } else if (isDeviantArtHost(host)) {
        // DeviantArt sign-in is OAuth in the in-app WebView,
        // run by the form itself (see AccountForm) — this dialog
        // only saves the guest mode (sign-out: revoke + clear)
        // or an unchanged signed-in identity.
        headers.remove(HttpHeaders.authorizationHeader);
        headers.remove(philomenaApiKeyHeader);
        if (username == null) {
          final DeviantArtSession? existing = deviantArtSessionFromHeaders(
            headers,
          );
          if (existing != null) {
            await DeviantArtApiClient(
              dio: Dio(
                BaseOptions(
                  connectTimeout: const Duration(seconds: 30),
                  sendTimeout: const Duration(seconds: 30),
                  receiveTimeout: const Duration(seconds: 30),
                ),
              ),
              store: DeviantArtSessionStore(headers: headers),
            ).signOut();
          }
          headers = clearDeviantArtSessionHeaders(headers);
        } else {
          // Keep the stored session; the username is the
          // session's own.
          username =
              deviantArtSessionFromHeaders(headers)?.username ?? username;
        }
      } else if (isSoFurryHost(host)) {
        username = await _soFurryLogin(
          username: username,
          pat: apikey,
          headers: headers,
        );
        headers = _soFurryHeaders;
      } else if (isBlueskyHost(host)) {
        username = await _blueskyLogin(
          identity: identity,
          username: username,
          appPassword: apikey,
          headers: headers,
        );
        headers = _blueskyHeaders;
      } else if (isInkbunnyHost(host)) {
        // §758 (wiki.inkbunny.net/wiki/API): no API key and
        // referral codes are invites. Sign-in is username +
        // account password with "Enable API Access" on; the
        // password goes once to api_login.php and is never
        // stored — only the returned sid (+ user id) is.
        // Empty/omitted field keeps the stored sid; Guest
        // (username null) logs out and clears it. §343:
        // saving must not erase the §335 website session
        // cookie; only explicit Guest sign-out clears it.
        headers.remove(HttpHeaders.authorizationHeader);
        if (username == null) {
          final String? oldSid = inkbunnySidFromHeaders(headers);
          if (oldSid != null) {
            await InkbunnySession(
              Dio(
                BaseOptions(
                  connectTimeout: const Duration(seconds: 15),
                  sendTimeout: const Duration(seconds: 15),
                  receiveTimeout: const Duration(seconds: 15),
                ),
              ),
              sid: oldSid,
            ).logout();
          }
          headers.remove(HttpHeaders.cookieHeader);
          headers.remove(inkbunnyApiKeyHeader);
          headers.remove(inkbunnySidHeader);
          headers.remove(inkbunnyUserIdHeader);
        } else {
          username = username.trim().replaceFirst('@', '');
          final bool typedPassword =
              apikey != null &&
              apikey.isNotEmpty &&
              apikey != OmittedPasswordTextInputFormatter.passwordOmitted;
          // Legacy §256 value was sent as the password field,
          // so migrate it once as that password, then delete
          // it; a referral code simply fails honestly.
          final String? legacy = headers[inkbunnyApiKeyHeader]?.trim();
          final String? password = typedPassword
              ? apikey
              : (inkbunnySidFromHeaders(headers) == null &&
                        legacy != null &&
                        legacy.isNotEmpty
                    ? legacy
                    : null);
          if (password != null) {
            try {
              final login = await InkbunnySession(
                Dio(
                  BaseOptions(
                    connectTimeout: const Duration(seconds: 30),
                    sendTimeout: const Duration(seconds: 30),
                    receiveTimeout: const Duration(seconds: 30),
                  ),
                ),
                username: username,
                password: password,
              ).loginWithPassword();
              headers[inkbunnySidHeader] = login.sid;
              if (login.userId != null) {
                headers[inkbunnyUserIdHeader] = '${login.userId}';
              } else {
                headers.remove(inkbunnyUserIdHeader);
              }
            } on InkbunnyException catch (e) {
              throw StateError(e.message);
            }
          } else if (inkbunnySidFromHeaders(headers) == null) {
            throw StateError(
              'Enter your Inkbunny password to sign in, and '
              'make sure "Enable API Access" is on in your '
              'Inkbunny Account Settings. There is no API '
              'key; only the session id is stored.',
            );
          } else if ((stored?.username ?? identity?.username) != null &&
              (stored?.username ?? identity?.username)!.toLowerCase() !=
                  username.toLowerCase()) {
            throw StateError(
              'That stored Inkbunny session belongs to '
              '${stored?.username ?? identity?.username}. Enter '
              'the password for $username to sign in as them.',
            );
          }
          headers.remove(inkbunnyApiKeyHeader);
        }
      } else if (isItchHost(host)) {
        // §477 own API key, optional: guest keeps public
        // reads; empty/omitted keeps stored key + website
        // session; Guest clears both (logout). A new key
        // is validated against api.itch.io/profile and
        // the username corrected from it.
        headers.remove(HttpHeaders.authorizationHeader);
        if (username == null) {
          headers.remove(HttpHeaders.cookieHeader);
          headers.remove(itchApiKeyHeader);
        } else {
          username = username.trim().replaceFirst('@', '');
          if (apikey != null &&
              apikey.trim().isNotEmpty &&
              apikey != OmittedPasswordTextInputFormatter.passwordOmitted) {
            try {
              final profile = await itchApiProfile(
                Dio(
                  BaseOptions(
                    connectTimeout: const Duration(seconds: 30),
                    sendTimeout: const Duration(seconds: 30),
                    receiveTimeout: const Duration(seconds: 30),
                  ),
                ),
                apiKey: apikey.trim(),
              );
              username = profile.username;
            } on ItchException catch (e) {
              throw StateError(e.message);
            }
            headers[itchApiKeyHeader] = apikey.trim();
          }
        }
      } else if (isWeasylHost(host)) {
        // Own API key (§240), optional: guest keeps public
        // reads; empty/omitted field keeps the stored key,
        // Guest (username null) clears it (logout).
        // §343: preserve the §330 website session cookie
        // on save, like Inkbunny above.
        headers.remove(HttpHeaders.authorizationHeader);
        if (username == null) {
          headers.remove(HttpHeaders.cookieHeader);
          headers.remove(weasylApiKeyHeader);
        } else {
          username = username.trim().replaceFirst('@', '');
          if (apikey != null &&
              apikey.trim().isNotEmpty &&
              apikey != OmittedPasswordTextInputFormatter.passwordOmitted) {
            // §680: validate against /api/whoami before
            // storing; a refused key is an honest error,
            // and the owner name corrects the username.
            try {
              final String? owner = await weasylWhoami(
                Dio(
                  BaseOptions(
                    connectTimeout: const Duration(seconds: 30),
                    receiveTimeout: const Duration(seconds: 30),
                  ),
                ),
                apiKey: apikey.trim(),
              );
              if (owner != null) username = owner;
            } on WeasylException catch (e) {
              throw StateError(e.message);
            }
            headers[weasylApiKeyHeader] = apikey.trim();
          }
        }
      } else if (isYerfVclHost(host)) {
        // §678 own API key, optional: guest keeps public
        // reads; empty/omitted keeps the stored key, Guest
        // clears it (logout). A new key is validated
        // against /api/v1/me before it is stored.
        headers.remove(HttpHeaders.authorizationHeader);
        if (username == null) {
          headers.remove(yerfVclApiKeyHeader);
        } else {
          username = username.trim().replaceFirst('@', '');
          if (apikey != null &&
              apikey.trim().isNotEmpty &&
              apikey != OmittedPasswordTextInputFormatter.passwordOmitted) {
            final Response me;
            try {
              me =
                  await Dio(
                    BaseOptions(
                      connectTimeout: const Duration(seconds: 30),
                      receiveTimeout: const Duration(seconds: 30),
                    ),
                  ).get(
                    '$yerfVclBaseUrl/api/v1/me',
                    options: Options(
                      headers: {
                        'User-Agent': yerfVclUserAgent,
                        HttpHeaders.authorizationHeader:
                            'Bearer ${apikey.trim()}',
                      },
                    ),
                  );
            } on DioException catch (e) {
              throw StateError(
                yerfVclErrorMessage(e.response?.data, e.response?.statusCode),
              );
            }
            // §680: the key owner is the account name.
            username = yerfVclMeUsername(me.data) ?? username;
            headers[yerfVclApiKeyHeader] = apikey.trim();
          }
        }
      } else if (isRule34Host(host)) {
        // Own api_key + user_id (§210/§502): pasted whole, or
        // saved by the Kurosearch Account sign-in. Empty
        // fields keep whatever the
        // capture already stored — saving the form must not
        // erase the session/key the manual check just saved.
        headers.remove(HttpHeaders.authorizationHeader);
        if (apikey != null &&
            apikey.trim().isNotEmpty &&
            apikey != OmittedPasswordTextInputFormatter.passwordOmitted) {
          final ({String? userId, String apiKey}) parsed =
              parseRule34Credentials(apikey);
          // §681: a newly pasted complete pair validates
          // against the official API before it is stored,
          // like Yerf VCL/Weasyl keys; a refused pair is an
          // honest error and nothing saves.
          final ({String userId, String apiKey})? pair =
              rule34ManualCredentials(
                userId: parsed.userId ?? username ?? '',
                apiKey: parsed.apiKey,
              );
          if (pair != null) {
            final String? problem = await validateRule34Credentials(pair);
            if (problem != null) throw StateError(problem);
            headers[rule34ApiKeyHeader] = pair.apiKey;
            username = pair.userId;
          } else if (parsed.apiKey.isNotEmpty) {
            headers[rule34ApiKeyHeader] = parsed.apiKey;
            username = parsed.userId ?? username;
          }
        }
        username = username?.trim();
        if (username != null && username.isEmpty) {
          username = identity?.username;
        }
      } else if (username != null && apikey != null) {
        if (isPhilomenaHost(host)) {
          // Philomena has no password login for its API: the "API key"
          // field is Derpibooru's authentication token, stored under its
          // own header name (never sent as an HTTP header — the clients
          // send it as the `key` query parameter instead).
          if (apikey == OmittedPasswordTextInputFormatter.passwordOmitted) {
            apikey = headers[philomenaApiKeyHeader];
            if (apikey == null) {
              throw StateError(
                'Login failed: API key was omitted but could not be recovered',
              );
            }
          }
          headers[philomenaApiKeyHeader] = apikey;
          headers.remove(HttpHeaders.authorizationHeader);
        } else {
          if (apikey == OmittedPasswordTextInputFormatter.passwordOmitted) {
            apikey = parseBasicAuth(
              headers[HttpHeaders.authorizationHeader],
            )?.$2;
            if (apikey == null) {
              throw StateError(
                'Login failed: API key was omitted but could not be recovered',
              );
            }
          }
          headers[HttpHeaders.authorizationHeader] = encodeBasicAuth(
            username,
            apikey,
          );
        }
      } else {
        headers.remove(HttpHeaders.authorizationHeader);
        headers.remove(philomenaApiKeyHeader);
      }
      if (widget.extraHeaders != null) {
        headers.addAll(widget.extraHeaders!);
      }
      if (identity != null) {
        savedIdentity = identity.copyWith(
          host: host,
          username: username,
          headers: headers,
        );
        await client.replace(savedIdentity);
      } else {
        Identity created = await client.add(
          IdentityRequest(host: host, username: username, headers: headers),
        );
        savedIdentity = created;
        if (widget.activate) await client.activate(created.id);
      }
    } on DriftRemoteException catch (e) {
      Object error = e.remoteCause;
      String? reason;
      // Duplicate username/host combination
      if (error is SqliteException && error.extendedResultCode == 2067) {
        // Reuse an existing anonymous identity so picking Guest is idempotent.
        if (identity == null && username == null) {
          List<Identity> all = await client.page(page: 1, limit: 9999);
          Iterable<Identity> matches = all.where(
            (e) =>
                e.username == null &&
                normalizeHostUrl(e.host) == normalizeHostUrl(host),
          );
          if (matches.isNotEmpty) {
            if (widget.activate) await client.activate(matches.first.id);
            await navigator.maybePop();
            widget.onDone?.call(matches.first);
            return;
          }
        }
        reason = 'You already have an identity under this host and username.';
      }
      await navigator.maybePop();
      widget.onError?.call(reason);
      return;
    } on KomgaException catch (e) {
      await navigator.maybePop();
      widget.onError?.call(e.message);
      return;
    } on SoFurryException catch (e) {
      await navigator.maybePop();
      widget.onError?.call(e.message);
      return;
    } on BlueskyException catch (e) {
      await navigator.maybePop();
      widget.onError?.call(e.message);
      return;
    } on Object catch (e) {
      await navigator.maybePop();
      widget.onError?.call(redactError(e));
      return;
    }
    await navigator.maybePop();
    widget.onDone?.call(savedIdentity);
  }

  Map<String, String> _soFurryHeaders = {};

  /// SoFurry PAT mode / logout. Guest clears the stored
  /// session and client secret. PAT mode validates the token
  /// against the official API (`/v1/user/me`) and stores only
  /// it; an omitted PAT keeps a matching stored PAT session,
  /// never an OAuth one (modes do not mix).
  Future<String?> _soFurryLogin({
    required String? username,
    required String? pat,
    required Map<String, String> headers,
  }) async {
    final SoFurrySession? existing = soFurrySessionFromHeaders(headers);
    if (username == null) {
      _soFurryHeaders = clearSoFurrySessionHeaders(headers)
        ..remove(HttpHeaders.authorizationHeader)
        ..remove(philomenaApiKeyHeader);
      return null;
    }
    final String handle = username.trim().replaceFirst('@', '');
    final bool omitted =
        pat == null || pat == OmittedPasswordTextInputFormatter.passwordOmitted;
    if (omitted) {
      if (existing != null &&
          existing.method == 'pat' &&
          existing.username.toLowerCase() == handle.toLowerCase()) {
        _soFurryHeaders = Map.of(headers)
          ..remove(HttpHeaders.authorizationHeader)
          ..remove(philomenaApiKeyHeader);
        return existing.username;
      }
      throw const SoFurryException(
        'Enter your Personal Access Token to sign in to '
        'SoFurry. Create one in SoFurry Settings → Personal '
        'Access Tokens.',
      );
    }
    final SoFurrySessionStore store = SoFurrySessionStore();
    final SoFurrySession session = await SoFurryApiClient(
      dio: Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 30),
          sendTimeout: const Duration(seconds: 30),
          receiveTimeout: const Duration(seconds: 30),
        ),
      ),
      store: store,
    ).connectPat(pat);
    if (session.username.toLowerCase() != handle.toLowerCase()) {
      throw SoFurryException(
        'That Personal Access Token belongs to '
        '${session.username}, not $handle. Check the handle '
        'or the token.',
      );
    }
    _soFurryHeaders = clearSoFurrySessionHeaders(headers)
      ..remove(HttpHeaders.authorizationHeader)
      ..remove(philomenaApiKeyHeader)
      ..addAll(session.toHeaders());
    return session.username;
  }

  Map<String, String> _blueskyHeaders = {};

  /// Bluesky sign-in/logout. Returns the username to store (the
  /// canonical handle from `createSession`, or `null` for guest)
  /// and leaves the headers to store in [_blueskyHeaders]. The
  /// app password is used only for `createSession` and never
  /// stored; a failed sign-in creates/replaces nothing.
  Future<String?> _blueskyLogin({
    required Identity? identity,
    required String? username,
    required String? appPassword,
    required Map<String, String> headers,
  }) async {
    final BlueskySession? existing = blueskySessionFromHeaders(headers);
    if (username == null) {
      // Guest = logout: best-effort server delete, then clear
      // locally even if the server call fails.
      if (existing != null) {
        await _blueskyApi().deleteSession(session: existing);
      }
      _blueskyHeaders = clearBlueskySessionHeaders(headers)
        ..remove(HttpHeaders.authorizationHeader)
        ..remove(philomenaApiKeyHeader);
      return null;
    }
    final String identifier = normalizeBlueskyIdentifier(username);
    final bool omitted =
        appPassword == null ||
        appPassword == OmittedPasswordTextInputFormatter.passwordOmitted;
    if (omitted) {
      // Keeping the stored session is only honest when it belongs
      // to the identifier still in the form.
      if (existing != null &&
          (identifier == normalizeBlueskyIdentifier(existing.handle) ||
              identifier == existing.did.toLowerCase())) {
        _blueskyHeaders = Map.of(headers)
          ..remove(HttpHeaders.authorizationHeader)
          ..remove(philomenaApiKeyHeader);
        return existing.handle;
      }
      throw const BlueskyException(
        'Enter your app password to sign in to Bluesky. '
        'The stored session does not match this identifier, or '
        'there is no session yet.',
      );
    }
    final BlueskySession session = await _blueskyApi().createSession(
      identifier: identifier,
      appPassword: appPassword,
    );
    if (existing != null && existing.did != session.did) {
      await _blueskyApi().deleteSession(session: existing);
    }
    _blueskyHeaders = clearBlueskySessionHeaders(headers)
      ..remove(HttpHeaders.authorizationHeader)
      ..remove(philomenaApiKeyHeader)
      ..addAll(session.toHeaders());
    return session.handle;
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(4),
              child: SizedBox(
                height: 28,
                width: 28,
                child: HexagonalLoadingIndicator(),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                'Connecting to ${linkToDisplay(widget.host)} as ${widget.username ?? 'anonymous'}...',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
