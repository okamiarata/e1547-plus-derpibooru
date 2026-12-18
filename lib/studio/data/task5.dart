import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:e1547/studio/data/material.dart';
import 'package:e1547/studio/data/note.dart';
import 'package:e1547/studio/data/studio_repository.dart';
import 'package:e1547/studio/data/wiki_article.dart';
import 'package:saf_util/saf_util.dart';
import 'package:saf_util/saf_util_platform_interface.dart' show SafDocumentFile;
import 'package:shared_preferences/shared_preferences.dart';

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

/// §201: a Shop List is also the Wishlist cart: wishlist
/// elements are marked into it, every element marked bought
/// makes it Finished, and it can be opened/closed to decide
/// whether more elements may be added. [scope] keeps the
/// Creator/Materials lists apart from the Wishlist ones.
class ShopList {
  const ShopList({
    this.id,
    required this.name,
    this.workId,
    this.items = const [],
    this.scope = 'creator',
    this.closed = false,
    this.hover,
  });
  final int? id;
  final String name;
  final int? workId;
  final List<ShopListItem> items;

  /// 'creator' (Materials/Request lists) or 'wishlist'.
  final String scope;

  /// §201: closed lists take no new elements until reopened.
  final bool closed;

  /// §576: hover image assigned on create (file / image URL
  /// / post link, the shared NoteImage), shown as the list
  /// thumbnail. Null = no hover yet.
  final NoteImage? hover;
  bool get isWishlist => scope == 'wishlist';

  /// Wishlist cart: Finished when every element is marked
  /// bought (§201). Creator lists keep the §168 rule:
  /// bought AND paid.
  bool get isFinished =>
      items.isNotEmpty &&
      items.every((e) => isWishlist ? e.bought : e.bought && e.paid);
  ShopList copyWith({
    String? name,
    bool? closed,
    List<ShopListItem>? items,
    NoteImage? hover,
    bool clearHover = false,
  }) => ShopList(
    id: id,
    name: name ?? this.name,
    workId: workId,
    items: items ?? this.items,
    scope: scope,
    closed: closed ?? this.closed,
    hover: clearHover ? null : hover ?? this.hover,
  );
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

/// §576: hover JSON column codec ('' = no hover).
String _encodeShopListHover(NoteImage? hover) =>
    hover == null ? '' : jsonEncode(hover.toJson());

NoteImage? _shopListHover(Object? raw) {
  if (raw is! String || raw.isEmpty) return null;
  try {
    final Object? decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) {
      final NoteImage image = NoteImage.fromJson(decoded);
      return image.value.isEmpty ? null : image;
    }
  } on Object {
    // A corrupt hover never blocks the list.
  }
  return null;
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
    this.serviceId,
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
    serviceId: r['service_id'] as int?,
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

  /// §201: the Wishlist element this cart entry marks, when
  /// it came from Wishlist. Removing the entry from the
  /// list never deletes the wishlist element.
  final int? serviceId;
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
    serviceId: serviceId,
  );
}

enum ServiceScope { service, wishlist }

/// Payment period (§192): full payment is [none]; periodic
/// payment picks biweekly/monthly/bimonthly/yearly/other.
/// [lifetime] is legacy (pre-§192 rows).
enum ServicePeriod {
  none('Full payment'),
  weekly('Weekly'),
  biweekly('Biweekly'),
  monthly('Monthly'),
  bimonthly('Bimonthly'),
  yearly('Yearly'),
  other('Other'),
  lifetime('Lifetime');

  const ServicePeriod(this.label);
  final String label;
}

/// Wishlist product type (§191/§193/§197/§198, Okami
/// 2026-12-12): Producto (general), Merch (only artist or
/// franchise merchandise), Servicio or Suscripción.
/// Producto, Merch and a service then also say whether
/// they are physical, digital or Mixed Media (§198; the
/// format lives in [StudioService.serviceFormat]). A
/// subscription pays by period by
/// default and has no number of periods. Rows saved before
/// §197 used physical/digital for the first two types;
/// [fromName] keeps reading them so saved data survives
/// the rename (new rows write product/merch).
enum ProductFormat {
  product('Product', 'Producto'),
  merch('Merch', 'Merch'),
  service('Service', 'Servicio'),
  subscription('Subscription', 'Suscripción');

  const ProductFormat(this.label, this.labelEs);

  /// English label (default interface language).
  final String label;
  final String labelEs;

  /// §284: labels follow the interface language — Spanish
  /// only when the app is in Spanish.
  String localizedLabel(bool es) => es ? labelEs : label;

  static ProductFormat? fromName(String? name) => switch (name) {
    'product' || 'physical' => ProductFormat.product,
    'merch' || 'digital' => ProductFormat.merch,
    'service' => ProductFormat.service,
    'subscription' => ProductFormat.subscription,
    _ => null,
  };
}

enum ServiceFormat {
  physical('Physical'),
  digital('Digital'),
  mixedMedia('Mixed Media');

  const ServiceFormat(this.label);
  final String label;

  static ServiceFormat? fromName(String? name) {
    for (final ServiceFormat f in values) {
      if (f.name == name) return f;
    }
    return null;
  }
}

