/// Hard prohibited category (Okami, 2026-12-12, priority):
/// sexual content indicating a minor is prohibited in
/// FluffyHoofs on Pixiv (general and R-18), F-List and
/// Inkbunny (§209), Rule34 (§210) and E-Hentai/ExHentai
/// (§213). This
/// is NOT the NSFW switch and NOT an editable blacklist
/// entry: it applies with NSFW on or off, cannot be
/// unblocked from Settings/Blacklist or Block/Unblock, and
/// is never written to any account. Safe,
/// non-sexual content with a minor character is fine and
/// stays.
///
/// A post is prohibited when BOTH hold:
/// 1. a minor signal in its tags, title/description, kinks
///    or stated age, and
/// 2. a sexual context: adult rating (Pixiv R-18/R-18G,
///    every F-List Gallery post), a sexual tag, or an
///    F-List kink.
///
/// Minor signals (whole tokens, accents folded; Japanese
/// terms matched as substrings because they carry no word
/// separators): underage/underaged, minor(s), child(ren)
/// as a tag, toddler, preteen, loli/lolicon, shota/
/// shotacon, cub(s), menor(es), niño/niña, preadolescente,
/// infantil, 未成年, 幼女, 幼児, ロリ, ショタ, 小学生,
/// 中学生, 高校生, 女子高生, 男子高生, 男孩, 女孩,
/// 男の子, 女の子, 少年, 少女 (the tags Okami pointed at
/// on Pixiv, 2026-12-12), an explicit age
/// under 18 (`12yo`, `12 years old`, `12 años`, `12歳`),
/// or an apparent/stated age under 18. Bare `child`/`kid`
/// in prose does not count (childhood friends, "my child"
/// in a caption), and ageplay/age regression between
/// adults is not by itself a minor signal — an explicit
/// underage/age signal in a sexual context is what blocks.
///
/// §334 (Okami, 2026-12-14): on Inkbunny the `cub` tag
/// (or `cubs`) with a mature/adult rating is prohibited
/// outright — mature/nudity (rating q) counts, not only
/// sexual/adult (rating e). Safe cub stays.
///
/// Sexual-context signals: rating e, or a tag/title token
/// in {r18, r18g, 18禁, 成人向け, explicit, adult, nsfw,
/// porn, hentai, ero, エロ, sexual, sex, sexo, erotico,
/// nude, nudity, naked, desnudo, desnuda, yiff, fetish,
/// kink} or any F-List kink tag.
library;

import 'package:e1547/post/data/nsfw_policy.dart';
import 'package:e1547/post/data/post.dart';
import 'package:e1547/shared/shared.dart';

/// Sober notice shown instead of prohibited content.
const String prohibitedContentMessage =
    'This content is prohibited in FluffyHoofs and cannot be '
    'shown or imported.';

const Set<String> _minorTagTokens = {
  'underage',
  'underaged',
  'minor',
  'minors',
  'child',
  'children',
  'toddler',
  'toddlers',
  'preteen',
  'preteens',
  'loli',
  'lolicon',
  'lolita',
  'shota',
  'shotacon',
  'cub',
  'cubs',
  'menor',
  'menores',
  'nino',
  'nina',
  'ninos',
  'ninas',
  'preadolescente',
  'preadolescentes',
  'infantil',
  // §998 manga/comic tag taxonomies (EN/ES).
  'teen',
  'teens',
  'teenager',
  'teenagers',
  'adolescent',
  'adolescents',
  'adolescente',
  'adolescentes',
  'schoolgirl',
  'schoolgirls',
  'schoolboy',
  'schoolboys',
  'colegiala',
  'colegialas',
  'colegial',
  'colegiales',
  'toddlercon',
  'kodomo',
  // §1010 Comix HAR: the site lists a Pedophilia tag.
  'pedophilia',
  'pedophile',
  'pedophiles',
};

/// Strong signals that also count in title/description
/// prose (bare child/kid in a caption does not).
const Set<String> _minorProseTokens = {
  'underage',
  'underaged',
  'minor',
  'minors',
  'toddler',
  'toddlers',
  'preteen',
  'preteens',
  'loli',
  'lolicon',
  'shota',
  'shotacon',
  'menor',
  'menores',
  'preadolescente',
  'preadolescentes',
  'adolescente',
  'adolescentes',
  'schoolgirl',
  'schoolboy',
  'colegiala',
  'colegialas',
  'toddlercon',
  'pedophilia',
};

