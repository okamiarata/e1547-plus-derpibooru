import 'dart:async';

import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/fanfic.dart';
import 'package:flutter/material.dart';

/// Reuses the saved Gallery DeviantArt/SoFurry sessions for
/// fanfics without activating those identities and without
/// asking for a second login (Okami, 2026-12-07).
///
/// Choice order per source: the active identity when signed
/// in, else the first signed-in saved identity, else guest.
/// When the chosen identity is active, the live Gallery
/// client's own session store is shared, so a token refresh
/// is the same refresh everywhere. For a non-active identity
/// one store per identity+headers is kept for the app run and
/// refreshes persist silently through
/// [IdentityClient.persistIdentityHeaderKeys], which never
/// hijacks the active identity or rebuilds the Gallery client.
final Map<String, DeviantArtSessionStore> _deviantArtStores = {};
final Map<String, SoFurrySessionStore> _soFurryStores = {};

String _fingerprint(Map<String, String>? headers, List<String> keys) =>
    keys.map((key) => headers?[key] ?? '').join('\u0000').hashCode.toString();

Identity? _choose(
  List<Identity> identities,
  bool Function(String host) matches,
  bool Function(Map<String, String>? headers) signedIn,
  int? activeId,
) {
  final List<Identity> candidates = identities
      .where((identity) => matches(identity.host))
      .toList();
  if (candidates.isEmpty) return null;
  for (final Identity identity in candidates) {
    if (identity.id == activeId && signedIn(identity.headers)) {
      return identity;
    }
  }
  for (final Identity identity in candidates) {
    if (signedIn(identity.headers)) return identity;
  }
  for (final Identity identity in candidates) {
    if (identity.id == activeId) return identity;
  }
  return candidates.first;
}

/// Resolves the fanfic sessions from saved Gallery identities.
/// Returns guest sessions when no identity/provider exists
/// (tests, first run) instead of throwing.
Future<FanficSessions> resolveFanficSessions(BuildContext context) async {
  final IdentityClient identities;
  try {
    identities = context.read<IdentityClient>();
  } on Object {
    return const FanficSessions();
  }
  Client? activeClient;
  try {
    activeClient = context.read<Client>();
  } on Object {
    activeClient = null;
  }
  final List<Identity> all;
  try {
    all = await identities.all();
  } on Object {
    return const FanficSessions();
  }
  int? activeId;
  try {
    activeId = identities.identity.id;
  } on Object {
    activeId = null;
  }

  final List<Future<void>> pending = [];
  Future<void> flush() async {
    final List<Future<void>> writes = List.of(pending);
    pending.clear();
    await Future.wait(writes);
  }

  void persist(
    Identity identity,
    Map<String, String> headers,
    List<String> keys,
  ) {
    final Map<String, String> values = {
      for (final String key in keys)
        if (headers[key] != null) key: headers[key]!,
    };
    final List<String> clear = [
      for (final String key in keys)
        if (headers[key] == null) key,
    ];
    pending.add(
      identities.persistIdentityHeaderKeys(
        identity.id,
        values: values,
        clearKeys: clear,
      ),
    );
  }

  final Identity? deviantArtIdentity = _choose(
    all,
    isDeviantArtHost,
    hasDeviantArtSession,
    activeId,
  );
  DeviantArtSessionStore? deviantArtStore;
  if (deviantArtIdentity != null) {
    if (deviantArtIdentity.id == activeId && activeClient != null) {
      deviantArtStore = activeClient.deviantArtSession;
    } else {
      final String key =
          '${deviantArtIdentity.id}:'
          '${_fingerprint(deviantArtIdentity.headers, deviantArtSessionHeaders)}';
      deviantArtStore = _deviantArtStores.putIfAbsent(
        key,
        () => DeviantArtSessionStore(
          headers: deviantArtIdentity.headers,
          onHeadersChanged: (headers) =>
              persist(deviantArtIdentity, headers, deviantArtSessionHeaders),
        ),
      );
    }
  }

  final Identity? soFurryIdentity = _choose(
    all,
    isSoFurryHost,
    // Website-session-only identities count as signed in:
    // Adult Writing import reads through their cookies.
    (headers) =>
        hasSoFurrySession(headers) || soFurryWebsiteCookie(headers) != null,
    activeId,
  );
  SoFurrySessionStore? soFurryStore;
  if (soFurryIdentity != null) {
    if (soFurryIdentity.id == activeId && activeClient != null) {
      soFurryStore = activeClient.soFurrySession;
    } else {
      final String key =
          '${soFurryIdentity.id}:'
          '${_fingerprint(soFurryIdentity.headers, soFurrySessionHeaders)}';
      soFurryStore = _soFurryStores.putIfAbsent(
        key,
        () => SoFurrySessionStore(
          headers: soFurryIdentity.headers,
          onHeadersChanged: (headers) =>
              persist(soFurryIdentity, headers, soFurrySessionHeaders),
        ),
      );
    }
  }

  final Identity? furAffinityIdentity = _choose(
    all,
    isFurAffinityHost,
    hasFurAffinitySession,
    activeId,
  );
  final Identity? fListIdentity = _choose(
    all,
    isFListHost,
    hasFListSession,
    activeId,
  );
  final Identity? wildDreamIdentity = _choose(
    all,
    isWildDreamHost,
    hasWildDreamSession,
    activeId,
  );
  final Identity? pixivIdentity = _choose(
    all,
    isPixivHost,
    hasPixivSession,
    activeId,
  );
  final Identity? inkbunnyIdentity = _choose(
    all,
    isInkbunnyHost,
    (headers) => inkbunnySidFromHeaders(headers) != null,
    activeId,
  );
  final Identity? weasylIdentity = _choose(
    all,
    isWeasylHost,
    // §1283: named identity with its own API key (§680).
    (headers) => headers?[weasylApiKeyHeader]?.trim().isNotEmpty ?? false,
    activeId,
  );

  return FanficSessions(
    deviantArt: deviantArtStore,
    soFurry: soFurryStore,
    furAffinityHeaders: furAffinityIdentity?.headers,
    furAffinityUsername: furAffinityIdentity?.username,
    fListHeaders: fListIdentity?.headers,
    pixivHeaders: pixivIdentity?.headers,
    inkbunnyHeaders: inkbunnyIdentity?.headers,
    weasylHeaders: weasylIdentity?.headers,
    weasylUsername: weasylIdentity?.username,
    wildDreamHeaders: wildDreamIdentity?.headers,
    deviantArtUsername:
        deviantArtStore?.session?.username ?? deviantArtIdentity?.username,
    soFurryUsername:
        soFurryStore?.session?.username ?? soFurryIdentity?.username,
    soFurryWebsiteCookie:
        soFurryIdentity != null &&
            soFurryWebsiteAccountMatches(
              soFurryIdentity.headers,
              soFurryStore?.session?.username ?? soFurryIdentity.username,
            )
        ? soFurryWebsiteCookie(soFurryIdentity.headers)
        : null,
    flush: flush,
  );
}

/// A [FanficClient] carrying the reused Gallery sessions, or
/// [override] when a test injected one.
Future<FanficClient> fanficClientForContext(
  BuildContext context, {
  FanficClient? override,
}) async {
  if (override != null) return override;
  return FanficClient(sessions: await resolveFanficSessions(context));
}
