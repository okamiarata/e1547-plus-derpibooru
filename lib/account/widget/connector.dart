import 'dart:async';

import 'package:e1547/account/account.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_sub/flutter_sub.dart';

class AccountConnector extends StatelessWidget {
  const AccountConnector({
    super.key,
    required this.child,
    required this.navigatorKey,
  });

  final Widget child;
  final GlobalKey<NavigatorState> navigatorKey;

  @override
  Widget build(BuildContext context) {
    final client = context.watch<Client>();
    return AvailabilityCheck(
      // Remount (and re-probe, deferred) when the active source
      // changes; without the key the state survived switches and
      // the new host was never probed.
      key: ValueKey('availability-${client.identity.id}-${client.host}'),
      navigatorKey: navigatorKey,
      child: SubEffect(
        effect: () {
          // Defer the account pull (avatar/denylist) behind the
          // first post page: it fired a search + profile request
          // in the same burst as the probe and home load.
          final Timer timer = Timer(
            const Duration(milliseconds: 2500),
            () => client.accounts.pull().ignore(),
          );
          return timer.cancel;
        },
        keys: [client],
        child: SubValueListener(
          listenable: client.traits,
          listener: (traits) => client.accounts.push(traits: traits),
          builder: (context, _) => child,
        ),
      ),
    );
  }
}
