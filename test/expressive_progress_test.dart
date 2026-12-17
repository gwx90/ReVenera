import 'dart:async';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';

import 'package:venera/utils/translations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(AppTranslation.init);
  testWidgets('unknown image totals morph, known totals show real progress', (
    tester,
  ) async {
    Widget host(int? total) => MaterialApp(
      home: Center(
        child: ImageLoadProgress(
          ImageChunkEvent(cumulativeBytesLoaded: 8, expectedTotalBytes: total),
        ),
      ),
    );
    for (final total in [null, 0]) {
      await tester.pumpWidget(host(total));
      expect(find.byType(ExpressiveLoadingIndicator), findsOneWidget);
    }
    await tester.pumpWidget(host(32));
    expect(find.byType(ExpressiveLoadingIndicator), findsNothing);
    expect(
      tester
          .widget<CircularProgressIndicator>(
            find.byType(CircularProgressIndicator),
          )
          .value,
      .25,
    );
  });

  testWidgets('the refresh button turns once and honors reduced motion', (
    tester,
  ) async {
    var calls = 0;
    Widget host(bool reduced) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: Material(
          child: Center(
            child: ExpressiveRefreshButton(onPressed: () => calls++),
          ),
        ),
      ),
    );
    for (final reduced in [false, true]) {
      await tester.pumpWidget(host(reduced));
      await tester.tap(find.byIcon(Icons.refresh_rounded));
      await tester.pumpAndSettle();
      expect(
        tester.widget<AnimatedRotation>(find.byType(AnimatedRotation)).turns,
        1,
      );
    }
    expect(calls, 2);
  });

  testWidgets('a themed shape morphs in place and stops for reduced motion', (
    tester,
  ) async {
    final boundary = GlobalKey();
    Widget host(bool reduced) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: Center(
          child: RepaintBoundary(
            key: boundary,
            child: const ExpressiveLoadingIndicator(
              size: 48,
              color: Colors.green,
            ),
          ),
        ),
      ),
    );
    Future<List<int>> pixels() async {
      final render =
          boundary.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = render.toImageSync();
      final data = await tester.runAsync(
        () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
      );
      image.dispose();
      return data!.buffer.asUint8List();
    }

    await tester.pumpWidget(host(false));
    expect(
      tester.getSize(find.byType(ExpressiveLoadingIndicator)),
      const Size.square(48),
    );
    await tester.pump();
    final first = await pixels();
    await tester.pump(const Duration(milliseconds: 740));
    expect(await pixels(), isNot(equals(first)));
    await tester.pumpWidget(host(true));
    await tester.pumpAndSettle();
    final still = await pixels();
    await tester.pump(const Duration(milliseconds: 740));
    expect(await pixels(), equals(still));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('refresh leaves one gap as a bouncing list settles', (
    tester,
  ) async {
    final gate = Completer<void>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ExpressiveRefreshIndicator(
            onRefresh: () => gate.future,
            child: ListView(
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              children: const [Text('first row')],
            ),
          ),
        ),
      ),
    );
    final row = find.text('first row');
    final originalTop = tester.getTopLeft(row).dy;
    final drag = await tester.startGesture(const Offset(100, 50));
    await drag.moveBy(const Offset(0, 24));
    await drag.moveBy(const Offset(0, 220));
    await tester.pump();
    await tester.pump();
    final scroll = tester.state<ScrollableState>(find.byType(Scrollable));
    expect(scroll.position.pixels, lessThan(-80));
    expect(
      tester.getTopLeft(row).dy,
      closeTo(originalTop - scroll.position.pixels, 1),
    );
    await drag.up();
    for (int i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 25));
    }
    expect(tester.getTopLeft(row).dy, closeTo(originalTop + 56, 1));
    gate.complete();
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(row).dy, originalTop);
  });

  testWidgets(
    'a short pull cancels, a full one waits and shares the button refresh',
    (tester) async {
      final key = GlobalKey<RefreshIndicatorState>();
      var gate = Completer<void>();
      var calls = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                height: 400,
                child: ExpressiveRefreshIndicator(
                  indicatorKey: key,
                  onRefresh: () {
                    calls++;
                    return gate.future;
                  },
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: const [Text('shelf')],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final list = find.byType(ListView);
      final shelf = find.text('shelf');
      final originalTop = tester.getTopLeft(shelf).dy;
      await tester.drag(list, const Offset(0, 44));
      await tester.pumpAndSettle();
      expect(calls, 0);
      expect(find.byType(ExpressiveLoadingIndicator), findsNothing);
      expect(tester.getTopLeft(shelf).dy, originalTop);
      final drag = await tester.startGesture(tester.getCenter(list));
      await drag.moveBy(const Offset(0, 24));
      await drag.moveBy(const Offset(0, 170));
      await tester.pump();
      expect(find.byType(ExpressiveLoadingIndicator), findsOneWidget);
      expect(calls, 0);
      await drag.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(calls, 1);
      void expectVisibleRow() {
        expect(
          tester.getTopLeft(shelf).dy,
          greaterThan(
            tester.getBottomLeft(find.byType(ExpressiveLoadingIndicator)).dy,
          ),
        );
      }

      expectVisibleRow();
      expect(
        tester
            .widget<ExpressiveLoadingIndicator>(
              find.byType(ExpressiveLoadingIndicator),
            )
            .pullProgress,
        isNull,
      );
      key.currentState!.show();
      await tester.pump(const Duration(milliseconds: 300));
      expect(calls, 1);
      expect(find.text('shelf'), findsOneWidget);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.byType(ExpressiveLoadingIndicator), findsNothing);
      expect(tester.getTopLeft(shelf).dy, originalTop);
      gate = Completer<void>();
      key.currentState!.show();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(calls, 2);
      expect(find.byType(ExpressiveLoadingIndicator), findsOneWidget);
      expectVisibleRow();
      gate.complete();
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(shelf).dy, originalTop);
    },
  );
}
