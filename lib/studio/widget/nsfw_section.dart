import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

bool nsfwElementBelongsToMode(String key, String mode) {
  const Map<String, List<String>> prefixes = {
    'Feeds': ['feed:', 'feed-source:', 'wiki:'],
    'Fiction': ['story:', 'lore:', 'character:'],
    'Creator': [
      'work:',
      'manual:',
      'reference:',
      'note:',
      'journal:',
      'contact:',
      'material:',
      'service:',
      'template:',
      'useful:',
      'request:',
      'project:',
    ],
  };
  return (prefixes[mode] ?? const []).any(key.startsWith);
}

class NsfwSectionPage extends StatefulWidget {
  const NsfwSectionPage({super.key, required this.mode});
  final String mode;

  @override
  State<NsfwSectionPage> createState() => _NsfwSectionPageState();
}

class _NsfwSectionPageState extends State<NsfwSectionPage> {
  /// Feed titles by subscription URL, so a marked feed
  /// source reads as its name (F-List Groups), not its
  /// virtual URL.
  Map<String, String> _feedTitles = const {};

  String get mode => widget.mode;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (mode != 'Feeds' || _feedTitles.isNotEmpty) return;
    // Reading the subscriptions reconciles their NSFW
    // flags into element marks (FeedRepository.all), so a
    // feed marked NSFW before its mark existed appears
    // here instead of an empty section.
    final AppStorage storage = context.read<AppStorage>();
    FeedRepository(database: storage.sqlite).all().then((feeds) {
      if (!mounted) return;
      setState(() {
        _feedTitles = {
          for (final FeedSubscription feed in feeds)
            feed.url: feed.displayTitle,
        };
      });
    }, onError: (_) {});
  }

  @override
  Widget build(BuildContext context) {
    final ContentMarks marks = ContentMarks.instance;
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: Text(mode == 'Feeds' ? 'NSFW Feeds' : 'NSFW · $mode'),
        ),
      ),
      drawer: const RouterDrawer(),
      body: ValueListenableBuilder<bool>(
        valueListenable: nsfwHiddenSwitch,
        builder: (context, hidden, _) {
          if (hidden) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.visibility_off_outlined, size: 48),
                    const SizedBox(height: 16),
                    const Text(
                      'NSFW is off. Activate it to view this section?',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.of(context).maybePop(),
                          child: const Text('Cancel'),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: () => passNsfwGate(context),
                          child: const Text('Activate NSFW'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }
          return ValueListenableBuilder<int>(
            valueListenable: marks.version,
            builder: (context, _, _) {
              final List<String> elements = marks
                  .markedElements()
                  .where((key) => nsfwElementBelongsToMode(key, mode))
                  .toList();
              if (elements.isEmpty) {
                return const Center(
                  child: IconMessage(
                    icon: Icon(Icons.visibility_off_outlined),
                    title: Text('Nothing marked NSFW yet'),
                  ),
                );
              }
              return ListView(
                children: [
                  for (final String key in elements)
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.visibility_off_outlined),
                        title: Text(_title(key)),
                        subtitle: const Text('Marked NSFW locally'),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline),
                          tooltip: 'Unmark NSFW',
                          onPressed: () => _unmark(context, key),
                        ),
                      ),
                    ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  String _title(String key) {
    final String value = key.substring(key.indexOf(':') + 1);
    if (key.startsWith('feed-source:')) {
      return _feedTitles[value] ?? 'Feed source · $value';
    }
    if (key.startsWith('feed:')) return 'Feed article · $value';
    if (key.startsWith('lore:')) return 'Lore entry #$value';
    if (key.startsWith('story:')) return 'Story #$value';
    return value;
  }

  Future<void> _unmark(BuildContext context, String key) async {
    await ContentMarks.instance.setElementNsfw(key, false);
    try {
      final AppStorage storage = context.read<AppStorage>();
      if (key.startsWith('feed:')) {
        await StudioRepository(
          database: storage.sqlite,
        ).setFeedMarkFields(key.substring(5), nsfw: false);
      } else if (key.startsWith('lore:')) {
        await StudioRepository(
          database: storage.sqlite,
        ).setFeedMarkFields(key, nsfw: false);
      } else if (key.startsWith('feed-source:')) {
        final FeedRepository feeds = FeedRepository(database: storage.sqlite);
        final String url = key.substring('feed-source:'.length);
        for (final FeedSubscription feed in await feeds.all()) {
          if (feed.url == url && feed.nsfw) {
            await feeds.update(feed.copyWith(nsfw: false));
          }
        }
      }
    } on Object {
      // Local element mark already cleared.
    }
  }
}

Future<void> openNsfwSection(BuildContext context, String mode) async {
  if (!await passNsfwGate(context)) return;
  if (!context.mounted) return;
  await Navigator.of(
    context,
  ).push(MaterialPageRoute(builder: (context) => NsfwSectionPage(mode: mode)));
}
