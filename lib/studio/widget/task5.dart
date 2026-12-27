import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

StudioRepository _repo(BuildContext c) =>
    StudioRepository(database: c.read<AppStorage>().sqlite);
bool _hideNsfw(BuildContext c) => c.watch<Settings>().hideNsfwPublished.value;
bool _isEs(BuildContext c) {
  try {
    return c.read<Settings>().normalizedInterfaceLanguage == 'es';
  } on Object {
    return false;
  }
}

/// §334: a Downloads post row recorded before a hard
/// prohibition rule (e.g. Inkbunny cub + mature) never
/// paints or opens again. Tags/rating/source were recorded
/// at download time (§300), so the shared rule re-runs here.
bool _downloadProhibited(StudioDownload d) {
  if (d.category != DownloadCategory.posts) return false;
  final Object? rawTags = d.metadata['tags'];
  final List<String> tags = [
    if (rawTags is Map)
      for (final Object? value in rawTags.values)
        ...'$value'.split(',').map((tag) => tag.trim()),
    if (rawTags is List)
      for (final Object? value in rawTags) '$value',
  ].where((tag) => tag.isNotEmpty).toList();
  final String ratingName = '${d.metadata['rating'] ?? ''}'.toLowerCase();
  final Rating rating = switch (ratingName) {
    'e' || 'explicit' || 'adult' || 'sexual' => Rating.e,
    'q' || 'questionable' || 'mature' || 'nudity' => Rating.q,
    _ => d.nsfw ? Rating.q : Rating.s,
  };
  return prohibitedSignals(
    host: d.source,
    tags: tags,
    description: d.metadata['description'] as String? ?? '',
    rating: rating,
  );
}

Widget _page(
  BuildContext context,
  String title,
  Widget body, {
  VoidCallback? add,
  String? addTip,
  List<Widget> actions = const [],
}) => Scaffold(
  appBar: TransparentAppBar(
    child: DefaultAppBar(title: Text(title), actions: actions),
  ),
  drawer: routerDrawerFor(context),
  // §523: these plain Scaffolds (Downloads and its detail
  // included) end above the playback bar like every other
  // section (§496): content slides until it rests above
  // the player, the bar is the interface's bottom limit,
  // and the + button floats just above it. Without this
  // the Downloads grid ended covered under the bar.
  floatingActionButton: add == null
      ? null
      : PlaybackFabPadding(
          child: FloatingActionButton(
            onPressed: add,
            tooltip: addTip,
            child: const Icon(Icons.add),
          ),
        ),
  body: PlaybackBodyPadding(child: LimitedWidthLayout(child: body)),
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
                child: f.$1 == 'currency'
                    ? CurrencyField(controller: controllers[f.$1]!)
                    : TextField(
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
          child: Text(context.tr('Cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, {
            for (final e in controllers.entries) e.key: e.value.text.trim(),
          }),
          child: Text(context.tr('Save')),
        ),
      ],
    ),
  );
  for (final c in controllers.values) c.dispose();
  return result;
}

double _num(String? v) => double.tryParse((v ?? '').replaceAll(',', '.')) ?? 0;
int _int(String? v, int fallback) => int.tryParse(v ?? '') ?? fallback;

/// Currency picker (§193, Okami 2026-12-12): the common
/// currencies in a dropdown — US dollar, euro, British
/// pound, Mexican peso, Chinese yuan and Japanese yen —
/// plus Other, which is the only manual entry. The chosen
/// code is written into [controller].
class CurrencyField extends StatefulWidget {
  const CurrencyField({super.key, required this.controller});

  final TextEditingController controller;

  static const List<(String, String)> common = [
    ('USD', r'US dollar ($)'),
    ('EUR', 'Euro (€)'),
    ('GBP', 'British pound (£)'),
    ('MXN', r'Mexican peso ($)'),
    ('CNY', 'Chinese yuan (¥)'),
    ('JPY', 'Japanese yen (¥)'),
  ];

  @override
  State<CurrencyField> createState() => _CurrencyFieldState();
}

class _CurrencyFieldState extends State<CurrencyField> {
  late String _selected = _initialSelection();
  late final TextEditingController _manual = TextEditingController(
    text: _selected == 'OTHER' ? widget.controller.text.trim() : '',
  );

  String _initialSelection() {
    final String code = widget.controller.text.trim().toUpperCase();
    return CurrencyField.common.any((c) => c.$1 == code) ? code : 'OTHER';
  }

  @override
  void dispose() {
    _manual.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<String>(
          initialValue: _selected,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Currency',
            border: OutlineInputBorder(),
          ),
          items: [
            for (final (String, String) currency in CurrencyField.common)
              DropdownMenuItem(
                value: currency.$1,
                child: Text('${currency.$1} — ${currency.$2}'),
              ),
            DropdownMenuItem(value: 'OTHER', child: Text(context.tr('Other'))),
          ],
          onChanged: (value) {
            if (value == null) return;
            setState(() => _selected = value);
            widget.controller.text = value == 'OTHER'
                ? _manual.text.trim()
                : value;
          },
        ),
        if (_selected == 'OTHER') ...[
          const SizedBox(height: 12),
          TextField(
            controller: _manual,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(
              labelText: 'Currency code (manual)',
              border: OutlineInputBorder(),
            ),
            onChanged: (value) => widget.controller.text = value.trim(),
          ),
        ],
      ],
    );
  }
}

/// Shop Lists: checklist lists (manual or auto-created from a
/// Request/Project). Finished only when every item is bought
/// AND paid. Purchase itself stays outside the app.
///
/// §201: in Wishlist ([scope] 'wishlist') a Shop List is the
/// shopping cart: Wishlist elements are marked into it,
/// every element marked bought makes it Finished, lists can
/// be opened/closed to decide whether more elements may be
/// added, and an element can be removed from the list when
/// it is not going to be bought after all (the Wishlist
/// element itself stays).
/// §576: create/edit a Shop List with its hover image —
/// file, image URL or post link through the shared
/// [CoverImageField], the same picker tasks use for their
/// hover. Returns (name, hover); name empty = invalid.
class _ShopListEditDialog extends StatefulWidget {
  const _ShopListEditDialog({this.list});

  final ShopList? list;

  @override
  State<_ShopListEditDialog> createState() => _ShopListEditDialogState();
}

class _ShopListEditDialogState extends State<_ShopListEditDialog> {
  late final TextEditingController _name = TextEditingController(
    text: widget.list?.name ?? '',
  );
  late NoteImage? _hover = widget.list?.hover;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        context.tr(widget.list == null ? 'New Shop List' : 'Edit Shop List'),
      ),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _name,
                decoration: InputDecoration(
                  labelText: context.tr('Name'),
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              CoverImageField(
                cover: _hover,
                label: context.tr('Hover image'),
                onChanged: (hover) => setState(() => _hover = hover),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.tr('Cancel')),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.pop(context, (name: _name.text.trim(), hover: _hover)),
          child: Text(context.tr(widget.list == null ? 'Create' : 'Save')),
        ),
      ],
    );
  }
}

Future<({String name, NoteImage? hover})?> _shopListForm(
  BuildContext context, {
  ShopList? list,
}) => showDialog<({String name, NoteImage? hover})>(
  context: context,
  builder: (context) => _ShopListEditDialog(list: list),
);

class ShopListsPage extends StatefulWidget {
  const ShopListsPage({super.key, this.scope = 'creator'});
  final String scope;
  bool get isWishlist => scope == 'wishlist';
  @override
  State<ShopListsPage> createState() => _ShopListsPageState();
}

class _ShopListsPageState extends State<ShopListsPage> {
  late Future<List<ShopList>> _future;

  /// §599: which lists are expanded. The header itself is
  /// the toggle now (no ExpansionTile row under the hover).
  final Set<Object> _expanded = {};
  bool get _wishlist => widget.isWishlist;

  /// §202: Services Creator Shop Lists (scope 'services').
  bool get _services => widget.scope == 'services';

  /// §246: the Creator Shop Lists page is unified — it shows
  /// the Materials lists (scope 'creator') AND the Services
  /// lists (scope 'services'), each labelled, and items can
  /// be added from Materials or from Services. The Wishlist
  /// cart keeps its own page/scope.
  bool get _unified => widget.scope == 'creator';

  Future<List<ShopList>> _load() async {
    final StudioRepository repo = _repo(context);
    if (!_unified) return repo.allShopLists(scope: widget.scope);
    final List<ShopList> all = await repo.allShopLists();
    return all.where((list) => list.scope != 'wishlist').toList();
  }

