import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/traits/traits.dart';
import 'package:flutter/foundation.dart';

class ClientConfig {
  ClientConfig({
    required this.identity,
    required this.traits,
    required this.storage,
    this.onHeadersChanged,
  });

  final Identity identity;
  final ValueNotifier<Traits> traits;
  final AppStorage storage;

  /// Called with the identity's full new headers map when a response
  /// rotates stored cookies (Philomena website session); the caller
  /// persists them by updating the identity.
  final void Function(Map<String, String> headers)? onHeadersChanged;
}

const String _e621Host = 'https://e621.net';
const String _e926Host = 'https://e926.net';

class ClientFactory {
  Client create(ClientConfig config) => Client(
    identity: config.identity,
    traits: config.traits,
    storage: config.storage,
    onHeadersChanged: config.onHeadersChanged,
  );

  IdentityRequest createDefaultIdentity() {
    return const IdentityRequest(host: _e926Host);
  }

  TraitsRequest createDefaultTraits(Identity identity) {
    // Philomena hosts get the same popular-posts home as e621
    // (`score:>=20` -> `score.gte:20`, verified live). New accounts
    // only: accounts already created keep their stored traits, so
    // the search layer also turns an empty query into `*`.
    if (isPhilomenaHost(identity.host)) {
      return TraitsRequest(identity: identity.id, homeTags: 'score:>=20');
    }
    return switch (normalizeHostUrl(identity.host)) {
      _e621Host || _e926Host => TraitsRequest(
        identity: identity.id,
        denylist: ['young -rating:s', 'gore', 'scat', 'watersports'],
        homeTags: 'score:>=20',
      ),
      _ => TraitsRequest(identity: identity.id),
    };
  }

  String? registrationUrl(String host) {
    if (isPhilomenaHost(host)) {
      // Derpibooru sign-up; verified live (200).
      return '${normalizeHostUrl(host)}/registrations/new';
    }
    return switch (normalizeHostUrl(host)) {
      _e621Host || _e926Host => '$host/users/new',
      _ => null,
    };
  }

  String? apiKeysUrl(String host) {
    if (isPhilomenaHost(host)) {
      // The API key (authentication token) lives in the account
      // settings on the website; verified live (200).
      return '${normalizeHostUrl(host)}/registrations/edit';
    }
    return switch (normalizeHostUrl(host)) {
      _e621Host || _e926Host => '$host/api_keys',
      _ => null,
    };
  }

  String? unsafeHostUrl(String host) {
    return switch (normalizeHostUrl(host)) {
      _e926Host => _e621Host,
      _ => null,
    };
  }
}
