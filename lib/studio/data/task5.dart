import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:e1547/studio/data/studio_repository.dart';
import 'package:e1547/studio/data/wiki_article.dart';
import 'package:saf_util/saf_util.dart';
import 'package:saf_util/saf_util_platform_interface.dart' show SafDocumentFile;

/// Task 5 local sections (Okami 2026-12-12): Materials offers,
/// Shop Lists, Services/Subscriptions, Wishlist and Downloads.
/// Shop sources are added later; every row here is manual/local
/// first, so a future shop import only fills these same fields.
class MaterialOffer {
  const MaterialOffer({
    this.id,
    required this.materialId,
    required this.provider,
    this.price = 0,
    this.currency = 'MXN',
    this.link = '',
    this.imageUrl = '',
    this.nsfw = false,
  });
  factory MaterialOffer.fromRow(Map<String, Object?> r) => MaterialOffer(
    id: r['id'] as int?,
    materialId: r['material_id'] as int? ?? 0,
    provider: r['provider'] as String? ?? '',
    price: (r['price'] as num?)?.toDouble() ?? 0,
    currency: r['currency'] as String? ?? 'MXN',
    link: r['link'] as String? ?? '',
    imageUrl: r['image_url'] as String? ?? '',
    nsfw: (r['nsfw'] as int? ?? 0) != 0,
  );
  final int? id;
  final int materialId;
  final String provider;
  final double price;
  final String currency;
  final String link;
  final String imageUrl;
  final bool nsfw;
}

class ShopList {
  const ShopList({
    this.id,
    required this.name,
    this.workId,
    this.items = const [],
  });
  final int? id;
  final String name;
  final int? workId;
  final List<ShopListItem> items;
  bool get isFinished =>
      items.isNotEmpty && items.every((e) => e.bought && e.paid);
  Map<String, double> get totalsByCurrency {
    final totals = <String, double>{};
    for (final e in items)
      totals.update(
        e.currency,
        (v) => v + e.price * e.quantity,
        ifAbsent: () => e.price * e.quantity,
      );
    return totals;
  }
}

class ShopListItem {
  const ShopListItem({
    this.id,
    required this.listId,
    this.materialId,
    this.offerId,
    required this.name,
    this.provider = '',
    this.price = 0,
    this.currency = 'MXN',
    this.quantity = 1,
    this.bought = false,
    this.paid = false,
    this.link = '',
  });
  factory ShopListItem.fromRow(Map<String, Object?> r) => ShopListItem(
    id: r['id'] as int?,
    listId: r['list_id'] as int? ?? 0,
    materialId: r['material_id'] as int?,
    offerId: r['offer_id'] as int?,
    name: r['name'] as String? ?? '',
    provider: r['provider'] as String? ?? '',
    price: (r['price'] as num?)?.toDouble() ?? 0,
    currency: r['currency'] as String? ?? 'MXN',
    quantity: (r['quantity'] as num?)?.toInt() ?? 1,
    bought: (r['bought'] as int? ?? 0) != 0,
    paid: (r['paid'] as int? ?? 0) != 0,
    link: r['link'] as String? ?? '',
  );
  final int? id;
  final int listId;
  final int? materialId;
  final int? offerId;
  final String name;
  final String provider;
  final double price;
  final String currency;
  final int quantity;
  final bool bought;
  final bool paid;
  final String link;
  ShopListItem copyWith({bool? bought, bool? paid}) => ShopListItem(
    id: id,
    listId: listId,
    materialId: materialId,
    offerId: offerId,
    name: name,
    provider: provider,
    price: price,
    currency: currency,
    quantity: quantity,
    bought: bought ?? this.bought,
    paid: paid ?? this.paid,
    link: link,
  );
}

enum ServiceScope { service, wishlist }

enum ServicePeriod { none, monthly, yearly, lifetime }