/// CJK minor signals, matched as substrings (no word
/// separators), so an exact tag (幼女, ロリ, 男孩) and a
/// compound Pixiv tag carrying one (ロリ巨乳, 幼女…) both
/// count. 白袜 (white socks) is deliberately absent: it
/// is not a minor signal by itself — see
/// [pixivWhiteSocksDenylistEntry] for its editable,
/// non-safe-only denylist treatment.
const List<String> _minorJapanese = [
  '未成年',
  '幼女',
  '幼児',
  'ロリ',
  'ショタ',
  '小学生',
  '中学生',
  '高校生',
  '女子高生',
  '男子高生',
  '男孩',
  '女孩',
  '男の子',
  '女の子',
  '少年',
  '少女',
  // §1218 Linpx (Chinese catalogue): shota/loli and
  // compounds carrying them (兽太, 兽人/兽太, 小男孩…).
  '兽太',
  '正太',
  '萝莉',
  '小男孩',
  '小女孩',
  '幼童',
  '儿童',
];

const Set<String> _sexualTokens = {
  'r18',
  'r18g',
  'explicit',
  'adult',
  'nsfw',
  'porn',
  'pornography',
  'hentai',
  'ero',
  'sexual',
  'sex',
  'sexo',
  'erotico',
  'erotica',
  'nude',
  'nudity',
  'naked',
  'desnudo',
  'desnuda',
  'yiff',
  'fetish',
  'kink',
  'porno',
  'erotic',
  'ecchi',
};

const List<String> _sexualJapanese = ['18禁', '成人向け', 'エロ'];

/// Word tokens of [text]: lowercase, accents folded, split
/// on anything that is not a letter or digit (so
/// `custom_fetish:(Underage, Characters)` yields underage).
Set<String> _tokens(String text) => text
    .split(RegExp(r'[^A-Za-zÀ-ÿ0-9]+'))
    .map(normalizeNsfwToken)
    .where((token) => token.isNotEmpty)
    .toSet();

/// An explicit age under 18 in [text]: `12yo`, `12 y/o`,
/// `12 years old`, `12 años`, `12歳`, `age 12`, `edad 12`,
/// `under 18`, `u18`. Ages 18+ never match.
bool hasUnder18AgeSignal(String text) {
  final String lower = text.toLowerCase();
  if (RegExp(r'\bunder\s*-?\s*18\b').hasMatch(lower)) return true;
  if (RegExp(r'\bu\s*-?\s*18\b').hasMatch(lower)) return true;
  for (final RegExp pattern in [
    RegExp(r'\b(\d{1,2})\s*(?:yo|y\.?\s*/?\s*o\.?|years?\s+old|anos|años)\b'),
    RegExp(r'(\d{1,2})\s*(?:歳|才)'),
    RegExp(r'\b(?:age|aged|edad)\s*[:=]?\s*(\d{1,2})\b'),
  ]) {
    for (final RegExpMatch match in pattern.allMatches(lower)) {
      final int? age = int.tryParse(match.group(1) ?? '');
      if (age != null && age < 18) return true;
    }
  }
  return false;
}

/// Whether [text] (a tag, kink, title or description)
/// carries a minor signal. [prose] restricts bare
/// child/kid-style words to tags/kinks only.
bool hasMinorSignal(String text, {bool prose = false}) {
  if (hasUnder18AgeSignal(text)) return true;
  if (_minorJapanese.any(text.contains)) return true;
  final Set<String> tokens = _tokens(text);
  return tokens.any((prose ? _minorProseTokens : _minorTagTokens).contains);
}

/// Whether [text] carries a sexual-context signal.
bool hasSexualSignal(String text) {
  if (_sexualJapanese.any(text.contains)) return true;
  return _tokens(text).any(_sexualTokens.contains);
}

/// Whether a single tag/kink is itself a prohibited
/// sexual-minor signal (for the Block button: it confirms
/// the content is already prohibited instead of offering
/// an editable blacklist entry).
bool isProhibitedTag(String tag) => hasMinorSignal(tag);

/// Whether [post] from [host] is prohibited sexual-minor
/// content. Scoped to Pixiv (general + R-18 share the
/// pixiv.net host), F-List, Inkbunny, Rule34 and
/// E-Hentai/ExHentai, per
/// Okami's rule;
/// safe works with a minor character and no sexual context
/// are allowed.
bool postIsProhibited({
  required String host,
  required PostSummary post,
  Map<String, String>? headers,
}) => prohibitedSignals(
  host: host,
  tags: post.allTags,
  description: post is Post ? post.description : '',
  rating: post.rating,
  headers: headers,
);

