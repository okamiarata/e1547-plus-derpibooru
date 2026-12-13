import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

StudioRepository _repo(BuildContext c) =>
    StudioRepository(database: c.read<AppStorage>().sqlite);
bool _hideNsfw(BuildContext c) => c.watch<Settings>().hideNsfwPublished.value;

Widget _page(
  BuildContext context,
  String title,
  Widget body, {
  VoidCallback? add,
  String? addTip,
}) => Scaffold(
  appBar: TransparentAppBar(child: DefaultAppBar(title: Text(title))),
  drawer: const RouterDrawer(),
  floatingActionButton: add == null
      ? null
      : FloatingActionButton(
          onPressed: add,
          tooltip: addTip,
          child: const Icon(Icons.add),
        ),
  body: LimitedWidthLayout(child: body),
);

Widget _empty(IconData icon, String title, String body) => Center(
  child: Padding(
    padding: const EdgeInsets.all(32),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 48),
        const SizedBox(height: 16),
        Text(
          title,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        Text(body, textAlign: TextAlign.center),
      ],
    ),
  ),
);

Future<Map<String, String>?> _form(
  BuildContext context,
  String title,
  List<(String, String, String)> fields,
) async {
  final controllers = {
    for (final f in fields) f.$1: TextEditingController(text: f.$3),
  };
  final result = await showDialog<Map<String, String>>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final f in fields)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: TextField(
                  controller: controllers[f.$1],
                  decoration: InputDecoration(
                    labelText: f.$2,
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, {
            for (final e in controllers.entries) e.key: e.value.text.trim(),
          }),
          child: const Text('Save'),
        ),
      ],
    ),
  );
  for (final c in controllers.values) c.dispose();
  return result;
}

double _num(String? v) => double.tryParse((v ?? '').replaceAll(',', '.')) ?? 0;
int _int(String? v, int fallback) => int.tryParse(v ?? '') ?? fallback;

/// Shop Lists: checklist lists (manual or auto-created from a
/// Request/Project). Finished only when every item is bought
/// AND paid. Purchase itself stays outside the app.
class ShopListsPage extends StatefulWidget {
  const ShopListsPage({super.key});
  @override
  State<ShopListsPage> createState() => _ShopListsPageState();
}

class _ShopListsPageState extends State<ShopListsPage> {
  late Future<List<ShopList>> _future;
  @override
  void initState() {
    super.initState();
    _future = _repo(context).allShopLists();
    StudioRepository.version.addListener(_refresh);
  }