class StudioService {
  const StudioService({
    this.id,
    this.scope = ServiceScope.service,
    required this.name,
    this.provider = '',
    this.price = 0,
    this.currency = 'MXN',
    this.link = '',
    this.imageUrl = '',
    this.period = ServicePeriod.none,
    this.active = true,
    this.installmentsTotal = 1,
    this.installmentsPaid = 0,
    this.nsfw = false,
    this.notes = '',
    this.sourceHost = '',
    this.sourcePostId,
  });
  factory StudioService.fromRow(Map<String, Object?> r) => StudioService(
    id: r['id'] as int?,
    scope: r['scope'] == 'wishlist'
        ? ServiceScope.wishlist
        : ServiceScope.service,
    name: r['name'] as String? ?? '',
    provider: r['provider'] as String? ?? '',
    price: (r['price'] as num?)?.toDouble() ?? 0,
    currency: r['currency'] as String? ?? 'MXN',
    link: r['link'] as String? ?? '',
    imageUrl: r['image_url'] as String? ?? '',
    period: ServicePeriod.values.firstWhere(
      (e) => e.name == r['period'],
      orElse: () => ServicePeriod.none,
    ),
    active: (r['active'] as int? ?? 1) != 0,
    installmentsTotal: (r['installments_total'] as num?)?.toInt() ?? 1,
    installmentsPaid: (r['installments_paid'] as num?)?.toInt() ?? 0,
    nsfw: (r['nsfw'] as int? ?? 0) != 0,
    notes: r['notes'] as String? ?? '',
    sourceHost: r['source_host'] as String? ?? '',
    sourcePostId: r['source_post_id'] as int?,
  );
  final int? id;
  final ServiceScope scope;
  final String name;
  final String provider;
  final double price;
  final String currency;
  final String link;
  final String imageUrl;
  final ServicePeriod period;
  final bool active;
  final int installmentsTotal;
  final int installmentsPaid;
  final bool nsfw;
  final String notes;
  final String sourceHost;
  final int? sourcePostId;
  bool get isSubscription =>
      period == ServicePeriod.monthly || period == ServicePeriod.yearly;
  StudioService copyWith({bool? active, int? installmentsPaid}) =>
      StudioService(
        id: id,
        scope: scope,
        name: name,
        provider: provider,
        price: price,
        currency: currency,
        link: link,
        imageUrl: imageUrl,
        period: period,
        active: active ?? this.active,
        installmentsTotal: installmentsTotal,
        installmentsPaid: installmentsPaid ?? this.installmentsPaid,
        nsfw: nsfw,
        notes: notes,
        sourceHost: sourceHost,
        sourcePostId: sourcePostId,
      );
}

enum DownloadCategory { posts, wikis, feeds, fanfics, characters }

/// One Downloads row (task 10, §179): the full info lives in
/// the app ([metadata] carries everything the surface knew —
/// tags, author, rating, chapters, …); only the file itself
/// sits on the phone when there is one (a downloaded post in
/// the chosen folder). Feed/wiki/fanfic/character content is
/// already stored in the app database, so those rows point at
/// it (`local_id` / `mark_key` in [metadata]) instead of
/// copying it.
class StudioDownload {
  const StudioDownload({
    this.id,
    required this.category,
    required this.title,
    this.source = '',
    this.url = '',
    this.filePath = '',
    this.metadata = const {},
    this.nsfw = false,
    this.createdAt,
  });
  factory StudioDownload.fromRow(Map<String, Object?> r) {
    Map<String, Object?> meta = {};
    try {
      final d = jsonDecode(r['metadata'] as String? ?? '{}');
      if (d is Map) meta = d.cast<String, Object?>();
    } catch (_) {}
    return StudioDownload(
      id: r['id'] as int?,
      category: DownloadCategory.values.firstWhere(
        (e) => e.name == r['category'],
        orElse: () => DownloadCategory.posts,
      ),
      title: r['title'] as String? ?? '',
      source: r['source'] as String? ?? '',
      url: r['url'] as String? ?? '',
      filePath: r['file_path'] as String? ?? '',
      metadata: meta,
      nsfw: (r['nsfw'] as int? ?? 0) != 0,
      createdAt: DateTime.tryParse(r['created_at'] as String? ?? ''),
    );
  }
  final int? id;
  final DownloadCategory category;
  final String title;
  final String source;
  final String url;
  final String filePath;
  final Map<String, Object?> metadata;
  final bool nsfw;
  final DateTime? createdAt;

