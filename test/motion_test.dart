import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:subzero/motion.dart';

void main() {
  for (final reduced in [false, true]) {
    testWidgets('bottom sheet uses finite motion (reduced motion: $reduced)', (
      tester,
    ) async {
      const panel = Key('panel');
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    sheetAnimationStyle: fluxSheetMotion(context),
                    builder: (_) => const SizedBox(key: panel, height: 200),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump();
      final widget = find.byKey(panel);
      final route = ModalRoute.of(tester.element(widget))!;
      final animation = route.animation!;
      if (reduced) {
        expect(route.transitionDuration, Duration.zero);
        expect(animation.value, 1);
      } else {
        expect(route.transitionDuration, const Duration(milliseconds: 220));
        expect(
          route.reverseTransitionDuration,
          const Duration(milliseconds: 160),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(animation.value, inExclusiveRange(0, 1));
        await tester.pump(const Duration(milliseconds: 120));
        expect(animation.value, 1);
      }
      await tester.pumpAndSettle();
      expect(tester.binding.transientCallbackCount, 0);
    });
  }
}
