import 'package:e1547/identity/identity.dart';
import 'package:e1547/upload/data/adaptation.dart';
import 'package:e1547/upload/data/content_type.dart';
import 'package:e1547/upload/data/multi.dart';
import 'package:e1547/upload/data/pawpalz.dart';
import 'package:e1547/upload/data/targets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§647 PawPalz preset 18+ furry, host variants', () {
    expect(
      sourcePresets.any((p) => p.name == 'PawPalz' && p.isPawpalz),
      isTrue,
    );
    expect(isPawpalzHost('https://www.pawpalz.us/'), isTrue);
    expect(isPawpalzHost('pawpalzsocial.com'), isTrue);
    expect(sourceCategoryForHost('pawpalz.us'), SourceCategory.furry);
    expect(isNsfwClassifiedSourceHost('pawpalz.us'), isTrue);
    expect(sourceHiddenWhenNsfwOff('pawpalz.us'), isTrue);
  });
  test('§647 panel details validate and round-trip draft', () {
    const d = PawpalzSubmissionDetails(
      type: PawpalzPostType.poll,
      text: 'bark?',
      pollOptions: 'a\nb',
      scope: 'Global',
      sort: 'Newest Posts',
    );
    expect(d.problems.join(' '), contains('18+'));
    expect(d.problems.join(' '), contains('HAR'));
    expect(
      const PawpalzSubmissionDetails(
        type: PawpalzPostType.poll,
      ).problems.join(' '),
      contains('two options'),
    );
    final back = PawpalzSubmissionDetails.fromJsonString(d.toJsonString())!;
    expect(back.type, PawpalzPostType.poll);
    expect(back.pollOptionList, ['a', 'b']);
    final item = const UploadMultiItem(
      fileName: 'a.png',
    ).copyWith(pawpalz: d.toJsonString());
    expect(UploadMultiItem.fromJson(item.toJson()).pawpalz, d.toJsonString());
  });
  test('§647 guards/adaptation honest, nothing wired', () {
    expect(
      uploadTargetGuard(
        Identity(
          id: 647,
          host: 'www.pawpalz.us',
          username: 'okamiarata',
          headers: const {},
        ),
      ).eligible,
      isFalse,
    );
    expect(
      uploadContentTypeBlockReason('pawpalz.us', UploadContentType.artwork),
      contains('HAR'),
    );
    expect(
      uploadMultiBlockReason('pawpalz.us', UploadContentType.artwork),
      contains('HAR'),
    );
    final a = adaptUploadForHost(
      host: 'https://www.pawpalz.us',
      contentType: UploadContentType.artwork,
      rating: 'explicit',
      title: 't',
      description: 'd',
      sources: const [],
      tagText: 'furry',
      anonymous: false,
      thumbnailChosen: true,
    );
    expect(a.wired, isFalse);
    expect(a.ratingLabel, contains('18+'));
  });
}
