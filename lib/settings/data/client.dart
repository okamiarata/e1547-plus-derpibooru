import 'dart:convert';
import 'dart:io';

import 'package:deep_pick/deep_pick.dart';
import 'package:dio/dio.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/settings/settings.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:native_dio_adapter/native_dio_adapter.dart';
import 'package:pub_semver/pub_semver.dart';

class AppInfoClient {
  AppInfoClient({required this.queryCache}) {
    _dio.httpClientAdapter = NativeAdapter();
    _dio.interceptors.add(LoggingDioInterceptor());
  }

  final AppInfo info = AppInfo.instance;
  final CachedQuery queryCache;
  late final Dio _dio = Dio(
    BaseOptions(headers: {HttpHeaders.userAgentHeader: info.userAgent}),
  );

  /// Normalizes a GitHub release tag for semver parsing.
  ///
  /// Release tags carry a leading 'v' (e.g. 'v21.2.1-fluffyhoof.1'),
  /// which pub_semver's [Version.parse] rejects.
  static String normalizeReleaseTag(String tag) =>
      tag.startsWith('v') ? tag.substring(1) : tag;

  Future<List<AppVersion>> getVersions() async {
    if (kDebugMode) return []; // Do not check for updates in debug mode
    return _fetchVersions(info.github);
  }

  /// Returns the fork's releases from its GitHub repository.
  Future<List<AppVersion>> getForkVersions() async {
    if (kDebugMode) return []; // Do not check for updates in debug mode
    return _fetchVersions(info.forkGithub);
  }

  Future<List<AppVersion>> _fetchVersions(String? repo) async {
    if (repo == null) return [];
    return _dio.get('https://api.github.com/repos/$repo/releases').then((
      response,
    ) {
      try {
        return pick(response.data).asListOrEmpty(
          (e) => pick(e.asMapOrThrow()).letOrThrow(
            (e) => AppVersion(
              version: Version.parse(
                normalizeReleaseTag(e('tag_name').asStringOrThrow()),
              ),
              name: e('name').asStringOrThrow(),
              description: e('body').asStringOrThrow(),
              date: e('published_at').asDateTimeOrThrow(),
              binaries: e('assets').asListOrEmpty(
                (e) => e('name').asStringOrThrow().split('.').last,
              ),
            ),
          ),
        );
      } on PickException catch (e) {
        throw AppUpdaterException(
          requestOptions: response.requestOptions,
          response: response,
          error: e,
        );
      }
    });
  }

  /// Retrieves versions which are newer than the currently installed one.
  ///
  /// If the app was installed via a store,
  /// versions newer than 7 days will be ignored.
  ///
  /// This is because we give the store a chance to automatically update the app.
  Future<List<AppVersion>> getNewVersions({bool beta = false}) async =>
      _filterNewVersions(await getVersions(), beta: beta);

  /// Retrieves fork versions which are newer than the currently installed
  /// one. Same rules as [getNewVersions], but against the fork's releases.
  ///
  /// The fork's tags are prereleases of the installed version's series
  /// (e.g. installed `21.2.1-fluffyhoof.1`, tag `v21.2.1-fluffyhoof.2`),
  /// so the prerelease comparison below is what decides: when both
  /// versions are prereleases, `Version.prioritize` falls back to a
  /// plain comparison, and numeric prerelease identifiers order
  /// numerically (`.10` > `.9`). Tags from the old `-derpibooru.N`
  /// series sort below the `-fluffyhoof.N` series and are never offered.
  Future<List<AppVersion>> getForkNewVersions({bool beta = false}) async =>
      _filterNewVersions(await getForkVersions(), beta: beta);

  List<AppVersion> _filterNewVersions(
    List<AppVersion> versions, {
    bool beta = false,
  }) {
    AppVersion current = AppVersion(
      version: Version.parse('${info.version}+${info.buildNumber}'),
    );

    // Remove prior versions
    versions.removeWhere(
      (e) =>
          e.version.compareTo(current.version) < 1 ||
          (!beta && Version.prioritize(e.version, current.version) < 1),
    );

    // Remove versions which do not contain our desired binary
    String? binary;
    if (Platform.isAndroid) {
      binary = 'apk';
    } else if (Platform.isIOS) {
      binary = 'ipa';
    } else if (Platform.isWindows) {
      // enable this when releasing windows
      // binary = 'exe';
    }
    if (binary != null) {
      versions.removeWhere((e) => !(e.binaries?.contains(binary) ?? false));
    }

    // Remove versions newer than 7 days if the app has been installed from a store
    if (info.source.isFromStore) {
      versions.removeWhere(
        (e) =>
            (e.date?.isAfter(
              DateTime.now().subtract(const Duration(days: 7)),
            )) ??
            false,
      );
    }

    return versions;
  }

  /// Returns the latest release URL.
  String latestReleaseUrl() =>
      'https://github.com/${AppInfo.instance.github!}/releases/latest';

  /// Returns the fork's latest release URL.
  String latestForkReleaseUrl() =>
      'https://github.com/${AppInfo.instance.forkGithub!}/releases/latest';

  /// Returns donors bundled statically with the app.
  ///
  /// These can be used as a fallback in case the GitHub API is not available.
  Future<List<Donor>> getBundledDonors() async {
    String raw = await rootBundle.loadString('assets/static/donations.json');
    return (json.decode(raw) as List<dynamic>)
        .map((e) => Donor.fromJson(e))
        .toList();
  }

  /// Returns donors from the GitHub repository.
  Future<List<Donor>> getDonors() async {
    List<dynamic> donors = await _dio
        .get(
          'https://raw.githubusercontent.com/${AppInfo.instance.github}/master/assets/static/donations.json',
        )
        .then((e) => jsonDecode(e.data));
    return donors.map((e) => Donor.fromJson(e)).toList();
  }
}

class AppVersion {
  /// Represents an App version with name, description and version number.
  AppVersion({
    required this.version,
    this.name,
    this.description,
    this.date,
    this.binaries,
  });

  /// Name of this version.
  final String? name;

  /// Description of this version.
  final String? description;

  /// The version. Should follow pub.dev semver standards.
  final Version version;

  /// Date of the release.
  final DateTime? date;

  /// List of file extensions of available binaries.
  final List<String>? binaries;
}

typedef AppUpdaterException = DioException;
