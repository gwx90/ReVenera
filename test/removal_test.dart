import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/undo_action.dart';

void main() {
  testWidgets(
    'independent deadlines survive another removal and page disposal',
    (tester) async {
      final queue = RemovalController();
      final events = <String>[];
      UndoAction action(String id) => UndoAction(
        () => events.add('restore $id'),
        expire: () => events.add('expire $id'),
      );
      queue.remember([action('first')]);
      await tester.pump(const Duration(seconds: 10));
      queue.remember([action('second'), action('third')]);
      await tester.pump(const Duration(seconds: 4));
      queue.undo();
      expect(queue.secondsLeft, 11);
      expect(events, ['restore third']);
      await tester.pump(const Duration(seconds: 1));
      expect(events, ['restore third', 'expire first']);
      queue.dispose();
      await tester.pump(const Duration(seconds: 9));
      expect(events, hasLength(2));
      await tester.pump(const Duration(seconds: 1));
      expect(events, ['restore third', 'expire first', 'expire second']);
    },
  );

  testWidgets('accessible navigation allows more time to undo each action', (
    tester,
  ) async {
    final dispatcher = tester.binding.platformDispatcher;
    dispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      accessibleNavigation: true,
    );
    addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
    final queue = RemovalController();
    addTearDown(queue.dispose);
    var restored = false;
    queue.remember([UndoAction(() => restored = true)]);
    await tester.pump(const Duration(seconds: 16));
    expect(queue.secondsLeft, 14);
    queue.undo();
    expect(restored, isTrue);
    expect(queue.secondsLeft, 0);
  });

  late RemovalController removals;
  late List<int> items;
  late StateSetter rebuild;
  late List<int> requests;
  Future<void> remove(List<int> targets) => removals.remove(targets, () {
    rebuild(() => items.removeWhere(targets.contains));
  });

  Future<void> show(
    WidgetTester tester, {
    bool cancel = false,
    bool selecting = false,
    bool reducedMotion = false,
  }) async {
    removals = RemovalController();
    items = [1, 2, 3];
    requests = [];
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reducedMotion),
          child: Material(
            child: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return ListView(
                  children: [
                    for (final id in items)
                      RemovableItem(
                        key: ValueKey(id),
                        controller: removals,
                        item: id,
                        collapse: Axis.vertical,
                        onRemove: selecting
                            ? null
                            : () async {
                                requests.add(id);
                                if (!cancel) await remove([id]);
                              },
                        child: SizedBox(
                          height: 120,
                          child: Center(child: Text('Book $id')),
                        ),
                      ),
                    const SizedBox(height: 1000),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  testWidgets(
    'trash follows the finger and ticks once per swipe at 40 percent',
    (tester) async {
      final pulses = <Object?>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') pulses.add(call.arguments);
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await show(tester, cancel: true);
      final row = find.text('Book 2');
      final trash = find.byIcon(Icons.delete_outline_rounded);
      double iconSize() => tester.widget<Icon>(trash).size!;
      for (final direction in [-1, 1]) {
        pulses.clear();
        final finger = await tester.startGesture(tester.getCenter(row));
        Future<void> move(double pixels) async {
          await finger.moveBy(Offset(pixels * direction, 0));
          await tester.pump();
        }

        await move(30);
        await move(100);
        final initial = iconSize();
        await move(175);
        expect(iconSize(), greaterThan(initial));
        expect(pulses, isEmpty);
        await move(68);
        expect(pulses, ['HapticFeedbackType.selectionClick']);
        await move(-100);
        await move(120);
        await finger.up();
        await tester.pumpAndSettle();
        expect(pulses, hasLength(1));
        expect(trash, findsNothing);
      }
    },
  );

  testWidgets('both directions remove the right item, including the last', (
    tester,
  ) async {
    await show(tester);
    for (final id in [2, 1, 3]) {
      await tester.drag(
        find.text('Book $id'),
        Offset(id.isEven ? 460 : -460, 0),
      );
      await tester.pumpAndSettle();
      expect(find.text('Book $id'), findsNothing);
    }
    expect(requests, [2, 1, 3]);
    expect(items, isEmpty);
  });

  testWidgets(
    'short swipes, vertical scrolls, and cancelled dialogs keep the row',
    (tester) async {
      await show(tester, cancel: true);
      final title = find.text('Book 2');
      final x = tester.getCenter(title).dx;
      await tester.timedDrag(
        title,
        const Offset(65, 0),
        const Duration(milliseconds: 420),
      );
      await tester.pumpAndSettle();
      await tester.timedDrag(
        title,
        const Offset(0, -55),
        const Duration(milliseconds: 420),
      );
      await tester.pumpAndSettle();
      expect(requests, isEmpty);
      await tester.drag(title, const Offset(-500, 0));
      await tester.pumpAndSettle();
      expect(requests, [2]);
      expect(tester.getCenter(title).dx, x);
      expect(items, [1, 2, 3]);
    },
  );

  testWidgets(
    'selection suppresses swipes, batch removal collapses before commit',
    (tester) async {
      await show(tester, selecting: true);
      await tester.drag(find.text('Book 1'), const Offset(-450, 0));
      await tester.pumpAndSettle();
      expect(requests, isEmpty);
      final last = find.text('Book 3');
      final before = tester.getCenter(last).dy;
      final done = remove([1, 2]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(items, [1, 2, 3]);
      expect(tester.getCenter(last).dy, lessThan(before));
      await tester.pumpAndSettle();
      await done;
      expect(items, [3]);
    },
  );

  testWidgets('reduced motion commits without waiting for an animation', (
    tester,
  ) async {
    await show(tester, reducedMotion: true);
    await remove([1, 2]);
    await tester.pump();
    expect(items, [3]);
  });
}