  String get imageUrl => metadata['image_url'] as String? ?? '';

  /// Local story/character id this row points at, when any.
  int? get localId => (metadata['local_id'] as num?)?.toInt();

  /// Feed-mark key (feeds/wikis), when any.
  String get markKey => metadata['mark_key'] as String? ?? '';

  /// Deleted from Downloads: the row stays as a tombstone so
  /// the automatic sync does not resurrect it; downloading /
  /// importing the same item again clears it.
  bool get isDeleted => metadata['deleted'] == true;
}

extension Task5Repository on StudioRepository {
  void _bumpTask5() => StudioRepository.version.value++;
  Future<List<MaterialOffer>> materialOffers(int materialId) async =>
      (await database
              .customSelect(
                'SELECT * FROM studio_material_offers_table WHERE material_id = ? ORDER BY price, id',
                variables: [Variable(materialId)],
              )
              .get())
          .map((r) => MaterialOffer.fromRow(r.data))
          .toList();
  Future<int> saveMaterialOffer(MaterialOffer o) async {
    final now = DateTime.now().toIso8601String();
    int id;
    if (o.id == null) {
      id = await database.customInsert(
        'INSERT INTO studio_material_offers_table (material_id,provider,price,currency,link,image_url,nsfw,created_at,updated_at) VALUES (?,?,?,?,?,?,?,?,?)',
        variables: [
          o.materialId,
          o.provider,
          o.price,
          o.currency,
          o.link,
          o.imageUrl,
          o.nsfw ? 1 : 0,
          now,
          now,
        ].map(Variable.new).toList(),
      );
    } else {
      id = o.id!;
      await database.customStatement(
        'UPDATE studio_material_offers_table SET provider=?,price=?,currency=?,link=?,image_url=?,nsfw=?,updated_at=? WHERE id=?',
        [
          o.provider,
          o.price,
          o.currency,
          o.link,
          o.imageUrl,
          o.nsfw ? 1 : 0,
          now,
          id,
        ],
      );
    }
    _bumpTask5();
    return id;
  }

  Future<void> deleteMaterialOffer(int id) async {
    await database.customStatement(
      'DELETE FROM studio_material_offers_table WHERE id=?',
      [id],
    );
    _bumpTask5();
  }

  Future<List<ShopList>> allShopLists() async {
    final lists = await database
        .customSelect(
          'SELECT * FROM studio_shop_lists_table ORDER BY updated_at DESC,id DESC',
        )
        .get();
    final result = <ShopList>[];
    for (final r in lists) {
      final id = r.data['id'] as int;
      final items =
          (await database
                  .customSelect(
                    'SELECT * FROM studio_shop_list_items_table WHERE list_id=? ORDER BY id',
                    variables: [Variable(id)],
                  )
                  .get())
              .map((e) => ShopListItem.fromRow(e.data))
              .toList();
      result.add(
        ShopList(
          id: id,
          name: r.data['name'] as String? ?? '',
          workId: r.data['work_id'] as int?,
          items: items,
        ),
      );
    }
    return result;
  }

  Future<int> saveShopList(ShopList list) async {
    final now = DateTime.now().toIso8601String();
    int id;
    if (list.id == null) {
      id = await database.customInsert(
        'INSERT INTO studio_shop_lists_table (name,work_id,created_at,updated_at) VALUES (?,?,?,?)',
        variables: [
          list.name,
          list.workId,
          now,
          now,
        ].map(Variable.new).toList(),
      );
    } else {
      id = list.id!;
      await database.customStatement(
        'UPDATE studio_shop_lists_table SET name=?,work_id=?,updated_at=? WHERE id=?',
        [list.name, list.workId, now, id],
      );
    }
    _bumpTask5();
    return id;
  }