  @override
  void initState() {
    super.initState();
    _future = _load();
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
        _future = _load();
      });
    }
  }

  Future<void> _addList() async {
    String scope = widget.scope;
    if (_unified) {
      final String? picked = await showModalBottomSheet<String>(
        context: context,
        builder: (context) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.inventory_2_outlined),
                title: Text(context.tr('Materials list')),
                onTap: () => Navigator.of(context).pop('creator'),
              ),
              ListTile(
                leading: const Icon(Icons.subscriptions_outlined),
                title: Text(context.tr('Services list')),
                onTap: () => Navigator.of(context).pop('services'),
              ),
            ],
          ),
        ),
      );
      if (picked == null || !mounted) return;
      scope = picked;
    }
    final v = await _shopListForm(context);
    if (v == null || v.name.isEmpty || !mounted) return;
    await _repo(
      context,
    ).saveShopList(ShopList(name: v.name, scope: scope, hover: v.hover));
  }

  Future<void> _addItem(ShopList list) async {
    if (list.closed) return;
    if (_wishlist) return _addWishlistItems(list);
    if (_services) return _addServiceItems(list);
    if (_unified) {
      // §246: choose where the item comes from.
      final String? source = await showModalBottomSheet<String>(
        context: context,
        builder: (context) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.inventory_2_outlined),
                title: Text(context.tr('Add from Materials')),
                onTap: () => Navigator.of(context).pop('materials'),
              ),
              ListTile(
                leading: const Icon(Icons.subscriptions_outlined),
                title: Text(context.tr('Add from Services')),
                onTap: () => Navigator.of(context).pop('services'),
              ),
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: Text(context.tr('Manual item')),
                onTap: () => Navigator.of(context).pop('manual'),
              ),
            ],
          ),
        ),
      );
      if (source == null || !mounted) return;
      if (source == 'materials') return _addMaterialItems(list);
      if (source == 'services') return _addServiceItems(list);
    }
    final v = await _form(context, 'Add item', [
      ('name', 'Name', ''),
      ('provider', 'Provider / shop', ''),
      ('price', 'Price', ''),
      ('currency', 'Currency code', 'MXN'),
      ('quantity', 'Quantity', '1'),
      ('link', 'Link', ''),
    ]);
    if (v == null || v['name']!.isEmpty || !mounted || list.id == null) {
      return;
    }
    await _repo(context).saveShopListItem(
      ShopListItem(
        listId: list.id!,
        name: v['name']!,
        provider: v['provider']!,
        price: _num(v['price']),
        currency: v['currency']!.isEmpty ? 'MXN' : v['currency']!.toUpperCase(),
        quantity: _int(v['quantity'], 1),
        link: v['link']!,
      ),
    );
  }

  /// §201: mark Wishlist elements into the cart — buyable
  /// ones only (subscriptions are active/inactive, never
  /// bought), not already in this list.
  Future<void> _addWishlistItems(ShopList list) async {
    if (list.id == null || list.closed) return;
    final StudioRepository repo = _repo(context);
    final bool hide = _hideNsfw(context);
    final List<StudioService> all = await repo.allServices(
      ServiceScope.wishlist,
    );
    if (!mounted) return;
    final Set<int?> inList = {for (final e in list.items) e.serviceId};
    final List<StudioService> candidates = all
        .where(
          (s) =>
              s.canMarkBought && !inList.contains(s.id) && (!hide || !s.nsfw),
        )
        .toList();
    final List<StudioService>? picked = await showDialog<List<StudioService>>(
      context: context,
      builder: (context) => _WishlistCartPickerDialog(items: candidates),
    );
    if (picked == null || picked.isEmpty || !mounted) return;
    for (final StudioService item in picked) {
      await repo.addWishlistItemToShopList(listId: list.id!, item: item);
    }
  }

  /// §202: mark Creator services/subscriptions into a
  /// Services Shop List.
  Future<void> _addServiceItems(ShopList list) async {
    if (list.id == null || list.closed) return;
    final StudioRepository repo = _repo(context);
    final bool hide = _hideNsfw(context);
    final List<StudioService> all = await repo.allServices(
      ServiceScope.service,
    );
    if (!mounted) return;
    final Set<int?> inList = {for (final e in list.items) e.serviceId};
    final List<StudioService> candidates = all
        .where((s) => !inList.contains(s.id) && (!hide || !s.nsfw))
        .toList();
    final List<StudioService>? picked = await showDialog<List<StudioService>>(
      context: context,
      builder: (context) => _WishlistCartPickerDialog(
        items: candidates,
        title: context.tr('Add from Services'),
        emptyText: 'No services left to add.',
      ),
    );
    if (picked == null || picked.isEmpty || !mounted) return;
    for (final StudioService item in picked) {
      await repo.addServiceToShopList(listId: list.id!, item: item);
    }
  }

  /// §246: mark Materials library entries into a Shop List.
  Future<void> _addMaterialItems(ShopList list) async {
    if (list.id == null || list.closed) return;
    final StudioRepository repo = _repo(context);
    final List<StudioMaterial> all = await repo.allMaterials();
    if (!mounted) return;
    final Set<int?> inList = {for (final e in list.items) e.materialId};
    final List<StudioMaterial> candidates = all
        .where((m) => !inList.contains(m.id))
        .toList();
    final List<StudioMaterial>? picked = await showDialog<List<StudioMaterial>>(
      context: context,
      builder: (context) => _MaterialPickerDialog(items: candidates),
    );
    if (picked == null || picked.isEmpty || !mounted) return;
    for (final StudioMaterial item in picked) {
      await repo.addMaterialToShopList(listId: list.id!, material: item);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _page(
      context,
      _wishlist ? 'Shop list' : 'Shop Lists',
      FutureBuilder<List<ShopList>>(
        future: _future,
        builder: (context, snap) {
          if (!snap.hasData) {
            return const Center(child: HexagonalLoadingIndicator());
          }
          final lists = snap.data!;
          if (lists.isEmpty) {
            return _empty(
              Icons.shopping_cart_outlined,
              'No shop lists yet',
              _wishlist
                  ? 'Mark Wishlist elements into a Shop list, '
                        'like a shopping cart. Finished when every '
                        'element is marked bought.'
                  : _services
                  ? 'Checklist lists for services and '
                        'subscriptions. Finished only when '
                        'bought and paid.'
                  : 'Materials and Services shop lists together. '
                        'Finished only when bought and paid.',
            );
          }
          return ListView.builder(
            padding: defaultActionListPadding,
            itemCount: lists.length,
            itemBuilder: (context, i) {
              final list = lists[i];
              final String listSubtitle = [
                if (_unified)
                  list.scope == 'services' ? 'Services' : 'Materials',
                if (list.isFinished) 'Finished',
                list.closed ? 'Closed' : 'Open',
                '${list.items.length} items',
                for (final e in list.totalsByCurrency.entries)
                  formatCurrencyAmount(e.value, e.key),
              ].join(' • ');
              final Object listKey = list.id ?? '${list.scope}:${list.name}';
              final bool expanded = _expanded.contains(listKey);
              void toggleExpanded() => setState(() {
                expanded ? _expanded.remove(listKey) : _expanded.add(listKey);
              });
              // §599: totally translucent — name/state/count
              // and edit/lock/delete live INSIDE the
              // translucent strip over the hover (white,
              // tappable), never in an opaque bar below it.
              // Tapping the header expands/collapses the
              // items; collapsed, nothing solid sits under
              // the hover.
              Widget stripAction({
                required IconData icon,
                required String tooltip,
                required VoidCallback? onPressed,
              }) => IconButton(
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 36,
                  height: 36,
                ),
                icon: Icon(icon, color: Colors.white, size: 20),
                tooltip: tooltip,
                onPressed: onPressed,
              );
              final Widget header = Stack(
                fit: StackFit.expand,
                children: [
                  if (list.hover != null)
                    CoverImage(image: list.hover!, interactive: false)
                  else
                    ColoredBox(
                      color: Theme.of(
                        context,
                      ).colorScheme.surfaceContainerHighest,
                      child: Center(
                        child: Icon(
                          list.isFinished
                              ? Icons.check_circle
                              : list.closed
                              ? Icons.lock_outline
                              : Icons.shopping_cart_outlined,
                          size: 40,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  const Positioned(
                    top: 4,
                    right: 4,
                    child: CornerBubbleIcon(icon: Icons.shopping_cart_outlined),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: TranslucentCoverStrip(
                      title: list.name,
                      subtitle: listSubtitle,
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          stripAction(
                            icon: Icons.edit_outlined,
                            tooltip: context.tr('Edit Shop List'),
                            onPressed: list.id == null
                                ? null
                                : () async {
                                    final v = await _shopListForm(
                                      context,
                                      list: list,
                                    );
                                    if (v == null || v.name.isEmpty) return;
                                    await _repo(context).saveShopList(
                                      list.copyWith(
                                        name: v.name,
                                        hover: v.hover,
                                        clearHover: v.hover == null,
                                      ),
                                    );
                                  },
                          ),
                          stripAction(
                            icon: list.closed
                                ? Icons.lock_open_outlined
                                : Icons.lock_outline,
                            tooltip: list.closed
                                ? 'Open list (allow adding)'
                                : 'Close list (no more items)',
                            onPressed: list.id == null
                                ? null
                                : () => _repo(context).saveShopList(
                                    list.copyWith(closed: !list.closed),
                                  ),
                          ),
                          stripAction(
                            icon: Icons.delete_outline,
                            tooltip: context.tr('Delete list'),
                            onPressed: list.id == null
                                ? null
                                : () => _repo(context).deleteShopList(list.id!),
                          ),
                          stripAction(
                            icon: expanded
                                ? Icons.expand_less
                                : Icons.expand_more,
                            tooltip: expanded ? 'Collapse' : 'Expand',
                            onPressed: toggleExpanded,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
              return Card(
                clipBehavior: Clip.antiAlias,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    InkWell(
                      onTap: toggleExpanded,
                      child: list.hover != null
                          ? AspectRatio(aspectRatio: 16 / 9, child: header)
                          : SizedBox(height: 104, child: header),
                    ),
                    if (expanded) ...[
                      for (final item in list.items)
                        ListTile(
                          title: Text(item.name),
                          subtitle: Text(
                            [
                              if (item.provider.isNotEmpty) item.provider,
                              formatCurrencyAmount(item.price, item.currency),
                              if (item.quantity > 1) '× ${item.quantity}',
                              if (item.bought) 'Bought',
                            ].join(' • '),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              FilterChip(
                                label: Text(context.tr('Bought')),
                                selected: item.bought,
                                onSelected: (value) => list.scope == 'wishlist'
                                    ? _repo(
                                        context,
                                      ).setShopListItemBought(item, value)
                                    : _repo(context).saveShopListItem(
                                        item.copyWith(bought: value),
                                      ),
                              ),
                              if (list.scope != 'wishlist') ...[
                                const SizedBox(width: 6),
                                FilterChip(
                                  label: Text(context.tr('Paid')),
                                  selected: item.paid,
                                  onSelected: (value) =>
                                      _repo(context).saveShopListItem(
                                        item.copyWith(paid: value),
                                      ),
                                ),
                              ],
                              IconButton(
                                icon: const Icon(Icons.delete_outline),
                                tooltip: _wishlist
                                    ? 'Remove from list'
                                    : 'Delete item',
                                onPressed: item.id == null
                                    ? null
                                    : () => _repo(
                                        context,
                                      ).deleteShopListItem(item.id!),
                              ),
                            ],
                          ),
                          onTap: item.link.isEmpty
                              ? null
                              : () => openInlineLink(context, item.link),
                        ),
                      if (list.closed)
                        ListTile(
                          leading: Icon(Icons.lock_outline),
                          title: Text(
                            context.tr(
                              'List closed — open it to add more items',
                            ),
                          ),
                        )
                      else
                        ListTile(
                          leading: const Icon(Icons.add),
                          title: Text(
                            _wishlist
                                ? 'Add from Wishlist'
                                : _services
                                ? 'Add from Services'
                                : 'Add item (Materials / Services / manual)',
                          ),
                          onTap: () => _addItem(list),
                        ),
                    ],
                  ],
                ),
              );
            },
          );
        },
      ),
      add: _addList,
      addTip: 'New Shop List',
    );
  }
}

/// §246: choose Materials library entries for a Shop List.
class _MaterialPickerDialog extends StatefulWidget {
  const _MaterialPickerDialog({required this.items});
  final List<StudioMaterial> items;
  @override
  State<_MaterialPickerDialog> createState() => _MaterialPickerDialogState();
}

class _MaterialPickerDialogState extends State<_MaterialPickerDialog> {
  final Set<int> _picked = {};
  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.tr('Add from Materials')),
      content: SizedBox(
        width: 420,
        child: widget.items.isEmpty
            ? Text(context.tr('No materials left to add.'))
            : ListView(
                shrinkWrap: true,
                children: [
                  for (final StudioMaterial m in widget.items)
                    CheckboxListTile(
                      value: m.id != null && _picked.contains(m.id),
                      title: Text(m.name),
                      subtitle: Text(
                        [
                          if (m.category.isNotEmpty) m.category,
                          if (m.provider.isNotEmpty) m.provider,
                          formatCurrencyAmount(m.price, m.currency.code),
                        ].join(' • '),
                      ),
                      onChanged: m.id == null
                          ? null
                          : (value) => setState(() {
                              if (value ?? false) {
                                _picked.add(m.id!);
                              } else {
                                _picked.remove(m.id);
                              }
                            }),
                    ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.tr('Cancel')),
        ),
        FilledButton(
          onPressed: _picked.isEmpty
              ? null
              : () => Navigator.pop(context, [
                  for (final StudioMaterial m in widget.items)
                    if (_picked.contains(m.id)) m,
                ]),
          child: Text(context.tr('Add to Shop list')),
        ),
      ],
    );
  }
}

/// §201: choose the Wishlist elements to mark into a Shop
/// list cart.
class _WishlistCartPickerDialog extends StatefulWidget {
  const _WishlistCartPickerDialog({
    required this.items,
    this.title = 'Add from Wishlist',
    this.emptyText =
        'No buyable Wishlist elements left to add. '
        'Subscriptions cannot be marked bought.',
  });
  final List<StudioService> items;
  final String title;
  final String emptyText;
  @override
  State<_WishlistCartPickerDialog> createState() =>
      _WishlistCartPickerDialogState();
}

class _WishlistCartPickerDialogState extends State<_WishlistCartPickerDialog> {
  final Set<int> _picked = {};
  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 420,
        child: widget.items.isEmpty
            ? Text(widget.emptyText)
            : ListView(
                shrinkWrap: true,
                children: [
                  for (final StudioService s in widget.items)
                    CheckboxListTile(
                      value: s.id != null && _picked.contains(s.id),
                      title: Text(s.name),
                      subtitle: Text(
                        [
                          if (s.productTypeLabelFor(_isEs(context)).isNotEmpty)
                            s.productTypeLabelFor(_isEs(context)),
                          if (s.provider.isNotEmpty) s.provider,
                          formatCurrencyAmount(s.price, s.currency),
                          s.wishlistStatusLabel,
                        ].join(' • '),
                      ),
                      onChanged: s.id == null
                          ? null
                          : (value) => setState(() {
                              if (value ?? false) {
                                _picked.add(s.id!);
                              } else {
                                _picked.remove(s.id);
                              }
                            }),
                    ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.tr('Cancel')),
        ),
        FilledButton(
          onPressed: _picked.isEmpty
              ? null
              : () => Navigator.pop(context, [
                  for (final StudioService s in widget.items)
                    if (_picked.contains(s.id)) s,
                ]),
          child: Text(context.tr('Add to Shop list')),
        ),
      ],
    );
  }
}

/// §202 purchase history (Okami 2026-12-12): bought
/// products, services and subscriptions of one section
/// ([scope] 'wishlist' / 'materials' / 'services'), each
/// rankable with stars and a note. Entries land here when
/// marked bought / bought+paid / active subscription, or
/// from the Rate purchase action.
class PurchaseHistoryPage extends StatefulWidget {
  const PurchaseHistoryPage({super.key, required this.scope, this.title});
  final String scope;
  final String? title;
  @override
  State<PurchaseHistoryPage> createState() => _PurchaseHistoryPageState();
}

