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

  /// Pixiv general and Pixiv R-18 are two sources sharing one
  /// website session (Okami 2026-12-10): adding either variant
  /// inherits the other's signed-in session and user id, so
  /// the user never signs in twice. The existing general
  /// identity row itself is never rewritten by this.
  Future<IdentityRequest> _inheritPixivSession(IdentityRequest item) async {
    if (!isPixivHost(item.host) || hasPixivSession(item.headers)) {
      return item;
    }
    final List<Identity> all = await select(identitiesTable).get();
    for (final Identity other in all) {
      if (!isPixivHost(other.host) || !hasPixivSession(other.headers)) {
        continue;
      }
      final Map<String, String> headers = Map.of(item.headers ?? const {});
      final String? cookie = other.headers?.entries
          .where((entry) => entry.key.toLowerCase() == 'cookie')
          .map((entry) => entry.value)
          .firstOrNull;
      if (cookie != null) headers['Cookie'] = cookie;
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

  /// Propagates a Pixiv identity's session cookie (or its
  /// removal on sign-out) to the other Pixiv variant, keeping
  /// the shared session in sync whichever source reconnects.
  Future<void> _syncPixivSession(Identity item) async {
    if (!isPixivHost(item.host)) return;
    final String? cookie = item.headers?.entries
        .where((entry) => entry.key.toLowerCase() == 'cookie')
        .map((entry) => entry.value)
        .firstOrNull;
    final List<Identity> all = await select(identitiesTable).get();
    for (final Identity other in all) {
      if (other.id == item.id || !isPixivHost(other.host)) continue;
      final Map<String, String> headers = Map.of(other.headers ?? const {});
      headers.removeWhere((key, value) => key.toLowerCase() == 'cookie');
      if (cookie != null) headers['Cookie'] = cookie;
      await (update(identitiesTable)..where((tbl) => tbl.id.equals(other.id)))
          .write(other.copyWith(headers: headers).toInsertable());
    }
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
      await (update(identitiesTable)
            ..where((tbl) => tbl.id.equals(conflict.id)))
          .write(conflict.copyWith(headers: item.headers).toInsertable());
      await _syncPixivSession(item);
      return;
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
