import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/custom_slider.dart';
import 'package:venera/components/reader_theme.dart';

void main() {
  for (final reversed in [false, true]) {
    testWidgets(
      'reading direction reversed=$reversed maps taps and drags to pages',
      (tester) async {
        final pages = <double>[];
        await tester.pumpWidget(
          MaterialApp(
            theme: readerTheme(
              brightness: Brightness.light,
              primary: Colors.purple,
            ),
            home: Material(
              child: Center(
                child: SizedBox(
                  width: 248,
                  child: CustomSlider(
                    min: 1,
                    max: 11,
                    divisions: 10,
                    value: 6,
                    focusNode: null,
                    reversed: reversed,
                    onChanged: pages.add,
                  ),
                ),
              ),
            ),
          ),
        );
        final center = tester.getCenter(find.byType(CustomSlider));
        await tester.tapAt(center + const Offset(80, 0));
        await tester.pumpAndSettle();
        expect(pages.last, reversed ? 2 : 10);
        pages.clear();
        final gesture = await tester.startGesture(center);
        await gesture.moveBy(const Offset(-32, 0));
        await gesture.moveTo(center - const Offset(80, 0));
        await gesture.up();
        await tester.pumpAndSettle();
        expect(pages.last, reversed ? 10 : 2);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('a single page has no seek action', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Center(
            child: CustomSlider(
              min: 1,
              max: 1,
              value: 1,
              divisions: 2,
              focusNode: null,
              onChanged: (_) => fail('Single page must not move'),
            ),
          ),
        ),
      ),
    );
    await tester.tapAt(tester.getCenter(find.byType(CustomSlider)));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
