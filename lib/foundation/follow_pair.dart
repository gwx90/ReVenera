part of 'follow_notifications.dart';

class FollowPairInUse implements Exception {
  const FollowPairInUse();
}

class FollowProjectMismatch implements Exception {
  const FollowProjectMismatch();
}

final _projectId = RegExp(r'^[a-z][a-z0-9-]{4,28}[a-z0-9]$');
final _hex64 = RegExp(r'^[a-f0-9]{64}$');

Uri _serverUri(Object? value, {required bool allowDns}) {
  if (value is! String ||
      value.length > 300 ||
      !RegExp(r'^https://[A-Za-z0-9.-]+:[0-9]{1,5}$').hasMatch(value)) {
    throw const FormatException();
  }
  final uri = Uri.parse(value);
  final host = uri.host;
  final isIp = InternetAddress.tryParse(host)?.type == InternetAddressType.IPv4;
  final label = RegExp(r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$');
  final dns =
      allowDns &&
      host.length <= 253 &&
      host.contains(RegExp('[a-z]')) &&
      host.split('.').every(label.hasMatch);
  if ((!isIp && !dns) || uri.port < 1 || uri.port > 65535) {
    throw const FormatException();
  }
  return uri;
}

/// The code lives only until the user confirms the displayed endpoint.
class FollowInvite {
  FollowInvite._(this.endpoint, this.pin, this._code);
  final Uri endpoint;
  final String pin, _code;

  static FollowInvite parse(String raw) {
    if (raw.length > 1024) throw const FormatException();
    final data = jsonDecode(raw);
    if (data is! Map ||
        data.length != 4 ||
        data['v'] is! int ||
        data['v'] != 1) {
      throw const FormatException();
    }
    final pin = data['pin'], code = data['code'];
    if (pin is! String ||
        !_hex64.hasMatch(pin) ||
        code is! String ||
        !_hex64.hasMatch(code)) {
      throw const FormatException();
    }
    return FollowInvite._(
      _serverUri(data['endpoint'], allowDns: true),
      pin,
      code,
    );
  }

  Future<Map<String, String>> redeem() async {
    final response = await _postFollow(endpoint, '/v2/pair', {
      'code': _code,
    }, pin: pin);
    final secret = response?['secret'];
    final transport = response?['transport'];
    final project = response?['project'];
    if ((transport != 'poll' && transport != 'fcm') ||
        (transport == 'fcm' &&
            (project is! String || !_projectId.hasMatch(project))) ||
        secret is! String ||
        !_hex64.hasMatch(secret)) {
      throw const FormatException();
    }
    return {
      'endpoint': 'https://${endpoint.host}:${endpoint.port}',
      'secret': secret,
      'pin': pin,
      'transport': transport as String,
      if (transport == 'fcm') 'project': project as String,
    };
  }
}

class FollowPair {
  FollowPair._(
    this.endpoint,
    this.secret, {
    this.certPem,
    this.pin,
    this.installation,
    this.poll = false,
  });
  final Uri endpoint;
  final String secret;
  final String? certPem, pin, installation;
  final bool poll;
  String? get registration => poll ? installation : null;

  static FollowPair parse(Map data) {
    final secret = data['secret'];
    if (secret is! String || !_hex64.hasMatch(secret)) {
      throw const FormatException();
    }
    final poll = data['transport'] == 'poll';
    final scanned = poll || data['transport'] == 'fcm';
    final uri = _serverUri(data['endpoint'], allowDns: scanned);
    if (scanned) {
      final pin = data['pin'], id = data['registration'];
      if (pin is! String ||
          !_hex64.hasMatch(pin) ||
          id is! String ||
          !RegExp(r'^[A-Za-z0-9_-]{22}$').hasMatch(id)) {
        throw const FormatException();
      }
      if (!poll &&
          (data['project'] is! String ||
              !_projectId.hasMatch(data['project']))) {
        throw const FormatException();
      }
      return FollowPair._(uri, secret, pin: pin, installation: id, poll: poll);
    }
    final pem = data['certPem'];
    if (data['transport'] != null || pem is! String || pem.isEmpty) {
      throw const FormatException();
    }
    return FollowPair._(uri, secret, certPem: pem);
  }

  static Future<Map?> post(
    FollowPair pair,
    String path,
    Map<String, Object> body,
  ) => _postFollow(
    pair.endpoint,
    path,
    body,
    pin: pair.pin,
    certPem: pair.certPem,
    secret: pair.secret,
  );
}

Future<Map?> _postFollow(
  Uri endpoint,
  String path,
  Map<String, Object> body, {
  String? pin,
  String? certPem,
  String? secret,
}) async {
  final context = SecurityContext(withTrustedRoots: false);
  if (certPem != null) {
    context.setTrustedCertificatesBytes(utf8.encode(certPem));
  }
  final client = HttpClient(context: context)
    ..findProxy = ((_) => 'DIRECT')
    ..connectionTimeout = const Duration(seconds: 5);
  var pinned = false;
  if (pin != null) {
    // Only the exact self-signed certificate shown in the terminal can
    // receive a code or subscription, even on the very first connection.
    client.badCertificateCallback = (cert, host, port) {
      final now = DateTime.now();
      return pinned =
          host == endpoint.host &&
          port == endpoint.port &&
          !now.isBefore(cert.startValidity) &&
          !now.isAfter(cert.endValidity) &&
          sha256.convert(cert.der).toString() == pin;
    };
  }
  Future<Map?> send() async {
    final request = await client.postUrl(endpoint.replace(path: path));
    if (pin != null && !pinned) throw const HandshakeException();
    request.followRedirects = false;
    request.headers.contentType = ContentType.json;
    if (secret != null) {
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $secret');
    }
    final payload = utf8.encode(jsonEncode(body));
    request.contentLength = payload.length;
    request.add(payload);
    final response = await request.close();
    if (path == '/v2/pair' && response.statusCode == HttpStatus.conflict) {
      throw const FollowPairInUse();
    }
    if (response.statusCode != (path == '/v1/test' ? 202 : 200)) return null;
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response) {
      if (bytes.length + chunk.length > 128 * 1024) {
        throw const FormatException();
      }
      bytes.add(chunk);
    }
    final json = jsonDecode(utf8.decode(bytes.takeBytes()));
    return json is Map ? json : null;
  }

  try {
    return await send().timeout(const Duration(seconds: 12));
  } finally {
    client.close(force: true);
  }
}
