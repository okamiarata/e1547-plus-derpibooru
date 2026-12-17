import 'package:e1547/identity/identity.dart';
import 'package:e1547/upload/upload.dart';
import 'package:flutter_test/flutter_test.dart';

Identity flistIdentity() =>
    Identity(id: 645, host: 'www.f-list.net', username: 'okamiarata', headers: const {});

void main() {
  group('§645 F-List character fields', () {
    test('capture field lists and kink categories', () {
      expect(
        fListContactSites,
        containsAll([
          'DeviantArt',
          'Furaffinity',
          'Inkbunny',
          'Discord',
          'Telegram Username',
          'XMPP (Jabber)',
        ]),
      );
      expect(fListContactSites.length, 26);
      expect(
        fListSexualDetailFields,
        containsAll(['Dom/Sub Role', 'Measurements']),
      );
      expect(
        fListGeneralDetailFields,
        containsAll(['Species', 'Gender', 'Age', 'Apparent Age']),
      );
      expect(fListRpingPreferenceFields, contains('Currently looking for'));
      expect(fListKinkCategories.first, 'General Kinks');
      expect(fListKinkCategories.last, 'Watersports & Scat');
      expect(fListKinkCategories, contains('Age Related'));
      expect(fListAvatarSize, 100);
    });

    test('settings defaults public + timezone', () {
      const FListSubmissionDetails d = FListSubmissionDetails(name: 'Loona');
      expect(d.isPublic, isTrue);
      expect(d.showTimezone, isTrue);
      expect(d.unbookmarkable, isFalse);
      expect(d.guestbook, isFalse);
      expect(d.problems.join(' '), contains('not wired'));
      expect(d.isHardBlocked, isFalse);
    });

    test('images 50 PNG/JPG/GIF under 8MB under 8000', () {
      expect(
        validateFListCharacterImages([
          (fileName: 'a.png', fileSize: 1024, width: 800, height: 600),
        ]),
        isNull,
      );
      expect(
        validateFListCharacterImages([
          for (int i = 0; i < 51; i++)
            (fileName: '$i.jpg', fileSize: 1, width: null, height: null),
        ]),
        contains('50'),
      );
      expect(
        validateFListCharacterImages([
          (fileName: 'a.webp', fileSize: 1, width: null, height: null),
        ]),
        contains('PNG/JPG/GIF'),
      );
      expect(
        validateFListCharacterImages([
          (
            fileName: 'a.gif',
            fileSize: 8 * 1024 * 1024,
            width: null,
            height: null,
          ),
        ]),
        contains('less than 8 MB'),
      );
      expect(
        validateFListCharacterImages([
          (fileName: 'a.png', fileSize: 1, width: 8000, height: 10),
        ]),
        contains('8000'),
      );
    });

    test('custom kinks cap 500 and images cap in problems', () {
      final FListSubmissionDetails d = FListSubmissionDetails(
        name: 'Loona',
        images: [for (int i = 0; i < 51; i++) '$i.png'].join('\n'),
        customKinks: [for (int i = 0; i < 501; i++) 'kink $i'].join('\n'),
      );
      expect(d.problems.join(' '), contains('50 character images'));
      expect(d.problems.join(' '), contains('500'));
    });
  });

  group('§645 hard minor block, no unlock', () {
    test('age and apparent age under 18 block', () {
      for (final Map<String, String> general in [
        {'Age': '17'},
        {'Apparent Age': '16'},
        {'Age': 'underage'},
        {'Apparent Age': '12yo'},
      ]) {
        final FListSubmissionDetails d = FListSubmissionDetails(
          name: 'Loona',
          generalDetails: general,
        );
        expect(d.isHardBlocked, isTrue, reason: '$general');
        expect(d.problems.first, contains('cannot be unlocked'));
      }
    });

    test('adult ages pass', () {
      const FListSubmissionDetails d = FListSubmissionDetails(
        name: 'Loona',
        generalDetails: {'Age': '25', 'Apparent Age': 'adult'},
      );
      expect(d.isHardBlocked, isFalse);
    });

    test('minor signal in kinks/custom/description blocks', () {
      for (final FListSubmissionDetails d in [
        const FListSubmissionDetails(
          name: 'Loona',
          kinks: 'Age Related: underage',
        ),
        const FListSubmissionDetails(name: 'Loona', customKinks: 'loli'),
        const FListSubmissionDetails(
          name: 'Loona',
          description: 'a minor character',
        ),
      ]) {
        expect(d.isHardBlocked, isTrue);
      }
    });
  });

  group('§645 integration', () {
    test('guard/content/multi/adaptation honest not wired', () {
      final Identity identity = flistIdentity();
      expect(uploadTargetGuard(identity).reason, contains('create-character'));
      expect(
        uploadContentTypeBlockReason(identity.host, UploadContentType.artwork),
        contains('F-List panel'),
      );
      expect(
        uploadMultiBlockReason(identity.host, UploadContentType.artwork),
        contains('50'),
      );
      final UploadAdaptation adaptation = adaptUploadForHost(
        host: identity.host,
        rating: 'explicit',
        title: 'Loona',
        description: 'desc',
        tagText: 'wolf',
        sources: const [],
        anonymous: false,
        contentType: UploadContentType.artwork,
        thumbnailChosen: false,
      );
      expect(adaptation.wired, isFalse);
      expect(adaptation.ratingLabel, 'Adult');
      expect(adaptation.categoryLabel, 'Character');
      expect(adaptation.notes.join(' '), contains('hard-blocked'));
    });

    test('draft JSON round trip via multi item', () {
      const FListSubmissionDetails d = FListSubmissionDetails(
        name: 'Loona OwO',
        description: '[b]hi[/b]',
        avatar: 'avatar.png',
        guestbook: true,
        moderateGuestbook: true,
        showInCharacterList: true,
        characterList: 'New List',
        images: 'a.png\nb.jpg',
        contactSites: {'Furaffinity': 'creepygamertip'},
        sexualDetails: {'Dom/Sub Role': 'Switch'},
        generalDetails: {'Species': 'wolf', 'Age': '25'},
        rpingPreferences: {'Language preference': 'Spanish'},
        kinks: 'General Kinks: cuddling',
        customKinks: 'custom one',
      );
      final UploadMultiItem item = UploadMultiItem(
        fileName: 'a.png',
        flist: d.toJsonString(),
      );
      final UploadMultiItem back = UploadMultiItem.fromJson(item.toJson());
      final FListSubmissionDetails? restored =
          FListSubmissionDetails.fromJsonString(back.flist);
      expect(restored?.name, 'Loona OwO');
      expect(restored?.contactSites['Furaffinity'], 'creepygamertip');
      expect(restored?.generalDetails['Age'], '25');
      expect(restored?.imageList, ['a.png', 'b.jpg']);
      expect(restored?.moderateGuestbook, isTrue);
    });
  });
}
