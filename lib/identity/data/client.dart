import 'dart:async';

import 'package:async/async.dart';
import 'package:drift/drift.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/foundation.dart';

/// §627: one source state per panel/tab — the panel's
/// IdentityClient. No hidden global Multimedia identity
/// fighting the selector/menu/content/actions.

class IdentityClient extends IdentityRepository with ChangeNotifier {
  IdentityClient({required GeneratedDatabase database, this.onCreate})
    : super(database) {
    // §733: persist MangaDex tokens renewed by the API
    // refresh back onto the identity that carried the
    // old refresh token, so the confirmed session
    // survives restarts instead of expiring in place.
    mangaDexOnTokensRefreshed = (oldRefresh, entries) async {
      for (final Identity identity in await all()) {
        if (!isMangaDexHost(identity.host)) continue;
        // §822: raw entries too — the validated reader
        // drops aged JWTs, so the rotated pair was never
        // persisted and the next start reused the dead
        // refresh token.
        final Map<String, String> stored = {
          ...customHostWebStorageRawEntries(identity.headers),
          ...customHostWebStorageSessionFromHeaders(identity.headers),
        };
        if (!stored.values.contains(oldRefresh)) continue;
        final String? encoded = encodeCustomHostWebStorageSession({
          ...stored,
          ...entries,
        });
        if (encoded == null) return;
        await persistIdentityHeaderKeys(
          identity.id,
          values: {customHostWebStorageSessionHeader: encoded},
        );
        return;
      }
    };
  }

  StreamSubscription<Identity?>? _subscription;

  final FutureOr<IdentityRequest> Function()? onCreate;

  bool _disposed = false;

  /// Bumped when the user explicitly reconnects the active
  /// identity's website session. The captured cookies can be
  /// identical to the stored ones, so the identity compares
  /// equal and the watch stream never notifies — the live
  /// client and its cached queries (a guest "No posts" Home,
  /// a comic served without pages) would otherwise survive
  /// the reconnect until a manual reload. The client provider
  /// keys on this revision, so bumping it rebuilds the client
  /// with a fresh query generation.
  int sessionRevision = 0;

  /// Forces a client rebuild after an explicit session
  /// reconnect/disconnect of the active identity, even when
  /// the stored headers did not change.
  void refreshSession() {
    sessionRevision++;
    if (!_disposed) notifyListeners();
  }

  /// [refreshSession] when [id] is the active identity;
  /// a no-op for a non-active identity or before activation.
  void refreshSessionIfActive(int id) {
    if (_identity?.id == id) refreshSession();
  }

  Future<void> _headerPersistQueue = Future<void>.value();

  Future<void> activate(int? id) async {
    _subscription?.cancel();
    Identity? result;
    Stream<Identity?>? stream;
    if (id != null) {
      stream = _find(id);
      result = await stream.firstOrNull;
    }
    if (result == null) {
      if (_disposed) return;
      result = (await page(page: 1, limit: 1)).singleOrNull;
      stream = _find(result?.id);
    }
    if (result == null) {
      if (onCreate == null) {
        throw StateError(
          'IdentitiesClient failed to activate because no identity '
          'was found and no onCreate callback was provided',
        );
      }
      if (_disposed) return;
      result = await add(await onCreate!());
      stream = _find(result.id);
    }
    result = await healPixivFamilySession(result);
    _identity = result;
    _subscription = stream!.listen(_onChanged);
    if (_disposed) return;
    notifyListeners();
  }

  Stream<Identity?> _find(int? id) => id == null
      ? Stream.value(null)
      : (select(
          identitiesTable,
        )..where((tbl) => tbl.id.equals(id))).watchSingleOrNull();

  Future<void> _onChanged(Identity? value) async {
    if (value == null) return activate(null);
    if (value == _identity) return;
    _identity = value;
    notifyListeners();
  }

  /// Writes [item] to storage and updates the in-memory identity
  /// without notifying listeners.
  ///
  /// For header-only rotations (a response rotated the stored
  /// cookies): the live Dio already carries the new header in
  /// memory, and the stored identity only needs to catch up. A
  /// notified replace would rebuild the whole `Client` — closing
  /// its Dio under any pending load and flashing the subtree blank
  /// through the traits loading layer — on every rotation.
  ///
  /// The in-memory identity is updated AFTER the write, not
  /// before: the watch stream replays its cached row
  /// asynchronously when it is (re-)listened to, and that stale
  /// push can land during the write. Updated before the write, it
  /// would compare unequal to the stale row, clobber the identity
  /// back to the old headers and notify — the rebuild this method
  /// exists to avoid. Updated after the write, the stale push
  /// still compares equal to the not-yet-updated identity, and the
  /// fresh echo after the write compares equal to the updated one,
  /// so neither notifies.
  ///
  /// Only for changes no listener needs to react to (stored
  /// headers). Anything the UI or the client is built from (host,
  /// username) must use [replace], which notifies.
  Future<void> replaceSilently(Identity item) async {
    await replace(item);
    _identity = item;
  }

  /// Persists only [values]/[clearKeys] on identity [id],
  /// serialized with other header writes. Unlike
  /// [replaceSilently], this is safe for a non-active identity:
  /// it never assigns that identity to [_identity]. When [id]
  /// is active, [_identity] catches up after the write without
  /// notifying, so the live Gallery client is not rebuilt.
  Future<void> persistIdentityHeaderKeys(
    int id, {
    Map<String, String> values = const {},
    Iterable<String> clearKeys = const [],
  }) {
    final Future<void> operation = _headerPersistQueue.then((_) async {
      final Identity? current = await getOrNull(id);
      if (current == null) return;
      final Map<String, String> headers = Map.of(current.headers ?? const {});
      for (final String key in clearKeys) {
        headers.remove(key);
      }
      headers.addAll(values);
      final Identity updated = current.copyWith(headers: headers);
      await replace(updated);
      if (_identity?.id == id) _identity = updated;
    });
    _headerPersistQueue = operation.catchError((Object _) {});
    return operation;
  }

  /// The stored row for [id], read once without opening a
  /// watch stream: status sections and capture saves refresh
  /// a possibly non-active identity from storage with this.
  Future<Identity?> storedIdentity(int id) => (select(
    identitiesTable,
  )..where((tbl) => tbl.id.equals(id))).getSingleOrNull();

  Identity? _identity;

  Identity get identity {
    if (_identity == null) {
      throw StateError(
        'IdentityClient was not activated before accessing '
        'the identity property',
      );
    }
    return _identity!;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