  @override
  void dispose() {
    StudioRepository.version.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) {
      setState(() {
        _future = _repo(context).allShopLists();
      });
    }
  }

  Future<void> _addList() async {
    final v = await _form(context, 'New Shop List', [('name', 'Name', '')]);
    if (v == null || v['name']!.isEmpty || !mounted) return;
    await _repo(context).saveShopList(ShopList(name: v['name']!));
  }

  Future<void> _addItem(ShopList list) async {
    final materials = await _repo(context).allMaterials();
    if (!mounted) return;
    final v = await _form(context, 'Add item', [
      ('name', 'Name (or exact material name)', ''),
      ('provider', 'Provider / shop', ''),
      ('price', 'Price', ''),
      ('currency', 'Currency code', 'MXN'),
      ('quantity', 'Quantity', '1'),
      ('link', 'Link', ''),
    ]);
    if (v == null || v['name']!.isEmpty || !mounted) return;
    final material = materials
        .where((m) => m.name.toLowerCase() == v['name']!.toLowerCase())
        .firstOrNull;
    MaterialOffer? offer;
    if (material?.id != null) {
      final offers = await _repo(context).materialOffers(material!.id!);
      if (offers.isNotEmpty) offer = offers.first;
    }
    if (!mounted) return;
    await _repo(context).saveShopListItem(
      ShopListItem(
        listId: list.id!,
        materialId: material?.id,
        offerId: offer?.id,
        name: v['name']!,
        provider: v['provider']!.isNotEmpty
            ? v['provider']!
            : (offer?.provider ?? material?.provider ?? ''),
        price: _num(v['price']) != 0
            ? _num(v['price'])
            : (offer?.price ?? material?.price ?? 0),
        currency: v['currency']!.isEmpty
            ? (offer?.currency ?? material?.currency.code ?? 'MXN')
            : v['currency']!.toUpperCase(),
        quantity: _int(v['quantity'], 1),
        link: v['link']!.isNotEmpty
            ? v['link']!
            : (offer?.link ?? material?.link ?? ''),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => _page(
    context,
    'Shop Lists',
    FutureBuilder<List<ShopList>>(
      future: _future,
      builder: (context, snap) {
        if (!snap.hasData)
          return const Center(child: HexagonalLoadingIndicator());
        final lists = snap.data!;
        if (lists.isEmpty)
          return _empty(
            Icons.shopping_cart_outlined,
            'No Shop Lists yet',
            'Create a checklist, or one is created from a Request/Project with materials.',
          );
        return ListView(
          padding: defaultActionListPadding,
          children: [
            for (final list in lists)
              Card(
                child: ExpansionTile(
                  leading: Icon(
                    list.isFinished
                        ? Icons.check_circle
                        : Icons.shopping_cart_outlined,
                  ),
                  title: Text(list.name),
                  subtitle: Text(
                    [
                      list.isFinished
                          ? 'Finished'
                          : '${list.items.where((e) => e.bought && e.paid).length}/${list.items.length} bought and paid',
                      ...list.totalsByCurrency.entries.map(
                        (e) => formatCurrencyAmount(e.value, e.key),
                      ),
                    ].join(' • '),
                  ),
                  trailing: PopupMenuButton<String>(
                    onSelected: (a) async {
                      if (a == 'add') await _addItem(list);
                      if (a == 'delete' && list.id != null)
                        await _repo(context).deleteShopList(list.id!);
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'add', child: Text('Add item')),
                      PopupMenuItem(
                        value: 'delete',
                        child: Text('Delete list'),
                      ),
                    ],
                  ),
                  children: [
                    for (final item in list.items)
                      ListTile(
                        leading: Checkbox(
                          value: item.bought,
                          onChanged: (v) => _repo(
                            context,
                          ).saveShopListItem(item.copyWith(bought: v ?? false)),
                        ),
                        title: Text(item.name),
                        subtitle: Text(
                          [
                            if (item.provider.isNotEmpty) item.provider,
                            '×${item.quantity}',
                            formatCurrencyAmount(
                              item.price * item.quantity,
                              item.currency,
                            ),
                          ].join(' • '),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Text('Paid'),
                            Checkbox(
                              value: item.paid,
                              onChanged: (v) => _repo(context).saveShopListItem(
                                item.copyWith(paid: v ?? false),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline),
                              tooltip: 'Delete item',
                              onPressed: () =>
                                  _repo(context).deleteShopListItem(item.id!),
                            ),
                          ],
                        ),
                        onTap: item.link.isEmpty
                            ? null
                            : () => openInlineLink(context, item.link),
                      ),
                    if (list.items.isEmpty)
                      const ListTile(title: Text('No items yet')),
                  ],
                ),
              ),
          ],
        );
      },
    ),
    add: _addList,
    addTip: 'New Shop List',
  );
}

/// Offers for one material: several providers/prices, cheapest
/// first; choosing one feeds Shop Lists and the calculator.
class MaterialOffersPage extends StatefulWidget {
  const MaterialOffersPage({super.key, required this.material});
  final StudioMaterial material;
  @override
  State<MaterialOffersPage> createState() => _MaterialOffersPageState();
}

class _MaterialOffersPageState extends State<MaterialOffersPage> {
  late Future<List<MaterialOffer>> _future;
  @override
  void initState() {
    super.initState();
    _future = _repo(context).materialOffers(widget.material.id!);
    StudioRepository.version.addListener(_refresh);
  }

