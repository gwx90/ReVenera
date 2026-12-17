import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

part 'follow_pair.dart';
part 'private_follow.dart';

typedef FollowNotificationState = ({
  bool enabled,
  bool allowed,
  bool configured,
  bool paired,
  bool scanned,
  bool incompatible,
  bool server,
  bool poll,
  bool removing,
  String endpoint,
});

/// The default build does not need a relay or a Firebase registration.
class FollowNotifications {
  FollowNotifications({
    this.channel = const MethodChannel('revenera/follow_notifications'),
    this.relayUrl = const String.fromEnvironment('REVENERA_FCM_RELAY'),
    this.post = FollowPair.post,
    this.send = _sendToRelay,
  });

  static final instance = FollowNotifications();
  final MethodChannel channel;
  final String relayUrl;
  bool _paired = false;
  String? _installation;
  String? get installation => _installation;
  final Future<Map?> Function(FollowPair, String, Map<String, Object>) post;

  Future<Map?> _pairing() async {
    try {
      return await channel
          .invokeMethod<Map>('pairing')
          .timeout(const Duration(seconds: 5));
    } on MissingPluginException {
      return null;
    }
  }

  Future<bool> consumeRemote() async =>
      await _call<bool>('consumeRemote') ?? false;

  final Future<bool> Function(Uri, String, String) send;

  Uri? get _endpoint {
    final uri = Uri.tryParse(relayUrl);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      return null;
    }
    return uri;
  }

  Future<T?> _call<T>(String method, [Object? arguments]) async {
    try {
      final result = channel.invokeMethod<T>(method, arguments);
      // A runtime permission prompt may stay open while the user decides.
      return await (method == 'setEnabled' || method == 'scanServer' ||
              method == 'importFcmPair'
          ? result
          : result.timeout(const Duration(seconds: 12)));
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    } on TimeoutException {
      return null;
    }
  }

  Future<FollowNotificationState> status() async {
    final data = await _call<Map>('status');
    return (
      enabled: data?['enabled'] == true,
      allowed: data?['allowed'] == true,
      configured: data?['configured'] == true && _endpoint != null,
      paired: data?['paired'] == true,
      scanned: data?['scanned'] == true,
      incompatible: data?['incompatible'] == true,
      server: data?['server'] == true,
      poll: data?['poll'] == true,
      removing: data?['removing'] == true,
      endpoint: data?['endpoint'] as String? ?? '',
    );
  }

  Future<void> schedule(bool hasFolder) async {
    await _call<void>('schedule', hasFolder);
  }

  Future<String?> scanServer() => _call<String>('scanServer');

  Future<bool> savePair(
    FollowInvite invite, {
    Future<bool> Function(String project)? confirmClient,
  }) async {
    if ((await status()).paired) return false;
    final credentials = await invite.redeem();
    if (credentials['transport'] == 'fcm' && confirmClient != null) {
      if (!await confirmClient(credentials['project']!)) return false;
      // Native Android reads only the selected document. The server never
      // supplies a Firebase API key and never receives the client's file.
      if (await _call<bool>('importFcmPair', credentials) != true) {
        throw const FollowProjectMismatch();
      }
      return true;
    }
    if (credentials['transport'] == 'fcm' &&
        await _call<bool>('matchesProject', credentials['project']) != true) {
      throw const FollowProjectMismatch();
    }
    return await _call<bool>('savePair', credentials) ?? false;
  }

  Future<bool> useServer(bool value) async =>
      await _call<bool>('serverMode', value) ?? false;

  Future<bool> forgetPair() async => await _call<bool>('forgetPair') ?? false;

  Future<bool> setEnabled(bool enabled) async =>
      await _call<bool>('setEnabled', enabled) ?? false;

  Future<String?> fingerprint() => _call<String>('fingerprint');

  void listenForOpens(Future<void> Function()? open) {
    channel.setMethodCallHandler(
      open == null
          ? null
          : (call) async {
              if (call.method == 'openUpdates') await open();
            },
    );
  }

  Future<bool> takeOpen() async => await _call<bool>('takeOpen') ?? false;

  Future<void> notify(int count) async {
    if (count > 0) await _dispatch(count);
  }

  // An explicit preview follows the same route but never claims a book updated.
  Future<void> preview() => _dispatch(0);

  Future<void> _dispatch(int count) async {
    final state = await status();
    if (!state.enabled || !state.allowed) return;
    var localOnly = _paired || state.paired;
    if (count == 0) {
      try {
        final raw = await _pairing();
        localOnly = state.paired || raw != null;
        if (raw != null &&
            raw['paused'] != 'true' &&
            raw['transport'] != 'poll') {
          if (await post(FollowPair.parse(raw), '/v1/test', {}) != null) return;
        }
      } catch (_) {
        localOnly = true;
      }
    }
    final random = Random.secure();
    final event = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final args = {'eventId': event, 'count': count};
    final relay = _endpoint;
    if (!localOnly && state.configured && relay != null) {
      final registration = await _call<String>('prepare', args);
      if (registration != null && registration.isNotEmpty) {
        try {
          if (await send(
            relay,
            registration,
            event,
          ).timeout(const Duration(seconds: 8))) {
            // An accepted FCM send isn't a delivery receipt. Android checks
            // the same event ID before showing this last-resort local alert.
            await Future<void>.delayed(const Duration(seconds: 12));
          }
        } on Exception {
          // Do not log the request, registration or private endpoint.
        }
      }
    }
    await _call<bool>('show', args);
  }

  static Future<bool> _sendToRelay(
    Uri endpoint,
    String registration,
    String event,
  ) async {
    final client = HttpClient(context: SecurityContext.defaultContext)
      ..badCertificateCallback = null
      ..connectionTimeout = const Duration(seconds: 4);
    try {
      final request = await client.postUrl(endpoint);
      request.followRedirects = false;
      request.headers.contentType = ContentType.json;
      request.add(
        utf8.encode(
          jsonEncode({'registration': registration, 'eventId': event}),
        ),
      );
      final response = await request.close().timeout(
        const Duration(seconds: 6),
      );
      return response.statusCode == HttpStatus.accepted;
    } finally {
      client.close(force: true);
    }
  }
}
