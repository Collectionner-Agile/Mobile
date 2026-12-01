import 'dart:math' as math;

import 'package:collectionner/app/router/app_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../support/harness.dart';

/// "Show closed" on the auctions screen has to stay readable once switched on.
void main() {
  double contrast(Color a, Color b) {
    final high = math.max(a.computeLuminance(), b.computeLuminance());
    final low = math.min(a.computeLuminance(), b.computeLuminance());
    return (high + 0.05) / (low + 0.05);
  }

  final chip = find.widgetWithText(FilterChip, 'Mostrar cerradas');

  Future<void> openAuctions(WidgetTester tester, String theme) async {
    await pumpApp(tester, prefs: {'pref.themeMode': theme});
    GoRouter.of(tester.element(find.byType(Scaffold).first)).go(Routes.auctions);
    await settle(tester);
  }

  for (final theme in ['dark', 'light']) {
    testWidgets('switched on, its words stand out from its fill ($theme)', (tester) async {
      await openAuctions(tester, theme);
      await tester.tap(chip);
      await settle(tester);

      final label = tester.element(find.text('Mostrar cerradas'));
      final ink = DefaultTextStyle.of(label).style.color!;
      final fill = ChipTheme.of(tester.element(chip)).selectedColor!;
      expect(tester.widget<FilterChip>(chip).selected, isTrue);
      expect(contrast(ink, fill), greaterThanOrEqualTo(4.5));
    });
  }

  testWidgets('the chips with an icon leave the same room on both sides', (tester) async {
    await openAuctions(tester, 'dark');
    for (final name in ['Agenda', 'Resultados', 'Mis pujas']) {
      final button = find.widgetWithText(ActionChip, name);
      final box = tester.getRect(button);
      final icon = tester.getRect(find.descendant(of: button, matching: find.byType(Icon)));
      final words = tester.getRect(find.text(name));
      expect(icon.left - box.left, moreOrLessEquals(box.right - words.right, epsilon: 1.5), reason: name);
    }
  });

  testWidgets('its words sit in the middle, on and off', (tester) async {
    await openAuctions(tester, 'dark');
    for (var pass = 0; pass < 2; pass++) {
      final label = tester.getCenter(find.text('Mostrar cerradas'));
      final box = tester.getCenter(chip);
      expect(label.dx, moreOrLessEquals(box.dx, epsilon: 1), reason: 'pass $pass');
      expect(label.dy, moreOrLessEquals(box.dy, epsilon: 1), reason: 'pass $pass');
      await tester.tap(chip);
      await settle(tester);
    }
  });
}