  Future<void> deleteShopList(int id) async {
    await database.customStatement(
      'DELETE FROM studio_shop_list_items_table WHERE list_id=?',
      [id],
    );
    await database.customStatement(
      'DELETE FROM studio_shop_lists_table WHERE id=?',
      [id],
    );
    _bumpTask5();
  }

  Future<int> saveShopListItem(ShopListItem e) async {
    final now = DateTime.now().toIso8601String();
    int id;
    if (e.id == null) {
      id = await database.customInsert(
        'INSERT INTO studio_shop_list_items_table (list_id,material_id,offer_id,name,provider,price,currency,quantity,bought,paid,link,created_at,updated_at) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)',
        variables: [
          e.listId,
          e.materialId,
          e.offerId,
          e.name,
          e.provider,
          e.price,
          e.currency,
          e.quantity,
          e.bought ? 1 : 0,
          e.paid ? 1 : 0,
          e.link,
          now,
          now,
        ].map(Variable.new).toList(),
      );
    } else {
      id = e.id!;
      await database.customStatement(
        'UPDATE studio_shop_list_items_table SET material_id=?,offer_id=?,name=?,provider=?,price=?,currency=?,quantity=?,bought=?,paid=?,link=?,updated_at=? WHERE id=?',
        [
          e.materialId,
          e.offerId,
          e.name,
          e.provider,
          e.price,
          e.currency,
          e.quantity,
          e.bought ? 1 : 0,
          e.paid ? 1 : 0,
          e.link,
          now,
          id,
        ],
      );
    }
    await database.customStatement(
      'UPDATE studio_shop_lists_table SET updated_at=? WHERE id=?',
      [now, e.listId],
    );
    _bumpTask5();
    return id;
  }

  Future<void> deleteShopListItem(int id) async {
    await database.customStatement(
      'DELETE FROM studio_shop_list_items_table WHERE id=?',
      [id],
    );
    _bumpTask5();
  }

  /// Auto-create (once) the Shop List for a Request/Project from
  /// its picked materials, choosing each material's cheapest
  /// known offer when offers exist.
  Future<int> ensureShopListForWork({
    required int workId,
    required String title,
    required List<
      ({int? materialId, String name, double price, String currency})
    >
    materials,
  }) async {
    final existing = await database
        .customSelect(
          'SELECT id FROM studio_shop_lists_table WHERE work_id=? ORDER BY id LIMIT 1',
          variables: [Variable(workId)],
        )
        .get();
    if (existing.isNotEmpty) return existing.first.data['id'] as int;
    final id = await saveShopList(ShopList(name: title, workId: workId));
    for (final m in materials) {
      MaterialOffer? offer;
      if (m.materialId != null) {
        final offers = await materialOffers(m.materialId!);
        if (offers.isNotEmpty) offer = offers.first;
      }
      await saveShopListItem(
        ShopListItem(
          listId: id,
          materialId: m.materialId,
          offerId: offer?.id,
          name: m.name,
          provider: offer?.provider ?? '',
          price: offer?.price ?? m.price,
          currency: offer?.currency ?? m.currency,
          link: offer?.link ?? '',
        ),
      );
    }
    return id;
  }

