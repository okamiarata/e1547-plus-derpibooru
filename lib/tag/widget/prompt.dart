import 'package:collection/collection.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/history/history.dart';
import 'package:e1547/markup/markup.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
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
            Navigator.of(context).push(
              MaterialPageRoute(
                // See TagCard: Philomena tag names hold spaces, and
                // searches split on whitespace.
                builder: (context) => client == null
                    ? PostsPage(
                        params: PostParams(tags: tag.replaceAll(' ', '_')),
                      )
                    : Provider<Client>.value(
                        value: client,
                        child: PostsPage(
                          params: PostParams(tags: tag.replaceAll(' ', '_')),
                        ),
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
    return FutureBuilder<Wiki?>(
      future: wiki,
      builder: (context, snapshot) => CrossFade.builder(
        style: FadeAnimationStyle.stacked,
        showChild: snapshot.connectionState == ConnectionState.done,
        builder: (context) {
          if (snapshot.hasData) {
            return DText(snapshot.data!.body);
          } else if (snapshot.hasError) {
            return const IconMessage(
              title: Text('unable to retrieve wiki entry'),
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
                    'no wiki entry',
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
