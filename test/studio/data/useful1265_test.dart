import 'package:e1547/studio/data/useful_page.dart';
import 'package:e1547/studio/data/useful_seed.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1265: Useful Sites and Useful Pages unified into one
/// list (Okami 2026-12-30 «unifica estas 2»).
void main() {
  UsefulPage row(
    String title,
    UsefulSectionKind kind,
    String section, {
    UsefulAudience audience = UsefulAudience.furry,
  }) => UsefulPage(
    title: title,
    url: 'https://example.org/$title',
    sectionKind: kind,
    sectionName: section,
    audience: audience,
  );

  test('sites and pages show together, resources never mix in', () {
    final List<UsefulPage> all = [
      row('Dir', UsefulSectionKind.sites, 'Directories'),
      row('Wiki', UsefulSectionKind.pages, 'Wiki'),
      row('Tool', UsefulSectionKind.resources, 'Tools'),
    ];
    expect(unifiedUsefulPages(all).map((p) => p.title), ['Dir', 'Wiki']);
  });

  test('one category filter: marked order, extras deduped after', () {
    final List<UsefulPage> all = [
      row('Dir', UsefulSectionKind.sites, 'Directories'),
      row('Conv', UsefulSectionKind.sites, 'Conventions'),
      row('Wiki', UsefulSectionKind.pages, 'Wiki'),
      row('Mine', UsefulSectionKind.pages, 'Zeta'),
    ];
    final List<String> cats = unifiedUsefulCategories(
      all,
      usefulPageSections372,
    );
    expect(cats.first, 'Wiki');
    expect(cats.where((c) => c == 'Conventions'), hasLength(1));
    expect(cats, isNot(contains('Tools')));
    expect(cats.sublist(cats.length - 2), ['Directories', 'Zeta']);
  });

  test('both old names search and export as the unified list', () {
    final UsefulPage site = row('Dir', UsefulSectionKind.sites, 'Directories');
    expect(site.matches('useful sites'), isTrue);
    expect(site.matches('useful pages'), isTrue);
    expect(site.exportSubtitle, startsWith('Useful Pages · Directories'));
    expect(
      row('Tool', UsefulSectionKind.resources, 'Tools').exportSubtitle,
      startsWith('Resources'),
    );
  });

  test('stored sites kind still parses for old rows and imports', () {
    expect(UsefulSectionKind.fromName('sites'), UsefulSectionKind.sites);
    expect(UsefulSectionKind.fromName('useful sites'), UsefulSectionKind.sites);
  });
}
