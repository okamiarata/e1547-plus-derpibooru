import 'package:e1547/client/client.dart';
import 'package:e1547/reply/reply.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:e1547/topic/topic.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

Future<void> showTopicPrompt({
  required BuildContext context,
  required Topic topic,
}) => showPrompt<void>(
  context,
  dialogWidth: 800,
  header: (context) => PromptHeader(
    title: Text(
      tagToRaw(topic.title),
      style: Theme.of(context).textTheme.titleLarge,
      softWrap: true,
    ),
    actions: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ActionButton(
          icon: const Icon(Icons.share),
          onTap: () => shareOrExportTopic(context, topic: topic),
          label: Text(context.tr('Share')),
        ),
        ActionButton(
          icon: const Icon(Icons.file_download_outlined),
          onTap: () => shareOrExportTopic(context, topic: topic, export: true),
          label: Text(context.tr('Export')),
        ),
      ],
    ),
  ),
  body: Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: TopicInfo(topic: topic),
      ),
    ],
  ),
);

/// §495: the complete topic document body — its details
/// and every post in reading order, not only the reply
/// count. [truncated] says honestly when the page cap cut
/// the thread short; [postsLoaded] is false when the posts
/// could not be fetched at all.
String topicExportBody(
  Topic topic,
  List<Reply> posts, {
  bool truncated = false,
  bool postsLoaded = true,
}) {
  final List<Reply> ordered = [...posts]..sort((a, b) => a.id.compareTo(b.id));
  return [
    [
      '## Details',
      '- Created by: ${topic.creator}',
      '- Replies: ${topic.responseCount}',
      '- Created: ${topic.createdAt.toIso8601String()}',
      '- Updated: ${topic.updatedAt.toIso8601String()}',
      if (topic.sticky) '- Sticky: yes',
      if (topic.locked) '- Locked: yes',
    ].join('\n'),
    if (!postsLoaded)
      'The posts could not be loaded; the full thread is at the original link.',
    if (ordered.isNotEmpty) '## Posts (${ordered.length})',
    for (final Reply post in ordered)
      '### ${post.creator} — ${post.createdAt.toIso8601String().split('T').first}\n\n${post.body.trim()}',
    if (truncated)
      'Only the first ${ordered.length} posts are included; the full thread is at the original link.',
  ].join('\n\n');
}

/// §495: image URLs the topic posts embed (DText `!url!`
/// and plain image links), sanitized and deduplicated.
List<String> topicExportImages(List<Reply> posts) {
  final RegExp imageUrl = RegExp(
    r'https?://[^\s!<>\)\]]+\.(?:jpg|jpeg|png|gif|webp|bmp|avif)(?:\?[^\s!<>\)\]]*)?',
    caseSensitive: false,
  );
  final List<String> out = [];
  for (final Reply post in posts) {
    for (final RegExpMatch match in imageUrl.allMatches(post.body)) {
      final String clean = Share.sanitizeUrl(match.group(0)!);
      if (!out.contains(clean)) out.add(clean);
    }
  }
  return out;
}

/// §495: Share/Export a topic with its posts. The [Topic]
/// model carries no posts, so they load here (oldest first,
/// page by page, capped so a huge thread cannot hang the
/// export); a failed load still exports the topic details
/// and says the posts are missing.
Future<void> shareOrExportTopic(
  BuildContext context, {
  required Topic topic,
  bool export = false,
}) async {
  final Client client = context.read<Client>();
  const int pageSize = 75;
  const int maxPages = 40;
  List<Reply> posts = const [];
  bool truncated = false;
  bool postsLoaded = true;
  try {
    final List<Reply> loaded = [];
    for (int page = 1; page <= maxPages; page++) {
      final List<Reply> batch = await client.replies.page(
        page: page,
        limit: pageSize,
        query: ReplyParams(topicId: topic.id).toQuery(),
      );
      loaded.addAll(batch);
      if (batch.length < pageSize) break;
      if (page == maxPages) truncated = true;
    }
    posts = loaded;
  } on Object {
    postsLoaded = false;
  }
  if (!context.mounted) return;
  await Share.chooseDocument(
    context,
    export: export,
    title: tagToRaw(topic.title),
    subtitle: topic.creator,
    body: topicExportBody(
      topic,
      posts,
      truncated: truncated,
      postsLoaded: postsLoaded,
    ),
    imageUrls: topicExportImages(posts),
    url: client.withHost(topic.link),
  );
}

class TopicInfo extends StatelessWidget {
  const TopicInfo({super.key, required this.topic});

  final Topic topic;

  @override
  Widget build(BuildContext context) {
    Widget textInfoRow(String label, String value) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [Text(label), Text(value)],
      );
    }

    return DefaultTextStyle(
      style: TextStyle(color: dimTextColor(context)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          textInfoRow('replies', topic.responseCount.toString()),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('id'),
              InkWell(
                child: Text('#${topic.id}'),
                onLongPress: () async {
                  ScaffoldMessengerState messenger = ScaffoldMessenger.of(
                    context,
                  );
                  Clipboard.setData(ClipboardData(text: topic.id.toString()));
                  await Navigator.of(context).maybePop();
                  messenger.showSnackBar(
                    SnackBar(
                      duration: const Duration(seconds: 1),
                      content: Text('Copied topic id #${topic.id}'),
                    ),
                  );
                },
              ),
            ],
          ),
          textInfoRow('locked', topic.locked ? 'yes' : 'no'),
          textInfoRow(
            'created',
            DateFormatting.dateTime(topic.createdAt.toLocal()),
          ),
          textInfoRow(
            'updated',
            DateFormatting.dateTime(topic.updatedAt.toLocal()),
          ),
        ],
      ),
    );
  }
}