class _PurchaseHistoryPageState extends State<PurchaseHistoryPage> {
  late Future<List<PurchaseHistoryEntry>> _future;
  @override
  void initState() {
    super.initState();
    _future = _repo(context).allPurchaseHistory(widget.scope);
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
        _future = _repo(context).allPurchaseHistory(widget.scope);
      });
    }
  }

  Future<void> _editNote(PurchaseHistoryEntry e) async {
    final v = await _form(context, 'Purchase note', [('note', 'Note', e.note)]);
    if (v == null || !mounted) return;
    await _repo(context).savePurchaseHistory(e.copyWith(note: v['note']));
  }

  @override
  Widget build(BuildContext context) {
    return _page(
      context,
      widget.title ?? 'Purchase history',
      FutureBuilder<List<PurchaseHistoryEntry>>(
        future: _future,
        builder: (context, snap) {
          if (!snap.hasData) {
            return const Center(child: HexagonalLoadingIndicator());
          }
          final List<PurchaseHistoryEntry> items = snap.data!;
          if (items.isEmpty) {
            return _empty(
              Icons.receipt_long_outlined,
              'No purchases yet',
              'Bought products, services and subscriptions '
                  'land here so you can rank them and add a note.',
            );
          }
          return ListView.builder(
            padding: defaultActionListPadding,
            itemCount: items.length,
            itemBuilder: (context, i) {
              final PurchaseHistoryEntry e = items[i];
              return Card(
                child: ListTile(
                  title: Text(e.name),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        [
                          if (e.kind.isNotEmpty) e.kind,
                          if (e.provider.isNotEmpty) e.provider,
                          formatCurrencyAmount(e.price, e.currency),
                          if (e.purchasedAt != null)
                            DateFormatting.named(e.purchasedAt!),
                        ].join(' • '),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (int star = 1; star <= 5; star++)
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              icon: Icon(
                                star <= e.effectiveRating
                                    ? Icons.star
                                    : Icons.star_border,
                              ),
                              tooltip: 'Rank $star',
                              onPressed: () =>
                                  _repo(context).savePurchaseHistory(
                                    e.copyWith(
                                      rating: star == e.effectiveRating
                                          ? 0
                                          : star,
                                    ),
                                  ),
                            ),
                          Text(
                            e.effectiveRating == 0
                                ? 'Unrated'
                                : '${e.effectiveRating}/5',
                          ),
                        ],
                      ),
                      if (e.note.isNotEmpty) Text(e.note),
                    ],
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.note_add_outlined),
                        tooltip: context.tr('Add note'),
                        onPressed: () => _editNote(e),
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline),
                        tooltip: context.tr('Delete from history'),
                        onPressed: e.id == null
                            ? null
                            : () => _repo(context).deletePurchaseHistory(e.id!),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

/// Offers for one material: several providers/prices, cheapest
/// first (the data layer orders by price).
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
    _future = _repo(context).materialOffers(widget.material.id ?? 0);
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
        _future = _repo(context).materialOffers(widget.material.id ?? 0);
      });
    }
  }

  Future<void> _add() async {
    final v = await _form(context, 'Add provider offer', [
      ('provider', 'Provider / shop', ''),
      ('price', 'Price', ''),
      ('currency', 'Currency code', 'MXN'),
      ('link', 'Link', ''),
      ('image', 'Image URL', ''),
    ]);
    if (v == null || v['provider']!.isEmpty || !mounted) return;
    await _repo(context).saveMaterialOffer(
      MaterialOffer(
        materialId: widget.material.id ?? 0,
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
          if (!snap.hasData) {
            return const Center(child: HexagonalLoadingIndicator());
          }
          final offers = snap.data!.where((o) => !hide || !o.nsfw).toList();
          if (offers.isEmpty) {
            return _empty(
              Icons.storefront_outlined,
              'No provider offers yet',
              'Add shops and prices for this material. More shops can be imported later.',
            );
          }
          return GridView.builder(
            padding: defaultActionListPadding,
            gridDelegate: customGridDelegate(
              context,
              spacing: 8,
              mainAxisExtent: 250,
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

/// What the product type chooser picked (§191/§193/§196/
/// §198): the type; for Producto, Merch and Servicio its
/// physical/digital/Mixed Media format (`serviceFormat`);
/// and for a service its type from that format's list, and
/// the free text when type is Other.
typedef ProductTypeChoice = ({
  ProductFormat format,
  ServiceFormat? serviceFormat,
  ServiceType? serviceType,
  String customServiceType,
});

/// Icon per §196 service type, shared by the chooser and
/// the form dropdown.
IconData serviceTypeIcon(ServiceType type) => switch (type) {
  ServiceType.traditionalCommission => Icons.brush_outlined,
  ServiceType.customFursuit => Icons.pets_outlined,
  ServiceType.customPlushie => Icons.toys_outlined,
  ServiceType.food => Icons.restaurant_outlined,
  ServiceType.physicalMusic ||
  ServiceType.digitalMusic => Icons.music_note_outlined,
  ServiceType.customCosplay => Icons.checkroom_outlined,
  ServiceType.customPropArmor => Icons.shield_outlined,
  ServiceType.sculptureFigure => Icons.emoji_people_outlined,
  ServiceType.jewelryAccessory => Icons.diamond_outlined,
  ServiceType.photographySession => Icons.photo_camera_outlined,
  ServiceType.tattooBodyArt => Icons.draw_outlined,
  ServiceType.repairRestoration => Icons.build_outlined,
  ServiceType.inPersonLessons => Icons.school_outlined,
  ServiceType.eventPerformance => Icons.celebration_outlined,
  ServiceType.digitalCommission => Icons.palette_outlined,
  ServiceType.customVrModel => Icons.view_in_ar_outlined,
  ServiceType.customAvatar => Icons.face_outlined,
  ServiceType.application => Icons.apps_outlined,
  ServiceType.videoGame => Icons.sports_esports_outlined,
  ServiceType.video => Icons.movie_outlined,
  ServiceType.customMod => Icons.extension_outlined,
  ServiceType.customWriting => Icons.edit_note_outlined,
  ServiceType.fanfic => Icons.menu_book_outlined,
  ServiceType.animation => Icons.animation_outlined,
  ServiceType.characterDesign => Icons.person_search_outlined,
  ServiceType.streamAssets => Icons.live_tv_outlined,
  ServiceType.graphicDesign => Icons.design_services_outlined,
  ServiceType.webDesign => Icons.web_outlined,
  ServiceType.model3d => Icons.threed_rotation_outlined,
  ServiceType.voiceAudio => Icons.mic_outlined,
  ServiceType.editingTranslation => Icons.translate_outlined,
  ServiceType.other => Icons.more_horiz,
};

/// Wishlist product type chooser (§191/§193/§196/§197/
/// §198): Producto (general), Merch (only artist or
/// franchise merchandise), Servicio or Suscripción;
/// Producto, Merch and a service then pick physical,
/// digital or Mixed Media, and a service then the kind of
/// service from that format's list (both lists for Mixed
/// Media), Other last with free text. Shown before the
/// creator/provider form, never after it.
Future<ProductTypeChoice?> showProductTypeChooser(
  BuildContext context, {
  ProductFormat? initial,
  ServiceFormat? initialService,
  ServiceType? initialType,
  String initialCustomType = '',
}) async {
  final bool es = _isEs(context);
  final ProductFormat? format = await showDialog<ProductFormat>(
    context: context,
    builder: (context) => SimpleDialog(
      title: Text(es ? 'Tipo de producto' : 'Product type'),
      children: [
        for (final (ProductFormat, IconData, String) option in [
          (
            ProductFormat.product,
            Icons.inventory_2_outlined,
            es ? 'General, cualquier producto' : 'General, any product',
          ),
          (
            ProductFormat.merch,
            Icons.storefront_outlined,
            es
                ? 'Solo mercancía de artistas o franquicias'
                : 'Only artist or franchise merchandise',
          ),
          (
            ProductFormat.service,
            Icons.handshake_outlined,
            es ? 'Un servicio' : 'A service',
          ),
          (
            ProductFormat.subscription,
            Icons.subscriptions_outlined,
            es
                ? 'Una suscripción, pago por periodo'
                : 'A subscription, paid by period',
          ),
        ])
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, option.$1),
            child: ListTile(
              leading: Icon(option.$2),
              title: Text(option.$1.localizedLabel(es)),
              subtitle: Text(option.$3),
              trailing: initial == option.$1 ? const Icon(Icons.check) : null,
            ),
          ),
      ],
    ),
  );
  if (format == null || !context.mounted) return null;
  if (format == ProductFormat.subscription) {
    return (
      format: format,
      serviceFormat: null,
      serviceType: null,
      customServiceType: '',
    );
  }
  // §198: Producto and Merch pick a format too, not only
  // a service.
  final ServiceFormat? serviceFormat = await showDialog<ServiceFormat>(
    context: context,
    builder: (context) => SimpleDialog(
      title: Text(
        format == ProductFormat.service ? 'Service format' : 'Format',
      ),
      children: [
        for (final (ServiceFormat, IconData) option in const [
          (ServiceFormat.physical, Icons.inventory_2_outlined),
          (ServiceFormat.digital, Icons.cloud_download_outlined),
          (ServiceFormat.mixedMedia, Icons.category_outlined),
        ])
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, option.$1),
            child: ListTile(
              leading: Icon(option.$2),
              title: Text(option.$1.label),
              trailing: initialService == option.$1
                  ? const Icon(Icons.check)
                  : null,
            ),
          ),
      ],
    ),
  );
  if (serviceFormat == null || !context.mounted) return null;
  if (format != ProductFormat.service) {
    return (
      format: format,
      serviceFormat: serviceFormat,
      serviceType: null,
      customServiceType: '',
    );
  }
  final ServiceType? serviceType = await showDialog<ServiceType>(
    context: context,
    builder: (context) => SimpleDialog(
      title: Text(context.tr('Service type')),
      children: [
        for (final ServiceType type in ServiceType.forFormat(serviceFormat))
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, type),
            child: ListTile(
              leading: Icon(serviceTypeIcon(type)),
              title: Text(type.labelFor(serviceFormat)),
              trailing: initialType == type ? const Icon(Icons.check) : null,
            ),
          ),
      ],
    ),
  );
  if (serviceType == null || !context.mounted) return null;
  String customServiceType = '';
  if (serviceType == ServiceType.other) {
    final String? custom = await showDialog<String>(
      context: context,
      builder: (context) => _OtherServiceTypeDialog(initial: initialCustomType),
    );
    if (custom == null) return null;
    customServiceType = custom;
  }
  return (
    format: format,
    serviceFormat: serviceFormat,
    serviceType: serviceType,
    customServiceType: customServiceType,
  );
}

/// §196 free-text service type for Other. Owns its
/// controller so it is disposed with the dialog, not while
/// the exit animation is still building the field.
class _OtherServiceTypeDialog extends StatefulWidget {
  const _OtherServiceTypeDialog({required this.initial});
  final String initial;
  @override
  State<_OtherServiceTypeDialog> createState() =>
      _OtherServiceTypeDialogState();
}

class _OtherServiceTypeDialogState extends State<_OtherServiceTypeDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.tr('Other service type')),
    content: TextField(
      controller: _controller,
      autofocus: true,
      decoration: const InputDecoration(
        labelText: 'Service type',
        border: OutlineInputBorder(),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.tr('Cancel')),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _controller.text.trim()),
        child: Text(context.tr('Save')),
      ),
    ],
  );
}

/// §194: import a product from its link, above the manual
/// form, with an "or" divider between them. Importing only
/// prefills the form below (name, Shop / Artist / Provider,
/// price, currency, link, image, notes) through
/// [onImported]; nothing is saved until Save is tapped, and
/// a page that declares nothing leaves the manual form as
/// the way in.
class ImportProductLinkSection extends StatefulWidget {
  const ImportProductLinkSection({
    super.key,
    required this.onImported,
    this.fetcher,
  });

  final ValueChanged<ImportedProduct> onImported;

  /// Test seam: production fetches the public product page.
  final Future<ImportedProduct> Function(String link)? fetcher;

  @override
  State<ImportProductLinkSection> createState() =>
      _ImportProductLinkSectionState();
}

class _ImportProductLinkSectionState extends State<ImportProductLinkSection> {
  final TextEditingController _link = TextEditingController();
  bool _importing = false;
  bool _imported = false;
  String? _error;

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  Future<void> _import() async {
    if (_importing) return;
    setState(() {
      _importing = true;
      _imported = false;
      _error = null;
    });
    try {
      final ImportedProduct product =
          await (widget.fetcher ?? fetchImportedProduct)(_link.text);
      if (!mounted) return;
      widget.onImported(product);
      setState(() => _imported = true);
    } on ProductImportException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on Object {
      if (mounted) {
        setState(
          () => _error =
              'Could not import that link. Fill the form below by hand.',
        );
      }
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          context.tr('Import product from link'),
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 4),
        Text(
          context.tr(
            'Paste the product link and its name, price and image fill the form below.',
          ),
        ),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                controller: _link,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'Product link',
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (_) => _import(),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.tonalIcon(
              onPressed: _importing ? null : _import,
              icon: _importing
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.link),
              label: Text(context.tr('Import')),
            ),
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(
            _error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
        if (_imported) ...[
          const SizedBox(height: 8),
          Text(context.tr('Imported — check the form below and Save.')),
        ],
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(child: Divider()),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: Text(context.tr('or')),
            ),
            Expanded(child: Divider()),
          ],
        ),
        const SizedBox(height: 16),
      ],
    );
  }
}

/// §195: one tile of a Wishlist/Services image or example.
/// Files, direct image URLs and post links render through
/// [CoverImage] (post links resolve to the post image,
/// including Commissions / Shop Gallery sources); a plain
/// link example shows its host and opens in the app.
class ServiceImageTile extends StatelessWidget {
  const ServiceImageTile({super.key, required this.image, this.onRemove});

  final NoteImage image;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final Widget child = image.kind == 'link'
        ? InkWell(
            onTap: () => openInlineLink(context, image.value),
            child: ColoredBox(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.link, size: 32),
                    const SizedBox(height: 4),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text(
                        Uri.tryParse(image.value)?.host ?? image.value,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          )
        : CoverImage(image: image);
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      child: Stack(
        fit: StackFit.expand,
        children: [
          child,
          if (onRemove != null)
            Positioned(
              top: 0,
              right: 0,
              child: IconButton(
                icon: const Icon(Icons.close),
                tooltip: context.tr('Remove'),
                onPressed: onRemove,
              ),
            ),
        ],
      ),
    );
  }
}

/// §195: grid of product images / service examples with an
/// add button. Images add by file, image link or post link
/// ([showCoverImageDialog]); examples also take a plain
/// link. Duplicates are not added twice.
class ServiceImagesField extends StatelessWidget {
  const ServiceImagesField({
    super.key,
    required this.label,
    required this.images,
    required this.onChanged,
    this.examples = false,
  });

  final String label;
  final List<NoteImage> images;
  final ValueChanged<List<NoteImage>> onChanged;

  /// Service examples: also offer post link / plain link.
  final bool examples;

  Future<void> _add(BuildContext context) async {
    NoteImage? picked;
    if (!examples) {
      picked = await showCoverImageDialog(context);
    } else {
      final String? choice = await showDialog<String>(
        context: context,
        builder: (context) => SimpleDialog(
          title: Text(context.tr('Add example')),
          children: [
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, 'image'),
              child: ListTile(
                leading: Icon(Icons.image_outlined),
                title: Text(context.tr('Image (file or link)')),
              ),
            ),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, 'post'),
              child: ListTile(
                leading: Icon(Icons.photo_library_outlined),
                title: Text(context.tr('Post link')),
                subtitle: Text(
                  context.tr('Including Commissions / Shop Gallery sources'),
                ),
              ),
            ),
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, 'link'),
              child: ListTile(
                leading: Icon(Icons.link),
                title: Text(context.tr('Link')),
              ),
            ),
          ],
        ),
      );
      if (choice == null || !context.mounted) return;
      if (choice == 'image') {
        picked = await showCoverImageDialog(context);
      } else {
        final String? link = await showDialog<String>(
          context: context,
          builder: (context) => _ExampleLinkDialog(post: choice == 'post'),
        );
        if (link != null && link.trim().isNotEmpty) {
          picked = NoteImage(
            kind: choice == 'post' ? 'post' : 'link',
            value: link.trim(),
          );
        }
      }
    }
    if (picked == null || images.contains(picked)) return;
    onChanged([...images, picked]);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(examples ? Icons.collections_outlined : Icons.image),
            const SizedBox(width: 8),
            Expanded(
              child: Text(label, style: Theme.of(context).textTheme.titleSmall),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (images.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                examples
                    ? 'No examples yet. Add images, posts or links.'
                    : 'No images yet. Add by file or link, including '
                          'Commissions / Shop Gallery post links.',
              ),
            ),
          )
        else
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 140,
              mainAxisExtent: 120,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
            ),
            itemCount: images.length,
            itemBuilder: (context, i) => ServiceImageTile(
              image: images[i],
              onRemove: () => onChanged([...images]..removeAt(i)),
            ),
          ),
        const SizedBox(height: 8),
        FilledButton.tonalIcon(
          onPressed: () => _add(context),
          icon: const Icon(Icons.add_photo_alternate_outlined),
          label: Text(examples ? 'Add example' : 'Add image'),
        ),
        const SizedBox(height: 12),
      ],
    );
  }
}

class _ExampleLinkDialog extends StatefulWidget {
  const _ExampleLinkDialog({required this.post});

  final bool post;

  @override
  State<_ExampleLinkDialog> createState() => _ExampleLinkDialogState();
}

