import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> sendBack(
  WidgetTester tester,
  String method, [
  double? progress,
]) async {
  final message = const StandardMethodCodec().encodeMethodCall(
    MethodCall(
      method,
      progress == null
          ? null
          : {
              'touchOffset': [5.0 + progress * 200, 300.0],
              'progress': progress,
              'swipeEdge': 0,
            },
    ),
  );
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    'flutter/backgesture',
    message,
    (_) {},
  );
  await tester.pump();
}

Future<void> drag(WidgetTester tester) async {
  await sendBack(tester, 'startBackGesture', 0);
  await sendBack(tester, 'updateBackGestureProgress', .65);
  await tester.pump();
}