/// §196 service type (Okami 2026-12-12): what kind of
/// service it is, chosen after the service format. Physical
/// and digital each have their own list; Mixed Media offers
/// both. [other] is always last and takes free text
/// ([StudioService.customServiceType]).
enum ServiceType {
  // Physical services.
  traditionalCommission('Traditional commission', ServiceFormat.physical),
  customFursuit('Custom fursuit', ServiceFormat.physical),
  customPlushie('Custom plushie', ServiceFormat.physical),
  food('Food', ServiceFormat.physical),
  physicalMusic('Music', ServiceFormat.physical),
  customCosplay('Custom cosplay / costume', ServiceFormat.physical),
  customPropArmor('Custom prop / armor', ServiceFormat.physical),
  sculptureFigure('Sculpture / figure', ServiceFormat.physical),
  jewelryAccessory('Custom jewelry / accessory', ServiceFormat.physical),
  photographySession('Photography session', ServiceFormat.physical),
  tattooBodyArt('Tattoo / body art', ServiceFormat.physical),
  repairRestoration('Repair / restoration', ServiceFormat.physical),
  inPersonLessons('Lessons / workshop', ServiceFormat.physical),
  eventPerformance('Event / performance', ServiceFormat.physical),
  // Digital services.
  digitalCommission('Commission', ServiceFormat.digital),
  digitalMusic('Music', ServiceFormat.digital),
  customVrModel('Custom VR model', ServiceFormat.digital),
  customAvatar('Custom avatar', ServiceFormat.digital),
  application('Application', ServiceFormat.digital),
  videoGame('Video game', ServiceFormat.digital),
  video('Video', ServiceFormat.digital),
  customMod('Custom mod', ServiceFormat.digital),
  customWriting('Custom writing', ServiceFormat.digital),
  fanfic('Fanfic', ServiceFormat.digital),
  animation('Animation', ServiceFormat.digital),
  characterDesign('Character design / reference sheet', ServiceFormat.digital),
  streamAssets('Stream assets / overlay', ServiceFormat.digital),
  graphicDesign('Logo / branding / graphic design', ServiceFormat.digital),
  webDesign('Website / web design', ServiceFormat.digital),
  model3d('3D model / rigging', ServiceFormat.digital),
  voiceAudio('Voice acting / audio', ServiceFormat.digital),
  editingTranslation('Editing / translation', ServiceFormat.digital),
  // Always last: free text.
  other('Other', null);

  const ServiceType(this.label, this.format);
  final String label;

  /// The format this type belongs to; null for [other],
  /// which fits every format.
  final ServiceFormat? format;

  bool appliesTo(ServiceFormat? serviceFormat) =>
      format == null ||
      serviceFormat == null ||
      serviceFormat == ServiceFormat.mixedMedia ||
      format == serviceFormat;

  /// Label in a list for [serviceFormat]: Mixed Media shows
  /// both lists, so the two Music entries (and the digital
  /// commission next to the traditional one) say which is
  /// which there.
  String labelFor(ServiceFormat? serviceFormat) {
    if (serviceFormat != ServiceFormat.mixedMedia) return label;
    return switch (this) {
      ServiceType.physicalMusic => 'Music (physical)',
      ServiceType.digitalMusic => 'Music (digital)',
      ServiceType.digitalCommission => 'Digital commission',
      _ => label,
    };
  }

  static List<ServiceType> forFormat(ServiceFormat? serviceFormat) =>
      values.where((type) => type.appliesTo(serviceFormat)).toList();