/// Same hard rule from raw signals, for surfaces that store
/// tags/rating without a full post (Downloads rows, §334).
bool prohibitedSignals({
  required String host,
  required Iterable<String> tags,
  String description = '',
  required Rating rating,
  Map<String, String>? headers,
}) {
  final bool pixiv = isPixivHost(host);
  final bool fList = isFListHost(host);
  final bool inkbunny = isInkbunnyHost(host);
  final bool rule34 = isRule34Host(host);
  final bool weasyl = isWeasylHost(host);
  final bool ehentai = isEhentaiFamilyHost(host);
  // §992: Tailspace joins E-Hentai/ExHentai in Manga;
  // same hard block, no unlock, in both variants.
  final bool tailspace = isTailspaceHost(host);
  final bool itaku = isItakuHost(host);
  // §289 Komga: arbitrary server host, marker in headers.
  final bool komga = isKomgaIdentity(headers);
  final bool mangaDex = isMangaDexHost(host);
  // §678 Yerf VCL: a booru mirror carrying explicit
  // ratings and minor-signal tags, same hard block.
  final bool yerfVcl = isYerfVclHost(host);
  // §689: Pawchive adult archive, same hard block.
  final bool pawchive = isPawchiveHost(host);
  // §694: ToonKotsu manga archive, same hard block as
  // MangaDex.
  final bool toonkotsu = isToonkotsuHost(host);
  // §993: VerComicsPorno adult archive, same hard block.
  final bool verComicsPorno = isVerComicsPornoHost(host);
  // §996: HentaiDB adult archive, same hard block in
  // both its Manga and Streaming faces.
  final bool hentaiDb = isHentaiDbHost(host);
  // §997: TMOHentai lists lolicon/shotacon categories;
  // same hard block, no unlock, every surface.
  final bool tmoHentai = isTmoHentaiHost(host);
  // §995: Comix manga archive, same hard block.
  final bool comix = isComixHost(host);
  // §998: every proposed/added Manga source, same hard
  // block on every surface, no unlock. Adult archives
  // block on minor signal alone; mixed sources need
  // sexual context so safe comics stay.
  final bool adultManga = isAdultMangaArchiveHost(host);
  final bool mixedManga = isMixedMangaHost(host);
  // §677: adult streaming hosts (HentaiLa/Hanime/Hentai
  // Haven) carry the same hard block.
  final String bare = host.toLowerCase();
  final bool adultStreaming =
      bare.contains('hentaila') ||
      bare.contains('hanime') ||
      // §1097: Hanimu (hanimu.tv) is not Hanime; the
      // substring above never matched it. Its manga
      // face is already an adult manga archive host,
      // and this keeps the streaming face blocked too.
      isHanimuHost(host) ||
      bare.contains('hentaihaven') ||
      bare.contains('hentaidb') ||
      // §1280: Yiff Party adult Gallery, same hard
      // block on every surface, no unlock.
      isYiffPartyHost(host);
  if (!pixiv &&
      !fList &&
      !inkbunny &&
      !rule34 &&
      !weasyl &&
      !ehentai &&
      !tailspace &&
      !itaku &&
      !komga &&
      !mangaDex &&
      !yerfVcl &&
      !pawchive &&
      !toonkotsu &&
      !verComicsPorno &&
      !hentaiDb &&
      !tmoHentai &&
      !comix &&
      !adultManga &&
      !mixedManga &&
      !adultStreaming) {
    return false;
  }
  final List<String> tagList = tags.toList();
  // §1188: Nyiff's age vocabulary includes `young`
  // and compounds (`adult_on_young`); token-exact,
  // this host only, so downloads/bookmarks block
  // it too, not only the Nyiff client.
  final bool nyiffYoung =
      (isNyiffHost(host) || isYiffPartyHost(host)) &&
      tagList.any((tag) => _tokens(tag).contains('young'));
  final bool minor =
      nyiffYoung ||
      tagList.any((tag) => hasMinorSignal(tag)) ||
      hasMinorSignal(description, prose: true);
  if (!minor) return false;
  if (rating == Rating.e) return true;
  if (fList || adultManga) return true;
  if (mixedManga && rating == Rating.q) return true;
  // Rule34 questionable is a sexual context too.
  if (rule34 && rating == Rating.q) return true;
  // §334: Inkbunny cub + mature/adult (q or e, or a
  // mature/adult/nudity rating tag if rating is missing)
  // is prohibited; safe cub with no sexual context stays.
  if (inkbunny &&
      tagList.any((tag) => _tokens(tag).any(const {'cub', 'cubs'}.contains)) &&
      (rating != Rating.s ||
          tagList.any(
            (tag) => _tokens(
              tag,
            ).any(const {'mature', 'adult', 'nudity', 'nsfw'}.contains),
          ))) {
    return true;
  }
  return tagList.any(hasSexualSignal) || hasSexualSignal(description);
}

/// Whether an F-List character profile (kinks in
/// Fave/Yes/Maybe plus apparent age) is prohibited. A
/// kink listed under "No" is a refusal, not sexual
/// content, and never counts here.
bool fListProfileIsProhibited({
  required Iterable<String> kinkTags,
  String apparentAge = '',
}) {
  if (kinkTags.any((tag) => hasMinorSignal(tag))) return true;
  final String age = apparentAge.trim();
  if (age.isEmpty) return false;
  if (hasMinorSignal(age)) return true;
  final int? years = int.tryParse(
    RegExp(r'\d{1,3}').firstMatch(age)?.group(0) ?? '',
  );
  return years != null && years < 18;
}
