import 'dart:async';

import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    final client = context.watch<AppInfoClient?>();
    final versions = client?.useNewForkVersions();

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: const TransparentAppBar(
        child: DefaultAppBar(leading: PageCloseButton()),
      ),
      // Sections keep the menu button: the drawer lives on this page.
      // (The leading stays the close button; the drawer opens by edge swipe.)
      drawer: routerDrawerFor(context),
      body: LimitedWidthLayout.builder(
        builder: (context) => PullToRefresh(
          onRefresh: () async {
            await Future.wait([?versions?.invalidate()]);
          },
          child: ListView(
            padding: LimitedWidthLayout.of(context).padding,
            children: [
              const SizedBox(height: 100),
              const DevOptionEnabler(child: AboutLogo()),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Card(
                  child: Column(
                    children: [
                      if (PlatformCapabilities.isExperimental)
                        const AboutExperimental(),
                      AboutVersion(newVersions: versions),
                      AboutForkLinks(newVersions: versions),
                      const AboutUsedSources(),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }
}

class DevOptionEnabler extends StatefulWidget {
  const DevOptionEnabler({super.key, required this.child});

  final Widget child;

  @override
  State<DevOptionEnabler> createState() => _DevOptionEnablerState();
}

class _DevOptionEnablerState extends State<DevOptionEnabler> {
  int taps = 0;
  Timer? reset;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        final messenger = ScaffoldMessenger.of(context);
        reset?.cancel();
        setState(() => taps++);
        if (taps == 7) {
          messenger.clearSnackBars();
          messenger.showSnackBar(
            SnackBar(
              duration: Duration(seconds: 2),
              content: Text(context.tr('You are now a developer!')),
            ),
          );
          context.read<Settings>().showDev.value = true;
          taps = 0;
        }
        reset = Timer(const Duration(seconds: 2), () {
          if (!mounted) return;
          setState(() => taps = 0);
        });
      },
      child: widget.child,
    );
  }
}

class AboutLogo extends StatelessWidget {
  const AboutLogo({super.key});

  @override
  Widget build(BuildContext context) {
    AppInfo appInfo = AppInfo.instance;
    return SizedBox(
      height: 320,
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const AppIcon(radius: 64),
            Padding(
              padding: const EdgeInsets.only(top: 24, bottom: 12),
              child: Text(
                appInfo.appName,
                style: const TextStyle(fontSize: 22),
              ),
            ),
            Text(appInfo.version, style: const TextStyle(fontSize: 16)),
            Padding(
              padding: const EdgeInsets.only(top: 12, left: 32, right: 32),
              child: Text(
                context.tr(
                  'Fork of e1547 project with more fun, enjoy it and support the original project',
                ),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  color: dimTextColor(context, 0.5),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class AboutExperimental extends StatelessWidget {
  const AboutExperimental({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        ListTile(
          leading: FaIcon(
            FontAwesomeIcons.triangleExclamation,
            color: Theme.of(context).colorScheme.error,
          ),
          title: Text(context.tr('Experimental platform')),
          subtitle: Text(
            context.tr(
              'This platform is not supported. Expect bugs and missing features.',
            ),
          ),
        ),
        const Divider(),
      ],
    );
  }
}

class AboutVersion extends StatelessWidget {
  // ignore: unused_element
  const AboutVersion({super.key, required this.newVersions});

  final Query<List<AppVersion>>? newVersions;

  @override
  Widget build(BuildContext context) {
    void openGithub() {
      AppInfoClient? updater = context.read<AppInfoClient?>();
      if (updater == null) return;
      launch(updater.latestForkReleaseUrl());
    }

    Widget changesDialog(List<AppVersion> versions) {
      return AlertDialog(
        title: Text(AppInfo.instance.appName),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 400),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.tr('A newer version is available: '),
                  style: TextStyle(color: dimTextColor(context, 0.5)),
                ),
                ...versions
                    .map(
                      (release) => [
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text(
                            '${release.name} (${release.version})',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                        Text(release.description!),
                      ],
                    )
                    .reduce((a, b) => [...a, ...b]),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: Navigator.of(context).maybePop,
            child: Text(context.tr('CANCEL')),
          ),
          TextButton(
            onPressed: openGithub,
            child: Text(context.tr('DOWNLOAD')),
          ),
        ],
      );
    }

    Widget tile(QueryState<List<AppVersion>>? state) {
      final List<AppVersion>? data = state?.data;
      String message;
      Widget icon;
      VoidCallback? onTap;
      if (data == null && (state?.isLoading ?? true)) {
        message = 'Fetching updates...';
        icon = const FaIcon(FontAwesomeIcons.clockRotateLeft);
      } else if (data == null) {
        message = 'Failed to check for updates';
        onTap = openGithub;
        icon = const FaIcon(FontAwesomeIcons.circleExclamation);
      } else if (data.isEmpty) {
        message = 'You have the newest version';
        icon = const FaIcon(FontAwesomeIcons.clockRotateLeft);
      } else {
        message = 'A newer version is available: ${data.first.version}';
        onTap = () => showDialog(
          context: context,
          builder: (context) => changesDialog(data),
        );
        icon = const FaIcon(FontAwesomeIcons.download);
      }

      return Column(
        children: [
          Stack(
            fit: StackFit.passthrough,
            children: [
              ListTile(
                leading: icon,
                title: Text(context.tr('Version')),
                subtitle: Text(message),
                onTap: onTap,
              ),
              if (data?.isNotEmpty ?? false)
                Positioned(
                  top: 12,
                  right: 12,
                  child: Container(
                    height: 10,
                    width: 10,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.red,
                    ),
                  ),
                ),
            ],
          ),
          const Divider(),
        ],
      );
    }

    final query = newVersions;
    if (query == null) return tile(null);
    return QueryBuilder(query: query, builder: (context, state) => tile(state));
  }
}

/// The fork's own GitHub tile: opens the fork repository, and shows
/// the same red dot as the Version tile when a newer fork release
/// is available.
class AboutForkLinks extends StatelessWidget {
  const AboutForkLinks({super.key, required this.newVersions});

  final Query<List<AppVersion>>? newVersions;

  @override
  Widget build(BuildContext context) {
    final String? fork = AppInfo.instance.forkGithub;
    if (fork == null) return const SizedBox();

    Widget tile(QueryState<List<AppVersion>>? state) {
      final List<AppVersion>? data = state?.data;
      return Column(
        children: [
          Stack(
            fit: StackFit.passthrough,
            children: [
              ListTile(
                leading: const FaIcon(FontAwesomeIcons.github),
                title: const Text('GitHub'),
                subtitle: Text(fork),
                onTap: () => launch('https://github.com/$fork'),
              ),
              if (data?.isNotEmpty ?? false)
                Positioned(
                  top: 12,
                  right: 12,
                  child: Container(
                    height: 10,
                    width: 10,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.red,
                    ),
                  ),
                ),
            ],
          ),
          const Divider(),
        ],
      );
    }

    final query = newVersions;
    if (query == null) return tile(null);
    return QueryBuilder(query: query, builder: (context, state) => tile(state));
  }
}

/// One repository FluffyHoofs was actually built from: the base
/// fork, or a reference whose selectors, fixtures, mechanisms or
/// design were incorporated/reimplemented. Repositories that
/// were only evaluated or rejected are not listed.
class UsedSource {
  const UsedSource({
    required this.name,
    required this.role,
    required this.github,
    this.website,
  });

  /// Repository name (`owner/repo`), shown in the accent color.
  final String name;

  /// What FluffyHoofs took from it, briefly.
  final String role;

  /// GitHub `owner/repo` path.
  final String github;

  /// The project's website, when the repository has one.
  final String? website;
}

/// The repositories used to build FluffyHoofs, with the record
/// for each: FURAFFINITY.md (FurAffinity references), the upload
/// data comments (PostyBirb), the Twitter parser comments
/// (Nitter markup) and the fork base itself.
const List<UsedSource> usedSources = [
  UsedSource(
    name: 'clragon/e1547',
    role:
        'The original project this fork builds on — please '
        'support it.',
    github: 'clragon/e1547',
    website: 'e1547.clynamic.net',
  ),
  UsedSource(
    name: 'Ceylo/FurAffinityApp',
    role:
        'FurAffinity page selectors, search/feed shapes and '
        'captured test fixtures.',
    github: 'Ceylo/FurAffinityApp',
  ),
  UsedSource(
    name: 'ModdingFox/OpenFuraffinityClient',
    role: 'FurAffinity legacy layout selectors and fallbacks.',
    github: 'ModdingFox/OpenFuraffinityClient',
  ),
  UsedSource(
    name: 'FurryCoders/FAAPI',
    role: 'FurAffinity selector cross-checks.',
    github: 'FurryCoders/FAAPI',
  ),
  UsedSource(
    name: 'Rehtt/furaffinity_app',
    role:
        'Flutter WebView session design precedent for '
        'FurAffinity.',
    github: 'Rehtt/furaffinity_app',
  ),
  UsedSource(
    name: 'FoxxoOwO/FAFeed',
    role: 'FurAffinity feed cursor and dedupe design.',
    github: 'FoxxoOwO/FAFeed',
  ),
  UsedSource(
    name: 'mvdicarlo/postybirb',
    role:
        'Upload flows and form option lists for FurAffinity, '
        'Philomena and e621.',
    github: 'mvdicarlo/postybirb',
  ),
  UsedSource(
    name: 'zedeus/nitter',
    role: 'Nitter HTML markup the Twitter parser mirrors.',
    github: 'zedeus/nitter',
  ),
];

/// The repositories FluffyHoofs was built from, each with its
/// role and links. The original e1547 project keeps only its
/// GitHub and Website links here.
class AboutUsedSources extends StatelessWidget {
  const AboutUsedSources({super.key});

  @override
  Widget build(BuildContext context) {
    final Color accent = Theme.of(context).colorScheme.primary;
    return ExpansionTile(
      leading: const FaIcon(FontAwesomeIcons.codeBranch),
      title: Text(context.tr('Used Sources')),
      children: [
        for (final UsedSource source in usedSources) ...[
          ListTile(
            title: Text(
              source.name,
              style: TextStyle(color: accent, fontWeight: FontWeight.bold),
            ),
            subtitle: Text(source.role),
          ),
          ListTile(
            leading: const FaIcon(FontAwesomeIcons.github),
            title: const Text('GitHub'),
            subtitle: Text('github.com/${source.github}'),
            onTap: () => launch('https://github.com/${source.github}'),
          ),
          if (source.website != null)
            ListTile(
              leading: const FaIcon(FontAwesomeIcons.house),
              title: Text(context.tr('Website')),
              subtitle: Text(source.website!),
              onTap: () => launch('https://${source.website}'),
            ),
          const Divider(),
        ],
      ],
    );
  }
}

class DrawerUpdateIcon extends StatelessWidget {
  const DrawerUpdateIcon({super.key});

  @override
  Widget build(BuildContext context) {
    final query = context.watch<AppInfoClient?>()?.useNewForkVersions();
    if (query == null) return const Icon(Icons.info);
    return QueryBuilder(
      query: query,
      builder: (context, state) {
        if (state.data?.isNotEmpty ?? false) {
          return Stack(
            children: [
              const Icon(Icons.update),
              Positioned(
                bottom: 0,
                left: 0,
                child: Container(
                  height: 10,
                  width: 10,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.red,
                  ),
                ),
              ),
            ],
          );
        } else {
          return const Icon(Icons.info);
        }
      },
    );
  }
}
