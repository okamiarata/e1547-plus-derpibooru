import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

/// Route scope for a pushed post page. [client] is the source
/// identity the post/pool belongs to: a route pushed from a
/// cross-source surface (New Comics, a pool reader opened for
/// another identity) must keep querying that identity, not fall
/// back to the globally active source across the route
/// boundary — that fallback queried the pool's post ids on the
/// wrong host and reported them unavailable.
class PostRouteScope extends StatelessWidget {
  const PostRouteScope({
    super.key,
    required this.params,
    required this.filter,
    required this.child,
    this.client,
  });

  final PostParamsController? params;
  final PostFilter? filter;
  final Client? client;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    Widget result = child;
    final filter = this.filter;
    if (filter != null) {
      result = FilterControllerProvider<PostFilter, Post>.value(
        value: filter,
        child: result,
      );
    }
    final params = this.params;
    if (params != null) {
      result = ChangeNotifierProvider<PostParamsController>.value(
        value: params,
        child: result,
      );
    }
    final client = this.client;
    if (client != null) {
      result = Provider<Client>.value(value: client, child: result);
    }
    return result;
  }
}

/// Wraps a pushed route in the [Client] of the current context,
/// preserving a cross-source identity across the route
/// boundary. Use for every post/pool/user/comments route pushed
/// from a surface that may not be the active source.
Widget preserveClientRoute(BuildContext context, Widget child) {
  final Client? client = context.read<Client?>();
  return client == null
      ? child
      : Provider<Client>.value(value: client, child: child);
}