  static ServiceType? fromName(String? name) {
    for (final ServiceType t in values) {
      if (t.name == name) return t;
    }
    return null;
  }
}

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
    this.productFormat,
    this.serviceFormat,
    this.serviceType,
    this.customServiceType = '',
    this.customPeriod = '',
    this.images = const [],
    this.examples = const [],
    this.isGift = false,
    this.giftContactId,
    this.giftContactName = '',
    this.bought = false,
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
    productFormat: ProductFormat.fromName(r['product_format'] as String?),
    // §198: pre-§197 physical/digital rows were the format
    // itself, so they keep it when no format was stored.
    serviceFormat:
        ServiceFormat.fromName(r['service_format'] as String?) ??
        switch (r['product_format']) {
          'physical' => ServiceFormat.physical,
          'digital' => ServiceFormat.digital,
          _ => null,
        },
    serviceType: ServiceType.fromName(r['service_type'] as String?),
    customServiceType: r['custom_service_type'] as String? ?? '',
    customPeriod: r['custom_period'] as String? ?? '',
    images: serviceImagesFromRow(r),
    examples: serviceExamplesFromRow(r),
    isGift: (r['gift'] as int? ?? 0) != 0,
    giftContactId: r['gift_contact_id'] as int?,
    giftContactName: r['gift_contact_name'] as String? ?? '',
    bought: (r['bought'] as int? ?? 0) != 0,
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

  /// §191 product type; null on legacy rows / plain services.
  final ProductFormat? productFormat;

  /// Physical / Digital / Mixed Media format (§198): for
  /// Producto, Merch and Servicio (or a plain Services
  /// entry, which is a service by scope). Never for a
  /// subscription.
  final ServiceFormat? serviceFormat;

  /// §196 kind of service, from the list for [serviceFormat]
  /// (both lists for Mixed Media). Only kept for a service.
  final ServiceType? serviceType;

  /// Free-text type when [serviceType] is other (§196).
  final String customServiceType;

  /// Free-text period when [period] is other (§192).
  final String customPeriod;

  /// §195 product images: local files, direct image URLs or
  /// post links (including Commissions / Shop Gallery
  /// sources), as [NoteImage] kinds file/url/post. Legacy
  /// rows with only `image_url` read as one URL image.
  final List<NoteImage> images;

  /// §195 service examples: images, posts or plain links
  /// (kinds file/url/post/link). Only kept for a service.
  final List<NoteImage> examples;

  /// §199: a Producto, Merch or Servicio is either For Me
  /// ([isGift] false) or a Gift for a contact. Never for a
  /// subscription. The contact name is snapshotted so the
  /// card still says who it is for if the contact is renamed
  /// or deleted (same as task attendees, §188).
  final bool isGift;
  final int? giftContactId;
  final String giftContactName;

  /// §201: marked bought. Only for a Wishlist element paid
  /// in full or over a specific number of periods; a
  /// subscription is only active/inactive, never bought.
  final bool bought;

  bool get isService =>
      productFormat == ProductFormat.service ||
      (productFormat == null && scope == ServiceScope.service);

  /// §198: Producto, Merch and Servicio carry a physical /
  /// digital / Mixed Media format; a subscription does not.
  bool get hasFormat =>
      isService ||
      productFormat == ProductFormat.product ||
      productFormat == ProductFormat.merch;

  /// The format that survives saving (§198).
  ServiceFormat? get effectiveFormat => hasFormat ? serviceFormat : null;

  /// Images to persist: [images], or the legacy single
  /// [imageUrl] as one URL image when no list was given.
  List<NoteImage> get effectiveImages => images.isNotEmpty
      ? images
      : imageUrl.trim().isEmpty
      ? const []
      : [NoteImage.url(imageUrl.trim())];

  List<NoteImage> get effectiveExamples => isService ? examples : const [];

  bool get isFullPayment => period == ServicePeriod.none;

  String get periodLabel =>
      period == ServicePeriod.other && customPeriod.trim().isNotEmpty
      ? customPeriod.trim()
      : period.label;

  /// The service type that survives saving: only for a
  /// service, and only when it belongs to [serviceFormat]
  /// (re-typing the format drops a type from the other list).
  ServiceType? get effectiveServiceType =>
      isService && serviceType != null && serviceType!.appliesTo(serviceFormat)
      ? serviceType
      : null;

  String get serviceTypeLabel {
    final ServiceType? type = effectiveServiceType;
    if (type == null) return '';
    if (type == ServiceType.other && customServiceType.trim().isNotEmpty) {
      return customServiceType.trim();
    }
    return type.labelFor(serviceFormat);
  }

  String productTypeLabelFor(bool es) {
    final List<String> parts = [
      if (productFormat != null) productFormat!.localizedLabel(es),
      if (hasFormat && serviceFormat != null) serviceFormat!.label,
      if (serviceTypeLabel.isNotEmpty) serviceTypeLabel,
    ];
    return parts.join(' · ');
  }

  String get productTypeLabel => productTypeLabelFor(false);

  /// §199: For Me / Gift only for Producto, Merch, Servicio.
  bool get hasGiftOption => hasFormat;

  bool get effectiveIsGift => hasGiftOption && isGift;

  String get giftLabel {
    if (!hasGiftOption) return '';
    if (!isGift) return 'For Me';
    return giftContactName.trim().isEmpty
        ? 'Gift'
        : 'Gift for ${giftContactName.trim()}';
  }

  bool get isSubscription =>
      productFormat == ProductFormat.subscription ||
      (period != ServicePeriod.none && period != ServicePeriod.lifetime);

  /// §201: the Suscripción product type itself (a Producto
  /// paid by periods is not a subscription).
  bool get isSubscriptionType => productFormat == ProductFormat.subscription;

  /// §201: bought marking applies to Wishlist elements paid
  /// in full or over a specific number of periods.
  bool get canMarkBought =>
      scope == ServiceScope.wishlist &&
      !isSubscriptionType &&
      (isFullPayment || installmentsTotal > 0);

  bool get effectiveBought => canMarkBought && bought;

  /// §201 status word: subscriptions active/inactive,
  /// other wishlist elements bought/not bought.
  String get wishlistStatusLabel => isSubscriptionType
      ? (active ? 'Active' : 'Inactive')
      : (effectiveBought ? 'Bought' : 'Not bought');

  StudioService copyWith({bool? active, int? installmentsPaid, bool? bought}) =>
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
        productFormat: productFormat,
        serviceFormat: serviceFormat,
        serviceType: serviceType,
        customServiceType: customServiceType,
        customPeriod: customPeriod,
        images: images,
        examples: examples,
        isGift: isGift,
        giftContactId: giftContactId,
        giftContactName: giftContactName,
        bought: bought ?? this.bought,
      );
}

/// §195: decode a JSON [NoteImage] list column; malformed or
/// empty entries are dropped, never crash the row.
List<NoteImage> decodeServiceImages(Object? raw) {
  if (raw is! String || raw.trim().isEmpty) return const [];
  try {
    final Object? decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    return [
      for (final Object? e in decoded)
        if (e is Map) NoteImage.fromJson(e.cast<String, dynamic>()),
    ].where((image) => image.value.trim().isNotEmpty).toList();
  } on Object {
    return const [];
  }
}

List<NoteImage> serviceImagesFromRow(Map<String, Object?> r) {
  final List<NoteImage> images = decodeServiceImages(r['images']);
  if (images.isNotEmpty) return images;
  final String legacy = (r['image_url'] as String? ?? '').trim();
  return legacy.isEmpty ? const [] : [NoteImage.url(legacy)];
}

