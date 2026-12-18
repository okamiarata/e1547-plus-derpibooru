import 'package:dio/dio.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/ticket/ticket.dart';

class TicketClient {
  TicketClient({required this.dio});

  final Dio dio;

  Future<void> create({
    required TicketType type,
    required int item,
    required String reason,
    PostReportType? postReportType,
  }) {
    if (isBlueskyHost(dio.options.baseUrl)) {
      throw UnsupportedError('Reports are not available on Bluesky.');
    }
    if (isPixivHost(dio.options.baseUrl)) {
      throw UnsupportedError('Reports are not available on Pixiv.');
    }
    if (isRedditHost(dio.options.baseUrl)) {
      throw UnsupportedError('Reports are not available on Reddit.');
    }
    if (isAnthroArtHost(dio.options.baseUrl)) {
      throw UnsupportedError('Reports are not available on anthro.art.');
    }
    if (isInkbunnyHost(dio.options.baseUrl)) {
      throw UnsupportedError('Reports are not available on Inkbunny.');
    }
    if (isRule34Host(dio.options.baseUrl)) {
      throw UnsupportedError(
        'Reports are not available on Rule34 (Kurosearch).',
      );
    }
    if (isReadOnlyCustomHostGalleryHost(dio.options.baseUrl)) {
      throw UnsupportedError(
        'Reports are not available on ${customHostDisplayName(dio.options.baseUrl)}.',
      );
    }
    if (isWildDreamHost(dio.options.baseUrl)) {
      throw UnsupportedError('Reports are not available on WildDream.');
    }
    if (isSoFurryHost(dio.options.baseUrl)) {
      throw UnsupportedError('Reports are not available on SoFurry.');
    }
    if (isFursuitDbHost(dio.options.baseUrl)) {
      throw UnsupportedError('Reports are not available on db.fursuit.me.');
    }
    return dio.post(
      '/tickets',
      queryParameters: {
        'ticket[qtype]': type.id,
        'ticket[disp_id]': item,
        'ticket[reason]': reason,
        if (postReportType != null) 'ticket[report_reason]': postReportType.id,
      },
      options: Options(
        followRedirects: false,
        validateStatus: (status) => status == 302,
      ),
    );
  }
}
