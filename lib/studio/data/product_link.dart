import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

/// §194: importing a Wishlist product from its link. The
/// public product page is read once (no session, no cookies)
/// and what it declares about itself — OpenGraph/Twitter
/// meta, `product:price:*` and JSON-LD `Product` offers —
/// prefills the manual form below the import box. Nothing is
/// saved by importing: the user checks the form and taps
/// Save, so a wrong scrape never lands in the Wishlist.
class ImportedProduct {
  const ImportedProduct({
    this.name = '',
    this.provider = '',
    this.price,
    this.currency = '',
    this.link = '',
    this.imageUrl = '',
    this.notes = '',
  });

  final String name;

  /// Shop / Artist / Provider: `og:site_name`, the JSON-LD
  /// brand/seller, or the host when the page says neither.
  final String provider;
  final double? price;

  /// ISO code as declared (`USD`, `MXN`, …), '' when the
  /// page does not declare one.
  final String currency;

  /// The link the product was imported from (final URL
  /// after redirects).
  final String link;
  final String imageUrl;

  /// The page description, when it declares one.
  final String notes;

  bool get isEmpty =>
      name.isEmpty && price == null && imageUrl.isEmpty && notes.isEmpty;
}

class ProductImportException implements Exception {
  const ProductImportException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Normalizes a pasted product link: a bare host/path gets
/// `https://`; anything that is not http(s) is rejected
/// honestly instead of being fetched.
Uri normalizeProductLink(String link) {
  String text = link.trim();
  if (text.isEmpty) {
    throw const ProductImportException('Paste a product link first.');
  }
  if (!text.contains('://')) text = 'https://$text';
  final Uri? uri = Uri.tryParse(text);
  if (uri == null ||
      (uri.scheme != 'http' && uri.scheme != 'https') ||
      uri.host.isEmpty) {
    throw const ProductImportException(
      'That does not look like a product link.',
    );
  }
  return uri;
}

/// Fetches [link]'s public page and parses the product it
/// declares. Throws [ProductImportException] with a plain
/// reason (blocked, not found, unreachable, nothing
/// declared) so the manual form below stays the fallback.
Future<ImportedProduct> fetchImportedProduct(String link, {Dio? dio}) async {
  final Uri uri = normalizeProductLink(link);
  final Dio client = dio ?? _defaultDio();
  final Response<String> response;
  try {
    response = await client.get<String>(
      uri.toString(),
      options: Options(responseType: ResponseType.plain),
    );
  } on DioException catch (e) {
    throw ProductImportException(_dioErrorMessage(e));
  }
  final Uri base = response.realUri;
  final ImportedProduct product = parseImportedProductHtml(
    response.data ?? '',
    base,
  );
  if (product.isEmpty) {
    throw const ProductImportException(
      'That page does not declare a product (no title, price '
      'or image). Fill the form below by hand.',
    );
  }
  return product;
}

/// Parses one product page's HTML against its [base] URL.
/// Pure and fixture-testable: JSON-LD `Product` first for
/// price/currency, OpenGraph/Twitter meta for the rest.
ImportedProduct parseImportedProductHtml(String html, Uri base) {
  final dom.Document doc = html_parser.parse(html);

  String meta(List<String> keys) {
    for (final String key in keys) {
      for (final dom.Element el in doc.querySelectorAll('meta')) {
        final String name =
            (el.attributes['property'] ?? el.attributes['name'] ?? '')
                .toLowerCase();
        if (name == key) {
          final String content = (el.attributes['content'] ?? '').trim();
          if (content.isNotEmpty) return content;
        }
      }
    }
    return '';
  }

  final Map<String, dynamic>? jsonLd = _jsonLdProduct(doc);
  final Map<String, dynamic>? offer = _jsonLdOffer(jsonLd);

  String textOf(Object? value) => value is String
      ? value.trim()
      : value == null
      ? ''
      : '$value'.trim();

  String firstNonEmpty(List<String> values) {
    for (final String value in values) {
      if (value.trim().isNotEmpty) return value.trim();
    }
    return '';
  }

  final String name = firstNonEmpty([
    textOf(jsonLd?['name']),
    meta(const ['og:title', 'twitter:title']),
    doc.querySelector('title')?.text ?? '',
  ]);

  String provider = firstNonEmpty([
    meta(const ['og:site_name']),
    textOf((jsonLd?['brand'] as Map?)?['name']),
    textOf(jsonLd?['brand']),
    textOf((offer?['seller'] as Map?)?['name']),
  ]);
  if (provider.isEmpty && base.host.isNotEmpty) {
    provider = base.host.startsWith('www.')
        ? base.host.substring(4)
        : base.host;
  }

  final double? price =
      parseProductPrice(textOf(offer?['price'])) ??
      parseProductPrice(textOf(offer?['lowPrice'])) ??
      parseProductPrice(
        meta(const [
          'product:price:amount',
          'og:price:amount',
          'twitter:data1',
        ]),
      ) ??
      parseProductPrice(
        doc.querySelector('[itemprop="price"]')?.attributes['content'] ?? '',
      );

  String currency = firstNonEmpty([
    textOf(offer?['priceCurrency']),
    meta(const ['product:price:currency', 'og:price:currency']),
    doc.querySelector('[itemprop="priceCurrency"]')?.attributes['content'] ??
        '',
  ]).toUpperCase();
  if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency)) currency = '';

  String image = firstNonEmpty([
    _jsonLdImage(jsonLd?['image']),
    meta(const ['og:image', 'twitter:image', 'twitter:image:src']),
  ]);
  if (image.isNotEmpty) {
    image = base.resolve(image).toString();
  }

  String notes = firstNonEmpty([
    meta(const ['og:description', 'twitter:description', 'description']),
    textOf(jsonLd?['description']),
  ]);
  if (notes.length > 500) notes = '${notes.substring(0, 500).trim()}…';

  return ImportedProduct(
    name: name,
    provider: provider,
    price: price,
    currency: currency,
    link: base.toString(),
    imageUrl: image,
    notes: notes,
  );
}