  Future<List<StudioService>> allServices(ServiceScope scope) async =>
      (await database
              .customSelect(
                'SELECT * FROM studio_services_table WHERE scope=? ORDER BY active DESC,updated_at DESC,id DESC',
                variables: [Variable(scope.name)],
              )
              .get())
          .map((r) => StudioService.fromRow(r.data))
          .toList();
  Future<int> saveService(StudioService s) async {
    final now = DateTime.now().toIso8601String();
    int id;
    if (s.id == null) {
      id = await database.customInsert(
        'INSERT INTO studio_services_table (scope,name,provider,price,currency,link,image_url,period,active,installments_total,installments_paid,nsfw,notes,source_host,source_post_id,created_at,updated_at) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
        variables: [
          s.scope.name,
          s.name,
          s.provider,
          s.price,
          s.currency,
          s.link,
          s.imageUrl,
          s.period.name,
          s.active ? 1 : 0,
          s.installmentsTotal,
          s.installmentsPaid,
          s.nsfw ? 1 : 0,
          s.notes,
          s.sourceHost,
          s.sourcePostId,
          now,
          now,
        ].map(Variable.new).toList(),
      );
    } else {
      id = s.id!;
      await database.customStatement(
        'UPDATE studio_services_table SET scope=?,name=?,provider=?,price=?,currency=?,link=?,image_url=?,period=?,active=?,installments_total=?,installments_paid=?,nsfw=?,notes=?,source_host=?,source_post_id=?,updated_at=? WHERE id=?',
        [
          s.scope.name,
          s.name,
          s.provider,
          s.price,
          s.currency,
          s.link,
          s.imageUrl,
          s.period.name,
          s.active ? 1 : 0,
          s.installmentsTotal,
          s.installmentsPaid,
          s.nsfw ? 1 : 0,
          s.notes,
          s.sourceHost,
          s.sourcePostId,
          now,
          id,
        ],
      );
    }
    _bumpTask5();
    return id;
  }

  Future<void> deleteService(int id) async {
    await database.customStatement(
      'DELETE FROM studio_services_table WHERE id=?',
      [id],
    );
    _bumpTask5();
  }

  Future<List<StudioDownload>> allDownloads([
    DownloadCategory? category,
  ]) async =>
      (await database
              .customSelect(
                category == null
                    ? 'SELECT * FROM studio_downloads_table ORDER BY created_at DESC,id DESC'
                    : 'SELECT * FROM studio_downloads_table WHERE category=? ORDER BY created_at DESC,id DESC',
                variables: category == null ? [] : [Variable(category.name)],
              )
              .get())
          .map((r) => StudioDownload.fromRow(r.data))
          .where((d) => !d.isDeleted)
          .toList();

  Future<int> saveDownload(StudioDownload d) => recordDownload(d);

  /// The existing row for the same item: same category + url,
  /// or same category + `dedupe_key` metadata when there is no
  /// url (Wolfery character, local book, …).
  Future<StudioDownload?> findDownload(StudioDownload d) async {
    final List<StudioDownload> rows = await allDownloadsIncludingDeleted(
      d.category,
    );
    final Object? key = d.metadata['dedupe_key'];
    for (final StudioDownload row in rows) {
      if (d.url.isNotEmpty && row.url == d.url) return row;
      if (key != null && row.metadata['dedupe_key'] == key) return row;
    }
    return null;
  }

  Future<List<StudioDownload>> allDownloadsIncludingDeleted([
    DownloadCategory? category,
  ]) async =>
      (await database
              .customSelect(
                category == null
                    ? 'SELECT * FROM studio_downloads_table ORDER BY created_at DESC,id DESC'
                    : 'SELECT * FROM studio_downloads_table WHERE category=? ORDER BY created_at DESC,id DESC',
                variables: category == null ? [] : [Variable(category.name)],
              )
              .get())
          .map((r) => StudioDownload.fromRow(r.data))
          .toList();

