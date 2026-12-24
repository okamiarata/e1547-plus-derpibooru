import 'package:cached_query_flutter/cached_query_flutter.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter/material.dart';

/// §960 Rule34 (Kurosearch) tag sheet info: the tag's wiki
/// entry inside the app, like Philomena tag info (§942),
/// instead of the old bare "No wiki entry". Type and count
/// come from the official tag index; entries already read
/// keep working offline from the on-device cache.
class Rule34TagWikiDisplay extends StatelessWidget {
  const Rule34TagWikiDisplay({super.key, required this.tag});

  final String tag;

  @override
  Widget build(BuildContext context) {
    final Client client = context.read<Client>();
    return QueryBuilder(
      query: Query(
        cache: client.posts.queryCache,
        key: ['rule34_tag_wiki', client.host, tag],
        queryFn: () => client.tags.rule34TagWiki(name: tag),
      ),
      builder: (context, state) {
        if (state.isLoading) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: Center(
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }
        final Rule34TagWiki? info = state.data;
        if (state.isError || info == null) {
          return IconMessage(
            title: Text(context.tr('unable to retrieve tag info')),
            icon: const Icon(Icons.warning_amber_outlined),
            direction: Axis.horizontal,
          );
        }
        return _Rule34TagWikiBody(info: info);
      },
    );
  }
}

class _Rule34TagWikiBody extends StatelessWidget {
  const _Rule34TagWikiBody({required this.info});

  final Rule34TagWiki info;

  @override
  Widget build(BuildContext context) {
    final String category = TagCategory.byId(info.category).name;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (info.hasEntry)
          for (final String paragraph in info.body.split('\n\n'))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(paragraph),
            )
        else
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              context.tr('No wiki entry for this tag yet.'),
              style: TextStyle(
                color: dimTextColor(context, 0.5),
                fontStyle: FontStyle.italic,
              ),
            ),
          ),
        Text(
          [
            if (info.count > 0) '${info.count} posts',
            category,
            if (info.fromCache) context.tr('saved copy'),
          ].join(' • '),
          style: TextStyle(color: dimTextColor(context, 0.7)),
        ),
        if (info.relatedTags.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            context.tr('Related tags'),
            style: TextStyle(
              color: dimTextColor(context, 0.7),
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final String tag in info.relatedTags) TagCard(tag: tag),
            ],
          ),
        ],
      ],
    );
  }
}
