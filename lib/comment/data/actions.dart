import 'package:e1547/client/client.dart';
import 'package:e1547/comment/comment.dart';
import 'package:e1547/markup/markup.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

Future<bool> replyComment({
  required BuildContext context,
  required Comment comment,
}) {
  String body = comment.body;
  body = body
      .replaceFirstMapped(
        RegExp(
          r'\[quote\]"[\S\s]*?":/user(s|/show)/\d* said:[\S\s]*?\[/quote\]',
        ),
        (match) => '',
      )
      .trim();
  if (isPhilomenaHost(context.read<Client>().host)) {
    // Philomena comments quote with `> ` lines, not e621's
    // `[quote]...[/quote]` DText block.
    body = body
        .trim()
        .split('\n')
        .map((line) => line.isEmpty ? '>' : '> $line')
        .join('\n');
    body = '$body\n\n';
  } else {
    body =
        '[quote]"${comment.creatorName}":/users/${comment.creatorId} said:\n$body[/quote]\n';
  }
  return writeComment(context: context, postId: comment.postId, text: body);
}

Future<bool> editComment({
  required BuildContext context,
  required Comment comment,
}) => writeComment(postId: comment.postId, context: context, comment: comment);

Future<bool> writeComment({
  required BuildContext context,
  required int postId,
  String? text,
  Comment? comment,
}) async {
  final Client client = context.read<Client>();
  // On Philomena hosts posting runs through the website session
  // (the JSON API has no comment endpoints): stop here with a
  // pointer instead of opening an editor whose submit would fail.
  if (isPhilomenaHost(client.host) &&
      !hasPhilomenaWebSession(client.identity.headers)) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          context.tr(
            'Posting a comment needs a website session: open this account, tap Edit, then "Website session", and sign in on the website.',
          ),
        ),
      ),
    );
    return false;
  }
  bool sent = false;
  await Navigator.of(context).push(
    MaterialPageRoute(
      builder: (context) => DTextEditor(
        title: Text('#$postId comment'),
        content: text ?? (comment?.body),
        onSubmitted: (text) async {
          final messenger = ScaffoldMessenger.of(context);
          final client = context.read<Client>();
          if (text.isNotEmpty) {
            final mutation = comment == null
                ? client.comments.useCreate(postId: postId)
                : client.comments.useUpdate(id: comment.id, postId: postId);
            final result = await mutation.mutate(text);
            if (result.isError) {
              // The website-write helper's own wording (session
              // expired, rate limit) already tells the user what to
              // do; surface it instead of the generic failure.
              final Object? error = result.error;
              if (error is UnsupportedError) {
                return '${error.message}';
              }
              return 'Failed to send comment!';
            }
            sent = true;
            messenger.showSnackBar(
              SnackBar(
                duration: Duration(seconds: 1),
                content: Text(context.tr('Comment sent!')),
              ),
            );
          }
          return null;
        },
        onClosed: Navigator.of(context).maybePop,
      ),
    ),
  );
  return sent;
}

extension Transitioning on Comment {
  String get hero => getCommentHero(id);
}

String getCommentHero(int id) => 'comment_$id';
