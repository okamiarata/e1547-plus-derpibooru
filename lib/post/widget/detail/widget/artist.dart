import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:e1547/user/user.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class ArtistDisplay extends StatelessWidget {
  const ArtistDisplay({super.key, required this.post});

  @override
  Widget build(BuildContext context) {
    // FurAffinity, Twitter, DeviantArt and Bluesky authors are
    // looked up by handle, and the handle is shown instead of a
    // numeric id (Bluesky's is a DID hash). Pixiv shows the
    // display name too, but its users resolve by numeric id, so
    // navigation must not go through the name.
    final Client client = context.read<Client>();
    final String host = client.host;
    final bool isPixiv = isPixivHost(host);
    final bool isYerf = isYerfHost(host);
    final String? yerfSlug = isYerf && post.sources.isNotEmpty
        ? parseYerfLink(post.sources.first)?.slug
        : null;
    final bool byHandle =
        isFurAffinityHost(host) ||
        isTwitterHost(host) ||
        isDeviantArtHost(host) ||
        isBlueskyHost(host) ||
        isRedditHost(host) ||
        isAnthroArtHost(host) ||
        isInkbunnyHost(host) ||
        isRule34Host(host) ||
        isFursuitDbHost(host) ||
        isReadOnlyCustomHostGalleryHost(host) ||
        isWildDreamHost(host) ||
        isBoothHost(host) ||
        isSoFurryHost(host);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: ArtistName(post: post)),
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(4),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text('#${post.id}'),
                  ),
                  onLongPress: () {
                    Clipboard.setData(ClipboardData(text: post.id.toString()));
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        duration: const Duration(seconds: 1),
                        content: Text('Copied post id #${post.id}'),
                      ),
                    );
                  },
                ),
                InkWell(
                  borderRadius: BorderRadius.circular(4),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (context) => Provider<Client>.value(
                        value: client,
                        child: yerfSlug != null
                            ? PostsPage(
                                params: PostParams(tags: 'user:$yerfSlug'),
                              )
                            : byHandle
                            ? UserLoadingPage.name(post.uploaderName ?? '')
                            : UserLoadingPage(post.uploaderId),
                      ),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.person, size: 14),
                        const SizedBox(width: 4),
                        Text(
                          yerfSlug ??
                              (byHandle || isPixiv
                                  ? post.uploaderName ?? ''
                                  : post.uploaderId.toString()),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        if (isReadOnlyCustomHostGalleryHost(host))
          for (final String line in post.description.split('\n'))
            if (line.startsWith('Fursuiter: ') ||
                line.startsWith('Photographer: ') ||
                line.startsWith('Character: ') ||
                line.startsWith('Maker: ') ||
                line.startsWith('Event: ') ||
                line.startsWith('Species: '))
              InkWell(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) => Provider<Client>.value(
                      value: client,
                      child: PostsPage(
                        params: PostParams(
                          tags: line.startsWith('Fursuiter: ')
                              ? isFurPicHost(host)
                                    ? 'fursuit:${line.substring(11).trim()}'
                                    : 'fursuiter:${line.substring(11).trim()}'
                              : line.startsWith('Photographer: ')
                              ? isFurPicHost(host)
                                    ? 'user:${line.substring(14).trim()}'
                                    : 'photographer:${line.substring(14).trim()}'
                              : '${line.split(':').first.toLowerCase()}:${line.split(':').skip(1).join(':').trim()}',
                        ),
                      ),
                    ),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Row(
                    children: [
                      const Icon(Icons.person, size: 16),
                      const SizedBox(width: 8),
                      Flexible(child: Text(line)),
                    ],
                  ),
                ),
              ),
        const Divider(),
      ],
    );
  }

  final Post post;
}

class ArtistName extends StatelessWidget {
  const ArtistName({super.key, required this.post});

  final Post post;

