import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/query/query.dart';

export 'package:dio/dio.dart' show CancelToken;

// TODO: Controllers now also throw Database exceptions, so this needs to be a real class.
typedef ClientException = DioException;

/// Whether [error] is a request that failed because its Dio was
/// closed under it (a client rebuild disposed the old Dio mid-load):
/// a request started after the close throws a `DioException`
/// ("Dio can't establish a new connection after it was closed."),
/// an in-flight one fails in the adapter ("Can't establish
/// connection after the adapter was closed."), and older paths
/// surface `StateError("Client is closed")`. Either means the
/// client — not the site or the network — died, so callers must not
/// report it as a plain fetch failure (see
/// `FurAffinityClientClosedException`).
bool isClosedClientError(DioException error) {
  final String text = '${error.message} ${error.error}';
  return text.contains('was closed') || text.contains('is closed');
}

/// Whether [error] means the source could not be reached at
/// all (DNS, unreachable address, timeout, aborted socket or a
/// temporary 5xx), as opposed to the source answering that a
/// post is removed/filtered/sign-in gated. Cronet surfaces DNS
/// failures as `DioExceptionType.unknown` with the Chromium
/// `ERR_*` name in the message, so the text is checked too.
bool isNetworkError(Object error) {
  if (error is SocketException) return true;
  final String text = '$error'.toLowerCase();
  if (error is DioException) {
    if (error.type == DioExceptionType.cancel) return false;
    if (error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.sendTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.connectionError) {
      return true;
    }
    final int? status = error.response?.statusCode;
    if (status != null && status >= 500) return true;
  }
  return text.contains('err_name_not_resolved') ||
      text.contains('err_address_unreachable') ||
      text.contains('err_internet_disconnected') ||
      text.contains('err_connection') ||
      text.contains('err_timed_out') ||
      text.contains('failed host lookup') ||
      text.contains('no address associated with hostname') ||
      text.contains('software caused connection abort') ||
      text.contains('connection abort') ||
      text.contains('network is unreachable');
}

/// User-facing copy for [isNetworkError]: never blame removal,
/// filtering or sign-in when the request never reached the
/// source.
String networkErrorMessage(Object error, {String? host}) {
  final String where = host == null || host.isEmpty ? 'the source' : host;
  return 'Could not reach $where (network/DNS). '
      'Check the connection and try again.';
}

bool isCloudflareChallenge(Response? response) {
  if (response == null) return false;
  // Set on managed (403) and legacy JS (503) challenges alike.
  final String? mitigated = response.headers.value('cf-mitigated');
  if (mitigated?.toLowerCase() == 'challenge') return true;
  final String? server = response.headers.value(HttpHeaders.serverHeader);
  if (server != null && server.toLowerCase().contains('cloudflare')) {
    final dynamic data = response.data;
    if (data is String) {
      return const [
        'challenge-platform',
        'cf-chl',
        '_cf_chl_opt',
      ].any(data.contains);
    }
  }
  return false;
}

Future<bool> validateCall(Future<void> Function() call) async {
  try {
    await call();
    return true;
  } on ClientException {
    return false;
  }
}

/// Ensures that a call takes at least [duration] time to complete.
/// This allows making API calls in loops while being mindful of the server.
///
/// - [duration] defaults to 500 ms
Future<T> rateLimit<T>(Future<T> call, [Duration? duration]) => Future.wait([
  call,
  Future.delayed(duration ?? const Duration(milliseconds: 500)),
]).then((value) => value[0]);

const String identityKeyTag = 'ident';

extension QueryCacheDioExtension on Dio {
  CachedQuery? get queryCache => options.extra['@query_cache@'] as CachedQuery?;

  set queryCache(CachedQuery? value) {
    options.extra['@query_cache@'] = value;
  }

  int? get queryIdentity => options.extra['@query_identity@'] as int?;

  set queryIdentity(int? value) {
    options.extra['@query_identity@'] = value;
  }

  /// A per-`Client` generation, bumped on every client creation
  /// (see `createDefaultDio`): cached queries are keyed on it, so
  /// a rebuilt client never reuses a query whose `queryFn` is bound
  /// to the previous (disposed) client's Dio — the cached-query
  /// factory returns the first mount's query otherwise. `null` on
  /// a Dio not built by `createDefaultDio` (tests, one-off reads),
  /// where the key falls back to the identity alone.
  int? get queryGeneration => options.extra['@query_generation@'] as int?;

  set queryGeneration(int? value) {
    options.extra['@query_generation@'] = value;
  }

  /// Keys are scoped, so that user-specific fields
  /// like votes and favorites cannot leak between accounts.
  ///
  /// The client generation is part of the key (when set): a client
  /// rebuild abandons the previous client's cached queries instead
  /// of refetching through its closed Dio, and the next fetch
  /// builds a fresh query bound to the live client. Stored entries
  /// under the old key expire with the query storage duration.
  List<Object> identityQueryKey(String domain) => [
    identityKeyTag,
    queryIdentity!,
    if (queryGeneration != null) queryGeneration!,
    domain,
  ];
}