class _ExampleLinkDialogState extends State<_ExampleLinkDialog> {
  final TextEditingController _link = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.post ? 'Post link' : 'Link'),
      content: TextField(
        controller: _link,
        keyboardType: TextInputType.url,
        decoration: InputDecoration(
          labelText: widget.post ? 'Post link *' : 'Link *',
          hintText: widget.post
              ? 'Post link, including Commissions / Shop sources'
              : null,
          border: const OutlineInputBorder(),
          errorText: _error,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.tr('Cancel')),
        ),
        FilledButton(
          onPressed: () {
            final String value = _link.text.trim();
            final Uri? uri = Uri.tryParse(value);
            if (value.isEmpty ||
                uri == null ||
                (uri.scheme != 'http' && uri.scheme != 'https') ||
                uri.host.isEmpty) {
              setState(() => _error = 'Paste a valid http(s) link.');
              return;
            }
            Navigator.pop(context, value);
          },
          child: Text(context.tr('Add')),
        ),
      ],
    );
  }
}

/// Add/edit form for Wishlist/Services (§191–§195): after
/// the product type, importing the product from its link
/// sits above an "or" divider and the manual form below
/// it — Shop / Artist / Provider, currency dropdown, and
/// payment type (Full payment, or by period:
/// biweekly/monthly/bimonthly/yearly/other, with how many
/// periods). A subscription pays by period by default and
/// never asks how many periods.
class _ServiceEditDialog extends StatefulWidget {
  const _ServiceEditDialog({
    required this.title,
    required this.scope,
    this.service,
    this.productType,
  });

  final String title;
  final ServiceScope scope;
  final StudioService? service;
  final ProductTypeChoice? productType;

  @override
  State<_ServiceEditDialog> createState() => _ServiceEditDialogState();
}

class _ServiceEditDialogState extends State<_ServiceEditDialog> {
  late final TextEditingController _name = TextEditingController(
    text: widget.service?.name ?? '',
  );
  late final TextEditingController _provider = TextEditingController(
    text: widget.service?.provider ?? '',
  );
  late final TextEditingController _price = TextEditingController(
    text: widget.service == null ? '' : '${widget.service!.price}',
  );
  late final TextEditingController _currency = TextEditingController(
    text: widget.service?.currency ?? 'MXN',
  );
  late final TextEditingController _periods = TextEditingController(
    text: '${widget.service?.installmentsTotal ?? 1}',
  );
  late final TextEditingController _customPeriod = TextEditingController(
    text: widget.service?.customPeriod ?? '',
  );
  late final TextEditingController _link = TextEditingController(
    text: widget.service?.link ?? '',
  );
  // §195: product images and (for a service) examples.
  late List<NoteImage> _images = [...?widget.service?.effectiveImages];
  late List<NoteImage> _examples = [...?widget.service?.effectiveExamples];
  late final TextEditingController _notes = TextEditingController(
    text: widget.service?.notes ?? '',
  );
  // §196: service format + type, editable here too (the
  // chooser picked them first for Wishlist; plain Services
  // entries pick them in this form).
  late ServiceFormat? _serviceFormat =
      widget.productType?.serviceFormat ?? widget.service?.serviceFormat;
  late ServiceType? _serviceType =
      widget.productType?.serviceType ?? widget.service?.serviceType;
  late final TextEditingController _customServiceType = TextEditingController(
    text:
        widget.productType?.customServiceType ??
        widget.service?.customServiceType ??
        '',
  );

  bool get _isService =>
      (widget.productType?.format ?? widget.service?.productFormat) ==
          ProductFormat.service ||
      (widget.productType == null &&
          widget.service?.productFormat == null &&
          widget.scope == ServiceScope.service);

  /// §198: Producto/Merch/Servicio show the format field.
  bool get _hasFormat =>
      _isService ||
      (widget.productType?.format ?? widget.service?.productFormat) ==
          ProductFormat.product ||
      (widget.productType?.format ?? widget.service?.productFormat) ==
          ProductFormat.merch;

  /// §199: NSFW toggle in the form (was stored but not
  /// editable here) and For Me / Gift.
  late bool _nsfw = widget.service?.nsfw ?? false;
  late bool _isGift = widget.service?.effectiveIsGift ?? false;
  late int? _giftContactId = widget.service?.giftContactId;
  late String _giftContactName = widget.service?.giftContactName ?? '';

  bool get _isSubscription =>
      (widget.productType?.format ?? widget.service?.productFormat) ==
      ProductFormat.subscription;

  /// §199: Producto/Merch/Servicio (not a subscription).
  bool get _hasGiftOption => _hasFormat;

  // §193: a new subscription (or one just re-typed as a
  // subscription) pays by period by default; editing an
  // existing subscription keeps its chosen payment type.
  late bool _fullPayment =
      _isSubscription &&
          widget.service?.productFormat != ProductFormat.subscription
      ? false
      : widget.service?.isFullPayment ?? true;
  late ServicePeriod _period =
      (widget.service?.period == ServicePeriod.none ||
          widget.service?.period == ServicePeriod.lifetime)
      ? ServicePeriod.monthly
      : widget.service?.period ?? ServicePeriod.monthly;

  /// Bumped when an import sets the currency, so the
  /// dropdown re-reads the controller (§194).
  int _currencyEpoch = 0;

  /// §194: an imported product prefills the manual form;
  /// fields the page did not declare keep what was typed.
  void _applyImported(ImportedProduct product) {
    setState(() {
      if (product.name.isNotEmpty) _name.text = product.name;
      if (product.provider.isNotEmpty) _provider.text = product.provider;
      if (product.price != null) {
        final double price = product.price!;
        _price.text = price == price.roundToDouble()
            ? '${price.round()}'
            : price.toStringAsFixed(2);
      }
      if (product.currency.isNotEmpty) {
        _currency.text = product.currency;
        _currencyEpoch++;
      }
      if (product.link.isNotEmpty) _link.text = product.link;
      if (product.imageUrl.isNotEmpty) {
        final NoteImage image = NoteImage.url(product.imageUrl);
        if (!_images.contains(image)) _images = [image, ..._images];
      }
      if (product.notes.isNotEmpty) _notes.text = product.notes;
    });
  }

  @override
  void dispose() {
    for (final TextEditingController c in [
      _name,
      _provider,
      _price,
      _currency,
      _periods,
      _customPeriod,
      _link,
      _notes,
      _customServiceType,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    TextInputType? keyboardType,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: controller,
      keyboardType: keyboardType,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
    ),
  );

  void _save() {
    final StudioService? s = widget.service;
    Navigator.pop(
      context,
      StudioService(
        id: s?.id,
        scope: widget.scope,
        name: _name.text.trim(),
        provider: _provider.text.trim(),
        price: _num(_price.text),
        currency: _currency.text.trim().isEmpty
            ? 'MXN'
            : _currency.text.trim().toUpperCase(),
        period: _fullPayment ? ServicePeriod.none : _period,
        customPeriod: !_fullPayment && _period == ServicePeriod.other
            ? _customPeriod.text.trim()
            : '',
        active: s?.active ?? true,
        bought: s?.bought ?? false,
        // §193: no number of periods for a subscription.
        installmentsTotal: _isSubscription
            ? 0
            : _fullPayment
            ? 1
            : _int(_periods.text, 1).clamp(1, 1 << 30),
        installmentsPaid: s?.installmentsPaid ?? 0,
        link: _link.text.trim(),
        imageUrl:
            _images
                .where((image) => image.kind == 'url')
                .map((image) => image.value)
                .firstOrNull ??
            '',
        images: _images,
        examples: _isService ? _examples : const [],
        notes: _notes.text.trim(),
        nsfw: _nsfw,
        isGift: _hasGiftOption && _isGift,
        giftContactId: _hasGiftOption && _isGift ? _giftContactId : null,
        giftContactName: _hasGiftOption && _isGift ? _giftContactName : '',
        sourceHost: s?.sourceHost ?? '',
        sourcePostId: s?.sourcePostId,
        productFormat: widget.productType?.format ?? s?.productFormat,
        serviceFormat: _hasFormat ? _serviceFormat : null,
        serviceType: _isService ? _serviceType : null,
        customServiceType: _isService && _serviceType == ServiceType.other
            ? _customServiceType.text.trim()
            : '',
      ),
    );
  }

  /// §199: choose who the gift is for — an existing contact
  /// or a new one (shared editor), like attendees (§188).
  Future<void> _pickGiftContact() async {
    final ContactRepository contacts = ContactRepository(
      database: context.read<AppStorage>().sqlite,
    );
    final List<Contact> all = await contacts.all();
    if (!mounted) return;
    final Object? picked = await showDialog<Object>(
      context: context,
      builder: (context) => _GiftContactPickerDialog(contacts: all),
    );
    if (!mounted || picked == null) return;
    Contact? contact = picked is Contact ? picked : null;
    if (picked == 'new') {
      final Set<int> before = {
        for (final Contact c in all)
          if (c.id != null) c.id!,
      };
      final bool? saved = await showContactEditDialog(context, contacts);
      if (!mounted || saved != true) return;
      final List<Contact> after = await contacts.all();
      contact = after
          .where((c) => c.id != null && !before.contains(c.id))
          .lastOrNull;
      if (contact == null) return;
    }
    final Contact chosen = contact!;
    if (chosen.id == null) return;
    setState(() {
      _giftContactId = chosen.id;
      _giftContactName = chosen.name;
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // §194/§255: import from a link above (Wishlist,
            // plain Services and Gumroad alike), "or", then
            // the manual form.
            ImportProductLinkSection(onImported: _applyImported),
            if (_hasFormat) ...[
              DropdownButtonFormField<ServiceFormat>(
                initialValue: _serviceFormat,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: _isService ? 'Service format' : 'Format',
                  border: const OutlineInputBorder(),
                ),
                items: [
                  for (final ServiceFormat format in ServiceFormat.values)
                    DropdownMenuItem(value: format, child: Text(format.label)),
                ],
                onChanged: (value) => setState(() {
                  _serviceFormat = value;
                  // A type from the other list no longer fits.
                  if (_serviceType != null && !_serviceType!.appliesTo(value)) {
                    _serviceType = null;
                  }
                }),
              ),
              const SizedBox(height: 12),
            ],
            if (_isService) ...[
              DropdownButtonFormField<ServiceType>(
                key: ValueKey('service-type-$_serviceFormat'),
                initialValue: _serviceType,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: 'Service type',
                  hintText: _serviceFormat == null
                      ? 'Pick a service format first'
                      : null,
                  border: const OutlineInputBorder(),
                ),
                items: [
                  for (final ServiceType type
                      in _serviceFormat == null
                          ? const <ServiceType>[]
                          : ServiceType.forFormat(_serviceFormat))
                    DropdownMenuItem(
                      value: type,
                      child: Row(
                        children: [
                          Icon(serviceTypeIcon(type), size: 20),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              type.labelFor(_serviceFormat),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                onChanged: (value) => setState(() => _serviceType = value),
              ),
              const SizedBox(height: 12),
              if (_serviceType == ServiceType.other)
                _field(_customServiceType, 'Other service type'),
            ],
            _field(_name, 'Name'),
            _field(_provider, 'Shop / Artist / Provider'),
            _field(
              _price,
              'Price',
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: CurrencyField(
                key: ValueKey('currency-$_currencyEpoch'),
                controller: _currency,
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('NSFW'),
              subtitle: Text(context.tr('Hide while NSFW is off')),
              value: _nsfw,
              onChanged: (value) => setState(() => _nsfw = value),
            ),
            if (_hasGiftOption) ...[
              Text(
                context.tr('For who?'),
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              SizedBox(height: 8),
              SegmentedButton<bool>(
                segments: [
                  ButtonSegment(
                    value: false,
                    label: Text(context.tr('For Me')),
                    icon: Icon(Icons.person_outline),
                  ),
                  ButtonSegment(
                    value: true,
                    label: Text(context.tr('Gift')),
                    icon: Icon(Icons.card_giftcard_outlined),
                  ),
                ],
                selected: {_isGift},
                onSelectionChanged: (selected) =>
                    setState(() => _isGift = selected.single),
              ),
              if (_isGift) ...[
                const SizedBox(height: 8),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.contacts_outlined),
                  title: Text(
                    _giftContactName.trim().isEmpty
                        ? 'Choose a contact'
                        : _giftContactName,
                  ),
                  subtitle: Text(context.tr('Who is this gift for?')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _pickGiftContact,
                ),
              ],
              const SizedBox(height: 12),
            ],
            Text(
              context.tr('Payment type'),
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            SizedBox(height: 8),
            SegmentedButton<bool>(
              segments: [
                ButtonSegment(
                  value: true,
                  label: Text(context.tr('Full payment')),
                  icon: Icon(Icons.payments_outlined),
                ),
                ButtonSegment(
                  value: false,
                  label: Text(context.tr('By period')),
                  icon: Icon(Icons.autorenew),
                ),
              ],
              selected: {_fullPayment},
              onSelectionChanged: (selected) =>
                  setState(() => _fullPayment = selected.single),
            ),
            if (!_fullPayment) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<ServicePeriod>(
                initialValue: _period,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Period',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final ServicePeriod period in const [
                    ServicePeriod.weekly,
                    ServicePeriod.biweekly,
                    ServicePeriod.monthly,
                    ServicePeriod.bimonthly,
                    ServicePeriod.yearly,
                    ServicePeriod.other,
                  ])
                    DropdownMenuItem(value: period, child: Text(period.label)),
                ],
                onChanged: (value) =>
                    setState(() => _period = value ?? _period),
              ),
              if (_period == ServicePeriod.other) ...[
                const SizedBox(height: 12),
                _field(_customPeriod, 'Other period (e.g. every 3 months)'),
              ],
              if (!_isSubscription) ...[
                const SizedBox(height: 12),
                _field(
                  _periods,
                  'Number of periods',
                  keyboardType: TextInputType.number,
                ),
              ],
            ],
            _field(_link, 'Link', keyboardType: TextInputType.url),
            ServiceImagesField(
              label: context.tr('Images'),
              images: _images,
              onChanged: (images) => setState(() => _images = images),
            ),
            if (_isService)
              ServiceImagesField(
                label: context.tr('Examples'),
                examples: true,
                images: _examples,
                onChanged: (examples) => setState(() => _examples = examples),
              ),
            _field(_notes, 'Notes'),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.tr('Cancel')),
        ),
        FilledButton(onPressed: _save, child: Text(context.tr('Save'))),
      ],
    );
  }
}

