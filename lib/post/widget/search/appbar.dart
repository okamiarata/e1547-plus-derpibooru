import 'package:e1547/client/client.dart';
import 'package:e1547/follow/follow.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter/material.dart';
import 'package:flutter_sub/flutter_sub.dart';

class PostPageAppBar extends StatelessWidget implements PreferredSizeWidget {
  const PostPageAppBar({super.key, this.actions});

  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) {
    final map = TagMap(context.watch<PostParamsController>().value.tags);
    final showInfo =
        map.isNotEmpty && map['order'] != 'rank' && map['fav'] == null;

    return DefaultAppBar(
      title: const _PostPageTitle(),
      actions: [
        // §709: no magnifier on top; search is the
        // yellow bubble at the bottom (PostsPageFab).
        if (context.watch<PostParamsController>().value.hasReaderMenu(
          context.watch<Client>().identity.host,
        ))
          const PoolReaderMenuButton(),
        if (showInfo) const _PostPageInfoButton(),
        ...?actions,
        // §1075: login + refresh, like Streaming.
        const GalleryLoginRefreshButtons(),
        // §701: folder tree beside the tiles button for
        // file sources (IWIFTP here; WebDAV/Nextcloud in
        // Multimedia), never chips inside the grid.
        const IwiftpFolderButton(),
        const GalleryQuiltToggleButton(),
        const ContextDrawerButton(),
      ],
    );
  }

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);
}

class _PostPageInfoButton extends StatelessWidget {
  const _PostPageInfoButton();

  @override
  Widget build(BuildContext context) {
    final params = context.watch<PostParamsController>().value;
    final tags = params.tags ?? '';
    final poolId = params.poolId;

    Widget button({Pool? pool}) => IconButton(
      icon: const Icon(Icons.info_outline),
      onPressed: () => pool != null
          ? showPoolPrompt(context: context, pool: pool)
          : showTagSearchPrompt(context: context, tag: tags),
    );

    if (poolId == null) return button();

    return QueryBuilder(
      query: context.watch<Client>().pools.useGet(id: poolId, vendored: true),
      builder: (context, state) => button(pool: state.data),
    );
  }
}

class _PostPageTitle extends StatelessWidget {
  const _PostPageTitle();

  @override
  Widget build(BuildContext context) {
    final client = context.watch<Client>();
    final params = context.watch<PostParamsController>().value;
    final tags = params.tags ?? '';
    final map = TagMap(tags);

    if (map.isEmpty) return Text(context.tr('Search'));
    if (map['order'] == 'rank') return Text(context.tr('Hot'));
    final fav = map['fav'];
    if (fav != null) {
      return Text(
        fav == client.identity.username ? 'Favorites' : "$fav's Favorites",
      );
    }

    // A comic folder opened as `user:<name> folder:<id>`
    // is the pool, not the artist's loose uploads (§105:
    // the two pages titled alike, so Okami could not tell
    // which route had no reading modes).
    if (map['folder'] != null) return Text(context.tr('Comic folder'));

    final uploader = map['user'];
    if (uploader != null) {
      return Text(
        uploader == client.identity.username
            ? 'Uploads'
            : "$uploader's Uploads",
      );
    }

    final fallback = tagToName(map.toString());

    final poolId = params.poolId;
    if (poolId != null) {
      return QueryBuilder(
        query: client.pools.useGet(id: poolId, vendored: true),
        builder: (context, state) =>
            Text(state.data != null ? tagToName(state.data!.name) : fallback),
      );
    }

    return SubFuture<Follow?>(
      keys: [tags, client],
      create: () => client.follows.getByTags(tags: tags),
      builder: (context, snapshot) => Text(snapshot.data?.name ?? fallback),
    );
  }
}

/// §1075 (Okami 2026-12-26 11:18 CST): unify the
/// Gallery and Streaming headers — Gallery feeds get
/// the login and refresh buttons Streaming already
/// had, in the same order (login, refresh, quilt,
/// context). Login opens the source's real sign-in
/// (§364 direct flow, inline WebView on desktop
/// §1074) and reloads the feed on return; guest-only
/// sources (HentaiDB, VerComicsPorno…) never offer a
/// login that does not exist. Refresh invalidates
/// the very page query the list is showing (same
/// cache key as PostPageQueryBuilder), never a
/// second invented query; surfaces without post
/// params (Twitter trends) pass their own reload.
class GalleryLoginRefreshButtons extends StatelessWidget {
  const GalleryLoginRefreshButtons({super.key, this.onRefresh});

  final Future<void> Function()? onRefresh;

  Future<void> _refresh(BuildContext context) async {
    if (onRefresh != null) return onRefresh!();
    final PostParamsController? params = context.read<PostParamsController?>();
    if (params == null) return;
    await context
        .read<Client>()
        .posts
        .usePage(query: params.value.toQuery())
        .invalidate();
  }

  @override
  Widget build(BuildContext context) {
    final Identity identity = context.watch<Client>().identity;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!sourceGuestOnly(identity.host))
          IconButton(
            icon: const Icon(Icons.login_outlined),
            tooltip: context.tr('Sign in'),
            onPressed: () async {
              await openIdentitySignIn(context, identity);
              if (context.mounted) await _refresh(context);
            },
          ),
        IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: context.tr('Refresh'),
          onPressed: () => _refresh(context),
        ),
      ],
    );
  }
}

/// §701 IWIFTP folder picker: folder icon beside the
/// tiles button opens the archive tree (Animals, Furry,
/// Pony… and their subfolders); choosing one searches
/// that folder, All folders clears it. Other Gallery
/// sources show nothing here.
class IwiftpFolderButton extends StatelessWidget {
  const IwiftpFolderButton({super.key});

  @override
  Widget build(BuildContext context) {
    final Client client = context.watch<Client>();
    if (!isIwiftpHost(client.identity.host)) {
      return const SizedBox.shrink();
    }
    final PostParamsController params = context.watch<PostParamsController>();
    final String tags = params.value.tags ?? '';
    final RegExpMatch? folder = RegExp(
      r'(?:^|\s)folder:(\S+)',
    ).firstMatch(tags);
    final String? currentPath = folder?.group(1)?.replaceAll('_', ' ');
    return IconButton(
      icon: const Icon(Icons.folder_outlined),
      tooltip: context.tr('Choose folder'),
      onPressed: () async {
        final String? chosen = await showFileFolderTreeSheet(
          context,
          title: 'IWIFTP folders',
          rootUrl: iwiftpBaseUrl,
          currentUrl: currentPath == null
              ? null
              : '$iwiftpBaseUrl${currentPath.split('/').map(Uri.encodeComponent).join('/')}/',
        );
        if (chosen == null || !context.mounted) return;
        final List<String> tokens = tags
            .split(RegExp(r'\s+'))
            .where((token) => token.isNotEmpty && !token.startsWith('folder:'))
            .toList();
        final Uri uri = Uri.parse(chosen);
        final String path = uri.pathSegments
            .where((segment) => segment.isNotEmpty)
            .join('/');
        if (path.isNotEmpty) {
          tokens.add('folder:${path.replaceAll(' ', '_')}');
        }
        params.update((value) => value.copyWith(tags: tokens.join(' ')));
      },
    );
  }
}
