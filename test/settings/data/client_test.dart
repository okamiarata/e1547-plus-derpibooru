import 'package:e1547/query/query.dart';
import 'package:e1547/settings/settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pub_semver/pub_semver.dart';

class ReleasedVersionsClient extends AppInfoClient {
  ReleasedVersionsClient(this.released, {this.forkReleased = const []})
    : super(queryCache: CachedQuery.asNewInstance());

  final List<AppVersion> released;
  final List<AppVersion> forkReleased;

  @override
  Future<List<AppVersion>> getVersions() async => released;

  @override
  Future<List<AppVersion>> getForkVersions() async => forkReleased;
}

void main() {
  void install(
    Source source, {
    String version = '1.0.0',
    String buildNumber = '1',
  }) => AppInfo.initializeMock(
    developer: 'tester',
    github: null,
    forkGithub: 'okamiarata/e1547-plus-derpibooru',
    discord: null,
    website: null,
    kofi: null,
    email: null,
    forumTopicId: null,
    appName: 'FluffyHoof',
    packageName: 'net.e1547',
    version: version,
    buildNumber: buildNumber,
    source: source,
  );

  ReleasedVersionsClient released() {
    final DateTime now = DateTime.now();
    return ReleasedVersionsClient([
      AppVersion(
        version: Version.parse('1.2.0+3'),
        date: now.subtract(const Duration(days: 2)),
      ),
      AppVersion(
        version: Version.parse('1.1.0+2'),
        date: now.subtract(const Duration(days: 10)),
      ),
    ]);
  }

  test(
    'offers store installs only versions released over a week ago',
    () async {
      install(Source.IS_INSTALLED_FROM_PLAY_STORE);

      final List<AppVersion> offered = await released().getNewVersions();

      expect(offered.map((e) => e.version.toString()), ['1.1.0+2']);
    },
  );

  test('offers other installs every newer version', () async {
    install(Source.IS_INSTALLED_FROM_OTHER_SOURCE);

    final List<AppVersion> offered = await released().getNewVersions();

    expect(offered.map((e) => e.version.toString()), ['1.2.0+3', '1.1.0+2']);
  });

  test('normalizeReleaseTag strips the leading v from release tags', () {
    expect(
      AppInfoClient.normalizeReleaseTag('v21.2.1-fluffyhoof.1'),
      '21.2.1-fluffyhoof.1',
    );
    expect(
      AppInfoClient.normalizeReleaseTag('21.2.1-fluffyhoof.1'),
      '21.2.1-fluffyhoof.1',
    );
  });

  test(
    'offers newer fluffyhoof releases but never the old derpibooru series',
    () async {
      install(
        Source.IS_INSTALLED_FROM_OTHER_SOURCE,
        version: '21.2.1-fluffyhoof.1',
        buildNumber: '109',
      );

      final DateTime now = DateTime.now();
      final ReleasedVersionsClient client = ReleasedVersionsClient(
        [],
        forkReleased: [
          AppVersion(version: Version.parse('21.2.1-fluffyhoof.10'), date: now),
          AppVersion(version: Version.parse('21.2.1-fluffyhoof.9'), date: now),
          AppVersion(version: Version.parse('21.2.1-fluffyhoof.2'), date: now),
          AppVersion(version: Version.parse('21.2.1-fluffyhoof.1'), date: now),
          AppVersion(version: Version.parse('21.2.1-derpibooru.5'), date: now),
        ],
      );

      final List<AppVersion> offered = await client.getForkNewVersions();

      expect(offered.map((e) => e.version.toString()), [
        '21.2.1-fluffyhoof.10',
        '21.2.1-fluffyhoof.9',
        '21.2.1-fluffyhoof.2',
      ]);
    },
  );

  test('prerelease numbers order numerically, not lexically', () async {
    install(
      Source.IS_INSTALLED_FROM_OTHER_SOURCE,
      version: '21.2.1-fluffyhoof.10',
      buildNumber: '109',
    );

    final DateTime now = DateTime.now();
    final ReleasedVersionsClient client = ReleasedVersionsClient(
      [],
      forkReleased: [
        AppVersion(version: Version.parse('21.2.1-fluffyhoof.9'), date: now),
        AppVersion(version: Version.parse('21.2.1-fluffyhoof.10'), date: now),
      ],
    );

    expect(await client.getForkNewVersions(), isEmpty);
  });
}
