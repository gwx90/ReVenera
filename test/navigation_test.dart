import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/components/reader_theme.dart';
import 'package:venera/foundation/appdata.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('floating selection contrast at large text in $brightness', (
      tester,
    ) async {
      final theme = readerTheme(brightness: brightness, primary: Colors.indigo);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 640),
              textScaler: TextScaler.linear(2),
            ),
            child: Center(
              child: SizedBox(
                width: 320,
                child: FloatingNavigation(
                  items: [
                    for (var i = 0; i < 4; i++)
                      PaneItemEntry(
                        label: 'Tab $i',
                        icon: Icons.star_outline,
                        activeIcon: Icons.star,
                      ),
                  ],
                  selectedIndex: 1,
                  onSelected: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      final decoration =
          tester
                  .widget<DecoratedBox>(
                    find.byKey(const Key('floating-tab-indicator')),
                  )
                  .decoration
              as ShapeDecoration;
      final pill = decoration.color!.computeLuminance() + .05;
      final surface =
          tester
              .widget<Material>(find.byKey(const Key('floating-bar-surface')))
              .color!
              .computeLuminance() +
          .05;
      final ink =
          tester
              .widget<Icon>(find.byIcon(Icons.star))
              .color!
              .computeLuminance() +
          .05;
      expect(
        pill > surface ? pill / surface : surface / pill,
        greaterThanOrEqualTo(3),
      );
      expect(pill > ink ? pill / ink : ink / pill, greaterThanOrEqualTo(4.5));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'floating search stays outside the tab gesture and follows the bar setting',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      tester.view.padding = const FakeViewPadding(bottom: 18);
      addTearDown(tester.view.reset);
      final previous = appdata.settings['floatingBar'];
      addTearDown(() => appdata.settings['floatingBar'] = previous);
      appdata.settings['floatingBar'] = true;
      var searches = 0;
      final visits = <int>[];
      final key = GlobalKey<NavigatorState>();
      final observer = NaviObserver();
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: NaviPane(
              navigatorKey: key,
              observer: observer,
              paneItems: [
                for (int i = 0; i < 4; i++)
                  PaneItemEntry(
                    label: 'Tab $i',
                    icon: Icons.star_outline,
                    activeIcon: Icons.star,
                  ),
              ],
              searchAction: PaneActionEntry(
                label: 'Search',
                icon: Icons.search_rounded,
                onTap: () => searches++,
              ),
              paneActions: const [],
              onPageChanged: visits.add,
              pageBuilder: (i) => SizedBox.expand(key: ValueKey('content $i')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final search = find.byTooltip('Search').hitTestable();
      final bar = find.byType(FloatingNavigation);
      final first = find.text('Tab 0'), last = find.text('Tab 3');
      expect(search, findsOneWidget);
      expect(
        tester.getCenter(search).dx,
        greaterThan(tester.getCenter(last).dx),
      );
      expect(tester.getSize(search).shortestSide, greaterThanOrEqualTo(48));
      expect(tester.getBottomLeft(search).dy, lessThanOrEqualTo(640 - 18));
      await tester.tap(search);
      await tester.pumpAndSettle();
      expect(searches, 1);
      expect(visits, isEmpty);
      final finger = await tester.startGesture(tester.getCenter(first));
      await finger.moveBy(const Offset(30, 0));
      await finger.moveTo(tester.getCenter(search));
      await tester.pump();
      expect(visits, isEmpty);
      await finger.up();
      await tester.pumpAndSettle();
      expect(visits, [3]);
      expect(searches, 1);
      final leaving = find.byKey(const ValueKey('content 3'));
      final entering = find.byKey(const ValueKey('content 0'));
      final bottom = tester.getBottomRight(leaving).dy;
      expect(bottom, tester.getTopLeft(bar).dy);
      final pill = find.byKey(const Key('floating-tab-indicator'));
      final start = tester.getRect(pill);
      await tester.tap(first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 55));
      expect(tester.getRect(pill).width, greaterThan(start.width));
      expect(tester.getCenter(pill).dx, lessThan(start.center.dx));
      expect(tester.getTopLeft(entering).dx, lessThan(0));
      expect(tester.getTopLeft(leaving).dx, greaterThan(0));
      expect(
        tester.getBottomRight(leaving).dy,
        bottom,
        reason: 'Keep old floating actions above the pill until they disappear',
      );
      // Rapid reversals must not leave duplicate tab bodies or touch targets.
      final beforeReverse = tester.getTopLeft(entering);
      await tester.tap(last);
      await tester.pump();
      expect(tester.getTopLeft(entering), beforeReverse);
      expect(leaving, findsOneWidget);
      expect(tester.getTopLeft(leaving).dx, greaterThan(0));
      await tester.pumpAndSettle();
      expect(tester.getRect(pill), start);
      expect(tester.getTopLeft(leaving).dx, 0);
      expect(visits, [3, 0, 3]);
      appdata.settings['floatingBar'] = false;
      await tester.pumpAndSettle();
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).height,
        64,
      );
      expect(bar, findsNothing);
      expect(tester.getCenter(search).dy, lessThan(100));
      appdata.settings['floatingBar'] = true;
      tester.view.physicalSize = const Size(900, 600);
      await tester.pumpAndSettle();
      expect(bar, findsNothing);
      expect(tester.getCenter(search).dx, lessThan(84));
      await tester.tap(search);
      expect(searches, 2);
      expect(visits, [3, 0, 3]);
      tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      tester.view.physicalSize = const Size(280, 640);
      await tester.pumpAndSettle();
      expect(tester.getSize(search).shortestSide, greaterThanOrEqualTo(48));
      await tester.tap(first);
      await tester.pump();
      expect(tester.getTopLeft(entering).dx, 0);
      expect(leaving, findsNothing);
      expect(
        tester.getCenter(pill).dx,
        closeTo(tester.getCenter(first).dx, .1),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('navigation keeps selection and actions when resizing', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    var actions = 0;
    var selected = 0;
    final key = GlobalKey<NavigatorState>();
    tester.view.physicalSize = const Size(360, 640);
    await tester.pumpWidget(
      MaterialApp(
        theme: readerTheme(
          brightness: Brightness.light,
          primary: Colors.indigo,
        ),
        home: Material(
          child: NaviPane(
            navigatorKey: key,
            observer: NaviObserver(),
            paneItems: [
              PaneItemEntry(
                label: 'Home',
                icon: Icons.home_outlined,
                activeIcon: Icons.home,
              ),
              PaneItemEntry(
                label: 'Explore',
                icon: Icons.explore_outlined,
                activeIcon: Icons.explore,
              ),
            ],
            paneActions: [
              PaneActionEntry(
                label: 'Settings',
                icon: Icons.settings_outlined,
                onTap: () => actions++,
              ),
            ],
            pageBuilder: (index) => Text('Page $index'),
            onPageChanged: (index) => selected = index,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.explore_outlined).hitTestable());
    await tester.pumpAndSettle();
    expect(selected, 1);
    expect(find.byType(NavigationBar), findsOneWidget);
    for (final size in const [
      Size(740, 300),
      Size(1340, 820),
      Size(320, 560),
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      expect(find.text('Page 1'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.settings_outlined).hitTestable());
      expect(tester.takeException(), isNull);
    }
    expect(actions, 3);
    expect(find.byType(NavigationBar), findsOneWidget);
    await tester.tap(find.byIcon(Icons.home_outlined).hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Page 0'), findsOneWidget);
  });
}
