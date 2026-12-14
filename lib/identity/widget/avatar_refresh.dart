import 'dart:async';

import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/material.dart';

/// §361 background refresh of persisted account avatars.
///
/// Accounts paints the stored avatar instantly; this only
/// re-asks a source when the avatar is missing/never checked,
/// monthly stale, forced after a session save, or refreshed
/// by hand. Bounded concurrency, one in-flight refresh per
/// identity, failures keep the stored avatar/placeholder and
/// still stamp the check so opening Accounts never loops.
class IdentityAvatarRefresh {
  IdentityAvatarRefresh._();

  static final Set<int> _inFlight = {};
  static int _running = 0;
  static final List<Future<void> Function()> _queue = [];

  static void ensure(
    BuildContext context,
    Iterable<Identity> identities, {
    bool force = false,
  }) {
    final AppStorage storage = context.read<AppStorage>();
    final TraitsClient traits = context.read<TraitsClient>();
    final IdentityClient identityClient = context.read<IdentityClient>();
    for (final Identity identity in identities) {
      if (identityIsGuest(identity) || _inFlight.contains(identity.id)) {
        continue;
      }
      _inFlight.add(identity.id);
      _queue.add(
        () => _refresh(
          storage: storage,
          traitsClient: traits,
          identityClient: identityClient,
          identity: identity,
          force: force,
        ),
      );
    }
    _pump();
  }

  static void _pump() {
    while (_running < 3 && _queue.isNotEmpty) {
      final Future<void> Function() job = _queue.removeAt(0);
      _running++;
      unawaited(
        job().whenComplete(() {
          _running--;
          _pump();
        }),
      );
    }
  }

  static Future<void> _refresh({
    required AppStorage storage,
    required TraitsClient traitsClient,
    required IdentityClient identityClient,
    required Identity identity,
    required bool force,
  }) async {
    try {
      final Traits? stored = await traitsClient
          .getOrNull(identity.id)
          .stream
          .first;
      if (!identityAvatarNeedsRefresh(
        identity,
        avatarUrl: stored?.avatar,
        force: force,
      )) {
        return;
      }
      final ValueNotifier<Traits> notifier = ValueNotifier<Traits>(
        stored ??
            Traits(
              id: identity.id,
              userId: null,
              denylist: const [],
              homeTags: '',
              avatar: null,
              perPage: null,
            ),
      );
      final Client client = Client(
        identity: identity,
        traits: notifier,
        storage: storage,
        onHeadersChanged: (headers) {
          unawaited(
            identityClient.persistIdentityHeaderKeys(
              identity.id,
              values: headers,
            ),
          );
        },
      );
      try {
        await client.accounts.pull().timeout(const Duration(seconds: 25));
      } on Object {
        // Offline / expired session / source wall: keep the
        // persisted avatar (or question placeholder); the
        // check stamp below prevents a retry loop.
      } finally {
        client.dispose();
      }
      final String? avatar = notifier.value.avatar;
      if (avatar != null && avatar.trim().isNotEmpty) {
        if (stored == null) {
          await traitsClient.add(
            TraitsRequest(identity: identity.id, avatar: avatar),
          );
        } else if (stored.avatar != avatar) {
          await traitsClient.replace(stored.copyWith(avatar: avatar));
        }
      }
      await identityClient.persistIdentityHeaderKeys(
        identity.id,
        values: {
          identityAvatarCheckedAtHeader: DateTime.now()
              .toUtc()
              .toIso8601String(),
        },
      );
    } on Object {
      // Avatar refresh never blocks or breaks Accounts.
    } finally {
      _inFlight.remove(identity.id);
    }
  }
}