List<NoteImage> serviceExamplesFromRow(Map<String, Object?> r) =>
    decodeServiceImages(r['examples']);

String encodeServiceImages(List<NoteImage> images) =>
    jsonEncode([for (final NoteImage image in images) image.toJson()]);

/// §202 purchase history (Okami 2026-12-12): one bought
/// product, service or subscription that can be ranked
/// (0–5 stars) and annotated. Shared by Wishlist,
/// Materials and Services Creator — [scope] says which
/// section's history it belongs to ('wishlist',
/// 'materials' or 'services'); name/provider/price are
/// snapshotted so the entry survives edits/deletes of the
/// source element ([sourceKind]/[sourceId] link back when
/// there is one).
class PurchaseHistoryEntry {
  const PurchaseHistoryEntry({
    this.id,
    required this.scope,
    this.kind = '',
    this.sourceKind = '',
    this.sourceId,
    required this.name,
    this.provider = '',
    this.price = 0,
    this.currency = 'MXN',
    this.rating = 0,
    this.note = '',
    this.purchasedAt,
  });
  factory PurchaseHistoryEntry.fromRow(Map<String, Object?> r) =>
      PurchaseHistoryEntry(
        id: r['id'] as int?,
        scope: r['scope'] as String? ?? '',
        kind: r['kind'] as String? ?? '',
        sourceKind: r['source_kind'] as String? ?? '',
        sourceId: r['source_id'] as int?,
        name: r['name'] as String? ?? '',
        provider: r['provider'] as String? ?? '',
        price: (r['price'] as num?)?.toDouble() ?? 0,
        currency: r['currency'] as String? ?? 'MXN',
        rating: ((r['rating'] as num?)?.toInt() ?? 0).clamp(0, 5),
        note: r['note'] as String? ?? '',
        purchasedAt: DateTime.tryParse(r['purchased_at'] as String? ?? ''),
      );
  final int? id;
  final String scope;

  /// Product/service/subscription label at purchase time.
  final String kind;
  final String sourceKind;
  final int? sourceId;
  final String name;
  final String provider;
  final double price;
  final String currency;

  /// 0 = unrated, 1–5 stars.
  final int rating;
  final String note;
  final DateTime? purchasedAt;

  int get effectiveRating => rating.clamp(0, 5);

  PurchaseHistoryEntry copyWith({int? rating, String? note}) =>
      PurchaseHistoryEntry(
        id: id,
        scope: scope,
        kind: kind,
        sourceKind: sourceKind,
        sourceId: sourceId,
        name: name,
        provider: provider,
        price: price,
        currency: currency,
        rating: rating ?? this.rating,
        note: note ?? this.note,
        purchasedAt: purchasedAt,
      );
}

/// §302 (Okami 2026-12-13): Comics and Music / Video were
/// missing from Downloads. Comics are the imported
/// Creator/Fiction comics (a `sourceKey` pool/post/url
/// import, not a manual own comic); Music / Video are the
/// Playlist items (gallery song/video, local file or link).
enum DownloadCategory {
  posts,
  comics,
  musicVideo,
  wikis,
  feeds,
  fanfics,
  characters;

  String get label => switch (this) {
    DownloadCategory.posts => 'Posts',
    DownloadCategory.comics => 'Comics',
    DownloadCategory.musicVideo => 'Music / Video',
    DownloadCategory.wikis => 'Wikis',
    DownloadCategory.feeds => 'Feeds',
    DownloadCategory.fanfics => 'Fanfics',
    DownloadCategory.characters => 'Characters',
  };
}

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

  StudioDownload copyWith({String? filePath}) => StudioDownload(
    id: id,
    category: category,
    title: title,
    source: source,
    url: url,
    filePath: filePath ?? this.filePath,
    metadata: metadata,
    nsfw: nsfw,
    createdAt: createdAt,
  );

  /// §668: SAF downloads record file_path as the bare file
  /// name plus metadata file_dir = the content:// folder.
  /// That pair must resolve to the child document URI;
  /// treating the bare name as a path/URL made Downloads
  /// paint a remote thumbnail (error triangle, blink,
  /// small centered thumb) instead of the complete local
  /// file already on the phone.
  bool get expectsSafFile =>
      (metadata['file_dir']?.toString().startsWith('content://') ?? false) &&
      !filePath.startsWith('content://');
}

final Map<String, Future<String?>> _downloadSafResolveCache = {};

/// Resolves a Downloads row to its real local file: an
/// existing path, a content:// document URI, or the SAF
/// child of file_dir + file_name. Null when no local file
/// can be proven (remote fallback is then honest).
Future<String?> resolveDownloadLocalFile(StudioDownload d) {
  final String path = d.filePath.trim();
  if (path.startsWith('content://')) return Future.value(path);
  if (path.isNotEmpty && File(path).existsSync()) {
    return Future.value(path);
  }
  final String dir = d.metadata['file_dir']?.toString().trim() ?? '';
  if (!dir.startsWith('content://')) return Future.value(null);
  String name = d.metadata['file_name']?.toString().trim() ?? '';
  if (name.isEmpty && path.isNotEmpty && !path.contains('://')) {
    name = path.split('/').last;
  }
  if (name.isEmpty) name = d.title.trim();
  if (name.isEmpty) return Future.value(null);
  final String key = '$dir\n$name';
  final Future<String?>? cached = _downloadSafResolveCache[key];
  if (cached != null) return cached;
  final Future<String?> future = () async {
    try {
      final SafDocumentFile? child = await SafUtil().child(dir, [name]);
      if (child != null && !child.isDir) return child.uri;
    } on Object {
      // Permission revoked / file moved: honest null.
    }
    return null;
  }();
  _downloadSafResolveCache[key] = future;
  unawaited(
    future.then((value) {
      if (value == null && _downloadSafResolveCache[key] == future) {
        _downloadSafResolveCache.remove(key);
      }
    }),
  );
  return future;
}

