import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class LowercaseTextInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) => newValue.copyWith(text: newValue.text.toLowerCase());
}

extension TextEditingSelectionMovement on TextEditingController {
  void setFocusToStart() =>
      selection = const TextSelection(baseOffset: 0, extentOffset: 0);

  void setFocusToEnd() => selection = TextSelection(
    baseOffset: text.length,
    extentOffset: text.length,
  );
}

/// §1379: source text (DeviantArt first, Okami Android
/// 2027-01-01) can carry a lone UTF-16 surrogate — truncated
/// emoji upstream, or a substring cut through a pair — and
/// TextSpan then throws "string is not well-formed UTF-16"
/// at paint time. Replace unpaired surrogates with U+FFFD,
/// keeping valid pairs (real emoji) untouched. Shared: any
/// source can serve this, not only DeviantArt (§1369).
String wellFormedUtf16(String text) {
  final List<int> units = text.codeUnits;
  bool bad = false;
  for (int i = 0; i < units.length; i++) {
    final int u = units[i];
    if (u >= 0xD800 && u <= 0xDBFF) {
      if (i + 1 < units.length &&
          units[i + 1] >= 0xDC00 &&
          units[i + 1] <= 0xDFFF) {
        i++;
      } else {
        bad = true;
        break;
      }
    } else if (u >= 0xDC00 && u <= 0xDFFF) {
      bad = true;
      break;
    }
  }
  if (!bad) return text;
  final StringBuffer out = StringBuffer();
  for (int i = 0; i < units.length; i++) {
    final int u = units[i];
    if (u >= 0xD800 && u <= 0xDBFF) {
      if (i + 1 < units.length &&
          units[i + 1] >= 0xDC00 &&
          units[i + 1] <= 0xDFFF) {
        out.writeCharCode(u);
        out.writeCharCode(units[++i]);
      } else {
        out.writeCharCode(0xFFFD);
      }
    } else if (u >= 0xDC00 && u <= 0xDFFF) {
      out.writeCharCode(0xFFFD);
    } else {
      out.writeCharCode(u);
    }
  }
  return out.toString();
}

extension StringEllipsing on String {
  String ellipse(int limit) {
    final String clean = wellFormedUtf16(this);
    if (clean.runes.length > limit) {
      return '${String.fromCharCodes(clean.runes.take(limit))}...';
    } else {
      return clean;
    }
  }
}

extension StringNullifying on String {
  String? get nullWhenEmpty {
    if (trim().isEmpty) return null;
    return this;
  }
}

extension StringListTrimming on List<String> {
  /// Trims all strings in the list and removes empty strings.
  List<String> trim() =>
      map((e) => e.trim()).toList()..removeWhere((element) => element.isEmpty);
}

extension StringInfixRegexing on String {
  String get infixRegex => '.*${RegExp.escape(this)}.*';
}

String linkToDisplay(String link) {
  Uri? url = Uri.tryParse(link.trim());
  if (url == null) return link;
  // §674: Rule34 is Kurosearch only (Okami, repeated).
  // The internal API host stays in code/DB, but no list,
  // tile or default ever displays the rejected
  // rule34.xxx variant as a source.
  final String bareHost = url.host.toLowerCase().replaceFirst('www.', '');
  if (bareHost == 'rule34.xxx' || bareHost == 'api.rule34.xxx') {
    return 'kurosearch.com';
  }
  List<String> allowed = ['v'];
  Map<String, dynamic> parameters = Map.of(url.queryParameters);
  parameters.removeWhere((key, value) => !allowed.contains(key));
  Uri newUrl = Uri(
    host: url.host,
    port: switch (url.port) {
      0 || 80 || 443 => null,
      _ => url.port,
    },
    path: url.path,
    queryParameters: parameters.isNotEmpty ? parameters : null,
  );
  String display = newUrl.toString();
  List<String> removed = [r'^///?', r'^www.', r'/$'];
  for (String pattern in removed) {
    display = display.replaceFirst(RegExp(pattern), '');
  }
  return display;
}