/// §199 gift contact picker: existing contacts,
/// searchable, plus creating a new one. Pops a [Contact]
/// or 'new' (same shape as the attendee picker, §188).
class _GiftContactPickerDialog extends StatefulWidget {
  const _GiftContactPickerDialog({required this.contacts});

  final List<Contact> contacts;

  @override
  State<_GiftContactPickerDialog> createState() =>
      _GiftContactPickerDialogState();
}

class _GiftContactPickerDialogState extends State<_GiftContactPickerDialog> {
  final TextEditingController _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final String query = _search.text.trim().toLowerCase();
    final List<Contact> shown = widget.contacts
        .where(
          (c) =>
              c.id != null &&
              (query.isEmpty || c.name.toLowerCase().contains(query)),
        )
        .toList();
    return AlertDialog(
      title: Text(context.tr('Gift for')),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _search,
              decoration: const InputDecoration(
                labelText: 'Search contacts',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: shown.isEmpty
                  ? Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(
                        context.tr(
                          'No contacts match. Create a new one below.',
                        ),
                      ),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: shown.length,
                      itemBuilder: (context, index) {
                        final Contact contact = shown[index];
                        return ListTile(
                          leading: ContactAvatar(contact: contact),
                          title: Text(contact.name),
                          subtitle: Text(contact.category.label),
                          onTap: () =>
                              Navigator.of(context).pop<Object>(contact),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.tr('Cancel')),
        ),
        FilledButton.tonalIcon(
          onPressed: () => Navigator.of(context).pop<Object>('new'),
          icon: const Icon(Icons.person_add_outlined),
          label: Text(context.tr('Create new contact')),
        ),
      ],
    );
  }
}