/// [d] with its resolved local file, when one exists.
Future<StudioDownload> downloadWithResolvedLocalFile(StudioDownload d) async {
  final String? resolved = await resolveDownloadLocalFile(d);
  return resolved == null || resolved == d.filePath
      ? d
      : d.copyWith(filePath: resolved);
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

  Future<List<ShopList>> allShopLists({String? scope}) async {
    final lists = await database
        .customSelect(
          scope == null
              ? 'SELECT * FROM studio_shop_lists_table ORDER BY updated_at DESC,id DESC'
              : 'SELECT * FROM studio_shop_lists_table WHERE scope=? ORDER BY updated_at DESC,id DESC',
          variables: scope == null ? [] : [Variable(scope)],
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
          scope: r.data['scope'] as String? ?? 'creator',
          closed: (r.data['closed'] as int? ?? 0) != 0,
          hover: _shopListHover(r.data['hover']),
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
        'INSERT INTO studio_shop_lists_table (name,work_id,scope,closed,hover,created_at,updated_at) VALUES (?,?,?,?,?,?,?)',
        variables: [
          list.name,
          list.workId,
          list.scope,
          list.closed ? 1 : 0,
          _encodeShopListHover(list.hover),
          now,
          now,
        ].map(Variable.new).toList(),
      );
    } else {
      id = list.id!;
      await database.customStatement(
        'UPDATE studio_shop_lists_table SET name=?,work_id=?,scope=?,closed=?,hover=?,updated_at=? WHERE id=?',
        [
          list.name,
          list.workId,
          list.scope,
          list.closed ? 1 : 0,
          _encodeShopListHover(list.hover),
          now,
          id,
        ],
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
      // §201: a closed Shop List takes no new elements.
      final List<QueryRow> owner = await database
          .customSelect(
            'SELECT closed FROM studio_shop_lists_table WHERE id=?',
            variables: [Variable(e.listId)],
          )
          .get();
      if (owner.isNotEmpty &&
          ((owner.first.data['closed'] as int? ?? 0) != 0)) {
        throw StateError('This Shop List is closed');
      }
      id = await database.customInsert(
        'INSERT INTO studio_shop_list_items_table (list_id,material_id,offer_id,name,provider,price,currency,quantity,bought,paid,link,service_id,created_at,updated_at) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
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
          e.serviceId,
          now,
          now,
        ].map(Variable.new).toList(),
      );
    } else {
      id = e.id!;
      await database.customStatement(
        'UPDATE studio_shop_list_items_table SET material_id=?,offer_id=?,name=?,provider=?,price=?,currency=?,quantity=?,bought=?,paid=?,link=?,service_id=?,updated_at=? WHERE id=?',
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
          e.serviceId,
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
    // §202: bought (Wishlist cart) / bought+paid (Creator
    // lists) lands in that section's purchase history.
    if (e.bought) {
      final List<QueryRow> owner = await database
          .customSelect(
            'SELECT scope FROM studio_shop_lists_table WHERE id=?',
            variables: [Variable(e.listId)],
          )
          .get();
      final String listScope = owner.isEmpty
          ? 'creator'
          : owner.first.data['scope'] as String? ?? 'creator';
      if (listScope == 'wishlist' || e.paid) {
        await recordPurchase(
          PurchaseHistoryEntry(
            scope: switch (listScope) {
              'wishlist' => 'wishlist',
              'services' => 'services',
              _ => 'materials',
            },
            kind: listScope == 'services' ? 'Service' : 'Product',
            sourceKind: e.serviceId != null
                ? 'service'
                : e.materialId != null
                ? 'material'
                : 'shop_item',
            sourceId: e.serviceId ?? e.materialId ?? id,
            name: e.name,
            provider: e.provider,
            price: e.price * e.quantity,
            currency: e.currency,
          ),
        );
      }
    }
    return id;
  }

  /// §201: remove an element from a Shop List (it is not
  /// going to be bought after all). The Wishlist element
  /// itself is untouched.
  Future<void> deleteShopListItem(int id) async {
    await database.customStatement(
      'DELETE FROM studio_shop_list_items_table WHERE id=?',
      [id],
    );
    _bumpTask5();
  }

  /// §201: mark a Wishlist element into a Shop List, like a
  /// shopping cart. One entry per element per list; the
  /// entry snapshots name/provider/price/link and starts
  /// with the element's bought state. Subscriptions cannot
  /// be marked bought, so they cannot enter the cart.
  Future<int> addWishlistItemToShopList({
    required int listId,
    required StudioService item,
  }) async {
    if (item.id == null || !item.canMarkBought) {
      throw StateError('Only buyable Wishlist elements go to a Shop List');
    }
    final List<QueryRow> existing = await database
        .customSelect(
          'SELECT id FROM studio_shop_list_items_table '
          'WHERE list_id=? AND service_id=?',
          variables: [Variable(listId), Variable(item.id)],
        )
        .get();
    if (existing.isNotEmpty) return existing.first.data['id'] as int;
    return saveShopListItem(
      ShopListItem(
        listId: listId,
        serviceId: item.id,
        name: item.name,
        provider: item.provider,
        price: item.price,
        currency: item.currency,
        bought: item.effectiveBought,
        paid: item.effectiveBought,
        link: item.link,
      ),
    );
  }

  /// §202: mark a Creator service/subscription into a
  /// Services Shop List (same cart, scope 'services';
  /// Finished keeps the Creator bought+paid rule).
  Future<int> addServiceToShopList({
    required int listId,
    required StudioService item,
  }) async {
    if (item.id == null) {
      throw StateError('Save the service before adding it to a Shop List');
    }
    final List<QueryRow> existing = await database
        .customSelect(
          'SELECT id FROM studio_shop_list_items_table '
          'WHERE list_id=? AND service_id=?',
          variables: [Variable(listId), Variable(item.id)],
        )
        .get();
    if (existing.isNotEmpty) return existing.first.data['id'] as int;
    return saveShopListItem(
      ShopListItem(
        listId: listId,
        serviceId: item.id,
        name: item.name,
        provider: item.provider,
        price: item.price,
        currency: item.currency,
        link: item.link,
      ),
    );
  }

  /// §246: add a Materials library entry to a Shop List,
  /// snapshotting its cheapest known offer when it has one.
  Future<int> addMaterialToShopList({
    required int listId,
    required StudioMaterial material,
  }) async {
    if (material.id == null) {
      throw StateError('Save the material before adding it to a Shop List');
    }
    final List<QueryRow> existing = await database
        .customSelect(
          'SELECT id FROM studio_shop_list_items_table '
          'WHERE list_id=? AND material_id=?',
          variables: [Variable(listId), Variable(material.id)],
        )
        .get();
    if (existing.isNotEmpty) return existing.first.data['id'] as int;
    final List<MaterialOffer> offers = await materialOffers(material.id!);
    final MaterialOffer? offer = offers.isEmpty ? null : offers.first;
    return saveShopListItem(
      ShopListItem(
        listId: listId,
        materialId: material.id,
        offerId: offer?.id,
        name: material.name,
        provider: offer?.provider ?? material.provider,
        price: offer?.price ?? material.price,
        currency: offer?.currency ?? material.currency.code,
        link: offer?.link ?? material.link,
      ),
    );
  }

  /// §201: marking a cart entry bought marks the Wishlist
  /// element bought too (and back).
  Future<void> setShopListItemBought(ShopListItem item, bool bought) async {
    await saveShopListItem(item.copyWith(bought: bought, paid: bought));
    if (item.serviceId != null) {
      await database.customStatement(
        'UPDATE studio_services_table SET bought=?,updated_at=? WHERE id=?',
        [bought ? 1 : 0, DateTime.now().toIso8601String(), item.serviceId],
      );
      _bumpTask5();
    }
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
        'INSERT INTO studio_services_table (scope,name,provider,price,currency,link,image_url,period,active,installments_total,installments_paid,nsfw,notes,source_host,source_post_id,product_format,service_format,service_type,custom_service_type,custom_period,images,examples,gift,gift_contact_id,gift_contact_name,bought,created_at,updated_at) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
        variables: [
          s.scope.name,
          s.name,
          s.provider,
          s.price,
          s.currency,
          s.link,
          // Legacy single-image column: first direct URL.
          s.effectiveImages
                  .where((image) => image.kind == 'url')
                  .map((image) => image.value)
                  .firstOrNull ??
              '',
          s.period.name,
          s.active ? 1 : 0,
          // §193: a subscription has no number of periods.
          s.productFormat == ProductFormat.subscription
              ? 0
              : s.installmentsTotal,
          s.installmentsPaid,
          s.nsfw ? 1 : 0,
          s.notes,
          s.sourceHost,
          s.sourcePostId,
          s.productFormat?.name ?? '',
          s.effectiveFormat?.name ?? '',
          // §196: type only for a service, from its format's
          // list; free text only for Other.
          s.effectiveServiceType?.name ?? '',
          s.effectiveServiceType == ServiceType.other
              ? s.customServiceType.trim()
              : '',
          s.period == ServicePeriod.other ? s.customPeriod : '',
          encodeServiceImages(s.effectiveImages),
          encodeServiceImages(s.effectiveExamples),
          s.effectiveIsGift ? 1 : 0,
          s.effectiveIsGift ? s.giftContactId : null,
          s.effectiveIsGift ? s.giftContactName.trim() : '',
          s.effectiveBought ? 1 : 0,
          now,
          now,
        ].map(Variable.new).toList(),
      );
    } else {
      id = s.id!;
      await database.customStatement(
        'UPDATE studio_services_table SET scope=?,name=?,provider=?,price=?,currency=?,link=?,image_url=?,period=?,active=?,installments_total=?,installments_paid=?,nsfw=?,notes=?,source_host=?,source_post_id=?,product_format=?,service_format=?,service_type=?,custom_service_type=?,custom_period=?,images=?,examples=?,gift=?,gift_contact_id=?,gift_contact_name=?,bought=?,updated_at=? WHERE id=?',
        [
          s.scope.name,
          s.name,
          s.provider,
          s.price,
          s.currency,
          s.link,
          // Legacy single-image column: first direct URL.
          s.effectiveImages
                  .where((image) => image.kind == 'url')
                  .map((image) => image.value)
                  .firstOrNull ??
              '',
          s.period.name,
          s.active ? 1 : 0,
          // §193: a subscription has no number of periods.
          s.productFormat == ProductFormat.subscription
              ? 0
              : s.installmentsTotal,
          s.installmentsPaid,
          s.nsfw ? 1 : 0,
          s.notes,
          s.sourceHost,
          s.sourcePostId,
          s.productFormat?.name ?? '',
          s.effectiveFormat?.name ?? '',
          // §196: type only for a service, from its format's
          // list; free text only for Other.
          s.effectiveServiceType?.name ?? '',
          s.effectiveServiceType == ServiceType.other
              ? s.customServiceType.trim()
              : '',
          s.period == ServicePeriod.other ? s.customPeriod : '',
          encodeServiceImages(s.effectiveImages),
          encodeServiceImages(s.effectiveExamples),
          s.effectiveIsGift ? 1 : 0,
          s.effectiveIsGift ? s.giftContactId : null,
          s.effectiveIsGift ? s.giftContactName.trim() : '',
          s.effectiveBought ? 1 : 0,
          now,
          id,
        ],
      );
    }
    // §201: the cart entries marking this element follow
    // its bought state.
    await database.customStatement(
      'UPDATE studio_shop_list_items_table SET bought=?,paid=? '
      'WHERE service_id=?',
      [s.effectiveBought ? 1 : 0, s.effectiveBought ? 1 : 0, id],
    );
    _bumpTask5();
    // §202: a bought Wishlist element, an active
    // subscription (either scope) or a fully paid service
    // lands in the purchase history to rank and annotate.
    final bool purchased =
        s.effectiveBought ||
        (s.isSubscriptionType && s.active) ||
        (s.scope == ServiceScope.service &&
            s.installmentsTotal > 0 &&
            s.installmentsPaid >= s.installmentsTotal);
    if (purchased) {
      await recordPurchase(
        PurchaseHistoryEntry(
          scope: s.scope == ServiceScope.wishlist ? 'wishlist' : 'services',
          kind: s.productTypeLabel.isNotEmpty
              ? s.productTypeLabel
              : s.isSubscriptionType
              ? 'Subscription'
              : 'Service',
          sourceKind: 'service',
          sourceId: id,
          name: s.name,
          provider: s.provider,
          price: s.price,
          currency: s.currency,
        ),
      );
    }
    return id;
  }

  Future<void> deleteService(int id) async {
    await database.customStatement(
      'DELETE FROM studio_services_table WHERE id=?',
      [id],
    );
    _bumpTask5();
  }

  /// §202: purchase history of one section, newest first.
  Future<List<PurchaseHistoryEntry>> allPurchaseHistory(String scope) async =>
      (await database
              .customSelect(
                'SELECT * FROM studio_purchase_history_table '
                'WHERE scope=? ORDER BY purchased_at DESC,id DESC',
                variables: [Variable(scope)],
              )
              .get())
          .map((r) => PurchaseHistoryEntry.fromRow(r.data))
          .toList();

  Future<int> savePurchaseHistory(PurchaseHistoryEntry e) async {
    final now = DateTime.now().toIso8601String();
    final purchased = (e.purchasedAt ?? DateTime.now()).toIso8601String();
    int id;
    if (e.id == null) {
      id = await database.customInsert(
        'INSERT INTO studio_purchase_history_table (scope,kind,source_kind,source_id,name,provider,price,currency,rating,note,purchased_at,created_at,updated_at) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)',
        variables: [
          e.scope,
          e.kind,
          e.sourceKind,
          e.sourceId,
          e.name,
          e.provider,
          e.price,
          e.currency,
          e.effectiveRating,
          e.note,
          purchased,
          now,
          now,
        ].map(Variable.new).toList(),
      );
    } else {
      id = e.id!;
      await database.customStatement(
        'UPDATE studio_purchase_history_table SET scope=?,kind=?,source_kind=?,source_id=?,name=?,provider=?,price=?,currency=?,rating=?,note=?,purchased_at=?,updated_at=? WHERE id=?',
        [
          e.scope,
          e.kind,
          e.sourceKind,
          e.sourceId,
          e.name,
          e.provider,
          e.price,
          e.currency,
          e.effectiveRating,
          e.note,
          purchased,
          now,
          id,
        ],
      );
    }
    _bumpTask5();
    return id;
  }

  Future<void> deletePurchaseHistory(int id) async {
    await database.customStatement(
      'DELETE FROM studio_purchase_history_table WHERE id=?',
      [id],
    );
    _bumpTask5();
  }

  /// §202: record a purchase into the history. The same
  /// source element records once per section — re-buying /
  /// re-saving refreshes the snapshot and date but keeps
  /// the ranking and note already given.
  Future<int> recordPurchase(PurchaseHistoryEntry e) async {
    if (e.sourceId != null && e.sourceKind.isNotEmpty) {
      final List<QueryRow> existing = await database
          .customSelect(
            'SELECT * FROM studio_purchase_history_table '
            'WHERE scope=? AND source_kind=? AND source_id=?',
            variables: [
              Variable(e.scope),
              Variable(e.sourceKind),
              Variable(e.sourceId),
            ],
          )
          .get();
      if (existing.isNotEmpty) {
        final PurchaseHistoryEntry old = PurchaseHistoryEntry.fromRow(
          existing.first.data,
        );
        return savePurchaseHistory(
          PurchaseHistoryEntry(
            id: old.id,
            scope: e.scope,
            kind: e.kind.isNotEmpty ? e.kind : old.kind,
            sourceKind: e.sourceKind,
            sourceId: e.sourceId,
            name: e.name,
            provider: e.provider,
            price: e.price,
            currency: e.currency,
            rating: old.rating,
            note: old.note,
            purchasedAt: e.purchasedAt ?? DateTime.now(),
          ),
        );
      }
    }
    return savePurchaseHistory(e);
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
  /// (incl. EPUB/PDF books), profile-imported characters,
  /// imported comics and Playlist music/video (§302).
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
    // §302: imported comics. Creator/Fiction comics live in
    // SharedPreferences (`creatorComics.v1`, CreatorComicsStore
    // in the widget layer); only an imported comic (sourceKey
    // from a pool/post/url) is a download — a manual own comic
    // is the user's work, not a download. The row points at
    // the comic by id/scope and opens its reader.
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? raw = prefs.getString('creatorComics.v1');
      final Object? decoded = raw == null ? null : jsonDecode(raw);
      if (decoded is List) {
        for (final Object? entry in decoded) {
          if (entry is! Map) continue;
          final Map<String, Object?> comic = entry.cast<String, Object?>();
          final String sourceKey = comic['sourceKey'] as String? ?? '';
          final String comicId = '${comic['id'] ?? ''}';
          if (sourceKey.isEmpty || comicId.isEmpty) continue;
          final String scope = comic['scope'] as String? ?? 'creator';
          int pageCount(Object? pages, Object? chapters) {
            int count = pages is List ? pages.length : 0;
            if (chapters is List) {
              for (final Object? chapter in chapters) {
                if (chapter is Map) {
                  count += pageCount(chapter['pages'], chapter['children']);
                }
              }
            }
            return count;
          }

          String cover = comic['coverUrl'] as String? ?? '';
          String postUrl = comic['coverPostUrl'] as String? ?? '';
          final Object? pages = comic['pages'];
          if (pages is List && pages.isNotEmpty && pages.first is Map) {
            final Map first = pages.first as Map;
            if (cover.isEmpty) {
              cover =
                  first['previewUrl'] as String? ??
                  first['sampleUrl'] as String? ??
                  first['imageUrl'] as String? ??
                  '';
            }
            if (postUrl.isEmpty) postUrl = first['postUrl'] as String? ?? '';
          }
          final List<String> keyParts = sourceKey.split(':');
          final String host =
              keyParts.length >= 3 &&
                  (keyParts.first == 'pool' || keyParts.first == 'post')
              ? keyParts[1]
              : '';
          await addIfAbsent(
            StudioDownload(
              category: DownloadCategory.comics,
              title: comic['title'] as String? ?? '',
              source: host.isNotEmpty
                  ? host
                  : scope == 'fiction'
                  ? 'Fiction Comics'
                  : 'Creator Comics',
              metadata: {
                'comic_id': comicId,
                'scope': scope,
                'source_key': sourceKey,
                'dedupe_key': 'comic:$scope:$comicId',
                'pages': pageCount(comic['pages'], comic['chapters']),
                'status': comic['publicationStatus'] ?? 'ongoing',
                if (cover.startsWith('http')) 'image_url': cover,
                if (postUrl.isNotEmpty) 'post_url': postUrl,
              },
              nsfw: comic['nsfw'] == true,
            ),
          );
        }
      }
    } on Object {
      // A broken comics store must not block the other
      // categories from filling Downloads.
    }
    // §302: Music / Video = Playlist items (gallery song/
    // video, local audio/video file, or imported link). The
    // row points at the playlist item; a local file keeps its
    // real path so it plays offline, a gallery/link item keeps
    // its direct media + page URLs in metadata.
    final List<QueryRow> playlist = await database
        .customSelect(
          'SELECT * FROM studio_playlist_items_table ORDER BY created_at DESC,id DESC',
        )
        .get();
    for (final QueryRow row in playlist) {
      final Map<String, Object?> r = row.data;
      final String sourceKind = r['source_kind'] as String? ?? 'gallery';
      final String filePath = r['file_path'] as String? ?? '';
      final String thumbnail = r['thumbnail_url'] as String? ?? '';
      await addIfAbsent(
        StudioDownload(
          category: DownloadCategory.musicVideo,
          title: r['title'] as String? ?? '',
          source: (r['source_host'] as String? ?? '').isNotEmpty
              ? r['source_host'] as String
              : 'Playlist',
          url: r['url'] as String? ?? '',
          filePath: sourceKind == 'file' ? filePath : '',
          metadata: {
            'local_id': r['id'],
            'dedupe_key': 'playlist:${r['id']}',
            'media_kind': r['media_kind'] ?? 'audio',
            'source_kind': sourceKind,
            if ((r['artist'] as String?)?.isNotEmpty ?? false)
              'artist': r['artist'],
            if (r['source_post_id'] != null) 'post_id': r['source_post_id'],
            if (sourceKind != 'file' && filePath.isNotEmpty)
              'direct_url': filePath,
            if (thumbnail.startsWith('http')) 'image_url': thumbnail,
            if ((r['cover_path'] as String?)?.isNotEmpty ?? false)
              'cover_path': r['cover_path'],
            'tags': r['tags'],
          },
          nsfw: (r['nsfw'] as int? ?? 0) != 0,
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
  /// (saved mark + content) goes with it. The story/character/
  /// comic/playlist item a row points at is NOT deleted — only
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