  @override
  Widget build(BuildContext context) {
    // FurAffinity, Twitter, DeviantArt, Yerf and Bluesky have no
    // artist tags: the author is the artist, shown as plain text
    // — not a tag gesture, since tapping it would search for the
    // name as a keyword.
    final Client client = context.read<Client>();
    final String host = client.host;
    if (isYerfHost(host)) {
      // Yerf artist: tappable to their gallery (user:<slug>),
      // slug recovered from the gallery source URL.
      final String? slug = post.sources.isEmpty
          ? null
          : parseYerfLink(post.sources.first)?.slug;
      final Widget row = Padding(
        padding: const EdgeInsets.all(4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.only(right: 8),
              child: Icon(Icons.account_circle),
            ),
            Flexible(
              child: Text(
                post.uploaderName ?? slug ?? '',
                overflow: TextOverflow.fade,
                style: const TextStyle(fontSize: 14),
              ),
            ),
          ],
        ),
      );
      if (slug == null) return row;
      return InkWell(
        borderRadius: BorderRadius.circular(4),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (context) => Provider<Client>.value(
              value: client,
              child: PostsPage(params: PostParams(tags: 'user:$slug')),
            ),
          ),
        ),
        child: row,
      );
    }
    if (isFurAffinityHost(host) ||
        isTwitterHost(host) ||
        isDeviantArtHost(host) ||
        isBlueskyHost(host) ||
        isPixivHost(host) ||
        isRedditHost(host) ||
        isAnthroArtHost(host) ||
        isInkbunnyHost(host) ||
        isRule34Host(host) ||
        isReadOnlyCustomHostGalleryHost(host) ||
        isWildDreamHost(host) ||
        isBoothHost(host) ||
        isSoFurryHost(host)) {
      // Big artist name is tappable too (Okami 2026-12-08):
      // same profile/uploads navigation as the small button.
      final String? avatarUrl = isSoFurryHost(host)
          ? soFurryAvatarForHandle(post.uploaderName)
          : isTailspaceHost(host)
          ? tailspaceAvatarForArtist(post.uploaderName)
          : null;
      final Widget row = Padding(
        padding: const EdgeInsets.all(4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: avatarUrl == null
                  ? const Icon(Icons.account_circle)
                  : ClipOval(
                      child: Image.network(
                        avatarUrl,
                        width: 24,
                        height: 24,
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stack) =>
                            const Icon(Icons.account_circle),
                      ),
                    ),
            ),
            Flexible(
              child: Text(
                post.uploaderName ?? '',
                overflow: TextOverflow.fade,
                style: const TextStyle(fontSize: 14),
              ),
            ),
          ],
        ),
      );
      if ((post.uploaderName ?? '').isEmpty && !isPixivHost(host)) {
        return row;
      }
      return InkWell(
        borderRadius: BorderRadius.circular(4),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (context) => Provider<Client>.value(
              value: client,
              child: isPixivHost(host)
                  ? UserLoadingPage(post.uploaderId)
                  : isTailspaceHost(host)
                  ? PostsPage(
                      params: PostParams(tags: 'user:${post.uploaderName}'),
                    )
                  : UserLoadingPage.name(post.uploaderName ?? ''),
            ),
          ),
        ),
        child: row,
      );
    }
    List<String> artists = filterArtists(post.tags['artist'] ?? []);
    if (artists.isNotEmpty) {
      return OverflowBar(
        children: [
          for (String artist in artists)
            TagGesture(
              tag: artist,
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(right: 8),
                      child: Icon(Icons.account_circle),
                    ),
                    Flexible(
                      child: Text(
                        tagToName(artist),
                        overflow: TextOverflow.fade,
                        style: const TextStyle(fontSize: 14),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      );
    } else {
      return Padding(
        padding: const EdgeInsets.all(8),
        child: Text(
          'no artist',
          style: TextStyle(
            color: Theme.of(context).textTheme.titleSmall!.color,
            fontStyle: FontStyle.italic,
          ),
        ),
      );
    }
  }
}