/// Opens the Wishlist edit flow for one item (§200): the
/// folder page tile opens the item itself through the same
/// product-type chooser + form as the Wishlist page.
Future<void> showWishlistItemEdit(
  BuildContext context,
  StudioService service,
) async {
  final ProductTypeChoice? productType = await showProductTypeChooser(
    context,
    initial: service.productFormat,
    initialService: service.serviceFormat,
    initialType: service.serviceType,
    initialCustomType: service.customServiceType,
  );
  if (productType == null || !context.mounted) return;
  final StudioService? edited = await showDialog<StudioService>(
    context: context,
    builder: (context) => _ServiceEditDialog(
      title: context.tr('Edit'),
      service: service,
      scope: ServiceScope.wishlist,
      productType: productType,
    ),
  );
  if (edited == null || edited.name.isEmpty || !context.mounted) return;
  await _repo(context).saveService(edited);
}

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
    // §191: Wishlist chooses the product type first, before
    // the creator/provider form appears.
    ProductTypeChoice? productType;
    if (_wishlist) {
      productType = await showProductTypeChooser(
        context,
        initial: s?.productFormat,
        initialService: s?.serviceFormat,
        initialType: s?.serviceType,
        initialCustomType: s?.customServiceType ?? '',
      );
      if (productType == null || !mounted) return;
    }
    final StudioService? edited = await showDialog<StudioService>(
      context: context,
      builder: (context) => _ServiceEditDialog(
        title: s == null
            ? (_wishlist ? 'Add to Wishlist' : 'Add service')
            : 'Edit',
        service: s,
        scope: widget.scope,
        productType: productType,
      ),
    );
    if (edited == null || edited.name.isEmpty || !mounted) return;
    await _repo(context).saveService(edited);
  }

  /// §201/§202: mark this element into an open Shop list
  /// cart (or a new one) — Wishlist cart, or Services
  /// Creator lists for a service/subscription.
  Future<void> _addToShopList(StudioService s) async {
    final StudioRepository repo = _repo(context);
    final String listScope = _wishlist ? 'wishlist' : 'services';
    final List<ShopList> lists = await repo.allShopLists(scope: listScope);
    if (!mounted) return;
    final Object? picked = await showDialog<Object>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(context.tr('Add to Shop list')),
        children: [
          for (final ShopList list in lists)
            SimpleDialogOption(
              onPressed: list.closed
                  ? null
                  : () => Navigator.pop(context, list),
              child: Text(list.closed ? '${list.name} (closed)' : list.name),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, 'new'),
            child: Text(context.tr('New Shop list…')),
          ),
        ],
      ),
    );
    if (!mounted || picked == null) return;
    int? listId;
    if (picked is ShopList) {
      listId = picked.id;
    } else {
      final v = await _shopListForm(context);
      if (v == null || v.name.isEmpty || !mounted) return;
      listId = await repo.saveShopList(
        ShopList(name: v.name, scope: listScope, hover: v.hover),
      );
    }
    if (listId == null || !mounted) return;
    if (_wishlist) {
      await repo.addWishlistItemToShopList(listId: listId, item: s);
    } else {
      await repo.addServiceToShopList(listId: listId, item: s);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(context.tr('Added to Shop list'))));
  }

  /// §202: record this purchase and open the history to
  /// rank it and add a note.
  Future<void> _ratePurchase(StudioService s) async {
    await _repo(context).recordPurchase(
      PurchaseHistoryEntry(
        scope: _wishlist ? 'wishlist' : 'services',
        kind: s.productTypeLabel.isNotEmpty
            ? s.productTypeLabel
            : s.isSubscriptionType
            ? 'Subscription'
            : 'Service',
        sourceKind: 'service',
        sourceId: s.id,
        name: s.name,
        provider: s.provider,
        price: s.price,
        currency: s.currency,
      ),
    );
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            PurchaseHistoryPage(scope: _wishlist ? 'wishlist' : 'services'),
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
          // §200: Wishlist folders, the shared section pattern
          // (visible strip, Select items, New folder).
          if (_wishlist)
            SectionFoldersStrip(
              section: 'wishlist',
              label: context.tr('Wishlist'),
            ),
          // §201/§202: Shop list cart (Wishlist and
          // Services Creator) + purchase history with
          // ranking and notes.
          Padding(
            padding: defaultActionListPadding,
            child: Column(
              children: [
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.shopping_cart_outlined),
                    title: Text(context.tr('Shop list')),
                    subtitle: Text(
                      _wishlist
                          ? 'Mark Wishlist elements into a cart; '
                                'Finished when all are bought'
                          : 'Mark services into a list; Finished '
                                'when bought and paid',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => ShopListsPage(
                          scope: _wishlist ? 'wishlist' : 'services',
                        ),
                      ),
                    ),
                  ),
                ),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.receipt_long_outlined),
                    title: Text(context.tr('Purchase history')),
                    subtitle: Text(
                      context.tr(
                        'Rank bought products, services and subscriptions, and add a note',
                      ),
                    ),
                    trailing: Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => PurchaseHistoryPage(
                          scope: _wishlist ? 'wishlist' : 'services',
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: defaultActionListPadding,
            child: CategorySegmentedButton<String>(
              segments: _wishlist
                  ? [
                      (
                        value: 'all',
                        label: context.tr('All'),
                        icon: Icons.select_all,
                      ),
                      (
                        value: 'bought',
                        label: context.tr('Bought'),
                        icon: Icons.shopping_bag_outlined,
                      ),
                      (
                        value: 'not-bought',
                        label: context.tr('Not bought'),
                        icon: Icons.shopping_bag,
                      ),
                      (
                        value: 'subscriptions',
                        label: context.tr('Subscriptions'),
                        icon: Icons.autorenew,
                      ),
                    ]
                  : [
                      (
                        value: 'all',
                        label: context.tr('All'),
                        icon: Icons.select_all,
                      ),
                      (
                        value: 'active',
                        label: context.tr('Active'),
                        icon: Icons.check_circle_outline,
                      ),
                      (
                        value: 'cancelled',
                        label: context.tr('Cancelled'),
                        icon: Icons.cancel_outlined,
                      ),
                      (
                        value: 'subscriptions',
                        label: context.tr('Subscriptions'),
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
                            'bought' => s.effectiveBought,
                            'not-bought' =>
                              s.canMarkBought && !s.effectiveBought,
                            'subscriptions' =>
                              _wishlist
                                  ? s.isSubscriptionType
                                  : s.isSubscription,
                            _ => true,
                          },
                    )
                    .toList();
                if (items.isEmpty)
                  return _empty(
                    _wishlist ? wishlistIconData : Icons.subscriptions_outlined,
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
                              child: s.effectiveImages.isEmpty
                                  ? Center(
                                      child: _wishlist
                                          ? const WishlistIcon(size: 48)
                                          : const Icon(
                                              Icons.subscriptions,
                                              size: 48,
                                            ),
                                    )
                                  : CoverImage(
                                      image: s.effectiveImages.first,
                                      interactive: false,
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
                                if (s
                                    .productTypeLabelFor(_isEs(context))
                                    .isNotEmpty)
                                  s.productTypeLabelFor(_isEs(context)),
                                if (s.provider.isNotEmpty) s.provider,
                                if (s.giftLabel.isNotEmpty) s.giftLabel,
                                if (s.nsfw) 'NSFW',
                                formatCurrencyAmount(s.price, s.currency),
                                s.isFullPayment
                                    ? 'Full payment'
                                    : '${s.periodLabel}'
                                          '${s.installmentsTotal > 1 ? ' × ${s.installmentsTotal}' : ''}',
                                _wishlist
                                    ? s.wishlistStatusLabel
                                    : s.active
                                    ? 'Active'
                                    : 'Cancelled',
                                if (s.effectiveImages.length > 1)
                                  '${s.effectiveImages.length} images',
                                if (s.effectiveExamples.isNotEmpty)
                                  '${s.effectiveExamples.length} examples',
                                if (s.installmentsTotal > 1)
                                  '${s.installmentsPaid}/${s.installmentsTotal} periods paid',
                              ].join(' • '),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Wrap(
                            alignment: WrapAlignment.end,
                            children: [
                              if (s.active &&
                                  !s.isSubscriptionType &&
                                  s.installmentsPaid < s.installmentsTotal)
                                IconButton(
                                  icon: const Icon(Icons.payments_outlined),
                                  tooltip: context.tr('Mark installment paid'),
                                  onPressed: () => _repo(context).saveService(
                                    s.copyWith(
                                      installmentsPaid: s.installmentsPaid + 1,
                                    ),
                                  ),
                                ),
                              // §201: a subscription is only
                              // active/inactive; any other
                              // Wishlist element (full payment
                              // or a specific number of
                              // periods) is marked bought.
                              if (_wishlist && s.canMarkBought)
                                IconButton(
                                  icon: Icon(
                                    s.effectiveBought
                                        ? Icons.shopping_bag
                                        : Icons.shopping_bag_outlined,
                                  ),
                                  tooltip: s.effectiveBought
                                      ? 'Mark not bought'
                                      : 'Mark bought',
                                  onPressed: () => _repo(context).saveService(
                                    s.copyWith(bought: !s.effectiveBought),
                                  ),
                                )
                              else
                                IconButton(
                                  icon: Icon(
                                    s.active
                                        ? Icons.pause_circle_outline
                                        : Icons.play_circle_outline,
                                  ),
                                  tooltip: _wishlist
                                      ? s.active
                                            ? 'Deactivate'
                                            : 'Activate'
                                      : s.active
                                      ? 'Cancel'
                                      : 'Reactivate',
                                  onPressed: () => _repo(
                                    context,
                                  ).saveService(s.copyWith(active: !s.active)),
                                ),
                              if (!_wishlist || s.canMarkBought)
                                IconButton(
                                  icon: const Icon(
                                    Icons.add_shopping_cart_outlined,
                                  ),
                                  tooltip: context.tr('Add to Shop list'),
                                  onPressed: () => _addToShopList(s),
                                ),
                              if (!_wishlist ||
                                  s.effectiveBought ||
                                  (s.isSubscriptionType && s.active))
                                IconButton(
                                  icon: const Icon(Icons.star_border),
                                  tooltip: context.tr('Rate purchase'),
                                  onPressed: () => _ratePurchase(s),
                                ),
                              IconButton(
                                icon: const Icon(Icons.edit_outlined),
                                tooltip: context.tr('Edit'),
                                onPressed: () => _edit(s),
                              ),
                              if (_wishlist && s.id != null)
                                SectionFolderItemMenuButton(
                                  section: 'wishlist',
                                  label: context.tr('Wishlist'),
                                  itemId: '${s.id}',
                                  onOpen: (context) async {
                                    if (s.link.isEmpty) {
                                      await _edit(s);
                                    } else {
                                      await openInlineLink(context, s.link);
                                    }
                                  },
                                ),
                              IconButton(
                                icon: const Icon(Icons.delete_outline),
                                tooltip: context.tr('Delete'),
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
      actions: [
        if (_wishlist)
          SectionFoldersButton(
            section: 'wishlist',
            label: context.tr('Wishlist'),
          ),
      ],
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

/// §300: one download opened from what the app kept — the
/// downloaded file on the phone (when it is a real path) and
/// the original metadata recorded at download time. The
/// original post/source links are explicit buttons only;
/// opening a download never navigates to a foreign page.
/// §507: a downloaded post (video, song or image) opens
/// in the Gallery viewer first — player/cover with its
/// artist, description, tags and file metadata, exactly
/// like Multimedia — never straight into the bare
/// fullscreen media viewer. The post is rebuilt from the
/// metadata recorded at download time (§300) and plays
/// the local file when it is on the phone, so it works
/// offline and never lands on the foreign source page.
/// Null when the row has nothing playable/viewable as a
/// post (PDF, text, queued without a file yet): those
/// keep the Downloads detail page.
/// §524: the recorded thumbnail of a download row, from
/// whichever metadata key its source used. Null when the
/// row recorded none (the embedded cover of a local song
/// is resolved on open, see [openDownloadGalleryPost]).
String? downloadCover(StudioDownload d) {
  for (final String key in const [
    'image_url',
    'sample_url',
    'cover_path',
    'thumbnail_url',
    'thumbnail',
  ]) {
    final String value = d.metadata[key]?.toString().trim() ?? '';
    if (value.isNotEmpty) return value;
  }
  return d.imageUrl.isEmpty ? null : d.imageUrl;
}

/// §653: the complete local file for image/video rows.
String? _downloadLocalMediaFile(StudioDownload d, String ext) {
  const Set<String> imageVideo = {
    'jpg',
    'jpeg',
    'png',
    'gif',
    'webp',
    'bmp',
    'avif',
    'mp4',
    'webm',
    'mov',
    'm4v',
    'mkv',
    'avi',
  };
  if (!imageVideo.contains(ext)) return null;
  final String path = d.filePath.trim();
  if (path.startsWith('content://')) return path;
  if (path.isNotEmpty && File(path).existsSync()) return path;
  return null;
}

Post? downloadGalleryPost(StudioDownload d) {
  final Map<String, Object?> meta = d.metadata;
  String metaText(String key) => meta[key]?.toString().trim() ?? '';
  final String directUrl = metaText('direct_url');
  String ext = metaText('ext').toLowerCase();
  if (ext.isEmpty) {
    final String candidate = d.filePath.isNotEmpty
        ? d.filePath
        : directUrl.isNotEmpty
        ? directUrl
        : d.url;
    final String path = Uri.tryParse(candidate)?.path ?? candidate;
    final int dot = path.lastIndexOf('.');
    if (dot >= 0 && dot < path.length - 1) {
      ext = path.substring(dot + 1).toLowerCase();
    }
  }
  if (!const {
    'mp4',
    'webm',
    'mov',
    'm4v',
    'mkv',
    'avi',
    'mp3',
    'ogg',
    'oga',
    'opus',
    'wav',
    'flac',
    'm4a',
    'aac',
    'jpg',
    'jpeg',
    'png',
    'gif',
    'webp',
    'bmp',
    'avif',
  }.contains(ext)) {
    // §509: a Music/Video row may record only media_kind.
    ext = switch (metaText('media_kind')) {
      'video' => 'mp4',
      'audio' || 'music' => 'mp3',
      _ => ext,
    };
  }
  const Set<String> mediaExts = {
    'mp4',
    'webm',
    'mov',
    'm4v',
    'mkv',
    'avi',
    'mp3',
    'ogg',
    'oga',
    'opus',
    'wav',
    'flac',
    'm4a',
    'aac',
    'jpg',
    'jpeg',
    'png',
    'gif',
    'webp',
    'bmp',
    'avif',
  };
  if (!mediaExts.contains(ext)) return null;
  // §668: a bare SAF file name is not a path or URL.
  // Only a proven local/SAF file or a real direct URL
  // may be the post file; openDownloadGalleryPost
  // resolves file_dir+file_name before building.
  final String? localMedia = _downloadLocalMediaFile(d, ext);
  final String localAny =
      d.filePath.startsWith('content://') ||
          (d.filePath.isNotEmpty && File(d.filePath).existsSync())
      ? d.filePath
      : '';
  final String file =
      localMedia ??
      (localAny.isNotEmpty
          ? localAny
          : directUrl.isNotEmpty
          ? directUrl
          : d.url);
  if (file.isEmpty) return null;
  final Map<String, List<String>> tags = {};
  void addTags(String group, Object? value) {
    final List<String> parsed = switch (value) {
      final String text =>
        text
            .split(RegExp(r'[,\n]'))
            .map((tag) => tag.trim())
            .where((tag) => tag.isNotEmpty)
            .toList(),
      final List<Object?> list => [
        for (final Object? entry in list)
          ...switch (entry) {
            final String text => [text.trim()],
            _ => const <String>[],
          },
      ],
      _ => const <String>[],
    };
    if (parsed.isEmpty) return;
    tags.putIfAbsent(group, () => []).addAll(parsed);
  }

  final Object? rawTags = meta['tags'];
  if (rawTags is Map) {
    for (final MapEntry<dynamic, dynamic> entry in rawTags.entries) {
      addTags('${entry.key}', entry.value);
    }
  } else {
    addTags('general', rawTags);
  }
  // §653: artist and uploader are different people on
  // Derpibooru (#3949870 artist:pyropk, uploader
  // PonyPowered): never merge them. The artist tag keeps
  // the artist; uploaderName keeps the uploader.
  String artist = metaText('artist');
  final String uploader = metaText('uploader').isNotEmpty
      ? metaText('uploader')
      : metaText('uploader_name');
  // A downloaded song's uploader is its artist when no
  // separate artist was recorded (§507); image/video posts
  // keep artist and uploader distinct (§653).
  if (artist.isEmpty &&
      const {
        'mp3',
        'ogg',
        'oga',
        'opus',
        'wav',
        'flac',
        'm4a',
        'aac',
      }.contains(ext)) {
    artist = uploader;
  }
  if (artist.isNotEmpty &&
      !(tags['artist'] ?? const <String>[]).contains(artist)) {
    tags.putIfAbsent('artist', () => []).add(artist);
  }
  final String ratingName = metaText('rating').toLowerCase();
  final Rating rating = switch (ratingName) {
    'e' || 'explicit' || 'adult' || 'sexual' => Rating.e,
    'q' || 'questionable' || 'mature' || 'nudity' => Rating.q,
    's' || 'safe' || 'general' => Rating.s,
    _ => d.nsfw ? Rating.q : Rating.s,
  };
  final String description = metaText('description');
  final String postUrl = metaText('post_url');
  final List<String> sources = [
    if (postUrl.isNotEmpty) postUrl,
    if (meta['sources'] case final List<Object?> list)
      for (final Object? source in list)
        if ('$source'.startsWith('http') && '$source' != postUrl) '$source',
  ];
  int metaInt(String key, int fallback) =>
      (meta[key] as num?)?.toInt() ?? fallback;
  final int originalPostId = metaInt('post_id', 0);
  return Post(
    // §509: keep the original Gallery identity when it was
    // recorded, so the downloaded copy opens with the exact
    // original Gallery design/actions of its source (the
    // file itself stays local/offline). No recorded id =
    // synthetic offline copy.
    id: originalPostId > 0
        ? originalPostId
        : -((d.id ?? file.hashCode.abs()) + 1),
    file: file,
    // §653: a complete local image/video paints from the
    // local file at every tier — offline, full width,
    // never the remote thumbnail (broken triangle, then
    // small/low-res) while the full file sits on disk.
    // Audio keeps its recorded cover chain (§524).
    sample: localMedia ?? downloadCover(d),
    preview: localMedia ?? downloadCover(d),
    width: metaInt('width', 400),
    height: metaInt('height', 400),
    ext: ext,
    size: metaInt('size', 0),
    variants: null,
    tags: tags,
    uploaderId: metaInt('uploader_id', 0),
    uploaderName: uploader.isEmpty
        ? (artist.isEmpty ? null : artist)
        : uploader,
    createdAt:
        DateTime.tryParse(metaText('created_at')) ??
        d.createdAt ??
        DateTime.now(),
    updatedAt: null,
    score: metaInt('score', 0),
    vote: (meta['vote'] as num?)?.toInt(),
    isDeleted: false,
    rating: rating,
    favCount: metaInt('fav_count', 0),
    // §653: recorded like state is stable on reopen;
    // shared post+account state still wins in the UI.
    isFavorited:
        meta['is_favorited'] == true ||
        meta['is_favourited'] == true ||
        meta['liked'] == true ||
        meta['favorite'] == true,
    commentCount: metaInt('comment_count', 0),
    description: description.isNotEmpty ? description : d.title,
    sources: sources,
    pools: switch (meta['pools']) {
      final List<Object?> list => [
        for (final Object? pool in list)
          if (pool is num) pool.toInt(),
      ],
      _ => null,
    },
    relationships: const Relationships(
      parentId: null,
      hasChildren: false,
      hasActiveChildren: false,
      children: [],
    ),
  );
}

/// §535: a recorded Downloads file the player can actually
/// open: a local file that exists, a content URI, or a
/// direct media URL with a media extension. A post page
/// URL (a SoFurry song saved from a list, where the list
/// item carries only its cover) is NOT playable — handing
/// it to the player sat at 00:00 forever.
bool downloadFilePlayable(String? file) {
  final String value = (file ?? '').trim();
  if (value.isEmpty) return false;
  if (value.startsWith('content://')) return true;
  final Uri? uri = Uri.tryParse(value);
  if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https')) {
    final String path = uri.path.toLowerCase();
    return const {
      '.mp3',
      '.ogg',
      '.oga',
      '.opus',
      '.wav',
      '.flac',
      '.m4a',
      '.aac',
      '.wma',
      '.mp4',
      '.webm',
      '.mov',
      '.mkv',
      '.avi',
      '.m4v',
      '.jpg',
      '.jpeg',
      '.png',
      '.gif',
      '.webp',
      '.bmp',
      '.avif',
    }.any(path.endsWith);
  }
  return File(value).existsSync();
}

/// §509: original source host of a download row.
String downloadOriginalHost(StudioDownload d) {
  for (final String candidate in [
    '${d.metadata['post_url'] ?? ''}',
    d.url,
    d.source,
  ]) {
    final String host = Uri.tryParse(candidate)?.host ?? '';
    if (host.isNotEmpty) {
      return host.startsWith('www.') ? host.substring(4) : host;
    }
  }
  final String source = d.source.trim().toLowerCase();
  return source.startsWith('www.') ? source.substring(4) : source;
}

/// §653: real dimensions of a complete local/SAF image
/// when metadata is missing or the old 400x400 fallback.
/// The detail box then hugs the full image at full width
/// instead of painting it small in a square box.
Future<Post> _downloadPostWithRealImageSize(Post post, StudioDownload d) async {
  const Set<String> imageExts = {
    'jpg',
    'jpeg',
    'png',
    'gif',
    'webp',
    'bmp',
    'avif',
  };
  if (!imageExts.contains(post.ext.toLowerCase())) return post;
  // §668: recorded dimensions can be the thumbnail's;
  // the complete local file's real size wins so the
  // detail box is full width from the first paint.
  try {
    final Uint8List bytes;
    if (d.filePath.startsWith('content://')) {
      bytes = await postSafImageBytes(d.filePath);
    } else if (d.filePath.isNotEmpty && File(d.filePath).existsSync()) {
      bytes = await File(d.filePath).readAsBytes();
    } else {
      return post;
    }
    final ui.Codec codec = await ui.instantiateImageCodec(bytes);
    try {
      final ui.FrameInfo frame = await codec.getNextFrame();
      final int width = frame.image.width;
      final int height = frame.image.height;
      frame.image.dispose();
      if (width > 0 && height > 0) {
        return post.copyWith(width: width, height: height);
      }
    } finally {
      codec.dispose();
    }
  } on Object {
    // Keep recorded/fallback size; image still paints local.
  }
  return post;
}

/// §509: a downloaded post keeps the original Gallery
/// design — same detail, like/favourite/recommendations/
/// Save-to-Multimedia sections as in Gallery — by opening
/// under its exact source client with its original id.
/// Only a row with no recorded original identity (or no
/// saved source) falls back to the synthetic Multimedia
/// detail, never actions on the wrong source.
Future<void> openDownloadGalleryPost(
  BuildContext context,
  StudioDownload raw,
) async {
  // §668: resolve SAF file_dir+file_name to the child
  // document URI before building the post, so every
  // tier paints the complete local file offline.
  final StudioDownload d = await downloadWithResolvedLocalFile(raw);
  if (!context.mounted) return;
  Post? post = downloadGalleryPost(d);
  if (post == null) return;
  // §1023: name the leg that paints a Downloads open —
  // local file, SAF document or remote fallback — so a
  // black viewer is diagnosable from the exported log.
  Logger('DownloadsOpen').info(
    'DownloadsOpen leg outcome='
    '${postImageIsSafContent(post.file)
        ? 'saf'
        : postImageLocalFile(post.file) != null
        ? 'local'
        : 'remote'} '
    'ext=${post.ext}',
  );
  post = await _downloadPostWithRealImageSize(post, d);
  if (!context.mounted) return;
  // §524: a downloaded song with no recorded thumbnail
  // still shows its embedded cover in the detail and the
  // playback bar (the tile already extracted it, §495):
  // resolve it here and hand it to the post as
  // preview/sample before opening.
  if ((post.preview ?? '').isEmpty &&
      d.filePath.isNotEmpty &&
      !d.filePath.startsWith('content://') &&
      File(d.filePath).existsSync()) {
    final String ext = post.ext.toLowerCase();
    const Set<String> audioExts = {
      'mp3',
      'ogg',
      'oga',
      'opus',
      'wav',
      'flac',
      'm4a',
      'aac',
    };
    const Set<String> videoExts = {'mp4', 'webm', 'mov', 'm4v', 'mkv', 'avi'};
    if (audioExts.contains(ext) || videoExts.contains(ext)) {
      final String? cover = await saveEmbeddedMediaCover(
        d.filePath,
        video: videoExts.contains(ext),
      );
      if (!context.mounted) return;
      if (cover != null && cover.isNotEmpty) {
        post = post.copyWith(preview: cover, sample: cover);
      }
    }
  }
  final String host = downloadOriginalHost(d);
  Client? override;
  bool original = false;
  if (post.id > 0 && host.isNotEmpty) {
    override = await exactSourceClientOverride(context, host);
    if (!context.mounted) return;
    final String current = context.read<Client?>()?.identity.host ?? '';
    final String currentHost = Uri.tryParse(current)?.host ?? current;
    final String bare = currentHost.startsWith('www.')
        ? currentHost.substring(4)
        : currentHost;
    original = override != null || bare == host;
  }
  // §535: a song/video row whose recorded file is not
  // playable (SoFurry list save: only the cover/page URL
  // was recorded) brings its full post detail from the
  // exact source before opening, so the player gets the
  // real media file instead of sitting at 00:00 on the
  // post page. A local downloaded file stays offline.
  const Set<String> avExts = {
    'mp3',
    'ogg',
    'oga',
    'opus',
    'wav',
    'flac',
    'm4a',
    'aac',
    'mp4',
    'webm',
    'mov',
    'm4v',
    'mkv',
    'avi',
  };
  if (avExts.contains(post.ext.toLowerCase()) &&
      !downloadFilePlayable(post.file) &&
      post.id > 0 &&
      original) {
    final Client? exact = override ?? context.read<Client?>();
    if (exact != null) {
      try {
        final Post fresh = await exact.posts.get(id: post.id);
        if (!context.mounted) return;
        if (downloadFilePlayable(fresh.file)) {
          post = post.copyWith(
            file: fresh.file,
            sample: (post.sample ?? '').isEmpty ? fresh.sample : post.sample,
            preview: (post.preview ?? '').isEmpty
                ? fresh.preview
                : post.preview,
            ext: fresh.ext,
          );
        }
      } on Object {
        // Keep the recorded copy; the detail shows its
        // honest player error instead of blocking opening.
      }
    }
  }
  if (!context.mounted) return;
  await pushResolvedPostDetail(
    context,
    post!,
    clientOverride: override,
    syntheticMultimedia: !original,
    // §1119: downloaded copy opens offline complete.
    downloadedCopy: true,
    originHost: host.isEmpty ? null : host,
  );
}

class DownloadDetailPage extends StatelessWidget {
  const DownloadDetailPage({super.key, required this.download});

  final StudioDownload download;

  static const Set<String> _hiddenKeys = {
    'image_url',
    'sample_url',
    'dedupe_key',
    'mark_key',
    'local_id',
    'own_file',
    'file_dir',
    'identity_id',
    'deleted',
    'post_url',
    'sources',
    'tags',
    'description',
    // §302 internal pointers, not metadata to read.
    'comic_id',
    'source_key',
    'cover_path',
    'direct_url',
  };

  String get _originalLink {
    final StudioDownload d = download;
    if (d.category == DownloadCategory.posts) {
      return repairedDownloadPostLink(
        postUrl: d.metadata['post_url'] as String? ?? '',
        source: d.source,
        postId: d.metadata['post_id'],
      );
    }
    return d.metadata['post_url'] as String? ?? d.url;
  }

  File? get _localFile {
    final String path = download.filePath;
    if (path.isEmpty || path.startsWith('content://')) return null;
    final File file = File(path);
    return file.existsSync() ? file : null;
  }

  Future<void> _openMedia(BuildContext context) async {
    final StudioDownload d = await downloadWithResolvedLocalFile(download);
    if (!context.mounted) return;
    // §507: Gallery viewer first, with metadata — never
    // the bare fullscreen media viewer. Music/Video rows
    // open like Multimedia items; downloaded posts open
    // their stored post in the Gallery detail.
    if (downloadGalleryPost(d) != null) {
      // §507/§509: Gallery viewer first, original design.
      await openDownloadGalleryPost(context, d);
      return;
    }
    if (d.category == DownloadCategory.musicVideo) {
      final PlaylistItem? item = downloadedMediaPlaylistItem(d);
      if (item != null) {
        await openPlaylistItem(context, item);
        return;
      }
    }
    final File? file =
        d.filePath.isNotEmpty &&
            !d.filePath.startsWith('content://') &&
            File(d.filePath).existsSync()
        ? File(d.filePath)
        : null;
    final String ext = (d.metadata['ext'] as String? ?? '').toLowerCase();
    if (file != null) {
      if (isPdfPath(file.path)) {
        await openPdfViewer(context, file: file, title: d.title);
      } else {
        await openMediaViewer(context, file: file, title: d.title);
      }
      return;
    }
    // §302: a Music / Video row whose playlist item is gone
    // still plays what was recorded with it.
    if (d.category == DownloadCategory.musicVideo) {
      final String direct = d.metadata['direct_url'] as String? ?? '';
      final String playable = direct.isNotEmpty ? direct : d.url;
      if (playable.isNotEmpty) {
        final bool video = d.metadata['media_kind'] == 'video';
        await openMediaViewer(
          context,
          audioUrl: video ? null : playable,
          videoUrl: video ? playable : null,
          posterUrl: d.imageUrl.isEmpty ? null : d.imageUrl,
          title: d.title,
          caption: d.metadata['artist'] as String?,
        );
        return;
      }
    }
    // §495: a downloaded audio/video post whose file sits
    // in the chosen SAF folder (content://, no local path)
    // still plays: the recorded direct file URL, or the
    // content URI itself, never just its cover image.
    const Set<String> audioExts = {
      'mp3',
      'ogg',
      'oga',
      'opus',
      'wav',
      'flac',
      'm4a',
      'aac',
    };
    const Set<String> videoExts = {'mp4', 'webm', 'mov', 'm4v', 'mkv', 'avi'};
    if (audioExts.contains(ext) || videoExts.contains(ext)) {
      final String direct = d.metadata['direct_url'] as String? ?? '';
      final String playable = d.filePath.startsWith('content://')
          ? d.filePath
          : direct.isNotEmpty
          ? direct
          : (d.url.isNotEmpty ? d.url : d.imageUrl);
      if (playable.isNotEmpty) {
        final bool video = videoExts.contains(ext);
        await openMediaViewer(
          context,
          audioUrl: video ? null : playable,
          videoUrl: video ? playable : null,
          posterUrl: d.imageUrl.isEmpty ? null : d.imageUrl,
          title: d.title,
        );
        return;
      }
    }
    final String sample = d.metadata['sample_url'] as String? ?? '';
    final String image = sample.isNotEmpty ? sample : d.imageUrl;
    if (ext == 'pdf' && d.url.isNotEmpty) {
      await openPdfViewer(context, url: d.url, title: d.title);
    } else if (image.isNotEmpty) {
      await openMediaViewer(context, imageUrl: image, title: d.title);
    }
  }

  @override
  Widget build(BuildContext context) {
    final StudioDownload d = download;
    if (_downloadProhibited(d)) {
      return _page(
        context,
        'Downloads',
        const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(prohibitedContentMessage),
          ),
        ),
      );
    }
    final String description = d.metadata['description'] as String? ?? '';
    final Object? tags = d.metadata['tags'];
    final Object? sources = d.metadata['sources'];
    final String link = _originalLink;
    final File? file = _localFile;
    String pretty(Object? value) => switch (value) {
      List() => value.join(', '),
      Map() => value.entries.map((e) => '${e.key}: ${e.value}').join('\n'),
      _ => '$value',
    };
    return _page(
      context,
      d.title,
      ListView(
        padding: defaultActionListPadding,
        children: [
          if (d.imageUrl.isNotEmpty ||
              file != null ||
              d.expectsSafFile ||
              d.filePath.startsWith('content://') ||
              d.category == DownloadCategory.comics ||
              d.category == DownloadCategory.musicVideo)
            Card(
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => _openMedia(context),
                child: AspectRatio(
                  aspectRatio: 4 / 3,
                  child: file != null && isPdfPath(file.path)
                      ? const Icon(Icons.picture_as_pdf, size: 72)
                      : DownloadThumbnail(download: d, fit: BoxFit.contain),
                ),
              ),
            ),
          const SizedBox(height: 12),
          Text(d.title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(
            [
              d.category.label,
              if (d.source.isNotEmpty) d.source,
              if (d.metadata['status'] == 'queued') 'downloading…',
              if (file != null) 'file on this device',
              if (file == null &&
                  (d.metadata['file_dir'] as String? ?? '').startsWith(
                    'content://',
                  ))
                'file in your chosen download folder',
            ].join(' • '),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (description.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(description),
          ],
          if (tags is Map && tags.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(
              context.tr('Tags'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            for (final MapEntry<dynamic, dynamic> group in tags.entries) ...[
              const SizedBox(height: 8),
              Text(
                '${group.key}',
                style: Theme.of(context).textTheme.labelLarge,
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final String tag in '${group.value}'.split(', '))
                    if (tag.trim().isNotEmpty) Chip(label: Text(tag.trim())),
                ],
              ),
            ],
          ],
          const SizedBox(height: 16),
          for (final MapEntry<String, Object?> e in d.metadata.entries)
            if (!_hiddenKeys.contains(e.key) &&
                e.value != null &&
                '${e.value}'.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: RichText(
                  text: TextSpan(
                    style: Theme.of(context).textTheme.bodyMedium,
                    children: [
                      TextSpan(
                        text: '${e.key}: ',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      TextSpan(text: pretty(e.value)),
                    ],
                  ),
                ),
              ),
          if (d.filePath.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: RichText(
                text: TextSpan(
                  style: Theme.of(context).textTheme.bodyMedium,
                  children: [
                    const TextSpan(
                      text: 'file: ',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    TextSpan(text: d.filePath),
                  ],
                ),
              ),
            ),
          if (link.isNotEmpty) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => openInlineLink(context, link),
              icon: const Icon(Icons.open_in_new),
              label: Text(context.tr('Original post')),
            ),
          ],
          if (sources is List)
            for (final Object? source in sources)
              if ('$source'.startsWith('http'))
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: OutlinedButton.icon(
                    onPressed: () => openInlineLink(context, '$source'),
                    icon: const Icon(Icons.link),
                    label: Text(
                      '$source',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
        ],
      ),
    );
  }
}

/// §495: Downloads thumbnails come from the local file
/// first (the downloaded image itself, or the embedded
/// cover/frame of downloaded audio/video), so they show
/// offline; the recorded remote image is only a fallback.
class DownloadThumbnail extends StatelessWidget {
  const DownloadThumbnail({
    super.key,
    required this.download,
    this.fit = BoxFit.cover,
  });

  final StudioDownload download;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final StudioDownload d = download;
    // §668: resolve the SAF child document first; while
    // resolving, a stable placeholder — never the remote
    // thumbnail blinking error -> small thumb.
    return FutureBuilder<String?>(
      future: resolveDownloadLocalFile(d),
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done &&
            d.expectsSafFile) {
          return const Center(child: HexagonalLoadingIndicator());
        }
        final String? resolved = snapshot.data;
        final String ext =
            (d.metadata['ext'] as String? ??
                    (resolved ?? d.filePath).split('.').last)
                .toLowerCase();
        const Set<String> imageExts = {
          'jpg',
          'jpeg',
          'png',
          'gif',
          'webp',
          'bmp',
          'avif',
        };
        const Set<String> mediaExts = {
          'mp3',
          'ogg',
          'oga',
          'opus',
          'wav',
          'flac',
          'm4a',
          'aac',
          'mp4',
          'webm',
          'mov',
          'm4v',
          'mkv',
          'avi',
        };
        Widget fallback() => d.imageUrl.isEmpty
            ? Icon(switch (d.category) {
                DownloadCategory.comics => Icons.auto_stories,
                DownloadCategory.musicVideo =>
                  d.metadata['media_kind'] == 'video'
                      ? Icons.play_circle_outline
                      : Icons.library_music,
                _ => Icons.download,
              }, size: 48)
            : CachedNetworkImage(
                imageUrl: d.imageUrl,
                fit: fit,
                width: double.infinity,
                height: double.infinity,
                placeholder: (_, _) =>
                    const Center(child: HexagonalLoadingIndicator()),
                errorWidget: (_, _, _) =>
                    const Icon(Icons.broken_image_outlined, size: 48),
              );
        Widget placeholder() =>
            const Center(child: HexagonalLoadingIndicator());
        if (resolved != null && imageExts.contains(ext)) {
          if (resolved.startsWith('content://')) {
            return FutureBuilder<Uint8List>(
              future: postSafImageBytes(resolved),
              builder: (context, bytesSnap) {
                if (bytesSnap.hasError) return fallback();
                final Uint8List? bytes = bytesSnap.data;
                if (bytes == null) return placeholder();
                return Image.memory(
                  bytes,
                  fit: fit,
                  width: double.infinity,
                  height: double.infinity,
                  gaplessPlayback: true,
                  cacheWidth: fit == BoxFit.cover ? 480 : null,
                  frameBuilder: (_, child, frame, wasSync) =>
                      frame == null && !wasSync ? placeholder() : child,
                  errorBuilder: (_, _, _) => fallback(),
                );
              },
            );
          }
          return Image.file(
            File(resolved),
            fit: fit,
            width: double.infinity,
            height: double.infinity,
            gaplessPlayback: true,
            cacheWidth: fit == BoxFit.cover ? 480 : null,
            frameBuilder: (_, child, frame, wasSync) =>
                frame == null && !wasSync ? placeholder() : child,
            errorBuilder: (_, _, _) => fallback(),
          );
        }
        if (resolved != null &&
            !resolved.startsWith('content://') &&
            mediaExts.contains(ext)) {
          return FutureBuilder<String?>(
            future: saveEmbeddedMediaCover(
              resolved,
              video:
                  d.metadata['media_kind'] == 'video' ||
                  const {
                    'mp4',
                    'webm',
                    'mov',
                    'm4v',
                    'mkv',
                    'avi',
                  }.contains(ext),
            ),
            builder: (context, coverSnap) {
              if (coverSnap.connectionState != ConnectionState.done) {
                return placeholder();
              }
              final String? cover = coverSnap.data;
              if (cover == null || cover.isEmpty) return fallback();
              return Image.file(
                File(cover),
                fit: fit,
                width: double.infinity,
                height: double.infinity,
                gaplessPlayback: true,
                cacheWidth: 480,
                frameBuilder: (_, child, frame, wasSync) =>
                    frame == null && !wasSync ? placeholder() : child,
                errorBuilder: (_, _, _) => fallback(),
              );
            },
          );
        }
        return fallback();
      },
    );
  }
}

/// Downloads in every mode (task 5 section, task 10 fill):
/// Posts/Comics/Music-Video/Wikis/Feeds/Fanfics/Characters
/// (§302), full info kept in
/// the app, only the file on the phone when there is one,
/// delete per item (its own file goes too). Opening it also
/// syncs everything downloaded/imported before the wiring.

/// §533: images a Downloads export embeds, local first —
/// the downloaded image file itself (offline, always
/// embeds in PDF/EPUB), then the recorded cover/sample/
/// thumbnail chain (§524). A remote image URL alone failed
/// to embed (headers/403) and the PDF showed only the URL.
List<String> downloadExportImages(StudioDownload d) {
  final List<String> images = [];
  void add(String? value) {
    final String v = (value ?? '').trim();
    if (v.isNotEmpty && !images.contains(v)) images.add(v);
  }

  final String ext =
      (d.metadata['ext'] as String? ??
              (d.filePath.contains('.') ? d.filePath.split('.').last : ''))
          .toLowerCase();
  if (const {
        'jpg',
        'jpeg',
        'png',
        'gif',
        'webp',
        'bmp',
        'avif',
      }.contains(ext) &&
      d.filePath.isNotEmpty &&
      !d.filePath.startsWith('content://') &&
      File(d.filePath).existsSync()) {
    add(d.filePath);
  }
  // §584: an individual Gallery image download records
  // the full file URL in [StudioDownload.url] (and its
  // local copy may sit in a SAF folder with no readable
  // path): the export embeds that individual image
  // itself, never only its sample/preview.
  if (const {
    'jpg',
    'jpeg',
    'png',
    'gif',
    'webp',
    'bmp',
    'avif',
  }.contains(ext)) {
    add(d.metadata['direct_url'] as String?);
    add(d.metadata['file_url'] as String?);
    if (d.url.startsWith('http') &&
        d.url.toLowerCase().split('?').first.endsWith('.$ext')) {
      add(d.url);
    }
  }
  for (final String key in [
    'cover_path',
    'sample_url',
    'image_url',
    'thumbnail_url',
    'thumbnail',
  ]) {
    add(d.metadata[key] as String?);
  }
  return images;
}

/// §533: complete Downloads export body — description, tags
/// by group and every recorded metadata field, never only
/// the one field the row happened to carry (a Character row
/// exported only "species").
String downloadExportBody(StudioDownload d) {
  String pretty(Object? value) => switch (value) {
    List() => value.join(', '),
    Map() => value.entries.map((e) => '${e.key}: ${e.value}').join('\n'),
    _ => '$value',
  };
  final List<String> parts = [];
  final String description = (d.metadata['description'] as String? ?? '')
      .trim();
  if (description.isNotEmpty) parts.add(description);
  final String content = (d.metadata['content'] as String? ?? '').trim();
  if (content.isNotEmpty && content != description) parts.add(content);
  final Object? tags = d.metadata['tags'];
  if (tags is Map && tags.isNotEmpty) {
    parts.add(
      '## Tags\n\n${tags.entries.map((e) => '- ${e.key}: ${e.value}').join('\n')}',
    );
  } else if (tags is List && tags.isNotEmpty) {
    parts.add('## Tags\n\n${tags.join(', ')}');
  }
  final List<String> details = [
    '- Category: ${d.category.label}',
    if (d.source.isNotEmpty) '- Source: ${d.source}',
    for (final MapEntry<String, Object?> e in d.metadata.entries)
      if (!DownloadDetailPage._hiddenKeys.contains(e.key) &&
          e.key != 'description' &&
          e.key != 'content' &&
          e.key != 'tags' &&
          e.value != null &&
          '${e.value}'.trim().isNotEmpty)
        '- ${e.key}: ${pretty(e.value)}',
  ];
  parts.add('## Details\n\n${details.join('\n')}');
  final Object? sources = d.metadata['sources'];
  if (sources is List) {
    final List<String> links = [
      for (final Object? source in sources)
        if ('$source'.startsWith('http')) Share.sanitizeUrl('$source'),
    ];
    if (links.isNotEmpty) parts.add('## Sources\n\n${links.join('\n')}');
  }
  return parts.join('\n\n');
}

List<String> downloadExportTags(StudioDownload d) {
  final Object? tags = d.metadata['tags'];
  return switch (tags) {
    final Map<dynamic, dynamic> map => [
      for (final Object? value in map.values)
        ...'$value'.split(',').map((tag) => tag.trim()),
    ].where((tag) => tag.isNotEmpty).toList(),
    final List<Object?> list => [
      for (final Object? value in list) '$value'.trim(),
    ].where((tag) => tag.isNotEmpty).toList(),
    _ => const [],
  };
}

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
  /// story, character, comic reader, Playlist playback
  /// (§302), feed reader (offline copy), wiki reader (stored
  /// blocks) or — posts and anything whose local item is
  /// gone — the downloaded file with its original metadata
  /// (§300), never the foreign link.
  Future<void> _open(StudioDownload d) async {
    final NavigatorState navigator = Navigator.of(context);
    switch (d.category) {
      case DownloadCategory.comics:
        final String comicId = d.metadata['comic_id'] as String? ?? '';
        final List<CreatorComic> comics = await CreatorComicsStore.all();
        if (!mounted) return;
        for (final CreatorComic comic in comics) {
          if (comic.id == comicId) {
            await navigator.push(
              MaterialPageRoute<void>(
                builder: (context) => CreatorComicReaderPage(comic: comic),
              ),
            );
            return;
          }
        }
      case DownloadCategory.musicVideo:
        // §507: Gallery viewer first with metadata, like
        // Multimedia — a downloaded video/song never opens
        // straight into the bare fullscreen media viewer,
        // and audio no longer just starts under the bar
        // while staying on this list.
        if (downloadGalleryPost(d) != null) {
          await openDownloadGalleryPost(context, d);
          return;
        }
        PlaylistItem? item;
        if (d.localId != null) {
          final PlaylistRepository playlist = PlaylistRepository(
            database: context.read<AppStorage>().sqlite,
          );
          final List<PlaylistItem> items = await playlist.allItems();
          if (!mounted) return;
          for (final PlaylistItem candidate in items) {
            if (candidate.id == d.localId) item = candidate;
          }
        }
        // The Playlist item is gone: rebuild it from the
        // metadata recorded with the download row.
        item ??= downloadedMediaPlaylistItem(
          await downloadWithResolvedLocalFile(d),
        );
        if (!mounted) return;
        if (item != null) {
          await openPlaylistItem(context, item);
          return;
        }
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
        // §507: a downloaded video/song/image post opens
        // in the Gallery viewer with its stored metadata
        // (artist, description, tags, file), playing the
        // local file offline. PDF/text/queued rows keep
        // the Downloads detail page below.
        if (downloadGalleryPost(d) != null && !_downloadProhibited(d)) {
          await openDownloadGalleryPost(context, d);
          return;
        }
        break;
    }
    if (!mounted) return;
    // §300: a download opens its own file + the original
    // metadata stored with it, never the foreign link (a
    // downloaded DeviantArt post landed on DeviantArt's 404).
    // The original post link stays inside as an explicit
    // button. This also covers rows whose local item is gone.
    await navigator.push(
      MaterialPageRoute<void>(
        builder: (context) => DownloadDetailPage(download: d),
      ),
    );
  }

  /// Full info kept in the app, readable in place.
  void _details(StudioDownload d) {
    String pretty(Object? value) => switch (value) {
      List() => value.join(', '),
      Map() => value.entries.map((e) => '${e.key}: ${e.value}').join('\n'),
      _ => '$value',
    };
    final List<(String, String)> rows = [
      ('Category', d.category.label),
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
                label: Text(context.tr('Open')),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// §533: Share/Export a Downloads row complete: a
  /// Character row resolves its local character and exports
  /// the full §511 document (never only "species"); a post
  /// embeds its local image file first (never only a URL in
  /// the PDF); every other row carries description, tags,
  /// all metadata and the cover chain.
  Future<void> _shareDownload(StudioDownload d, {required bool export}) async {
    if (d.category == DownloadCategory.characters && d.localId != null) {
      final CharacterRepository characters = CharacterRepository(
        database: context.read<AppStorage>().sqlite,
      );
      final StudioCharacter? character = await characters.get(d.localId!);
      if (!mounted) return;
      if (character != null) {
        await shareOrExportCharacter(
          context,
          character,
          characters,
          export: export,
        );
        return;
      }
    }
    await Share.chooseDocument(
      context,
      export: export,
      title: d.title,
      subtitle: [
        d.category.label,
        if (d.source.isNotEmpty) d.source,
      ].join(' • '),
      body: downloadExportBody(d),
      tags: downloadExportTags(d),
      imageUrls: downloadExportImages(d),
      url: d.url.isEmpty ? null : d.url,
      // §584: "Export file as-is" for an individual
      // Gallery image whose local copy is in a SAF folder
      // (filePath is only its name): the recorded full
      // file URL exports as the real file, like §495
      // remote media. A readable local file still wins.
      filePath: d.filePath.isNotEmpty && File(d.filePath).existsSync()
          ? d.filePath
          : ((d.category == DownloadCategory.posts ||
                        d.category == DownloadCategory.musicVideo) &&
                    d.url.startsWith('http')
                ? d.url
                : null),
    );
  }

  /// §533: Downloads options as a bottom sheet from the
  /// page context — the tile-anchored PopupMenuButton died
  /// with a RenderBox/FractionalTranslation layout error on
  /// the phone; the sheet needs no tile anchor and matches
  /// the post options sheet.
  void _options(StudioDownload d) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.open_in_new),
                title: Text(sheetContext.tr('Open')),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _open(d);
                },
              ),
              ListTile(
                leading: const Icon(Icons.info_outline),
                title: Text(sheetContext.tr('Download info')),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _details(d);
                },
              ),
              ListTile(
                leading: const Icon(Icons.share_outlined),
                title: Text(sheetContext.tr('Share')),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _shareDownload(d, export: false);
                },
              ),
              ListTile(
                leading: const Icon(Icons.file_download_outlined),
                title: Text(sheetContext.tr('Export')),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _shareDownload(d, export: true);
                },
              ),
              ListTile(
                leading: const Icon(Icons.link),
                title: Text(sheetContext.tr('Copy link')),
                onTap: () {
                  Navigator.pop(sheetContext);
                  Share.clipboard(context, d.url.isEmpty ? d.filePath : d.url);
                },
              ),
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: Text(sheetContext.tr('Delete download')),
                onTap: () async {
                  Navigator.pop(sheetContext);
                  await _repo(context).deleteDownload(d.id!);
                },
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
                (value: null, label: context.tr('All'), icon: Icons.select_all),
                for (final c in DownloadCategory.values)
                  (
                    value: c,
                    label: c.label,
                    icon: switch (c) {
                      DownloadCategory.posts => Icons.image_outlined,
                      DownloadCategory.comics => Icons.auto_stories,
                      DownloadCategory.musicVideo => Icons.library_music,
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
                    .where((d) => !_downloadProhibited(d) && (!hide || !d.nsfw))
                    .toList();
                if (items.isEmpty)
                  return _empty(
                    Icons.download_outlined,
                    'No downloads yet',
                    'Downloaded posts, comics, music/video, wikis, feeds, fanfics and characters will live here.',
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
                    final bool highlighted = d.id == widget.highlightId;
                    // §509: Downloads wears the original
                    // Gallery post design (ElementTile, like
                    // pools/bookmarks §498): cover fills the
                    // tile, section icon top-right, source
                    // favicon in the bottom strip, ⋮ in the
                    // strip — never its own different card.
                    final Widget tile = ElementTile(
                      cover: DownloadThumbnail(download: d),
                      title: d.title,
                      subtitle: [
                        d.category.label,
                        if (d.source.isNotEmpty) d.source,
                        if (d.metadata['status'] == 'queued') 'downloading…',
                      ].join(' • '),
                      sectionIcon: switch (d.category) {
                        DownloadCategory.posts => Icons.image_outlined,
                        DownloadCategory.comics => Icons.auto_stories,
                        DownloadCategory.musicVideo =>
                          d.metadata['media_kind'] == 'video'
                              ? Icons.movie_outlined
                              : Icons.library_music,
                        DownloadCategory.wikis => Icons.menu_book_outlined,
                        DownloadCategory.feeds => Icons.rss_feed,
                        DownloadCategory.fanfics => Icons.auto_stories_outlined,
                        DownloadCategory.characters => Icons.pets_outlined,
                      },
                      sourceIcon: downloadOriginalHost(d).isEmpty
                          ? null
                          : SiteFavicon(
                              url: 'https://${downloadOriginalHost(d)}',
                              size: 18,
                            ),
                      onMenu: () => _options(d),
                      onTap: () => _open(d),
                      onLongPress: () => _details(d),
                    );
                    return highlighted
                        ? DecoratedBox(
                            decoration: BoxDecoration(
                              border: Border.all(
                                color: Theme.of(context).colorScheme.primary,
                                width: 3,
                              ),
                            ),
                            child: tile,
                          )
                        : tile;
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
              title: Text(context.tr('Add to Wishlist/Services')),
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
                    title: Text(context.tr('Wishlist')),
                    secondary: const WishlistIcon(),
                  ),
                  CheckboxListTile(
                    value: selected.contains(ServiceScope.service),
                    onChanged: (v) => setState(
                      () => v!
                          ? selected.add(ServiceScope.service)
                          : selected.remove(ServiceScope.service),
                    ),
                    title: Text(context.tr('Services')),
                    secondary: const Icon(Icons.subscriptions_outlined),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, <ServiceScope>{}),
                  child: Text(context.tr('Cancel')),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, selected),
                  child: Text(context.tr('Add')),
                ),
              ],
            ),
          );
        },
      ) ??
      {};
  if (chosen.isEmpty || !context.mounted) return;
  ProductTypeChoice? productType;
  if (chosen.contains(ServiceScope.wishlist)) {
    productType = await showProductTypeChooser(context);
    if (productType == null || !context.mounted) return;
  }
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
        images: imageUrl.trim().isEmpty
            ? const []
            : [NoteImage.url(imageUrl.trim())],
        nsfw: nsfw,
        sourceHost: sourceHost,
        sourcePostId: sourcePostId,
        productFormat: scope == ServiceScope.wishlist
            ? productType?.format
            : null,
        // §196: the chosen service format/type also describe
        // the Services copy of the same service. A Producto/
        // Merch format (§198) stays on the Wishlist copy.
        serviceFormat:
            scope == ServiceScope.wishlist ||
                productType?.format == ProductFormat.service
            ? productType?.serviceFormat
            : null,
        serviceType: productType?.serviceType,
        customServiceType: productType?.customServiceType ?? '',
        // §193: a subscription pays by period by default,
        // with no number of periods.
        period:
            scope == ServiceScope.wishlist &&
                productType?.format == ProductFormat.subscription
            ? ServicePeriod.monthly
            : ServicePeriod.none,
        installmentsTotal:
            scope == ServiceScope.wishlist &&
                productType?.format == ProductFormat.subscription
            ? 0
            : 1,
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
