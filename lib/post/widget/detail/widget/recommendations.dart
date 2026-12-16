import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/links.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter/material.dart';

/// Source-shaped searches listing this post's artist uploads.
///
/// Philomena/Danbooru artist tags are already searchable. Most
/// other Gallery sources identify the artist by uploader handle,
/// so their normal `user:`/`uploader:` route is used; Pixiv needs
/// the numeric user id and Yerf the gallery slug.
List<String> artistUploadQueries({required String host, required Post post}) {
  final List<String> artists = filterArtists(post.tags['artist'] ?? const []);
  if (isPhilomenaHost(host)) {
    return [
      for (final String artist in artists)
        // Derpibooru names artists `artist:`; Tantabus uses
        // `creator:` for the same origin category.
        if (artist.startsWith('artist:') || artist.startsWith('creator:'))
          artist,
    ];
  }
  final bool handleSource =
      isFurAffinityHost(host) ||
      isTwitterHost(host) ||
      isDeviantArtHost(host) ||
      isBlueskyHost(host) ||
      isPixivHost(host) ||
      isRedditHost(host) ||
      isAnthroArtHost(host) ||
      isInkbunnyHost(host) ||
      isRule34Host(host) ||
      isFursuitDbHost(host) ||
      isTailspaceHost(host) ||
      isFurPicHost(host) ||
      isCustomHostGalleryHost(host) ||
      isWildDreamHost(host) ||
      isBoothHost(host) ||
      isItchHost(host) ||
      isSoFurryHost(host) ||
      isYerfHost(host);
  if (isDanbooruUploadHost(host) || !handleSource) return artists;
  if (isPixivHost(host)) {
    return post.uploaderId > 0 ? ['user:${post.uploaderId}'] : const [];
  }
  if (isYerfHost(host)) {
    final String? slug = post.sources.isEmpty
        ? null
        : parseYerfLink(post.sources.first)?.slug;
    return slug == null || slug.isEmpty ? const [] : ['user:$slug'];
  }
  final String uploader = (post.uploaderName ?? '').trim();
  if (uploader.isNotEmpty) {
    return [uploaderSearchTag(host, uploader)];
  }
  return [
    for (final String artist in artists)
      if (artist.trim().isNotEmpty)
        uploaderSearchTag(
          host,
          artist.startsWith('artist:')
              ? artist.substring('artist:'.length)
              : artist,
        ),
  ];
}

class ArtistRecommendations extends StatelessWidget {
  const ArtistRecommendations({super.key, required this.post});

  final Post post;

  @override
  Widget build(BuildContext context) {
    // §405 synthetic Multimedia post: nothing to recommend
    // from the active source.
    if (MultimediaDetailScope.isSynthetic(context)) {
      return const SizedBox.shrink();
    }
    // §409 Creator: real artist uploads only for a published
    // post read through its own source; references are added
    // by the Creator From-the-artist section around this.
    final CreatorDetailData? creator = CreatorDetailScope.of(context);
    if (creator != null &&
        (creator.synthetic ||
            !creator.publishedLink ||
            !creator.clientMatches)) {
      return const SizedBox.shrink();
    }
    final Client client = context.watch<Client>();
    final List<String> queries = artistUploadQueries(
      host: client.host,
      post: post,
    );
    if (queries.isEmpty) return const SizedBox.shrink();
    if (isSkeleton(context)) {
      return ArtistRecommendationsRow(queries: queries, loading: true);
    }
    final PostFilter? filter = context.watch<PostFilter?>();
    return QueryBuilder(
      query: client.posts.useArtistRecommendations(
        id: post.id,
        artistQueries: queries,
      ),
      builder: (context, state) {
        final List<PartialPost>? found = state.data;
        if (found == null) {
          if (state.isError) return const SizedBox.shrink();
          return ArtistRecommendationsRow(queries: queries, loading: true);
        }
        final List<PartialPost> shown = [
          for (final PartialPost post in found)
            if (filter?.allows(post) ?? true) post,
        ];
        if (shown.isEmpty) return const SizedBox.shrink();
        final String ids = shown.map((e) => e.id).join(',');
        return ArtistRecommendationsRow(
          queries: queries,
          children: [
            for (final PartialPost post in shown)
              PostRowTile(
                post: post,
                onTap: () => pushPostGallery(
                  context,
                  params: PostParams(tags: 'id:$ids'),
                  initialPostId: post.id,
                ),
              ),
          ],
        );
      },
    );
  }
}

class ArtistRecommendationsRow extends StatelessWidget {
  const ArtistRecommendationsRow({
    super.key,
    required this.queries,
    this.children = const [],
    this.loading = false,
  });

  /// Source-shaped artist-upload searches. See all opens them in
  /// the original source client: Philomena ORs artist tags,
  /// Danbooru ORs artist names, other sources open the primary
  /// artist's uploads.
  final List<String> queries;
  final List<Widget> children;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final Client? client = context.read<Client?>();
    final String host = client?.host ?? '';
    final String tags = queries.length == 1
        ? queries.single
        : isPhilomenaHost(host)
        ? queries.join(' || ')
        : queries.every((e) => !e.contains(':'))
        ? queries.map((e) => '~$e').join(' ')
        : queries.first;
    void all() => Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => client == null
            ? PostsPage(params: PostParams(tags: tags))
            : Provider<Client>.value(
                value: client,
                child: PostsPage(params: PostParams(tags: tags)),
              ),
      ),
    );
    const String title = 'From the artist';
    if (loading) return PostRowSection.loading(title: title, onAll: all);
    return PostRowSection(title: title, onAll: all, children: children);
  }
}
