import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/markup/markup.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/topic/topic.dart';
import 'package:e1547/user/user.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

/// Renders a Derpibooru forum post body the way e621 renders DText:
/// links in the theme link color, `>>123p` embeds as post thumbnails,
/// `> ` quotes in a bordered block, `||spoilers||` hidden until tapped.
///
/// Philomena bodies are Markdown-flavoured, not DText, so DText itself
/// cannot render them: mentions are `[text](url)` links, quotes are
/// `> ` lines, image references are `>>123p`, and spoilers are
/// `||text||`. Block parsing and the inline tokenizer below are pure
/// functions mirrored by `tool/philomena_mapping_check.py`.
///
/// Link targets: a forum post mention (`/<forum>/<topic>/post/<id>`)
/// opens that topic, `/images/<id>` opens the post in the app,
/// `/profiles/<name>` opens the user, everything else opens in the
/// browser. A mention opens the topic from its first post; jumping
/// straight to the mentioned post is not implemented.
class PhilomenaMarkup extends StatefulWidget {
  const PhilomenaMarkup({super.key, required this.body});

  final String body;

  @override
  State<PhilomenaMarkup> createState() => _PhilomenaMarkupState();
}

class _PhilomenaMarkupState extends State<PhilomenaMarkup> {
  late List<_PhilomenaBlock> _blocks;
  final List<GestureRecognizer> _recognizers = [];
  final Set<int> _revealedSpoilers = {};
  int _spoilerCount = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _parse();
  }

  @override
  void didUpdateWidget(covariant PhilomenaMarkup oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.body != widget.body) {
      _parse();
    }
  }

  @override
  void dispose() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    super.dispose();
  }

  void _parse() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();
    _revealedSpoilers.clear();
    _spoilerCount = 0;
    _blocks = _parseBlocks(widget.body);
  }

  void _toggleSpoiler(int index) {
    setState(() {
      if (_revealedSpoilers.contains(index)) {
        _revealedSpoilers.remove(index);
      } else {
        _revealedSpoilers.add(index);
      }
    });
  }

  void _openLink(String href) {
    final host = context.read<Client>().host;
    final uri = Uri.tryParse(href);
    final isLocal = href.startsWith('/') || (uri != null && uri.host == host);
    if (isLocal) {
      final postMatch = RegExp(r'/([^/]+)/([^/]+)/post/(\d+)').firstMatch(href);
      if (postMatch != null) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (context) => PhilomenaForumTopicPage(
              topic: PhilomenaForumTopic(
                forum: postMatch.group(1)!,
                slug: postMatch.group(2)!,
                // The mention carries no title, so the page shows
                // the topic slug until its posts load.
                title: postMatch.group(2)!,
                author: '',
                authorId: null,
                postCount: 0,
                viewCount: 0,
                sticky: false,
                locked: false,
                lastRepliedAt: null,
              ),
            ),
          ),
        );
        return;
      }
      final imageMatch = RegExp(r'/images/(\d+)').firstMatch(href);
      if (imageMatch != null) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (context) =>
                PostLoadingPage(int.parse(imageMatch.group(1)!)),
          ),
        );
        return;
      }
      final profileMatch = RegExp(r'/profiles/([^/?#]+)').firstMatch(href);
      if (profileMatch != null) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (context) => UserLoadingPage.name(
              Uri.decodeComponent(profileMatch.group(1)!),
            ),
          ),
        );
        return;
      }
    }
    () async {
      final String absolute = _absoluteUrl(href);
      if (!await openSourceLinkInApp(context, absolute)) {
        await launch(absolute);
      }
    }();
  }

  _PhilomenaToken _linkToken(String display, String href) {
    final recognizer = TapGestureRecognizer()..onTap = () => _openLink(href);
    _recognizers.add(recognizer);
    return _PhilomenaToken(
      kind: _PhilomenaTokenKind.link,
      text: display,
      href: href,
      recognizer: recognizer,
    );
  }

  List<_PhilomenaToken> _parseInline(String text) {
    final tokens = <_PhilomenaToken>[];
    var cursor = 0;
    for (final match in _inlinePattern.allMatches(text)) {
      if (match.start > cursor) {
        tokens.add(
          _PhilomenaToken(
            kind: _PhilomenaTokenKind.text,
            text: text.substring(cursor, match.start),
          ),
        );
      }
      cursor = match.end;
      if (match.group(1) != null) {
        // Markdown image: inline it stays a link to the image.
        final alt = match.group(1)!;
        tokens.add(
          _linkToken(
            alt.isNotEmpty ? alt : 'image',
            _absoluteUrl(match.group(2)!),
          ),
        );
      } else if (match.group(3) != null) {
        tokens.add(_linkToken(match.group(3)!, match.group(4)!));
      } else if (match.group(5) != null) {
        // Image reference: `>>123` links to the image, `>>123p`
        // (and `t`/`s`) previews it when it stands on its own line.
        tokens.add(_linkToken(match.group(0)!, '/images/${match.group(5)!}'));
      } else if (match.group(7) != null) {
        tokens.add(
          _PhilomenaToken(
            kind: _PhilomenaTokenKind.bold,
            text: match.group(7)!,
          ),
        );
      } else if (match.group(8) != null) {
        tokens.add(
          _PhilomenaToken(
            kind: _PhilomenaTokenKind.italic,
            text: match.group(8)!,
          ),
        );
      } else if (match.group(9) != null) {
        final index = _spoilerCount++;
        final recognizer = TapGestureRecognizer()
          ..onTap = () => _toggleSpoiler(index);
        _recognizers.add(recognizer);
        tokens.add(
          _PhilomenaToken(
            kind: _PhilomenaTokenKind.spoiler,
            text: match.group(9)!,
            recognizer: recognizer,
            spoilerIndex: index,
          ),
        );
      } else if (match.group(10) != null) {
        tokens.add(
          _PhilomenaToken(
            kind: _PhilomenaTokenKind.code,
            text: match.group(10)!,
          ),
        );
      } else if (match.group(11) != null) {
        tokens.add(
          _PhilomenaToken(
            kind: _PhilomenaTokenKind.strike,
            text: match.group(11)!,
          ),
        );
      } else if (match.group(12) != null) {
        tokens.add(_linkToken(match.group(12)!, match.group(12)!));
      }
    }
    if (cursor < text.length) {
      tokens.add(
        _PhilomenaToken(
          kind: _PhilomenaTokenKind.text,
          text: text.substring(cursor),
        ),
      );
    }
    return tokens;
  }

  List<_PhilomenaBlock> _parseBlocks(String body) {
    // `\u00a0` is Philomena's blank-line filler; without it every
    // paragraph break would look like a line of its own.
    final lines = body.replaceAll('\u00a0', ' ').split('\n');
    final blocks = <_PhilomenaBlock>[];
    var i = 0;
    while (i < lines.length) {
      final trimmed = lines[i].trim();
      if (trimmed.isEmpty) {
        i++;
        continue;
      }
      if (trimmed == '>' || trimmed.startsWith('> ')) {
        final quoteLines = <String>[];
        while (i < lines.length) {
          final quote = lines[i].trim();
          if (quote == '>') {
            quoteLines.add('');
            i++;
          } else if (quote.startsWith('> ')) {
            quoteLines.add(quote.substring(2));
            i++;
          } else {
            break;
          }
        }
        while (quoteLines.isNotEmpty && quoteLines.last.isEmpty) {
          quoteLines.removeLast();
        }
        blocks.add(_PhilomenaQuote(_parseInline(quoteLines.join('\n'))));
        continue;
      }
      final embed = _embedPattern.firstMatch(trimmed);
      if (embed != null) {
        blocks.add(_PhilomenaEmbed(int.parse(embed.group(1)!)));
        i++;
        continue;
      }
      final image = _imagePattern.firstMatch(trimmed);
      if (image != null) {
        blocks.add(
          _PhilomenaImage(image.group(1)!, _absoluteUrl(image.group(2)!)),
        );
        i++;
        continue;
      }
      final paragraphLines = <String>[];
      while (i < lines.length) {
        final line = lines[i].trim();
        if (line.isEmpty) {
          break;
        }
        if (line == '>' || line.startsWith('> ')) {
          break;
        }
        if (_embedPattern.hasMatch(line)) {
          break;
        }
        if (_imagePattern.hasMatch(line)) {
          break;
        }
        paragraphLines.add(line);
        i++;
      }
      blocks.add(_PhilomenaParagraph(_parseInline(paragraphLines.join(' '))));
    }
    return blocks;
  }

  List<InlineSpan> _spans(List<_PhilomenaToken> tokens) {
    // Links use the same color DText uses for its links.
    final linkStyle = TextStyle(color: Theme.of(context).colorScheme.secondary);
    final baseColor = Theme.of(context).textTheme.bodyMedium?.color;
    return [
      for (final token in tokens)
        switch (token.kind) {
          _PhilomenaTokenKind.text => TextSpan(text: token.text),
          _PhilomenaTokenKind.link => TextSpan(
            text: token.text,
            style: linkStyle,
            recognizer: token.recognizer,
          ),
          _PhilomenaTokenKind.bold => TextSpan(
            text: token.text,
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          _PhilomenaTokenKind.italic => TextSpan(
            text: token.text,
            style: const TextStyle(fontStyle: FontStyle.italic),
          ),
          _PhilomenaTokenKind.code => TextSpan(
            text: token.text,
            style: const TextStyle(fontFamily: 'monospace'),
          ),
          _PhilomenaTokenKind.strike => TextSpan(
            text: token.text,
            style: const TextStyle(decoration: TextDecoration.lineThrough),
          ),
          // Hidden spoilers mirror DText's: transparent text on an
          // opaque block, tap to reveal (and tap again to hide).
          _PhilomenaTokenKind.spoiler => TextSpan(
            text: token.text,
            recognizer: token.recognizer,
            style: TextStyle(
              color: _revealedSpoilers.contains(token.spoilerIndex)
                  ? null
                  : Colors.transparent,
              backgroundColor: _revealedSpoilers.contains(token.spoilerIndex)
                  ? baseColor?.withAlpha(26)
                  : baseColor?.withAlpha(255),
            ),
          ),
        },
    ];
  }

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    for (var i = 0; i < _blocks.length; i++) {
      if (i > 0) {
        children.add(const SizedBox(height: 8));
      }
      final block = _blocks[i];
      if (block is _PhilomenaParagraph) {
        children.add(Text.rich(TextSpan(children: _spans(block.tokens))));
      } else if (block is _PhilomenaQuote) {
        children.add(
          QuoteWrap(child: Text.rich(TextSpan(children: _spans(block.tokens)))),
        );
      } else if (block is _PhilomenaEmbed) {
        children.add(PostThumbnail(id: block.id));
      } else if (block is _PhilomenaImage) {
        children.add(_PhilomenaImagePreview(alt: block.alt, url: block.url));
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }
}

/// Image reference or markdown image standing on its own line.
final _embedPattern = RegExp(r'^>>(\d+)([tsp])?$');
final _imagePattern = RegExp(r'^!\[([^\]]*)\]\(([^)\s]+)\)$');

/// Markdown image, markdown link, image reference, bold, italic,
/// spoiler, inline code, strikethrough, bare URL — in that order,
/// so `![...](...)` wins over `[...](...)` and `**...**` over `*...*`.
final _inlinePattern = RegExp(
  r'!\[([^\]]*)\]\(([^)\s]+)\)'
  r'|\[([^\]]+)\]\(([^)\s]+)\)'
  r'|>>(\d+)([tsp])?'
  r'|\*\*([^*]+)\*\*'
  r'|\*([^*]+)\*'
  r'|\|\|([^|]+)\|\|'
  r'|`([^`]+)`'
  r'|~~~~([^~]+)~~~~'
  r'|(https?://\S+)',
);

String _absoluteUrl(String url) {
  if (url.startsWith('//')) {
    return 'https:$url';
  }
  return url;
}

enum _PhilomenaTokenKind { text, link, bold, italic, spoiler, code, strike }

class _PhilomenaToken {
  const _PhilomenaToken({
    required this.kind,
    required this.text,
    this.href,
    this.recognizer,
    this.spoilerIndex,
  });

  final _PhilomenaTokenKind kind;

  /// Display text (plain text for text/bold/italic/code/strike
  /// tokens, link text for links, hidden text for spoilers).
  final String text;

  /// Link target for link tokens.
  final String? href;

  /// Created once per parse and disposed with the widget; link
  /// tokens open the link, spoiler tokens toggle it.
  final GestureRecognizer? recognizer;

  /// Document-order index of a spoiler token, for reveal state.
  final int? spoilerIndex;
}

abstract class _PhilomenaBlock {}

class _PhilomenaParagraph extends _PhilomenaBlock {
  _PhilomenaParagraph(this.tokens);

  final List<_PhilomenaToken> tokens;
}

class _PhilomenaQuote extends _PhilomenaBlock {
  _PhilomenaQuote(this.tokens);

  final List<_PhilomenaToken> tokens;
}

class _PhilomenaEmbed extends _PhilomenaBlock {
  _PhilomenaEmbed(this.id);

  /// Image id from `>>123p` (the suffix only picks the preview
  /// size on the website; the app shows the post thumbnail).
  final int id;
}

class _PhilomenaImage extends _PhilomenaBlock {
  _PhilomenaImage(this.alt, this.url);

  final String alt;
  final String url;
}

/// A markdown image standing on its own line: the image itself,
/// capped in height, tapping it opens the full image in the browser.
/// A failed load falls back to the alt text as a link.
class _PhilomenaImagePreview extends StatelessWidget {
  const _PhilomenaImagePreview({required this.alt, required this.url});

  final String alt;
  final String url;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => launch(url),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 320),
        child: Image.network(
          url,
          headers: mediaHttpHeaders(url),
          fit: BoxFit.contain,
          errorBuilder: (context, error, stackTrace) => Text(
            alt.isNotEmpty ? alt : url,
            style: TextStyle(color: Theme.of(context).colorScheme.secondary),
          ),
          loadingBuilder: (context, child, loadingProgress) {
            if (loadingProgress == null) {
              return child;
            }
            return const SizedBox(
              height: 120,
              child: Center(child: CircularProgressIndicator()),
            );
          },
        ),
      ),
    );
  }
}
