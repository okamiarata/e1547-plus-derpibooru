import 'dart:io';

import 'package:e1547/client/client.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/links.dart';
import 'package:e1547/tag/tag.dart';
import 'package:e1547/user/user.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// §423: the artist handle for by-handle sources. Some
/// SoFurry posts reach detail with no uploaderName but an
/// artist tag carrying the handle; tapping the artist then
/// fell back to a tag search (1 post) instead of opening
/// the profile, and Follow got an empty name. The artist
/// tag IS the handle on those sources.
/// §959: booru-family hosts (Rule34/Kurosearch, Philomena,
/// e621/Danbooru/Gelbooru and unknown booru hosts) carry
/// the real artist in the artist tag; the uploader is
/// often a bot/reposter (Kurosearch header said "bot"
/// while Artist said crilix). The detail author is the
/// artist tag there, uploader shown apart. Author-is-
/// artist sources (FA, Pixiv, SoFurry…) keep uploader.
bool isBooruArtistTagHost(String host) =>
    isRule34Host(host) || isPhilomenaHost(host) || !isKnownNonBooruHost(host);

String artistHandleFor(Post post, {String? host}) {
  final List<String> artists = filterArtists(post.tags['artist'] ?? []);
  if (host != null && isBooruArtistTagHost(host) && artists.isNotEmpty) {
    return artists.first;
  }
  final String uploader = post.uploaderName ?? '';
  if (uploader.isNotEmpty) return uploader;
  return artists.isEmpty ? '' : artists.first;
}

class ArtistDisplay extends StatelessWidget {
  const ArtistDisplay({super.key, required this.post});

