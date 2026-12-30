import 'package:e1547/identity/identity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // §1209 (Okami 2026-12-30 13:18 CST): HentaiDB header said
  // Anonymous with no sign-in option. The site has no sign-in
  // (§1038 guest-only), so the header says so; a source with a
  // real sign-in keeps Anonymous, and a username always wins.
  test('guest-only header says Guest (no sign-in)', () {
    expect(
      identitySwitcherLabel(
        const Identity(
          id: 1,
          host: 'https://hentaidb.xyz',
          username: null,
          headers: null,
        ),
      ),
      'HentaiDB · Guest (no sign-in)',
    );
    expect(
      identitySwitcherLabel(
        const Identity(
          id: 2,
          host: 'https://www.pixiv.net',
          username: null,
          headers: null,
        ),
      ),
      'Pixiv · Anonymous',
    );
    expect(
      identitySwitcherLabel(
        const Identity(
          id: 3,
          host: 'https://hentaidb.xyz',
          username: 'someone',
          headers: null,
        ),
      ),
      'HentaiDB · someone',
    );
    expect(sourceGuestOnly('https://hentaidb.xyz'), isTrue);
  });
}