  /// Records a real download/import (task 10): upserts by
  /// category+url (or dedupe_key), merging metadata so a later
  /// surface only adds info, and clears a previous tombstone.
  /// Returns the row id (for the Ver/Open notice).
  Future<int> recordDownload(StudioDownload d) async {
    final StudioDownload? existing = await findDownload(d);
    final String now = DateTime.now().toIso8601String();
    final Map<String, Object?> metadata = {
      ...?existing?.metadata,
      ...d.metadata,
    }..remove('deleted');
    if (existing?.id == null) {
      final int id = await database.customInsert(
        'INSERT INTO studio_downloads_table (category,title,source,url,file_path,metadata,nsfw,created_at) VALUES (?,?,?,?,?,?,?,?)',
        variables: [
          d.category.name,
          d.title,
          d.source,
          d.url,
          d.filePath,
          jsonEncode(metadata),
          d.nsfw ? 1 : 0,
          now,
        ].map(Variable.new).toList(),
      );
      _bumpTask5();
      return id;
    }
    await database.customStatement(
      'UPDATE studio_downloads_table SET title=?,source=?,url=?,'
      'file_path=?,metadata=?,nsfw=?,created_at=? WHERE id=?',
      [
        d.title.isNotEmpty ? d.title : existing!.title,
        d.source.isNotEmpty ? d.source : existing!.source,
        d.url.isNotEmpty ? d.url : existing!.url,
        d.filePath.isNotEmpty ? d.filePath : existing!.filePath,
        jsonEncode(metadata),
        d.nsfw || existing!.nsfw ? 1 : 0,
        now,
        existing!.id,
      ],
    );
    _bumpTask5();
    return existing.id!;
  }

  /// Automatic fill (task 10): everything already downloaded /
  /// imported before Downloads was wired shows up without
  /// re-downloading — saved feed/wiki marks, imported fanfics
  /// (incl. EPUB/PDF books) and profile-imported characters.
  /// Insert-if-absent only: a row the user deleted from
  /// Downloads (tombstone) or edited by a newer download is
  /// never overwritten or resurrected here.
  Future<void> syncDownloadsFromExisting() async {
    Future<void> addIfAbsent(StudioDownload d) async {
      if (await findDownload(d) == null) await recordDownload(d);
    }

    final List<QueryRow> marks = await database
        .customSelect(
          'SELECT * FROM feed_marks WHERE saved=1 ORDER BY updated_at DESC',
        )
        .get();
    for (final QueryRow row in marks) {
      final Map<String, Object?> r = row.data;
      final String key = r['key'] as String? ?? '';
      if (key.isEmpty || key.startsWith('journal:')) continue;
      final bool wiki = isWikiArticleUrl(key) || key.startsWith('lore:');
      await addIfAbsent(
        StudioDownload(
          category: wiki ? DownloadCategory.wikis : DownloadCategory.feeds,
          title: r['title'] as String? ?? key,
          source: r['feed_title'] as String? ?? '',
          url: key.startsWith('lore:') ? '' : key,
          metadata: {
            'mark_key': key,
            'dedupe_key': 'mark:$key',
            if ((r['image_url'] as String?)?.isNotEmpty ?? false)
              'image_url': r['image_url'],
            'has_offline_content':
                (r['content'] as String?)?.isNotEmpty ?? false,
          },
          nsfw: (r['nsfw'] as int? ?? 0) != 0,
        ),
      );
    }
    final List<QueryRow> stories = await database
        .customSelect(
          'SELECT * FROM character_stories_table '
          'WHERE source IS NOT NULL AND external_id IS NOT NULL '
          'ORDER BY updated_at DESC',
        )
        .get();
    for (final QueryRow row in stories) {
      final Map<String, Object?> r = row.data;
      final String source = r['source'] as String? ?? '';
      final String sourceUrl = r['source_url'] as String? ?? '';
      final bool book = source == 'epub' || source == 'pdf';
      await addIfAbsent(
        StudioDownload(
          category: DownloadCategory.fanfics,
          title: r['title'] as String? ?? '',
          source: source,
          url: book ? '' : sourceUrl,
          filePath: book ? sourceUrl : '',
          metadata: {
            'local_id': r['id'],
            'dedupe_key': 'story:${r['id']}',
            'external_id': r['external_id'],
            if ((r['author'] as String?)?.isNotEmpty ?? false)
              'author': r['author'],
            if ((r['synopsis'] as String?)?.isNotEmpty ?? false)
              'synopsis': r['synopsis'],
            if (r['word_count'] != null) 'word_count': r['word_count'],
            if ((r['rating'] as String?)?.isNotEmpty ?? false)
              'rating': r['rating'],
            'tags': r['tags'],
          },
          nsfw: (r['nsfw'] as int? ?? 0) != 0,
        ),
      );
    }
    final List<QueryRow> characters = await database
        .customSelect(
          'SELECT * FROM characters_table '
          "WHERE profile_source IS NOT NULL AND profile_source<>'' "
          'ORDER BY updated_at DESC',
        )
        .get();
    for (final QueryRow row in characters) {
      final Map<String, Object?> r = row.data;
      String imageUrl = '';
      try {
        final Object? images = jsonDecode(r['images'] as String? ?? '[]');
        if (images is List) {
          for (final Object? image in images) {
            if (image is Map &&
                image['kind'] == 'url' &&
                (image['path'] as String? ?? '').isNotEmpty) {
              imageUrl = image['path'] as String;
              break;
            }
          }
        }
      } catch (_) {}
      await addIfAbsent(
        StudioDownload(
          category: DownloadCategory.characters,
          title: r['name'] as String? ?? '',
          source: r['profile_source'] as String? ?? '',
          metadata: {
            'local_id': r['id'],
            'dedupe_key': 'character:${r['id']}',
            if (imageUrl.isNotEmpty) 'image_url': imageUrl,
            if ((r['species'] as String?)?.isNotEmpty ?? false)
              'species': r['species'],
            'tags': r['tags'],
          },
          nsfw: (r['is_nsfw'] as int? ?? 0) != 0,
        ),
      );
    }
  }

