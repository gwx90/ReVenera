import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

final launcherIcons = LauncherIcons();

class LauncherIcon {
  const LauncherIcon(this.id, this.image, this.mask);

  final String id;
  final Uint8List image;
  final Uint8List mask;
}

/// Only the foreground Android engine loads the icons included in this build.
class LauncherIcons extends ValueNotifier<LauncherIcon?> {
  LauncherIcons() : super(null);

  static const _channel = MethodChannel('venera/method_channel');
  Map<String, LauncherIcon> _icons = {};
  Iterable<LauncherIcon> get choices => _icons.values;
  bool _switching = false;

  Future<void> load() async {
    final data = await _channel.invokeMapMethod<String, dynamic>(
      'getLauncherIcons',
    );
    if (data == null) return;
    final icons = (data['icons'] as Map).cast<String, Map>();
    _icons = icons.map(
      (id, assets) => MapEntry(
        id,
        LauncherIcon(
          id,
          assets['image'] as Uint8List,
          assets['mask'] as Uint8List,
        ),
      ),
    );
    value = _icons[data['selected']];
  }

  Future<void> select(LauncherIcon icon) async {
    if (_switching || value == icon || _icons[icon.id] != icon) return;
    _switching = true;
    try {
      final selected = await _channel.invokeMethod<String>(
        'setLauncherIcon',
        icon.id,
      );
      if (selected != icon.id) throw PlatformException(code: 'launcher_icon');
      value = icon;
    } finally {
      _switching = false;
    }
  }
}
