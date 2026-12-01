import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/topic/topic.dart';

extension TopicQuerying on TopicClient {
  static const queryDomain = 'topics';

  List<Object> get queryKey => dio.identityQueryKey(queryDomain);

  CachedQuery get queryCache => dio.queryCache!;

  QueryBridge<Topic, int> get topicCache =>
      queryCache.bridge(queryKey, fromJson: Topic.fromJson);

  Query<Topic> useGet({required int id, bool? vendored}) => Query(
    cache: queryCache,
    key: [...queryKey, id],
    queryFn: () => get(id: id),
    config: topicCache.getConfig(vendored: vendored),
  );

  InfiniteQuery<List<int>, int> usePage({required QueryMap? query}) =>
      InfiniteQuery<List<int>, int>(
        cache: queryCache,
        key: [...queryKey, query],
        getNextArg: (state) => state.nextPage,
        config: pagedIdConfig(),
        queryFn: (key) =>
            page(page: key, query: query).then(topicCache.savePage),
      );
}

extension PhilomenaForumQuerying on TopicClient {
  Query<List<PhilomenaForum>> usePhilomenaForums() => Query(
    cache: queryCache,
    key: [...queryKey, 'philomena_forums'],
    queryFn: () => philomenaForums(),
  );

  InfiniteQuery<List<PhilomenaForumTopic>, int> usePhilomenaTopics({
    required String forum,
  }) => InfiniteQuery<List<PhilomenaForumTopic>, int>(
    cache: queryCache,
    key: [...queryKey, 'philomena_topics', forum],
    getNextArg: (state) => state.nextPage,
    queryFn: (page) => philomenaTopics(forum: forum, page: page),
  );

  InfiniteQuery<List<PhilomenaForumPost>, int> usePhilomenaTopicPosts({
    required String forum,
    required String topic,
  }) => InfiniteQuery<List<PhilomenaForumPost>, int>(
    cache: queryCache,
    key: [...queryKey, 'philomena_posts', forum, topic],
    getNextArg: (state) => state.nextPage,
    queryFn: (page) =>
        philomenaTopicPosts(forum: forum, topic: topic, page: page),
  );
}
