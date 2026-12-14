import 'dart:math';

import 'package:drift/drift.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';

class NullToEmptyStringSqlConverter extends TypeConverter<String?, String> {
  const NullToEmptyStringSqlConverter();

  @override
  String? fromSql(String fromDb) => fromDb.isEmpty ? null : fromDb;

  @override
  String toSql(String? value) => value ?? '';
}

@UseRowClass(Identity, generateInsertable: true)
class IdentitiesTable extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get host => text()();
  TextColumn get username =>
      text().map(const NullToEmptyStringSqlConverter())();
  TextColumn get headers =>
      text().nullable().map(JsonSqlConverter.map<String>())();

  @override
  List<Set<Column<Object>>>? get uniqueKeys => [
    {host, username},
  ];
}

@DriftAccessor(tables: [IdentitiesTable])
class IdentityRepository extends DatabaseAccessor<GeneratedDatabase>
    with $IdentityRepositoryMixin {
  IdentityRepository(super.db);

  StreamFuture<int> length() {
    final Expression<int> count = identitiesTable.id.count();

    return (selectOnly(
      identitiesTable,
    )..addColumns([count])).map((row) => row.read(count)!).watchSingle().future;
  }

  StreamFuture<Identity?> getOrNull(int id) => (select(
    identitiesTable,
  )..where((tbl) => tbl.id.equals(id))).watchSingleOrNull().future;

  StreamFuture<Identity> get(int id) =>
      getOrNull(id).stream.map((e) => e!).future;

  SimpleSelectStatement<IdentitiesTable, Identity> _queryExpression({
    String? nameRegex,
    String? hostRegex,
    int? limit,
    int? offset,
  }) {
    final selectable = select(identitiesTable)
      ..orderBy([
        (t) => OrderingTerm(expression: t.host),
        (t) => OrderingTerm(expression: t.username),
      ]);
    if (nameRegex != null) {
      selectable.where(
        (tbl) => tbl.username.regexp(nameRegex, caseSensitive: false),
      );
    }
    if (hostRegex != null) {
      selectable.where(
        (tbl) => tbl.host.regexp(hostRegex, caseSensitive: false),
      );
    }
    assert(
      offset == null || limit != null,
      'Cannot specify offset without limit!',
    );
    if (limit != null) {
      selectable.limit(limit, offset: offset);
    }
    return selectable;
  }

  StreamFuture<List<Identity>> page({
    required int page,
    int? limit,
    String? nameRegex,
    String? hostRegex,
  }) {
    limit ??= 80;
    int offset = (max(1, page) - 1) * limit;
    return _queryExpression(
      nameRegex: nameRegex,
      hostRegex: hostRegex,
      limit: limit,
      offset: offset,
    ).watch().future;
  }

  StreamFuture<List<Identity>> all({String? nameRegex, String? hostRegex}) {
    return _queryExpression(
      nameRegex: nameRegex,
      hostRegex: hostRegex,
    ).watch().future;
  }

  /// Adds an identity, or updates the existing row with the
  /// same host+username (unique key) instead of failing with
  /// a constraint error whose message embeds the headers —
  /// OAuth reconnects hit exactly that duplicate.
  Future<Identity> add(IdentityRequest item) async {
    item = await _inheritPixivSession(item);
    final IdentityCompanion companion = item.toCompanion();
    final Identity? existing =
        await (select(identitiesTable)..where(
              (tbl) =>
                  tbl.host.equals(companion.host.value) &
                  tbl.username.equals(item.username ?? ''),
            ))
            .getSingleOrNull();
    if (existing == null) {
      return into(identitiesTable).insertReturning(companion);
    }
    final Identity updated = existing.copyWith(headers: item.headers);
    await replace(updated);
    return updated;
  }

  Future<void> addAll(List<IdentityRequest> items) async => batch(
    (batch) => batch.insertAll(
      identitiesTable,
      items.map((item) => item.toCompanion()),
    ),
  );

  Future<void> remove(Identity item) async =>
      (delete(identitiesTable)..where((tbl) => tbl.id.equals(item.id))).go();

  Future<void> removeAll(List<Identity> items) async => (delete(
    identitiesTable,
  )..where((tbl) => tbl.id.isIn(items.map((e) => e.id)))).go();

  /// Pixiv general, Pixiv R-18 and BOOTH share one Pixiv
  /// sign-in (Okami 2026-12-10/11): adding any of them
  /// inherits the family session jar and user id, so the
  /// user never signs in twice. BOOTH was added as a bare
  /// guest preset and never received the jar stored on the
  /// Pixiv identity, so its listing failed on the phone
  /// (2026-12-11) while Pixiv itself was signed in.
  bool _isPixivFamilyIdentityHost(String host) =>
      isPixivHost(host) || isBoothHost(host) || isFanboxHost(host);

  Future<IdentityRequest> _inheritPixivSession(IdentityRequest item) async {
    if (!_isPixivFamilyIdentityHost(item.host) ||
        hasPixivFamilySession(item.headers, item.host)) {
      return item;
    }
    final List<Identity> all = await select(identitiesTable).get();
    // Prefer a sibling whose jar actually holds THIS host's
    // session: a Pixiv-only jar has no BOOTH plaza cookie and
    // inheriting it left BOOTH reading as guest (401).
    final List<Identity> siblings = [
      ...all.where(
        (other) =>
            _isPixivFamilyIdentityHost(other.host) &&
            hasPixivFamilySession(other.headers, item.host),
      ),
      ...all.where(
        (other) =>
            _isPixivFamilyIdentityHost(other.host) &&
            hasPixivFamilySession(other.headers, other.host),
      ),
    ];
    for (final Identity other in siblings) {
      final Map<String, String> headers = Map.of(item.headers ?? const {});
      final String? cookie = other.headers?.entries
          .where((entry) => entry.key.toLowerCase() == 'cookie')
          .map((entry) => entry.value)
          .firstOrNull;
      final String? merged = mergePixivFamilyCookieHeaders(
        headers.entries
            .where((entry) => entry.key.toLowerCase() == 'cookie')
            .map((entry) => entry.value)
            .firstOrNull,
        cookie,
      );
      if (merged != null) headers['Cookie'] = merged;
      return IdentityRequest(
        host: item.host,
        username:
            other.username ??
            pixivUserIdFromSession(other.headers)?.toString() ??
            item.username,
        headers: headers,
      );
    }
    return item;
  }

  /// Propagates a family identity's session jar (or its
  /// removal on sign-out) to the other family sources
  /// (Pixiv variants and BOOTH), keeping the shared session
  /// in sync whichever source reconnects.
  Future<void> _syncPixivSession(Identity item) async {
    if (!_isPixivFamilyIdentityHost(item.host)) return;
    final String? cookie = item.headers?.entries
        .where((entry) => entry.key.toLowerCase() == 'cookie')
        .map((entry) => entry.value)
        .firstOrNull;
    final List<Identity> all = await select(identitiesTable).get();
    for (final Identity other in all) {
      if (other.id == item.id || !_isPixivFamilyIdentityHost(other.host)) {
        continue;
      }
      final Map<String, String> headers = Map.of(other.headers ?? const {});
      final String? existing = headers.entries
          .where((entry) => entry.key.toLowerCase() == 'cookie')
          .map((entry) => entry.value)
          .firstOrNull;
      headers.removeWhere((key, value) => key.toLowerCase() == 'cookie');
      // Merge, never overwrite: a Pixiv-only reconnect jar
      // carries no BOOTH/FANBOX cookie and verbatim sync
      // wiped their sessions (§124). A null jar is sign-out
      // and still clears every sibling.
      final String? merged = cookie == null
          ? null
          : mergePixivFamilyCookieHeaders(existing, cookie);
      if (merged != null) headers['Cookie'] = merged;
      await (update(identitiesTable)..where((tbl) => tbl.id.equals(other.id)))
          .write(other.copyWith(headers: headers).toInsertable());
    }
  }

  /// Heals a family identity created before the jar was
  /// shared with it (the BOOTH guest preset, 2026-12-11):
  /// copies the jar from a signed-in sibling and persists
  /// it, so activating BOOTH uses the Pixiv session instead
  /// of reading as a bare guest. No-op when it already has
  /// its own session or no sibling is signed in.
  Future<Identity> healPixivFamilySession(Identity item) async {
    if (!_isPixivFamilyIdentityHost(item.host)) return item;
    final List<Identity> all = await select(identitiesTable).get();
    Identity? sibling;
    for (final Identity other in all) {
      if (other.id != item.id &&
          _isPixivFamilyIdentityHost(other.host) &&
          hasPixivFamilySession(other.headers, item.host)) {
        sibling = other;
        break;
      }
    }
    if (sibling == null) {
      for (final Identity other in all) {
        if (other.id != item.id &&
            _isPixivFamilyIdentityHost(other.host) &&
            hasPixivFamilySession(other.headers, other.host)) {
          sibling = other;
          break;
        }
      }
    }
    // Username healing (§109): a BOOTH/FANBOX identity saved
    // as a bare guest (username forced null) takes the named
    // family sibling's username, so the profile shows instead
    // of Anonymous. A duplicate guest row next to an existing
    // named row for the same host resolves to the named row.
    String? username = item.username;
    if ((username == null || username.isEmpty) &&
        (isBoothHost(item.host) || isFanboxHost(item.host))) {
      final Identity? named = all
          .where(
            (other) =>
                other.id != item.id &&
                normalizeHostUrl(other.host) == normalizeHostUrl(item.host) &&
                (other.username?.isNotEmpty ?? false),
          )
          .firstOrNull;
      if (named != null) {
        item = named;
        username = named.username;
      } else if (sibling?.username?.isNotEmpty ?? false) {
        username = sibling!.username;
      }
    }
    final bool needsSession =
        !hasPixivFamilySession(item.headers, item.host) && sibling != null;
    if (!needsSession && username == item.username) return item;
    final Map<String, String> headers = Map.of(item.headers ?? const {});
    if (needsSession) {
      final String? cookie = sibling.headers?.entries
          .where((entry) => entry.key.toLowerCase() == 'cookie')
          .map((entry) => entry.value)
          .firstOrNull;
      if (cookie == null && username == item.username) return item;
      if (cookie != null) {
        final String? existing = headers.entries
            .where((entry) => entry.key.toLowerCase() == 'cookie')
            .map((entry) => entry.value)
            .firstOrNull;
        headers.removeWhere((key, value) => key.toLowerCase() == 'cookie');
        final String? merged = mergePixivFamilyCookieHeaders(existing, cookie);
        if (merged != null) headers['Cookie'] = merged;
      }
    }
    final Identity healed = item.copyWith(username: username, headers: headers);
    await (update(
      identitiesTable,
    )..where((tbl) => tbl.id.equals(item.id))).write(healed.toInsertable());
    return healed;
  }

  Future<void> replace(Identity item) async {
    // Renaming onto an existing host+username row (OAuth
    // reconnect on a guest identity) updates that row's
    // headers instead of violating the unique key.
    final Identity? conflict =
        await (select(identitiesTable)..where(
              (tbl) =>
                  tbl.host.equals(item.host) &
                  tbl.username.equals(item.username ?? '') &
                  tbl.id.equals(item.id).not(),
            ))
            .getSingleOrNull();
    if (conflict != null) {
      Identity updated = conflict.copyWith(headers: item.headers);
      if (identityAvatarInvalidated(conflict, updated)) {
        updated = identityWithoutAvatarCheck(updated);
      }
      await (update(identitiesTable)
            ..where((tbl) => tbl.id.equals(conflict.id)))
          .write(updated.toInsertable());
      await _syncPixivSession(item);
      return;
    }
    final Identity? stored = await (select(
      identitiesTable,
    )..where((tbl) => tbl.id.equals(item.id))).getSingleOrNull();
    if (stored != null && identityAvatarInvalidated(stored, item)) {
      item = identityWithoutAvatarCheck(item);
    }
    await (update(
      identitiesTable,
    )..where((tbl) => tbl.id.equals(item.id))).write(item.toInsertable());
    await _syncPixivSession(item);
  }
}

extension IdentityRequestCompanion on IdentityRequest {
  IdentityCompanion toCompanion() => IdentityCompanion(
    host: Value(normalizeHostUrl(host)),
    username: Value(username),
    headers: Value(headers),
  );
}
