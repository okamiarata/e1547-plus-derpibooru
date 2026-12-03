import 'package:e1547/query/query.dart';
import 'package:e1547/settings/settings.dart';

extension AppInfoQuerying on AppInfoClient {
  static const queryKey = 'appInfo';

  Query<List<AppVersion>> useNewVersions({bool beta = false}) => Query(
    cache: queryCache,
    key: [queryKey, 'versions', beta],
    queryFn: () => getNewVersions(beta: beta),
  );

  /// New fork versions, from the fork's GitHub releases. This is what
  /// the About page and the drawer update icon watch.
  Query<List<AppVersion>> useNewForkVersions({bool beta = false}) => Query(
    cache: queryCache,
    key: [queryKey, 'forkVersions', beta],
    queryFn: () => getForkNewVersions(beta: beta),
  );
}
