import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/context.dart';

import 'support/back_gesture.dart';

void main() {
  late GlobalKey<NavigatorState> nested;
  late GlobalKey boundary;
  late ValueNotifier<bool> allowed;
  late int blocked;

  Future<void> openPane(WidgetTester tester) async {
    nested = GlobalKey<NavigatorState>();
    boundary = GlobalKey();
    allowed = ValueNotifier(true);
    addTearDown(allowed.dispose);
    blocked = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: RepaintBoundary(
            key: boundary,
            child: NaviPane(
              navigatorKey: nested,
              observer: NaviObserver(),
              paneItems: [
                PaneItemEntry(
                  label: 'Home',
                  icon: Icons.home_outlined,
                  activeIcon: Icons.home,
                ),
                PaneItemEntry(
                  label: 'Other',
                  icon: Icons.star_outline,
                  activeIcon: Icons.star,
                ),
              ],
              paneActions: [],
              pageBuilder: (_) => const Center(child: Text('home page')),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    tester
        .element(find.text('home page'))
        .to<void>(
          () => const ColoredBox(
            color: Color(0xff00ff00),
            child: Center(child: Text('previous')),
          ),
        );
    await tester.pumpAndSettle();
    tester
        .element(find.text('previous'))
        .to<void>(
          () => ValueListenableBuilder<bool>(
            valueListenable: allowed,
            builder: (_, canPop, child) => PopScope<void>(
              canPop: canPop,
              onPopInvokedWithResult: (didPop, _) {
                if (!didPop) blocked++;
              },
              child: child!,
            ),
            child: const ColoredBox(
              color: Color(0xffff0000),
              child: Center(child: Text('detail')),
            ),
          ),
        );
    await tester.pumpAndSettle();
  }

  testWidgets('nested drag paints the previous page, cancels, then pops once', (
    tester,
  ) async {
    await openPane(tester);
    final previous = tester.element(find.text('previous', skipOffstage: false));
    expect(find.text('previous'), findsNothing);
    await drag(tester);
    expect(nested.currentState!.userGestureInProgress, isTrue);
    expect(tester.element(find.text('previous')), same(previous));
    final layer =
        boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final visible = await tester.runAsync(() async {
      final image = await layer.toImage();
      final pixels = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      final row = image.height ~/ 2 * image.width * 4;
      final colors = {
        for (var x = 0; x < image.width; x++) pixels.getUint32(row + x * 4),
      };
      image.dispose();
      return colors;
    });
    expect(visible, containsAll([0x00ff00ff, 0xff0000ff]));
    await sendBack(tester, 'cancelBackGesture');
    await tester.pumpAndSettle();
    expect(nested.currentState!.userGestureInProgress, isFalse);
    expect(find.text('detail'), findsOneWidget);
    expect(find.text('previous'), findsNothing);
    await drag(tester);
    await sendBack(tester, 'commitBackGesture');
    await tester.pumpAndSettle();
    expect(find.text('detail'), findsNothing);
    expect(tester.element(find.text('previous')), same(previous));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('home page'), findsOneWidget);
    expect(nested.currentState!.canPop(), isFalse);
  });

  testWidgets(
    'PopScope veto blocks preview and receives fallback exactly once',
    (tester) async {
      await openPane(tester);
      allowed.value = false;
      await tester.pumpAndSettle();
      await drag(tester);
      expect(nested.currentState!.userGestureInProgress, isFalse);
      expect(find.text('previous'), findsNothing);
      await sendBack(tester, 'commitBackGesture');
      await tester.pumpAndSettle();
      expect(blocked, 1);
      expect(find.text('detail'), findsOneWidget);
    },
  );

  testWidgets('a veto arriving during a drag restores the current route', (
    tester,
  ) async {
    await openPane(tester);
    await drag(tester);
    allowed.value = false;
    await tester.pump();
    await sendBack(tester, 'commitBackGesture');
    await tester.pumpAndSettle();
    expect(nested.currentState!.userGestureInProgress, isFalse);
    expect(find.text('detail'), findsOneWidget);
    expect(find.text('previous'), findsNothing);
  });

  testWidgets('a root dialog gets back without popping the covered navigator', (
    tester,
  ) async {
    await openPane(tester);
    showDialog<void>(
      context: tester.element(find.text('detail')),
      builder: (_) => const AlertDialog(title: Text('dialog')),
    );
    await tester.pumpAndSettle();
    await drag(tester);
    expect(nested.currentState!.userGestureInProgress, isFalse);
    await sendBack(tester, 'commitBackGesture');
    await tester.pumpAndSettle();
    expect(find.text('dialog'), findsNothing);
    expect(find.text('detail'), findsOneWidget);
  });
}
