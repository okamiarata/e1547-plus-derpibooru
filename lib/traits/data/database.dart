import 'package:drift/drift.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/traits/traits.dart';

@UseRowClass(Traits, generateInsertable: true)
class TraitsTable extends Table {
  IntColumn get id => integer().references(
    IdentitiesTable,
    #id,
    onUpdate: KeyAction.cascade,
    onDelete: KeyAction.cascade,
  )();
  IntColumn get userId => integer().nullable()();
  TextColumn get denylist => text().map(JsonSqlConverter.list<String>())();
  TextColumn get homeTags => text()();
  TextColumn get avatar => text().nullable()();
  IntColumn get perPage => integer().nullable()();
  BoolColumn get writeHistory => boolean().nullable()();
  BoolColumn get trimHistory => boolean().nullable()();

  @override
  Set<Column<Object>>? get primaryKey => {id};
}

@DriftAccessor(tables: [IdentitiesTable, TraitsTable])
class TraitsRepository extends DatabaseAccessor<GeneratedDatabase>
    with $TraitsRepositoryMixin {
  TraitsRepository(super.db);

  StreamFuture<Traits?> getOrNull(int id) {
    return (select(
      traitsTable,
    )..where((t) => t.id.equals(id))).watchSingleOrNull().future;
  }

  StreamFuture<Traits> get(int id) =>
      getOrNull(id).stream.map((event) => event!).future;

  Future<Traits> add(TraitsRequest value) async {
    final Traits inserted = await into(traitsTable).insertReturning(
      TraitsCompanion(
        id: Value(value.identity),
        userId: Value(value.userId),
        denylist: Value(value.denylist),
        avatar: Value(value.avatar),
        perPage: Value(value.perPage),
        homeTags: Value(value.homeTags),
        writeHistory: Value(value.writeHistory),
        trimHistory: Value(value.trimHistory),
      ),
    );
    // A Pixiv variant created after blocks exist on its
    // sibling inherits them (see [syncPixivDenylist]).
    return await syncPixivDenylist(value.identity) ?? inserted;
  }

  Future<void> remove(Traits value) =>
      (delete(traitsTable)..where((t) => t.id.equals(value.id))).go();

  Future<void> replace(Traits value) async {
    await update(traitsTable).replace(value.toInsertable());
    await _propagatePixivDenylist(value);
  }

  /// Pixiv general and Pixiv R-18 are two identities sharing
  /// one account/session, so their local denylists (Block)
  /// are one list: blocking in either hides the user in
  /// both, and unblocking propagates the same way (Okami
  /// 2026-12-12). Traits are stored per identity, so the
  /// list is mirrored between the sibling rows here — the
  /// one place every denylist write passes through. Only
  /// Pixiv hosts mirror; BOOTH/FANBOX keep their own.
  ///
  /// Siblings are the Pixiv identities of the same account:
  /// same username (or session user id). A guest variant
  /// with no account key mirrors the named ones only when a
  /// single Pixiv account exists, so two accounts' blocks
  /// never merge through a guest row.
  Future<List<Identity>> _pixivSiblings(Identity own) async {
    if (!isPixivHost(own.host)) return const [];
    final List<Identity> pixiv = [
      for (final Identity identity in await select(identitiesTable).get())
        if (isPixivHost(identity.host)) identity,
    ];
    String keyOf(Identity identity) {
      final String username = (identity.username ?? '').trim().toLowerCase();
      if (username.isNotEmpty) return username;
      return pixivUserIdFromSession(identity.headers)?.toString() ?? '';
    }

    final String ownKey = keyOf(own);
    final Set<String> namedKeys = {
      for (final Identity identity in pixiv)
        if (keyOf(identity).isNotEmpty) keyOf(identity),
    };
    return [
      for (final Identity identity in pixiv)
        if (identity.id != own.id &&
            (keyOf(identity) == ownKey ||
                (keyOf(identity).isEmpty && namedKeys.length <= 1) ||
                (ownKey.isEmpty && namedKeys.length <= 1)))
          identity,
    ];
  }

  Future<Identity?> _identityOrNull(int id) => (select(
    identitiesTable,
  )..where((tbl) => tbl.id.equals(id))).getSingleOrNull();

  /// Writes [value]'s denylist to its Pixiv siblings exactly
  /// (removals included, so Unblock in one variant unblocks
  /// in the other).
  Future<void> _propagatePixivDenylist(Traits value) async {
    final Identity? own = await _identityOrNull(value.id);
    if (own == null) return;
    for (final Identity sibling in await _pixivSiblings(own)) {
      await (update(traitsTable)..where((tbl) => tbl.id.equals(sibling.id)))
          .write(TraitsCompanion(denylist: Value(value.denylist)));
    }
  }

  /// Heals a desynced Pixiv pair (blocks saved before the
  /// mirroring existed, or a variant created later): unions
  /// the denylists of [identityId] and its Pixiv siblings,
  /// writes the union to every row, and returns the merged
  /// traits for [identityId] (null when it has no traits row
  /// or is not Pixiv). Unblocks cannot resurrect through
  /// this: [replace] propagates removals immediately, so a
  /// later union only sees already-mirrored lists.
  ///
  /// A bare 白袜 entry (white socks, in Okami's Pixiv
  /// denylist 2026-12-12) is re-scoped to
  /// [pixivWhiteSocksDenylistEntry] here: it is not a minor
  /// signal by itself, so safe works keep showing while
  /// non-safe ones stay hidden. The entry stays editable —
  /// deleting it removes it for good (nothing re-seeds an
  /// existing identity); only the bare form is re-scoped.
  Future<Traits?> syncPixivDenylist(int identityId) async {
    final Identity? own = await _identityOrNull(identityId);
    if (own == null || !isPixivHost(own.host)) return null;
    final List<Identity> siblings = await _pixivSiblings(own);
    final List<Traits> rows =
        await (select(traitsTable)..where(
              (tbl) => tbl.id.isIn([identityId, ...siblings.map((e) => e.id)]),
            ))
            .get();
    Traits? ownRow;
    final List<String> union = [];
    // Own entries first, then siblings', order preserved.
    for (final Traits row in [
      ...rows.where((row) => row.id == identityId),
      ...rows.where((row) => row.id != identityId),
    ]) {
      if (row.id == identityId) ownRow = row;
      for (final String entry in row.denylist) {
        final String scoped = entry.trim() == pixivWhiteSocksTag
            ? pixivWhiteSocksDenylistEntry
            : entry;
        if (!union.contains(scoped)) union.add(scoped);
      }
    }
    if (ownRow == null) return null;
    for (final Traits row in rows) {
      if (row.denylist.length == union.length &&
          row.denylist.every(union.contains)) {
        continue;
      }
      await (update(traitsTable)..where((tbl) => tbl.id.equals(row.id))).write(
        TraitsCompanion(denylist: Value(union)),
      );
    }
    return ownRow.copyWith(denylist: union);
  }
}
