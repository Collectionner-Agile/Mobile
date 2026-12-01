import 'dart:async';

import 'package:collectionner/app/router/app_router.dart';
import 'package:collectionner/core/widgets/kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../support/fake_backend.dart';
import '../support/harness.dart';

/// The three figures on a collector's page read as three separate columns.
void main() {
  Future<void> openCollector(WidgetTester tester, Size size) async {
    // Large figures: the ones that used to run into their neighbour.
    final backend = Fixtures.standardBackend()
      ..json('GET', '/api/v1/collectibles', [
        Fixtures.collectible(id: 1, value: 35040),
        Fixtures.collectible(id: 4, value: 0, auctionId: 7),
      ]);
    await pumpApp(tester, backend: backend, size: size);
    unawaited(GoRouter.of(tester.element(find.byType(Scaffold).first)).push(Routes.collector(2)));
    await settle(tester);
  }

  final tiles = find.byType(StatTile);

  for (final size in const [Size(320, 700), Size(412, 915)]) {
    final name = '${size.width.toInt()} wide';

    testWidgets('the figures keep apart from each other ($name)', (tester) async {
      await openCollector(tester, size);

      expect(tiles, findsNWidgets(3));
      final figures = [
        for (var i = 0; i < 3; i++) tester.getRect(find.descendant(of: tiles.at(i), matching: find.byType(FittedBox))),
      ];
      final words = [
        for (var i = 0; i < 3; i++) tester.getRect(find.descendant(of: tiles.at(i), matching: find.byType(Text)).first),
      ];
      for (var i = 0; i < 2; i++) {
        expect(words[i + 1].left - words[i].right, greaterThanOrEqualTo(8), reason: 'figures $i and ${i + 1}');
        expect(figures[i + 1].center.dy, moreOrLessEquals(figures[i].center.dy, epsilon: 1));
      }
    });

    testWidgets('each column has its icon on one line, centred over its label ($name)', (tester) async {
      await openCollector(tester, size);

      final icons = [for (var i = 0; i < 3; i++) find.descendant(of: tiles.at(i), matching: find.byType(Icon))];
      for (var i = 0; i < 3; i++) {
        expect(icons[i], findsOneWidget, reason: 'column $i');
        final column = tester.getRect(tiles.at(i)).center.dx;
        expect(tester.getCenter(icons[i]).dx, moreOrLessEquals(column, epsilon: 1), reason: 'icon $i');
        expect(tester.getCenter(icons[i]).dy, moreOrLessEquals(tester.getCenter(icons[0]).dy, epsilon: 1));
        final label = find.descendant(of: tiles.at(i), matching: find.byType(Text)).last;
        expect(tester.getCenter(label).dx, moreOrLessEquals(column, epsilon: 1), reason: 'label $i');
      }
    });
  }
}
