import 'package:e1547/client/client.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/user/user.dart';
import 'package:flutter/material.dart';

class UserLoadingPage extends StatelessWidget {
  const UserLoadingPage(int this.id, {super.key}) : name = null;

  const UserLoadingPage.name(String this.name, {super.key}) : id = null;

  final int? id;
  final String? name;

  @override
  Widget build(BuildContext context) {
    final users = context.watch<Client>().users;
    final id = this.id;
    final query = id != null
        ? users.useGet(id: id)
        : users.useGetByName(name: name!);
    return QueryBuilder(
      query: query,
      builder: (context, state) => LoadingPage(
        isLoading: state.isLoading || state.isInitial,
        isError: state.isError,
        isEmpty: state.data == null,
        loadingBuilder: (context, child) => Scaffold(
          appBar: AppBar(
            leading: const PageCloseButton(),
            title: Text(id != null ? 'User #$id' : 'User $name'),
          ),
          body: child(context),
        ),
        skeleton: (context) => UserPage(
          user: const UserGhost(),
          summary: id == null ? null : users.partialUserCache.get(id),
        ),
        // Never the raw error (DioException 404 and friends):
        // the adapter's readable message, or a plain retry.
        onError: Text(
          state.error is UnsupportedError
              ? 'Failed to load user\n'
                    '${(state.error! as UnsupportedError).message}'
              : 'Failed to load user. Try again.',
        ),
        onRetry: query.invalidate,
        onEmpty: Text(context.tr('User not found')),
        child: (context) => UserPage(user: state.data!),
      ),
    );
  }
}
