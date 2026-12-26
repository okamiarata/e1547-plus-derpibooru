import 'package:collection/collection.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/history/history.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/markup/markup.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:e1547/traits/traits.dart';
import 'package:e1547/wiki/wiki.dart';
import 'package:flutter/material.dart';

Future<void> showTagSearchPrompt({
  required BuildContext context,
  required String tag,
}) {
  final controller = context.read<PostParamsController?>();
  final Client? client = context.read<Client?>();
  return showPrompt<void>(
    context,
    pinnedHeader: true,
    dialogWidth: 800,
    // A prompt opens in its own route, so the page's controller is out of
    // scope.
    parentBuilder: (context, child) {
      Widget result = child;
      if (controller != null) {
        result = ChangeNotifierProvider<PostParamsController>.value(
          value: controller,
          child: result,
        );
      }
      if (client != null) {
        result = Provider<Client>.value(value: client, child: result);
      }
      return result;
    },
    header: (context) {
      final canSearch =
          context.read<PostParamsController?>()?.canSearch ?? false;
      return PromptHeader(
        title: InkWell(
          onTap: () {
            Navigator.of(context).maybePop();
            // §1048 (Okami 2026-12-25 21:40 CST):
            // MyGallery plain words title-match, so a
            // clicked tag searches `tag:<name>`, never
            // the bare word. Other sources keep the
            // bare tag (Philomena names hold spaces,
            // searches split on whitespace).
            final String searchTag =
                client != null && isMyGalleryHost(client.identity.host)
                ? 'tag:${tag.replaceAll(' ', '_')}'
                : tag.replaceAll(' ', '_');
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (context) => client == null
                    ? PostsPage(params: PostParams(tags: searchTag))
                    : Provider<Client>.value(
                        value: client,
                        child: PostsPage(params: PostParams(tags: searchTag)),
                      ),
              ),
            );
          },
          child: Text(
            tagToName(tag),
            style: Theme.of(context).textTheme.titleLarge,
            softWrap: true,
          ),
        ),
        actions: HorizontalWheelScrollView(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (canSearch) TagSearchActions(tag: tag),
              // §134: the source selector is Fiction-only;
              // in Gallery the tag already searches here.
              if (!canSearch) TagGallerySearchAction(tag: tag),
              TagListActions(tag: tag),
              ContentMarkButtons(
                host: context.read<Client>().identity.host,
                tag: tag,
              ),
            ],
          ),
        ),
      );
    },
    body: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          // Keeps the dialog from jumping as each tag resolves.
          child: AnimatedSize(
            duration: const Duration(milliseconds: 200),
            alignment: Alignment.topCenter,
            child: TagSearchInfo(tag: tag),
          ),
        ),
      ],
    ),
  );
}

bool _isFListProfileTag(String tag) {
  final String lower = tag.trim().toLowerCase();
  return lower.startsWith('custom_fetish:') ||
      lower.startsWith('kink:') ||
      lower.startsWith('gender:') ||
      lower.startsWith('sexuality:');
}

class TagSearchInfo extends StatelessWidget {
  const TagSearchInfo({super.key, required this.tag});

  final String tag;

  @override
  Widget build(BuildContext context) {
    // Parenthesized values stay one tag: an F-List kink
    // `custom_fetish:(Underage, Characters)` must not split
    // at the space inside the parentheses (Okami 2026-12-12).
    List<String> tags = splitTagTokens(TagMap(tag).toString());

    if (tags.length > 1) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: tags.map((e) => TagSearchInfoChild(tag: e)).toList(),
      );
    }
    return SearchTagDisplay(tag: tag);
  }
}

class TagSearchInfoChild extends StatelessWidget {
  const TagSearchInfoChild({super.key, required this.tag});

  final String tag;

  @override
  Widget build(BuildContext context) {
    final canSearch = context.read<PostParamsController?>()?.canSearch ?? false;
    Widget actions(String tag, bool alignRight) {
      return HorizontalWheelScrollView(
        reverse: alignRight,
        child: Row(
          mainAxisAlignment: alignRight
              ? MainAxisAlignment.end
              : MainAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (canSearch) TagSearchActions(tag: tag),
            if (!canSearch) TagGallerySearchAction(tag: tag),
            TagListActions(tag: tag),
            ContentMarkButtons(
              host: context.read<Client>().identity.host,
              tag: tag,
            ),
          ],
        ),
      );
    }

