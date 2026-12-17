import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:rhttp/rhttp.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/follow_notifications.dart';
import 'package:venera/foundation/follow_updates.dart';
import 'package:venera/foundation/js_engine.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/network/cookie_jar.dart';
import 'package:venera/utils/opencc.dart';
import 'package:venera/utils/tags_translation.dart';
import 'package:venera/utils/translations.dart';

/// Only called in the dedicated engine. Keep source and network errors private.
void startFollowWorker() {
  Log.isMuted = true;
  unawaited(runFollowWorker(check: _checkAndClose));
}

Future<bool> _checkAndClose() async {
  try {
    return await runScheduledFollowCheck();
  } finally {
    JsEngine().dispose();
    App.favorites.close();
    SingleInstanceCookieJar.instance?.dispose();
  }
}

Future<void> runFollowWorker({
  Future<void> Function() initialize = _initialize,
  Future<bool> Function() check = runScheduledFollowCheck,
}) async {
  // Source scripts can fail in delayed callbacks outside the awaited chain.
  final result = Completer<bool>();
  void finish(bool success) {
    if (!result.isCompleted) result.complete(success);
  }

  runZonedGuarded(
    () async {
      WidgetsFlutterBinding.ensureInitialized();
      final status = await FollowNotifications.instance.status();
      if (!status.enabled || !status.allowed) {
        finish(true);
        return;
      }
      await initialize();
      if (!result.isCompleted) finish(await check());
    },
    (_, _) => finish(false),
    zoneSpecification: ZoneSpecification(print: (_, _, _, _) {}),
  );

  final success = await result.future;
  try {
    await const MethodChannel(
      'revenera/follow_worker',
    ).invokeMethod<void>('complete', success);
  } catch (_) {
    // The host may already be stopping the engine. Never send a second reply.
  }
}

Future<void> _initialize() async {
  final zone = Zone.current;
  FlutterError.onError = (details) {
    zone.handleUncaughtError(
      details.exception,
      details.stack ?? StackTrace.empty,
    );
  };
  await App.init(followWorker: true);
  await App.data.init();
  await SingleInstanceCookieJar.createInstance();
  await Future.wait([
    Rhttp.init(),
    AppTranslation.init(),
    TagsTranslation.readData(),
    OpenCC.init(),
  ]);
  await App.favorites.init();
  final engine = JsEngine();
  await engine.init();
  // JsEngine catches its own startup errors. Verify the bootstrap before use.
  if (engine.runCode('typeof ComicSource.sources === "object"') != true) {
    throw StateError('JS initialization failed');
  }
  await ComicSourceManager().init();
}
