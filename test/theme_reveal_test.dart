import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/theme_reveal.dart';

void main() {
  const red = Color(0xffef2020);
  const blue = Color(0xff1641f0);
  const green = Color(0xff08ae73);
  const near = Offset(33, 40);
  const far = Offset(260, 353);
  const center = Offset(150, 200);
  const bounds = Key('surface');
  final surface = find.byKey(bounds);

  Widget host(ValueNotifier<Color> color, {bool reduced = false}) {
    return MaterialApp(
      home: Center(
        child: SizedBox(
          width: 300,
          height: 400,
          child: RepaintBoundary(
            key: bounds,
            child: ValueListenableBuilder<Color>(
              valueListenable: color,
              builder: (context, current, _) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(disableAnimations: reduced),
                child: Theme(
                  data: ThemeData(
                    colorScheme: ColorScheme.light(primary: current),
                  ),
                  child: ThemeReveal(
                    child: GestureDetector(
                      onTap: () => color.value = current == red ? blue : green,
                      child: ColoredBox(color: current),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<List<Color>> samples(WidgetTester tester) async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(surface);
    final pixels = await tester.runAsync(() async {
      final image = await boundary.toImage();
      try {
        final data = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        return [
          for (final p in [near, center, far])
            Color(
              0xff000000 |
                  (data.getUint32(
                        4 * (image.width * p.dy.toInt() + p.dx.toInt()),
                      ) >>
                      8),
            ),
        ];
      } finally {
        image.dispose();
      }
    });
    return pixels!;
  }

  testWidgets(
    'starts at the tap, preserves the far side and covers all corners',
    (tester) async {
      final color = ValueNotifier(red);
      await tester.pumpWidget(host(color));
      await tester.tapAt(tester.getTopLeft(surface) + near);
      await tester.pump();
      // A slow first frame should not eat the start of the animation.
      await tester.pump(const Duration(milliseconds: 100));
      expect(await samples(tester), [red, red, red]);
      await tester.pump(const Duration(milliseconds: 68));
      expect(await samples(tester), [blue, red, red]);
      await tester.pump(const Duration(milliseconds: 155));
      expect(await samples(tester), [blue, blue, red]);
      await tester.pumpAndSettle();
      expect(await samples(tester), [blue, blue, blue]);
    },
  );

  testWidgets('another tap continues from the displayed frame and wins', (
    tester,
  ) async {
    final color = ValueNotifier(red);
    await tester.pumpWidget(host(color));
    final origin = tester.getTopLeft(surface);
    await tester.tapAt(origin + near);
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 64));
    await tester.tapAt(origin + far);
    await tester.pump();
    await tester.pump();
    expect(await samples(tester), [blue, red, red]);
    await tester.pump(const Duration(milliseconds: 64));
    expect(await samples(tester), [blue, red, green]);
    await tester.pumpAndSettle();
    expect(await samples(tester), [green, green, green]);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'reduced motion switches immediately and disposal stops a reveal',
    (tester) async {
      final color = ValueNotifier(red);
      await tester.pumpWidget(host(color, reduced: true));
      await tester.tapAt(tester.getTopLeft(surface) + near);
      await tester.pump();
      expect(await samples(tester), [blue, blue, blue]);
      await tester.pumpWidget(host(color));
      await tester.tapAt(tester.getTopLeft(surface) + far);
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(await samples(tester), [blue, blue, green]);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}
