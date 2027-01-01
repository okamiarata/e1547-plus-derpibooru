import 'package:cached_query_flutter/cached_query_flutter.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:e1547/user/user.dart';
import 'package:flutter/material.dart';

/// Tag info on Philomena hosts: the tag prompt shows the tag's
/// description, aliases, implications and linked user instead of
/// e621's wiki entry (Philomena has no wiki).
///
/// The artist's profile links come from the tag page HTML through
/// the hidden WebView (the JSON API omits their URLs), so that
/// section loads separately and fails silently — the JSON info is
/// the primary content.
class PhilomenaTagInfoDisplay extends StatelessWidget {
  const PhilomenaTagInfoDisplay({super.key, required this.tag});

  final String tag;

  @override
  Widget build(BuildContext context) {
    final Client client = context.read<Client>();
    return QueryBuilder(
      query: Query(
        cache: client.posts.queryCache,
        key: ['philomena_tag_info', client.host, tag],
        queryFn: () => client.tags.philomenaTagInfo(name: tag),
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
        if (state.isError) {
          return IconMessage(
            title: Text(context.tr('unable to retrieve tag info')),
            icon: Icon(Icons.warning_amber_outlined),
            direction: Axis.horizontal,
          );
        }
        final PhilomenaTagInfo? info = state.data;
        if (info == null) {
          return Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  context.tr('no tag info'),
                  style: TextStyle(
                    color: dimTextColor(context, 0.5),
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ),
            ],
          );
        }
        return _PhilomenaTagInfoBody(info: info);
      },
    );
  }
}

class _PhilomenaTagInfoBody extends StatelessWidget {
  const _PhilomenaTagInfoBody({required this.info});

  final PhilomenaTagInfo info;

  @override
  Widget build(BuildContext context) {
    final String description = info.displayDescription;
    final bool canHaveLinks =
        info.category == 'origin' || info.category == 'content-fanmade';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (description.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(description),
          ),
        Text(
          '${info.images} images'
          '${info.namespace != null ? ' • ${info.namespace}' : ''}',
          style: TextStyle(color: dimTextColor(context, 0.7)),
        ),
        if (info.associatedUserId != null && info.associatedUserName != null)
          _InfoRow(
            icon: Icons.person,
            label: context.tr('Associated user'),
            child: InkWell(
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => preserveClientRoute(
                    context,
                    UserLoadingPage.name(info.associatedUserName!),
                  ),
                ),
              ),
              child: Text(
                info.associatedUserName!,
                style: TextStyle(color: Theme.of(context).colorScheme.primary),
              ),
            ),
          ),
        if (canHaveLinks)
          _PhilomenaTagLinks(
            slug: info.slug,
            knownUsers: {
              if (info.associatedUserName != null) info.associatedUserName!,
            },
          ),
        if (info.aliasedTag != null)
          _InfoRow(
            icon: Icons.merge,
            label: context.tr('Aliased to'),
            child: TagCard(tag: info.aliasedTag!),
          ),
        if (info.aliases.isNotEmpty)
          _InfoRow(
            icon: Icons.copy,
            label: context.tr('Also known as'),
            child: _TagChips(tags: info.aliases),
          ),
        if (info.impliedTags.isNotEmpty)
          _InfoRow(
            icon: Icons.subdirectory_arrow_right,
            label: context.tr('Implies'),
            child: _TagChips(tags: info.impliedTags),
          ),
      ],
    );
  }
}

/// The tag page's associated links and users, read through the
/// website helper (see `PhilomenaWebExecutor.readTagPage` on mobile,
/// `PhilomenaDesktopWebExecutor.readTagPage` on desktop). Best
/// effort: a missing helper or a failed page load simply hides this
/// section.
class _PhilomenaTagLinks extends StatelessWidget {
  const _PhilomenaTagLinks({required this.slug, required this.knownUsers});

  final String slug;
  final Set<String> knownUsers;

  @override
  Widget build(BuildContext context) {
    final Client client = context.read<Client>();
    return QueryBuilder(
      query: Query(
        cache: client.posts.queryCache,
        key: ['philomena_tag_links', client.host, slug],
        queryFn: () => philomenaDesktopWebView
            ? PhilomenaDesktopWebExecutor.readTagPage(
                host: client.host,
                slug: slug,
              )
            : PhilomenaWebExecutor.readTagPage(slug: slug),
      ),
      builder: (context, state) {
        final data = state.data;
        if (data == null) return const SizedBox.shrink();
        final List<({String text, String href})> users = data.users
            .where((u) => !knownUsers.contains(u.text))
            .toList();
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (data.links.isNotEmpty)
              _InfoRow(
                icon: Icons.link,
                label: context.tr('Associated links'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: data.links
                      .map(
                        (link) => Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: InkWell(
                            onTap: () async {
                              if (!await openSourceLinkInApp(
                                context,
                                link.href,
                              )) {
                                await launch(link.href);
                              }
                            },
                            child: Text(
                              link.text.isNotEmpty ? link.text : link.href,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.primary,
                              ),
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ),
            if (users.isNotEmpty)
              _InfoRow(
                icon: Icons.person,
                label: context.tr('Associated users'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: users
                      .map(
                        (user) => Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: InkWell(
                            onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (context) =>
                                    UserLoadingPage.name(user.text),
                              ),
                            ),
                            child: Text(
                              user.text,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.primary,
                              ),
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.child,
  });

  final IconData icon;
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2, right: 8),
            child: Icon(icon, size: 18),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: dimTextColor(context, 0.7),
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                child,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TagChips extends StatelessWidget {
  const _TagChips({required this.tags});

  final List<String> tags;

  @override
  Widget build(BuildContext context) {
    const int maxShown = 8;
    final List<String> shown = tags.take(maxShown).toList();
    final int remaining = tags.length - shown.length;
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        ...shown.map((tag) => TagCard(tag: tag)),
        if (remaining > 0)
          Padding(
            padding: const EdgeInsets.only(left: 4, top: 8),
            child: Text(
              'and $remaining more',
              style: TextStyle(color: dimTextColor(context, 0.7)),
            ),
          ),
      ],
    );
  }
}