    final bool onDesktop = Theme.of(context).isDesktop;
    return ExpandableNotifier(
      child: ExpandableTheme(
        data: ExpandableThemeData(
          headerAlignment: ExpandablePanelHeaderAlignment.center,
          iconColor: Theme.of(context).iconTheme.color,
          iconPlacement: onDesktop ? ExpandablePanelIconPlacement.left : null,
        ),
        child: ExpandablePanel(
          header: Builder(
            builder: (context) {
              bool expanded = ExpandableController.of(context)!.expanded;
              return Row(
                children: [
                  Expanded(
                    child: AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 200),
                      style: expanded
                          ? Theme.of(context).textTheme.titleLarge!
                          : Theme.of(context).textTheme.titleMedium!,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(tagToName(tag)),
                      ),
                    ),
                  ),
                  if (expanded && onDesktop) actions(tag, onDesktop),
                ],
              );
            },
          ),
          collapsed: const SizedBox.shrink(),
          expanded: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!onDesktop) actions(tag, onDesktop),
              const SizedBox(height: 8),
              Flexible(
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: SearchTagDisplay(tag: tag),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SearchTagDisplay extends StatefulWidget {
  const SearchTagDisplay({super.key, required this.tag});

  final String tag;

  @override
  State<SearchTagDisplay> createState() => _SearchTagDisplayState();
}

class _SearchTagDisplayState extends State<SearchTagDisplay> {
  Future<Wiki?>? wiki;

  Future<Wiki?> retrieveWiki() async {
    final client = context.read<Client>();
    List<Wiki> results = await client.wikis.page(
      query: {'search[title]': tagToRaw(widget.tag)},
    );
    return results.firstWhereOrNull((e) => e.title == tagToRaw(widget.tag));
  }

  @override
  void initState() {
    super.initState();
    final client = context.read<Client>();
    // Philomena has no wiki: the prompt shows the tag's own info
    // instead (see PhilomenaTagInfoDisplay), so no wiki is fetched.
    if (isPhilomenaHost(client.host)) return;
    // §960 Rule34 does have a wiki: the prompt shows its tag
    // entry in-app (Rule34TagWikiDisplay), Kurosearch stays
    // the only frontend.
    if (isRule34Host(client.host)) return;
    // F-List kinks/gender/sexuality have no wiki entry to
    // retrieve (§126): the prompt shows a local note instead
    // of a bare "unable to retrieve wiki entry".
    if (isFListHost(client.host) || _isFListProfileTag(widget.tag)) return;
    // TODO: history connector?
    wiki = retrieveWiki();
    wiki!.then((value) {
      if (value != null) {
        client.histories.add(WikiHistoryRequest.item(wiki: value));
      } else {
        client.histories.add(
          WikiHistoryRequest.search(
            query: {'search[title]': tagToRaw(widget.tag)},
          ),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (isPhilomenaHost(context.read<Client>().host)) {
      return PhilomenaTagInfoDisplay(tag: widget.tag);
    }
    if (isRule34Host(context.read<Client>().host)) {
      return Rule34TagWikiDisplay(tag: widget.tag);
    }
    if (isFListHost(context.read<Client>().host) ||
        _isFListProfileTag(widget.tag)) {
      return Padding(
        padding: EdgeInsets.all(16),
        child: Text(
          context.tr(
            'F-List kink/tag — no wiki entry. Use Search in Gallery to find it on a source.',
          ),
        ),
      );
    }
    return FutureBuilder<Wiki?>(
      future: wiki,
      builder: (context, snapshot) => CrossFade.builder(
        style: FadeAnimationStyle.stacked,
        showChild: snapshot.connectionState == ConnectionState.done,
        builder: (context) {
          if (snapshot.hasData) {
            return DText(snapshot.data!.body);
          } else if (snapshot.hasError) {
            return IconMessage(
              title: Text(context.tr('No wiki entry for this tag')),
              icon: Icon(Icons.warning_amber_outlined),
              direction: Axis.horizontal,
            );
          } else {
            return Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    context.tr('no wiki entry'),
                    style: TextStyle(
                      color: dimTextColor(context, 0.5),
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ),
              ],
            );
          }
        },
        secondChild: Skeletonizer(child: DText(const WikiGhost().body)),
      ),
    );
  }
}

/// Query for searching [tag] on the Gallery source at [host]
/// (Okami 2026-12-12 §126): an F-List kink keeps its field
/// form on F-List (`custom_fetish:(…)`, `gender:`/
/// `sexuality:` as-is) and becomes the normalized tag
/// everywhere else.
String tagGallerySearchQuery(String tag, String host) {
  String value = tag.trim();
  final RegExp kink = RegExp(
    r'^(?:custom_fetish|kink):\s*"?\(?(.+?)\)?"?$',
    caseSensitive: false,
  );
  final RegExpMatch? kinkMatch = kink.firstMatch(value);
  if (kinkMatch != null) {
    String raw = kinkMatch.group(1)!.trim();
    if (raw.endsWith('.')) raw = raw.substring(0, raw.length - 1).trim();
    return isFListHost(host)
        ? 'custom_fetish:($raw)'
        : customHostNormalizeTag(raw);
  }
  final RegExp field = RegExp(
    r'^(gender|sexuality):\s*(.+)$',
    caseSensitive: false,
  );
  final RegExpMatch? fieldMatch = field.firstMatch(value);
  if (fieldMatch != null) {
    final String name = fieldMatch.group(1)!.toLowerCase();
    final String raw = fieldMatch.group(2)!.trim();
    return isFListHost(host)
        ? '$name:${customHostNormalizeTag(raw)}'
        : customHostNormalizeTag(raw);
  }
  return value.replaceAll(' ', '_');
}

/// "Search in Gallery" in the tag About (Okami 2026-12-12
/// §126): tapping a kink/tag on a Fiction character gave
/// Follow/Bookmark/Block but no way to search it. Opens the
/// source selector (same categories/filters as Accounts);
/// the chosen source searches with its own syntax.
class TagGallerySearchAction extends StatelessWidget {
  const TagGallerySearchAction({super.key, required this.tag});

  final String tag;

  @override
  Widget build(BuildContext context) {
    return ActionButton(
      icon: const Icon(Icons.image_search),
      label: Text(context.tr('Search in Gallery')),
      onTap: () => showTagGallerySourceSheet(context, tag: tag),
    );
  }
}

/// Choosing a source selects it (activates its identity)
/// and searches the tag there immediately (§126).
Future<void> showTagGallerySourceSheet(
  BuildContext context, {
  required String tag,
}) async {
  final Identity? identity = await pickGallerySourceIdentity(context);
  if (identity == null || !context.mounted) return;
  await context.read<IdentityClient>().activate(identity.id);
  if (!context.mounted) return;
  await Navigator.of(context).push(
    MaterialPageRoute(
      builder: (context) => TagGallerySearchPage(identity: identity, tag: tag),
    ),
  );
}

/// Sources with a real pool search (§128): Tailspace,
/// Pixiv, F-List, Philomena/Danbooru pool search, and
/// Yerf/WildDream whose pools page searches its index.
/// Sources without one (Bluesky, DeviantArt, FurAffinity,
/// SoFurry, BOOTH, custom hosts…) never appear in the
/// linked-pool selector.
bool hostHasPoolSearch(String host) =>
    isFListHost(host) ||
    isTailspaceHost(host) ||
    isPixivHost(host) ||
    isYerfHost(host) ||
    isWildDreamHost(host) ||
    isPhilomenaHost(host) ||
    isDanbooruUploadHost(host);

/// Gallery source selector shared by tag search (§126) and
/// linked character searches (§127): F-List first, the
/// rest in Accounts category order, NSFW/AI filters on.
Future<Identity?> pickGallerySourceIdentity(
  BuildContext context, {
  String title = 'Search in Gallery',
  bool poolsOnly = false,
}) async {
  final Settings settings = context.read<Settings>();
  final List<Identity> identities = await context.read<IdentityClient>().all();
  if (!context.mounted) return null;
  final List<Identity> visible = identities
      .where(
        (identity) =>
            (settings.aiEnabled.value || !sourceAiChecked(identity.host)) &&
            (!sourceHiddenWhenNsfwOff(identity.host) ||
                !settings.hideNsfwPublished.value) &&
            (!poolsOnly || hostHasPoolSearch(identity.host)),
      )
      .toList();
  // F-List first (Okami 2026-12-12 §126): the kink/tag
  // usually comes from there; the rest keep category order.
  final List<Identity> fList = visible
      .where((identity) => isFListHost(identity.host))
      .toList();
  final grouped = groupIdentitiesByCategory(
    visible.where((identity) => !isFListHost(identity.host)).toList(),
  );
  final int? currentId = context.read<IdentityClient?>()?.identity.id;
  Widget tile(BuildContext sheetContext, Identity identity) => SourceMenuTile(
    leading: SiteFavicon(url: identity.host, size: 32),
    title: identitySwitcherLabel(identity),
    subtitle: linkToDisplay(identity.host),
    // §619: same accent check as the mini menu.
    selected: identity.id == currentId,
    onTap: () => Navigator.of(sheetContext).pop(identity),
  );
  return showModalBottomSheet<Identity>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => SourceMenuSheet(
      title: title,
      children: [
        if (visible.isEmpty)
          ListTile(
            title: Text(
              poolsOnly
                  ? 'No sources with pool search configured'
                  : 'No Gallery sources configured',
            ),
          ),
        for (final Identity identity in fList) tile(sheetContext, identity),
        for (final MapEntry(key: category, value: hosts)
            in grouped.entries) ...[
          SourceMenuSection(category.label),
          for (final Identity identity in [
            for (final group in hosts.values) ...group,
          ])
            tile(sheetContext, identity),
        ],
      ],
    ),
  );
}

/// Gallery search for [tag] on a chosen identity (the
/// caller activates it first, §126/§127; same per-identity
/// client pattern as the artist gallery page).
class TagGallerySearchPage extends StatefulWidget {
  const TagGallerySearchPage({
    super.key,
    required this.identity,
    required this.tag,
    this.rawQuery = false,
    this.pools = false,
  });

  final Identity identity;
  final String tag;

  /// Pasted post/pool link (§127): search the link itself
  /// on its exact source, without tag-syntax rewriting.
  final bool rawQuery;

  /// Linked pool search (§128): open the source's Pools
  /// search with the tag, not the normal post search.
  final bool pools;

  @override
  State<TagGallerySearchPage> createState() => _TagGallerySearchPageState();
}

class _TagGallerySearchPageState extends State<TagGallerySearchPage> {
  late final Future<({TraitsClient traits, Client client})> _future = _load();

  ({TraitsClient traits, Client client})? _loaded;

  Future<({TraitsClient traits, Client client})> _load() async {
    final AppStorage storage = context.read<AppStorage>();
    final IdentityClient identities = context.read<IdentityClient>();
    final ClientFactory factory = context.read<ClientFactory>();
    final TraitsClient traits = TraitsClient(
      database: storage.sqlite,
      onCreate: (int id) async {
        final Identity? found = await identities.getOrNull(id);
        if (found == null) return null;
        return factory.createDefaultTraits(found);
      },
    );
    try {
      await traits.activate(widget.identity.id);
      final Client client = factory.create(
        ClientConfig(
          identity: widget.identity,
          traits: traits.notifier,
          storage: storage,
          onHeadersChanged: (Map<String, String> headers) async {
            final Identity? current = await identities.getOrNull(
              widget.identity.id,
            );
            if (current != null) {
              await identities.replace(current.copyWith(headers: headers));
            }
          },
        ),
      );
      final loaded = (traits: traits, client: client);
      _loaded = loaded;
      return loaded;
    } catch (_) {
      traits.dispose();
      rethrow;
    }
  }

  @override
  void dispose() {
    _loaded?.client.dispose();
    _loaded?.traits.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<({TraitsClient traits, Client client})>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          return Provider<Client>.value(
            value: snapshot.data!.client,
            child: widget.pools
                ? PoolsPage(
                    search: PoolParams(
                      name: tagGallerySearchQuery(
                        widget.tag,
                        widget.identity.host,
                      ),
                    ),
                  )
                : PostsPage(
                    params: PostParams(
                      tags: widget.rawQuery
                          ? widget.tag
                          : tagGallerySearchQuery(
                              widget.tag,
                              widget.identity.host,
                            ),
                    ),
                  ),
          );
        }
        return Scaffold(
          appBar: AppBar(title: Text(context.tr('Search in Gallery'))),
          body: Center(
            child: snapshot.hasError
                ? Text(context.tr('Could not open that source. Try again.'))
                : const HexagonalLoadingIndicator(),
          ),
        );
      },
    );
  }
}
