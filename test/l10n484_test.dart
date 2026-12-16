import 'dart:convert';

import 'package:e1547/shared/data/l10n.dart';
import 'package:e1547/shared/data/pdf_document.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('§484 Spanish interface strings translate', (tester) async {
    late BuildContext captured;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('es'),
        supportedLocales: const [Locale('en'), Locale('es')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Builder(
          builder: (context) {
            captured = context;
            return Text(context.tr('Settings'));
          },
        ),
      ),
    );
    expect(find.text('Ajustes'), findsOneWidget);
    expect(captured.tr('Creator'), 'Creador');
    expect(captured.tr('Collapse menu'), 'Contraer menú');
    expect(captured.tr('Requests'), 'Solicitudes');
    // Unknown / user content falls back untouched.
    expect(captured.tr('Okami Arata'), 'Okami Arata');
    expect(spanishUiStrings.length, greaterThan(1500));
  });

  testWidgets('§484 English stays English', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        supportedLocales: const [Locale('en'), Locale('es')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Builder(builder: (context) => Text(context.tr('Settings'))),
      ),
    );
    expect(find.text('Settings'), findsOneWidget);
  });

  test('§486 styled PDF keeps accents and structure', () async {
    final List<int> pdf = await PdfDocument.build(
      title: 'Diario de Okami',
      subtitle: 'Reflexión',
      body: '# Encabezado\n\nPárrafo con ñ y acentos: canción.\n- punto',
      tags: ['arte'],
    );
    final String text = latin1.decode(pdf);
    expect(text.startsWith('%PDF-1.4'), isTrue);
    expect(text, contains('Diario de Okami'));
    expect(text, contains('Reflexión'));
    expect(text, contains('canción'));
    expect(text, contains('/Helvetica-Bold'));
    expect(text, contains('/WinAnsiEncoding'));
    expect(text, contains('1 / 1'));
  });
}