  @override
  void dispose() {
    StudioRepository.version.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) {
      setState(() {
        _future = _repo(context).materialOffers(widget.material.id!);
      });
    }
  }

  Future<void> _add() async {
    final v = await _form(context, 'Add provider offer', [
      ('provider', 'Provider / shop', ''),
      ('price', 'Price', ''),
      ('currency', 'Currency code', widget.material.currency.code),
      ('link', 'Link', ''),
      ('image', 'Image URL', ''),
    ]);
    if (v == null || v['provider']!.isEmpty || !mounted) return;
    await _repo(context).saveMaterialOffer(
      MaterialOffer(
        materialId: widget.material.id!,
        provider: v['provider']!,
        price: _num(v['price']),
        currency: v['currency']!.isEmpty ? 'MXN' : v['currency']!.toUpperCase(),
        link: v['link']!,
        imageUrl: v['image']!,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hide = _hideNsfw(context);
    return _page(
      context,
      '${widget.material.name} — Providers',
      FutureBuilder<List<MaterialOffer>>(
        future: _future,
        builder: (context, snap) {
          if (!snap.hasData)
            return const Center(child: HexagonalLoadingIndicator());
          final offers = snap.data!.where((o) => !hide || !o.nsfw).toList();
          if (offers.isEmpty)
            return _empty(
              Icons.storefront_outlined,
              'No provider offers yet',
              'Add shops and prices for this material. More shops can be imported later.',
            );
          return GridView.builder(
            padding: defaultActionListPadding,
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 220,
              mainAxisExtent: 250,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
            ),
            itemCount: offers.length,
            itemBuilder: (context, i) {
              final o = offers[i];
              return Card(
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: o.link.isEmpty
                      ? null
                      : () => openInlineLink(context, o.link),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: o.imageUrl.isEmpty
                            ? const Icon(Icons.storefront, size: 48)
                            : CachedNetworkImage(
                                imageUrl: o.imageUrl,
                                fit: BoxFit.cover,
                                errorWidget: (_, _, _) => const Icon(
                                  Icons.broken_image_outlined,
                                  size: 48,
                                ),
                              ),
                      ),
                      ListTile(
                        title: Text(
                          o.provider,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          formatCurrencyAmount(o.price, o.currency),
                        ),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () =>
                              _repo(context).deleteMaterialOffer(o.id!),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
      add: _add,
      addTip: 'Add provider offer',
    );
  }
}

/// Services/Subscriptions (Creator) and Wishlist (general,
/// between Journal and Contacts) share this page: same fields,
/// different scope. Active/cancelled always changeable;
/// installments only advance while active.
class ServicesPage extends StatefulWidget {
  const ServicesPage({super.key, this.scope = ServiceScope.service});
  final ServiceScope scope;
  @override
  State<ServicesPage> createState() => _ServicesPageState();
}

class WishlistPage extends StatelessWidget {
  const WishlistPage({super.key});
  @override
  Widget build(BuildContext context) =>
      const ServicesPage(scope: ServiceScope.wishlist);
}

class _ServicesPageState extends State<ServicesPage> {
  late Future<List<StudioService>> _future;
  String _filter = 'all';
  bool get _wishlist => widget.scope == ServiceScope.wishlist;
  @override
  void initState() {
    super.initState();
    _future = _repo(context).allServices(widget.scope);
    StudioRepository.version.addListener(_refresh);
  }

  @override
  void dispose() {
    StudioRepository.version.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) {
      setState(() {
        _future = _repo(context).allServices(widget.scope);
      });
    }
  }

  Future<void> _edit([StudioService? s]) async {
    final v = await _form(
      context,
      s == null ? (_wishlist ? 'Add to Wishlist' : 'Add service') : 'Edit',
      [
        ('name', 'Name', s?.name ?? ''),
        ('provider', 'Provider', s?.provider ?? ''),
        ('price', 'Price', s == null ? '' : '${s.price}'),
        ('currency', 'Currency code', s?.currency ?? 'MXN'),
        (
          'period',
          'Period: none/monthly/yearly/lifetime',
          s?.period.name ?? 'none',
        ),
        ('installments', 'Installments total', '${s?.installmentsTotal ?? 1}'),
        ('link', 'Link', s?.link ?? ''),
        ('image', 'Image URL', s?.imageUrl ?? ''),
        ('notes', 'Notes', s?.notes ?? ''),
      ],
    );
    if (v == null || v['name']!.isEmpty || !mounted) return;
    await _repo(context).saveService(
      StudioService(
        id: s?.id,
        scope: widget.scope,
        name: v['name']!,
        provider: v['provider']!,
        price: _num(v['price']),
        currency: v['currency']!.isEmpty ? 'MXN' : v['currency']!.toUpperCase(),
        period: ServicePeriod.values.firstWhere(
          (e) => e.name == v['period']!.toLowerCase(),
          orElse: () => ServicePeriod.none,
        ),
        active: s?.active ?? true,
        installmentsTotal: _int(v['installments'], 1),
        installmentsPaid: s?.installmentsPaid ?? 0,
        link: v['link']!,
        imageUrl: v['image']!,
        notes: v['notes']!,
        nsfw: s?.nsfw ?? false,
        sourceHost: s?.sourceHost ?? '',
        sourcePostId: s?.sourcePostId,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hide = _hideNsfw(context);
    return _page(
      context,
      _wishlist ? 'Wishlist' : 'Services / Subscriptions',
      Column(
        children: [
          Padding(
            padding: defaultActionListPadding,
            child: CategorySegmentedButton<String>(
              segments: const [
                (value: 'all', label: 'All', icon: Icons.select_all),
                (
                  value: 'active',
                  label: 'Active',
                  icon: Icons.check_circle_outline,
                ),
                (
                  value: 'cancelled',
                  label: 'Cancelled',
                  icon: Icons.cancel_outlined,
                ),
                (
                  value: 'subscriptions',
                  label: 'Subscriptions',
                  icon: Icons.autorenew,
                ),
              ],
              selected: _filter,
              onChanged: (v) => setState(() => _filter = v),
            ),
          ),
          Expanded(
            child: FutureBuilder<List<StudioService>>(
              future: _future,
              builder: (context, snap) {
                if (!snap.hasData)
                  return const Center(child: HexagonalLoadingIndicator());
                final items = snap.data!
                    .where(
                      (s) =>
                          (!hide || !s.nsfw) &&
                          switch (_filter) {
                            'active' => s.active,
                            'cancelled' => !s.active,
                            'subscriptions' => s.isSubscription,
                            _ => true,
                          },
                    )
                    .toList();
                if (items.isEmpty)
                  return _empty(
                    _wishlist
                        ? Icons.favorite_border
                        : Icons.subscriptions_outlined,
                    _wishlist ? 'Wishlist is empty' : 'No services yet',
                    _wishlist
                        ? 'Things you want, from any shop or post.'
                        : 'Services and subscriptions you pay for, full or in installments.',
                  );
                return GridView.builder(
                  padding: defaultActionListPadding,
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 240,
                    mainAxisExtent: 300,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                  ),
                  itemCount: items.length,
                  itemBuilder: (context, i) {
                    final s = items[i];
                    return Card(
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: InkWell(
                              onTap: s.link.isEmpty
                                  ? () => _edit(s)
                                  : () => openInlineLink(context, s.link),
                              child: s.imageUrl.isEmpty
                                  ? Icon(
                                      _wishlist
                                          ? Icons.favorite_border
                                          : Icons.subscriptions,
                                      size: 48,
                                    )
                                  : CachedNetworkImage(
                                      imageUrl: s.imageUrl,
                                      fit: BoxFit.cover,
                                      errorWidget: (_, _, _) => const Icon(
                                        Icons.broken_image_outlined,
                                        size: 48,
                                      ),
                                    ),
                            ),
                          ),
                          ListTile(
                            title: Text(
                              s.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              [
                                if (s.provider.isNotEmpty) s.provider,
                                formatCurrencyAmount(s.price, s.currency),
                                if (s.period != ServicePeriod.none)
                                  s.period.name,
                                s.active ? 'Active' : 'Cancelled',
                                if (s.installmentsTotal > 1)
                                  '${s.installmentsPaid}/${s.installmentsTotal} installments',
                              ].join(' • '),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              if (s.active &&
                                  s.installmentsPaid < s.installmentsTotal)
                                IconButton(
                                  icon: const Icon(Icons.payments_outlined),
                                  tooltip: 'Mark installment paid',
                                  onPressed: () => _repo(context).saveService(
                                    s.copyWith(
                                      installmentsPaid: s.installmentsPaid + 1,
                                    ),
                                  ),
                                ),
                              IconButton(
                                icon: Icon(
                                  s.active
                                      ? Icons.pause_circle_outline
                                      : Icons.play_circle_outline,
                                ),
                                tooltip: s.active ? 'Cancel' : 'Reactivate',
                                onPressed: () => _repo(
                                  context,
                                ).saveService(s.copyWith(active: !s.active)),
                              ),
                              IconButton(
                                icon: const Icon(Icons.edit_outlined),
                                tooltip: 'Edit',
                                onPressed: () => _edit(s),
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete_outline),
                                tooltip: 'Delete',
                                onPressed: () =>
                                    _repo(context).deleteService(s.id!),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
      add: () => _edit(),
      addTip: _wishlist ? 'Add to Wishlist' : 'Add service',
    );
  }
}

/// Browser-download-style notice (task 10): after a download
/// or import, a floating snackbar whose **Ver** action opens
/// Downloads on the exact item, like the Fanfics Ver notice.
void showDownloadRecordedSnackBar(
  BuildContext context, {
  required String message,
  required DownloadCategory category,
  int? downloadId,
}) {
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  final NavigatorState navigator = Navigator.of(context);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 8),
      content: Row(
        children: [
          const Icon(Icons.download_done),
          const SizedBox(width: 12),
          Expanded(child: Text(message)),
        ],
      ),
      action: SnackBarAction(
        label: 'Ver',
        onPressed: () => navigator.push(
          MaterialPageRoute<void>(
            builder: (context) => DownloadsPage(
              initialCategory: category,
              highlightId: downloadId,
            ),
          ),
        ),
      ),
    ),
  );
}

/// Ver notice for a fanfic just imported/downloaded: the
/// Downloads row was recorded by `importFanfic` itself.
Future<void> showFanficDownloadSnackBar(
  BuildContext context, {
  required int storyId,
  required String message,
}) async {
  final StudioDownload? row = await _repo(context).findDownload(
    StudioDownload(
      category: DownloadCategory.fanfics,
      title: '',
      metadata: {'dedupe_key': 'story:$storyId'},
    ),
  );
  if (!context.mounted) return;
  showDownloadRecordedSnackBar(
    context,
    message: message,
    category: DownloadCategory.fanfics,
    downloadId: row?.id,
  );
}

/// Task 10: a character imported/synced from a Characters
/// source fills Downloads with the full profile info; the
/// character itself stays in Characters, in the app.
Future<int> recordCharacterDownload(
  BuildContext context,
  CharacterProfileSyncResult result,
  int characterId,
) => _repo(context).recordDownload(
  StudioDownload(
    category: DownloadCategory.characters,
    title: result.name,
    source: result.source,
    url: result.link,
    metadata: {
      'local_id': characterId,
      'dedupe_key': 'character:$characterId',
      if (result.images.isNotEmpty) 'image_url': result.images.first.path,
      'images': [for (final image in result.images) image.path],
      if (result.species.isNotEmpty) 'species': result.species,
      if (result.description.isNotEmpty) 'description': result.description,
      if (result.genderIdentity.isNotEmpty) 'gender': result.genderIdentity,
      if (result.sexuality.isNotEmpty) 'sexuality': result.sexuality,
      if (result.pronouns.isNotEmpty) 'pronouns': result.pronouns,
      if (result.characterId != null) 'external_id': result.characterId,
      if (result.kinks.isNotEmpty)
        'kinks': {
          for (final e in result.kinks.entries) e.key: e.value.join(', '),
        },
      if (result.tags.isNotEmpty) 'tags': result.tags,
    },
    nsfw: result.nsfwChoice ?? result.isNsfw,
  ),
);

/// Downloads in every mode (task 5 section, task 10 fill):
/// Posts/Wikis/Feeds/Fanfics/Characters, full info kept in
/// the app, only the file on the phone when there is one,
/// delete per item (its own file goes too). Opening it also
/// syncs everything downloaded/imported before the wiring.
class DownloadsPage extends StatefulWidget {
  const DownloadsPage({super.key, this.initialCategory, this.highlightId});
  final DownloadCategory? initialCategory;

  /// The exact item a Ver notice landed on: outlined in grid.
  final int? highlightId;
  @override
  State<DownloadsPage> createState() => _DownloadsPageState();
}

class _DownloadsPageState extends State<DownloadsPage> {
  late Future<List<StudioDownload>> _future;
  DownloadCategory? _category;
  @override
  void initState() {
    super.initState();
    _category = widget.initialCategory;
    _future = _load();
    StudioRepository.version.addListener(_refresh);
  }

  Future<List<StudioDownload>> _load() async {
    final StudioRepository repo = _repo(context);
    await repo.syncDownloadsFromExisting();
    return repo.allDownloads(_category);
  }

  @override
  void dispose() {
    StudioRepository.version.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) {
      setState(() {
        _future = _repo(context).allDownloads(_category);
      });
    }
  }

  /// Opens the exact downloaded item in its own surface:
  /// story, character, feed reader (offline copy), wiki
  /// reader (stored blocks) or the post link.
  Future<void> _open(StudioDownload d) async {
    final NavigatorState navigator = Navigator.of(context);
    switch (d.category) {
      case DownloadCategory.fanfics:
        if (d.localId != null) {
          await navigator.push(
            MaterialPageRoute<void>(
              builder: (context) => StoryDetailPage(storyId: d.localId!),
            ),
          );
          return;
        }
      case DownloadCategory.characters:
        if (d.localId != null) {
          await navigator.push(
            MaterialPageRoute<void>(
              builder: (context) =>
                  CharacterDetailPage(characterId: d.localId!),
            ),
          );
          return;
        }
      case DownloadCategory.wikis:
        if (d.markKey.startsWith('lore:')) {
          final int? loreId = int.tryParse(d.markKey.substring(5));
          if (loreId != null) {
            await navigator.push(
              MaterialPageRoute<void>(
                builder: (context) => LoreEntryDetailPage(entryId: loreId),
              ),
            );
            return;
          }
        }
        final FeedMark? mark = d.markKey.isEmpty
            ? null
            : await _repo(context).getFeedMark(d.markKey);
        final WikiArticle? stored = wikiArticleFromStoredContent(
          mark?.content,
          fallbackTitle: d.title,
          fallbackWikiName: d.source.isEmpty ? 'Wiki' : d.source,
          fallbackArticleUrl: d.url,
        );
        if (!mounted) return;
        if (stored != null) {
          await navigator.push(
            MaterialPageRoute<void>(
              builder: (context) => WikiReaderPage(article: stored),
            ),
          );
          return;
        }
      case DownloadCategory.feeds:
        final FeedMark? mark = d.markKey.isEmpty
            ? null
            : await _repo(context).getFeedMark(d.markKey);
        if (!mounted) return;
        await navigator.push(
          MaterialPageRoute<void>(
            builder: (context) => FeedReaderPage(
              item: FeedItem(
                title: d.title,
                link: d.url.isEmpty ? d.markKey : d.url,
                content: mark?.content,
                imageUrl: d.imageUrl.isEmpty ? null : d.imageUrl,
                feedTitle: d.source,
                feedUrl: d.metadata['feed_url'] as String? ?? d.url,
                nsfw: d.nsfw,
              ),
            ),
          ),
        );
        return;
      case DownloadCategory.posts:
        break;
    }
    if (!mounted) return;
    final String link = d.metadata['post_url'] as String? ?? d.url;
    if (link.isNotEmpty) await openInlineLink(context, link);
  }

  /// Full info kept in the app, readable in place.
  void _details(StudioDownload d) {
    String pretty(Object? value) => switch (value) {
      List() => value.join(', '),
      Map() => value.entries.map((e) => '${e.key}: ${e.value}').join('\n'),
      _ => '$value',
    };
    final List<(String, String)> rows = [
      ('Category', d.category.name),
      if (d.source.isNotEmpty) ('Source', d.source),
      if (d.url.isNotEmpty) ('URL', d.url),
      if (d.filePath.isNotEmpty) ('File on phone', d.filePath),
      if (d.createdAt != null) ('Downloaded', '${d.createdAt}'),
      for (final MapEntry<String, Object?> e in d.metadata.entries)
        if (e.key != 'image_url' && e.value != null && '${e.value}'.isNotEmpty)
          (e.key, pretty(e.value)),
    ];
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: defaultActionListPadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(d.title, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              for (final (String label, String value) in rows)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: RichText(
                    text: TextSpan(
                      style: Theme.of(context).textTheme.bodyMedium,
                      children: [
                        TextSpan(
                          text: '$label: ',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        TextSpan(text: value),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: () {
                  Navigator.pop(context);
                  _open(d);
                },
                icon: const Icon(Icons.open_in_new),
                label: const Text('Open'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hide = _hideNsfw(context);
    return _page(
      context,
      'Downloads',
      Column(
        children: [
          Padding(
            padding: defaultActionListPadding,
            child: CategorySegmentedButton<DownloadCategory?>(
              segments: [
                (value: null, label: 'All', icon: Icons.select_all),
                for (final c in DownloadCategory.values)
                  (
                    value: c,
                    label: c.name[0].toUpperCase() + c.name.substring(1),
                    icon: switch (c) {
                      DownloadCategory.posts => Icons.image_outlined,
                      DownloadCategory.wikis => Icons.menu_book_outlined,
                      DownloadCategory.feeds => Icons.rss_feed,
                      DownloadCategory.fanfics => Icons.auto_stories_outlined,
                      DownloadCategory.characters => Icons.pets_outlined,
                    },
                  ),
              ],
              selected: _category,
              onChanged: (v) => setState(() {
                _category = v;
                _future = _repo(context).allDownloads(v);
              }),
            ),
          ),
          Expanded(
            child: FutureBuilder<List<StudioDownload>>(
              future: _future,
              builder: (context, snap) {
                if (!snap.hasData)
                  return const Center(child: HexagonalLoadingIndicator());
                final items = snap.data!
                    .where((d) => !hide || !d.nsfw)
                    .toList();
                if (items.isEmpty)
                  return _empty(
                    Icons.download_outlined,
                    'No downloads yet',
                    'Downloaded posts, wikis, feeds, fanfics and characters will live here.',
                  );
                return GridView.builder(
                  padding: defaultActionListPadding,
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 240,
                    mainAxisExtent: 220,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                  ),
                  itemCount: items.length,
                  itemBuilder: (context, i) {
                    final d = items[i];
                    final image = d.imageUrl;
                    final bool highlighted = d.id == widget.highlightId;
                    return Card(
                      clipBehavior: Clip.antiAlias,
                      shape: highlighted
                          ? RoundedRectangleBorder(
                              side: BorderSide(
                                color: Theme.of(context).colorScheme.primary,
                                width: 3,
                              ),
                            )
                          : null,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: InkWell(
                              onTap: () => _open(d),
                              onLongPress: () => _details(d),
                              child: image.isEmpty
                                  ? const Icon(Icons.download, size: 48)
                                  : CachedNetworkImage(
                                      imageUrl: image,
                                      fit: BoxFit.cover,
                                      errorWidget: (_, _, _) => const Icon(
                                        Icons.broken_image_outlined,
                                        size: 48,
                                      ),
                                    ),
                            ),
                          ),
                          ListTile(
                            title: Text(
                              d.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              [
                                d.category.name,
                                if (d.source.isNotEmpty) d.source,
                                if (d.metadata['status'] == 'queued')
                                  'downloading…',
                              ].join(' • '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.info_outline),
                                  tooltip: 'Download info',
                                  onPressed: () => _details(d),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline),
                                  tooltip: 'Delete download',
                                  onPressed: () =>
                                      _repo(context).deleteDownload(d.id!),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Add to Wishlist/Services chooser for the post "+" button
/// (BOOTH and similar shops included): either or both.
Future<void> showAddToWishlistServices(
  BuildContext context, {
  required String name,
  String provider = '',
  double price = 0,
  String currency = 'MXN',
  String link = '',
  String imageUrl = '',
  bool nsfw = false,
  String sourceHost = '',
  int? sourcePostId,
}) async {
  final Set<ServiceScope> chosen =
      await showDialog<Set<ServiceScope>>(
        context: context,
        builder: (context) {
          final selected = <ServiceScope>{ServiceScope.wishlist};
          return StatefulBuilder(
            builder: (context, setState) => AlertDialog(
              title: const Text('Add to Wishlist/Services'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CheckboxListTile(
                    value: selected.contains(ServiceScope.wishlist),
                    onChanged: (v) => setState(
                      () => v!
                          ? selected.add(ServiceScope.wishlist)
                          : selected.remove(ServiceScope.wishlist),
                    ),
                    title: const Text('Wishlist'),
                  ),
                  CheckboxListTile(
                    value: selected.contains(ServiceScope.service),
                    onChanged: (v) => setState(
                      () => v!
                          ? selected.add(ServiceScope.service)
                          : selected.remove(ServiceScope.service),
                    ),
                    title: const Text('Services'),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, <ServiceScope>{}),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, selected),
                  child: const Text('Add'),
                ),
              ],
            ),
          );
        },
      ) ??
      {};
  if (chosen.isEmpty || !context.mounted) return;
  for (final scope in chosen)
    await _repo(context).saveService(
      StudioService(
        scope: scope,
        name: name,
        provider: provider,
        price: price,
        currency: currency,
        link: link,
        imageUrl: imageUrl,
        nsfw: nsfw,
        sourceHost: sourceHost,
        sourcePostId: sourcePostId,
      ),
    );
  if (context.mounted)
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Added to ${chosen.map((e) => e == ServiceScope.wishlist ? 'Wishlist' : 'Services').join(' and ')}',
        ),
      ),
    );
}
