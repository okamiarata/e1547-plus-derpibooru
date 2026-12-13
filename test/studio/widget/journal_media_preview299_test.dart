import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§299 single-link paragraph previews, sentence link does not', () {
    expect(
      mediaPreviewUrl(const [
        JournalTextSpan(text: 'PDF', url: 'https://example.com/a.pdf'),
      ]),
      'https://example.com/a.pdf',
    );
    expect(
      mediaPreviewUrl(const [
        JournalTextSpan(text: 'Video', url: 'https://example.com/a.mp4'),
      ]),
      'https://example.com/a.mp4',
    );
    expect(
      mediaPreviewUrl(const [
        JournalTextSpan(
          text: 'Video',
          url: 'https://www.youtube.com/watch?v=abc123',
        ),
      ]),
      'https://www.youtube.com/watch?v=abc123',
    );
    // Link inside a sentence stays inline.
    expect(
      mediaPreviewUrl(const [
        JournalTextSpan(text: 'mira '),
        JournalTextSpan(text: 'este video', url: 'https://example.com/a.mp4'),
        JournalTextSpan(text: ' luego'),
      ]),
      isNull,
    );
    // A plain web link alone is not a media preview.
    expect(
      mediaPreviewUrl(const [
        JournalTextSpan(text: 'sitio', url: 'https://example.com/'),
      ]),
      isNull,
    );
    // Paragraph splitting keeps links per paragraph.
    final List<List<JournalTextSpan>> paragraphs = splitSpanParagraphs(const [
      JournalTextSpan(text: 'hola\n'),
      JournalTextSpan(text: 'PDF', url: 'https://example.com/a.pdf'),
      JournalTextSpan(text: '\nVideo', url: 'https://example.com/a.mp4'),
    ]);
    expect(paragraphs.length, 3);
    expect(mediaPreviewUrl(paragraphs[0]), isNull);
    expect(mediaPreviewUrl(paragraphs[1]), 'https://example.com/a.pdf');
    expect(mediaPreviewUrl(paragraphs[2]), 'https://example.com/a.mp4');
  });

  testWidgets('§299 PDF and video links render preview cards', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: LinkedJournalTextWithMediaPreviews(
              spans: [
                JournalTextSpan(text: 'PDF', url: 'https://example.com/a.pdf'),
                JournalTextSpan(text: '\n'),
                JournalTextSpan(
                  text: 'Video',
                  url: 'https://example.com/a.mp4',
                ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.byIcon(Icons.picture_as_pdf), findsOneWidget);
    expect(find.byIcon(Icons.play_arrow), findsOneWidget);
    expect(find.text('PDF · example.com'), findsOneWidget);
    expect(find.text('Video · example.com'), findsOneWidget);
  });
}