/// `1,299.00`, `1.299,00`, `$ 499`, `¥1,980` → the number.
/// Null when there is no number to read.
double? parseProductPrice(String raw) {
  String text = raw.trim().replaceAll(RegExp(r'[^0-9.,]'), '');
  if (text.isEmpty || !RegExp(r'[0-9]').hasMatch(text)) return null;
  final int lastDot = text.lastIndexOf('.');
  final int lastComma = text.lastIndexOf(',');
  if (lastDot >= 0 && lastComma >= 0) {
    // The last separator is the decimal one.
    if (lastComma > lastDot) {
      text = text.replaceAll('.', '').replaceAll(',', '.');
    } else {
      text = text.replaceAll(',', '');
    }
  } else if (lastComma >= 0) {
    // `499,50` is a decimal comma; `1,299` is thousands.
    final String after = text.substring(lastComma + 1);
    text = after.length == 2
        ? text.replaceAll(',', '.')
        : text.replaceAll(',', '');
  }
  return double.tryParse(text);
}

Map<String, dynamic>? _jsonLdProduct(dom.Document doc) {
  Map<String, dynamic>? fallback;
  void walk(Object? node) {
    if (node is Map) {
      final Map<String, dynamic> map = node.cast<String, dynamic>();
      final Object? type = map['@type'];
      final bool isProduct =
          type == 'Product' || (type is List && type.contains('Product'));
      if (isProduct) {
        fallback ??= map;
      } else if (fallback == null &&
          map.containsKey('offers') &&
          map.containsKey('name')) {
        fallback = map;
      }
      for (final Object? value in map.values) {
        walk(value);
      }
    } else if (node is List) {
      for (final Object? value in node) {
        walk(value);
      }
    }
  }

  for (final dom.Element script in doc.querySelectorAll(
    'script[type="application/ld+json"]',
  )) {
    try {
      walk(jsonDecode(script.text));
    } on Object {
      // A broken JSON-LD block never blocks the meta parse.
    }
  }
  return fallback;
}

Map<String, dynamic>? _jsonLdOffer(Map<String, dynamic>? product) {
  final Object? offers = product?['offers'];
  if (offers is Map) return offers.cast<String, dynamic>();
  if (offers is List) {
    for (final Object? offer in offers) {
      if (offer is Map) return offer.cast<String, dynamic>();
    }
  }
  return null;
}

String _jsonLdImage(Object? image) {
  if (image is String) return image.trim();
  if (image is List) {
    for (final Object? entry in image) {
      final String url = _jsonLdImage(entry);
      if (url.isNotEmpty) return url;
    }
  }
  if (image is Map) {
    final Object? url = image['url'] ?? image['contentUrl'];
    if (url is String) return url.trim();
  }
  return '';
}

Dio _defaultDio() => Dio(
  BaseOptions(
    headers: {HttpHeaders.userAgentHeader: _browserUserAgent},
    connectTimeout: const Duration(seconds: 20),
    sendTimeout: const Duration(seconds: 20),
    receiveTimeout: const Duration(seconds: 20),
  ),
);

String _dioErrorMessage(DioException e) {
  final int? status = e.response?.statusCode;
  if (status == 404) {
    return 'No product at that link (404). Check the link, '
        'or fill the form below by hand.';
  }
  if (status == 403 || status == 429) {
    return 'The shop blocked this request (bot check, HTTP '
        '$status). Fill the form below by hand.';
  }
  if (status != null) {
    return 'The shop answered with HTTP $status. Fill the '
        'form below by hand.';
  }
  return 'Could not reach the shop. Check your connection, '
      'or fill the form below by hand.';
}

/// A generic browser user agent for the public fetch, like
/// the post-link resolver: shops deny the app's own agent
/// on HTML pages outright.
const String _browserUserAgent =
    'Mozilla/5.0 (Linux; Android 14; Pixel 8) '
    'AppleWebKit/537.36 (KHTML, like Gecko) '
    'Chrome/126.0.0.0 Mobile Safari/537.36';
