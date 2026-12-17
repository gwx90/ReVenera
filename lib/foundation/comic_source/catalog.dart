import 'dart:convert';

const officialCatalog =
    'https://cdn.jsdelivr.net/gh/venera-app/venera-configs@main/index.json';
const officialMirror =
    'https://raw.githubusercontent.com/venera-app/venera-configs/main/index.json';
const communityCatalog =
    'https://raw.githubusercontent.com/Souitou-iop/venerax-configs-enhanced/main/index.json';

/// Only catalog metadata ships with the reader. A script is downloaded
/// separately when the reader selects an individual entry.
enum BuiltInCatalog {
  original(officialCatalog, 'assets/catalogs/venera.json', 'venera-app'),
  community(communityCatalog, 'assets/catalogs/community.json', 'Souitou-iop');

  const BuiltInCatalog(this.url, this.asset, this.owner);

  final String url;
  final String asset;
  final String owner;

  static BuiltInCatalog? forUrl(String url) {
    if (url == officialMirror) return original;
    return values.where((catalog) => catalog.url == url).firstOrNull;
  }
}

class SourceEntry {
  const SourceEntry({
    required this.key,
    required this.name,
    required this.version,
    required this.url,
    this.description,
  });

  final String key;
  final String name;
  final String version;
  final String url;
  final String? description;
}

Uri _webUri(String url) {
  final uri = Uri.parse(url.trim());
  if (!const {'http', 'https'}.contains(uri.scheme) || uri.host.isEmpty) {
    throw const FormatException('Invalid source URL');
  }
  return uri;
}

// Only mirror requests within the same official repository. Never redirect
// custom catalogs or arbitrary third-party scripts.
String? officialScriptMirror(String url) {
  final prefix = Uri.parse(officialCatalog).resolve('.').toString();
  if (!url.startsWith(prefix)) return null;
  final file = url.substring(prefix.length);
  if (!RegExp(r'^[a-zA-Z0-9_.-]+\.js$').hasMatch(file)) return null;
  return Uri.parse(officialMirror).resolve(file).toString();
}

String sourceFileName(String url) {
  final name = _webUri(url).pathSegments.lastOrNull;
  if (name == null ||
      name.isEmpty ||
      name == '.' ||
      name == '..' ||
      name.contains(RegExp(r'[/\\:\x00-\x1f]'))) {
    throw const FormatException('Invalid source file name');
  }
  return name;
}

Future<List<SourceEntry>> loadSourceCatalog(
  String url,
  Future<String> Function(String url) fetch,
) async {
  Future<List<SourceEntry>> load(String address) async {
    final uri = _webUri(address);
    return parseSourceCatalog(address, await fetch(uri.toString()));
  }

  try {
    return await load(url);
  } on Exception {
    if (url != officialCatalog) rethrow;
    return load(officialMirror);
  }
}

// venera-app/venera-configs@a04e055: these scripts were updated without a
// matching index bump. Only correct the exact stale entries in that repo.
const _upstreamVersions = {
  ('ehentai', 'ehentai.js', '1.1.8'): '1.2.0',
  ('manwaba', 'manwaba.js', '1.0.2'): '1.0.3',
  ('lanraragi', 'lanraragi.js', '1.1.0'): '1.2.0',
};

final sourceVersionPattern = RegExp(r'^\d+\.\d+\.\d+(?:[-.][\w.-]+)?$');
final _key = RegExp(r'^[a-zA-Z0-9_]+$');

List<SourceEntry> parseSourceCatalog(String address, String contents) {
  final base = _webUri(address);
  final list = jsonDecode(contents);
  if (list is! List) throw const FormatException('Expected a source list');
  final official = address == officialCatalog || address == officialMirror;
  final entries = <String, SourceEntry>{};
  for (final item in list) {
    if (item is! Map) continue;
    final key = item['key'];
    final name = item['name'];
    final version = item['version'];
    if (key is! String ||
        !_key.hasMatch(key) ||
        name is! String ||
        name.trim().isEmpty ||
        version is! String ||
        !sourceVersionPattern.hasMatch(version)) {
      continue;
    }
    final file = item['fileName'] ?? item['filename'];
    final url = item['url'];
    late String script;
    try {
      if (url is String && url.trim().isNotEmpty) {
        script = _webUri(url).toString();
      } else if (file is String && file.trim().isNotEmpty) {
        final resolved = base.resolve(file);
        if (resolved.scheme != base.scheme ||
            resolved.authority != base.authority) {
          continue;
        }
        script = resolved.toString();
      } else {
        continue;
      }
      sourceFileName(script);
    } on FormatException {
      continue;
    }
    if (entries.containsKey(key)) {
      throw FormatException('Duplicate comic source key: $key');
    }
    final corrected = official && script == base.resolve('$key.js').toString()
        ? _upstreamVersions[(key, file, version)]
        : null;
    entries[key] = SourceEntry(
      key: key,
      name: name.trim(),
      version: corrected ?? version,
      url: script,
      description: item['description']?.toString(),
    );
  }
  if (list.isNotEmpty && entries.isEmpty) {
    throw const FormatException('No valid sources in catalog');
  }
  return entries.values.toList();
}