  /// Removes the download record for [category]+[url] (the
  /// feed/wiki Download toggle turning off): tombstone, so a
  /// later sync does not bring it back while the mark is gone.
  Future<void> removeDownloadFor(DownloadCategory category, String url) async {
    final StudioDownload? row = await findDownload(
      StudioDownload(category: category, title: '', url: url),
    );
    if (row?.id != null) await deleteDownload(row!.id!);
  }

  /// Deletes one download: its own file too when the app put
  /// it on the phone (`own_file` metadata — a downloaded post
  /// in the chosen folder, SAF or desktop path; never a file
  /// the user merely pointed at, never the shared book file a
  /// story still uses), and for feeds/wikis the offline copy
  /// (saved mark + content) goes with it. The story/character
  /// a fanfic/character row points at is NOT deleted — only
  /// the download record (tombstone, see [StudioDownload]).
  Future<void> deleteDownload(int id) async {
    final List<QueryRow> rows = await database
        .customSelect(
          'SELECT * FROM studio_downloads_table WHERE id=?',
          variables: [Variable(id)],
        )
        .get();
    if (rows.isEmpty) return;
    final StudioDownload d = StudioDownload.fromRow(rows.single.data);
    await _deleteOwnDownloadFile(d);
    if (d.markKey.isNotEmpty) {
      await setFeedMarkFields(d.markKey, saved: false);
    }
    final Map<String, Object?> metadata = {...d.metadata, 'deleted': true};
    await database.customStatement(
      'UPDATE studio_downloads_table SET metadata=? WHERE id=?',
      [jsonEncode(metadata), id],
    );
    _bumpTask5();
  }

  Future<void> _deleteOwnDownloadFile(StudioDownload d) async {
    if (d.metadata['own_file'] != true) return;
    final String dir = d.metadata['file_dir'] as String? ?? '';
    final String name = d.metadata['file_name'] as String? ?? '';
    try {
      if (dir.startsWith('content://') && name.isNotEmpty) {
        if (!Platform.isAndroid) return;
        final SafDocumentFile? child = await SafUtil().child(dir, [name]);
        if (child != null && !child.isDir) {
          await SafUtil().delete(child.uri, false);
        }
        return;
      }
      final String path = d.filePath;
      if (path.isNotEmpty && !path.startsWith('content://')) {
        final File file = File(path);
        if (await file.exists()) await file.delete();
      }
    } on Object catch (_) {
      // The record still goes; a file the OS refuses to delete
      // (permission revoked, already gone) must not block it.
    }
  }
}