  @override
  Widget build(BuildContext context) {
    // §409 Creator: the imported post's artist, or Me for a
    // manual file — no Follow/Subscribe/id of the active
    // source, which may not be this element's source at all.
    final CreatorDetailData? creator = CreatorDetailScope.of(context);
    if (creator != null) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.all(4),
            child: Row(
              children: [
                const Padding(
                  padding: EdgeInsets.only(right: 8),
                  child: Icon(Icons.account_circle),
                ),
                Flexible(
                  child: Text(
                    creator.artistName,
                    overflow: TextOverflow.fade,
                    style: const TextStyle(fontSize: 14),
                  ),
                ),
              ],
            ),
          ),
          const Divider(),
        ],
      );
    }
    // §426 synthetic Multimedia detail (radio/local/
    // streaming): plain name only. Follow/Subscribe/id
    // belong to the active Gallery source, which this
    // item is not part of (Bronies Radio showed Follow
    // for p.onlineradiobox.com).
    if (MultimediaDetailScope.isSynthetic(context)) {
      final String name = artistHandleFor(post);
      // §698: with an origin channel profile the whole
      // artist row opens it (stream + clips); without
      // one it stays plain text, never a Gallery search.
      final VoidCallback? onOpenArtist = MultimediaDetailScope.onOpenArtistOf(
        context,
      );
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: onOpenArtist,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: Row(
                children: [
                  const Padding(
                    padding: EdgeInsets.only(right: 8),
                    child: Icon(Icons.account_circle),
                  ),
                  Flexible(
                    child: Text(
                      name.isEmpty ? 'Multimedia' : name,
                      overflow: TextOverflow.fade,
                      style: const TextStyle(fontSize: 14),
                    ),
                  ),
                  if (onOpenArtist != null)
                    const Icon(Icons.chevron_right, size: 18),
                ],
              ),
            ),
          ),
          const Divider(),
        ],
      );
    }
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
        isItchHost(host) ||
        isSoFurryHost(host);
    final bool hasArtistActions =
        (post.uploaderName ?? '').isNotEmpty ||
        filterArtists(post.tags['artist'] ?? []).isNotEmpty;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(child: ArtistName(post: post)),
            // §350 Follow (real, compatible sources + signed
            // in only) and Subscribe (local) stay in this same
            // artist-name row as small icon-above-label
            // buttons, never on a row below. The name flexes
            // and the id column is capped, so neither is
            // crushed or overflows on mobile.
            if (hasArtistActions) ...[
              ArtistFollowButton(
                compact: true,
                user: User(
                  id: post.uploaderId,
                  name: isPixiv
                      ? '${post.uploaderId}'
                      : artistHandleFor(post, host: host),
                  avatarId: null,
                  about: null,
                  stats: null,
                ),
              ),
              TagListActions(
                tag:
                    // §720: MangaDex artist tags are plain
                    // names; subscribing the plain name
                    // searched titles. Subscribe artist:<name>.
                    isMangaDexHost(host) || isToonkotsuHost(host)
                    ? uploaderSearchTag(host, artistHandleFor(post, host: host))
                    // §1050: nhentai artist subscribes as
                    // artist:<tag>, never the plain name.
                    : (isNhentaiHost(host) ||
                              isHanimuHost(host) ||
                              (isNyiffHost(host) ||
                                  isLionWebsiteHost(host) ||
                                  isYiffPartyHost(host))) &&
                          filterArtists(post.tags['artist'] ?? []).isNotEmpty
                    ? 'artist:${filterArtists(post.tags['artist'] ?? []).first}'
                    : (isBooruArtistTagHost(host) || !byHandle) &&
                          !isPixiv &&
                          filterArtists(post.tags['artist'] ?? []).isNotEmpty
                    ? filterArtists(post.tags['artist'] ?? []).first
                    : uploaderSearchTag(
                        host,
                        isPixiv
                            ? '${post.uploaderId}'
                            : artistHandleFor(post, host: host),
                      ),
                showComicsActions: false,
                profileMode: true,
                compactSubscribe: true,
              ),
              const SizedBox(width: 2),
            ],
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 112),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  InkWell(
                    borderRadius: BorderRadius.circular(4),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        '#${post.id}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    onLongPress: () {
                      Clipboard.setData(
                        ClipboardData(text: post.id.toString()),
                      );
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
                              // §1050: nhentai has no user
                              // page; the artist row opens
                              // artist:<tag> search, never
                              // UserLoadingPage(0).
                              : (isNhentaiHost(host) ||
                                        isHanimuHost(host) ||
                                        (isNyiffHost(host) ||
                                            isLionWebsiteHost(host) ||
                                            isYiffPartyHost(host))) &&
                                    filterArtists(
                                      post.tags['artist'] ?? [],
                                    ).isNotEmpty
                              ? PostsPage(
                                  params: PostParams(
                                    tags:
                                        'artist:${filterArtists(post.tags['artist'] ?? []).first}',
                                  ),
                                )
                              : byHandle
                              ? UserLoadingPage.name(
                                  isBooruArtistTagHost(host) &&
                                          (post.uploaderName ?? '').isNotEmpty
                                      ? post.uploaderName!
                                      : artistHandleFor(post, host: host),
                                )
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
                          Flexible(
                            child: Text(
                              yerfSlug ??
                                  (isBooruArtistTagHost(host) &&
                                          (post.uploaderName ?? '').isNotEmpty
                                      ? post.uploaderName!
                                      : byHandle ||
                                            isPixiv ||
                                            isNhentaiHost(host) ||
                                            isHanimuHost(host) ||
                                            (isNyiffHost(host) ||
                                                isLionWebsiteHost(host) ||
                                                isYiffPartyHost(host))
                                      ? artistHandleFor(post, host: host)
                                      : post.uploaderId.toString()),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        // §959: uploader apart when the artist tag is the
        // author and someone else (bot) uploaded it.
        if (isBooruArtistTagHost(host) &&
            filterArtists(post.tags['artist'] ?? []).isNotEmpty &&
            (post.uploaderName ?? '').isNotEmpty &&
            post.uploaderName != filterArtists(post.tags['artist'] ?? []).first)
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 2),
            child: Text(
              '${context.tr('Uploaded by')} ${post.uploaderName}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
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

class ArtistName extends StatefulWidget {
  const ArtistName({super.key, required this.post});

  final Post post;

  @override
  State<ArtistName> createState() => _ArtistNameState();
}

class _ArtistNameState extends State<ArtistName> {
  Post get post => widget.post;

  /// §279: when the JSON carries no profile image, let the
  /// user set one by file or URL for Profile (local only).
  Future<void> _setProfileImage(String host, String username) async {
    final TextEditingController urlController = TextEditingController();
    final String? choice = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Profile image for $username'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              context.tr(
                'This JSON carries no profile image. Choose a file or paste an image URL; it is kept on this device and shown on Profile.',
              ),
            ),
            TextField(
              controller: urlController,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: 'Image URL',
                hintText: 'https://example.com/avatar.jpg',
              ),
            ),
          ],
        ),
        actions: [
          if (hasAuthorAvatarOverride(host: host, username: username))
            TextButton(
              onPressed: () => Navigator.of(context).pop('remove'),
              child: Text(context.tr('Remove')),
            ),
          TextButton(
            onPressed: () => Navigator.of(context).pop('file'),
            child: Text(context.tr('Choose file')),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop('url'),
            child: Text(context.tr('Use URL')),
          ),
        ],
      ),
    );
    if (!mounted || choice == null) return;
    try {
      if (choice == 'remove') {
        await setAuthorAvatarOverride(
          host: host,
          username: username,
          avatarUrl: null,
        );
      } else if (choice == 'url') {
        final String url = urlController.text.trim();
        final Uri? uri = Uri.tryParse(url);
        if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
          throw const FormatException('Image URL must be https.');
        }
        await setAuthorAvatarOverride(
          host: host,
          username: username,
          avatarUrl: url,
        );
      } else {
        final FilePickerResult? result = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp', 'gif', 'bmp'],
        );
        final String? path = result?.files.single.path;
        if (path == null) return;
        final Directory dir = Directory(
          p.join(
            (await getApplicationSupportDirectory()).path,
            'artist_avatars',
          ),
        );
        await dir.create(recursive: true);
        final String dest = p.join(
          dir.path,
          '${host}_${username}${p.extension(path)}'.replaceAll(
            RegExp(r'[^A-Za-z0-9_.-]'),
            '_',
          ),
        );
        await File(path).copy(dest);
        await setAuthorAvatarOverride(
          host: host,
          username: username,
          avatarUrl: Uri.file(dest).toString(),
        );
      }
      if (mounted) setState(() {});
    } on Object catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$error')));
      }
    }
  }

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
      return HoverInkWell(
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
        (isRule34Host(host) &&
            filterArtists(post.tags['artist'] ?? []).isEmpty) ||
        isReadOnlyCustomHostGalleryHost(host) ||
        isWildDreamHost(host) ||
        isBoothHost(host) ||
        isItchHost(host) ||
        isSoFurryHost(host)) {
      // Big artist name is tappable too (Okami 2026-12-08):
      // same profile/uploads navigation as the small button.
      // §423: handle falls back to the artist tag.
      final String handle = artistHandleFor(post, host: host);
      final String? avatarUrl = isSoFurryHost(host)
          ? soFurryAvatarForHandle(handle)
          : isTailspaceHost(host)
          ? tailspaceAvatarForArtist(handle)
          // §279: JSON/spec/override profile image.
          : authorAvatarFor(host: host, username: handle);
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
                      child: avatarUrl.startsWith('file://')
                          ? Image.file(
                              File(Uri.parse(avatarUrl).toFilePath()),
                              width: 24,
                              height: 24,
                              fit: BoxFit.cover,
                              errorBuilder: (context, error, stack) =>
                                  const Icon(Icons.account_circle),
                            )
                          : Image.network(
                              // §347 pximg/FA avatars need Referer.
                              resolveMediaUrl(avatarUrl),
                              headers: mediaHttpHeaders(avatarUrl),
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
                handle,
                overflow: TextOverflow.fade,
                style: const TextStyle(fontSize: 14),
              ),
            ),
            // §279: no profile image in the JSON -> offer
            // file/URL for Profile, right in the artist row.
            if (isCustomHostGalleryHost(host) && handle.isNotEmpty)
              IconButton(
                icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                tooltip: context.tr('Set profile image (file or URL)'),
                onPressed: () => _setProfileImage(host, handle),
              ),
          ],
        ),
      );
      if (handle.isEmpty && !isPixivHost(host)) {
        return row;
      }
      return HoverInkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (context) => Provider<Client>.value(
              value: client,
              child: isPixivHost(host)
                  ? UserLoadingPage(post.uploaderId)
                  : isTailspaceHost(host)
                  ? PostsPage(params: PostParams(tags: 'user:$handle'))
                  : UserLoadingPage.name(handle),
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
              // §1050: nhentai artist tap = artist:<tag>.
              // §1097: Hanimu artist tap likewise (q=).
              tag:
                  isNhentaiHost(host) ||
                      isHanimuHost(host) ||
                      (isNyiffHost(host) ||
                          isLionWebsiteHost(host) ||
                          isYiffPartyHost(host))
                  ? 'artist:$artist'
                  : artist,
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
          context.tr('no artist'),
          style: TextStyle(
            color: Theme.of(context).textTheme.titleSmall!.color,
            fontStyle: FontStyle.italic,
          ),
        ),
      );
    }
  }
}
