import 'dart:convert';
import 'dart:io';

import 'package:collectionner/app/router/app_router.dart';
import 'package:collectionner/core/widgets/kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_backend.dart';
import '../support/harness.dart';

/// The text is drawn whole: no ellipsis, nothing cut.
void expectWhole(WidgetTester tester, Finder text) {
  final paragraph = tester.renderObject<RenderParagraph>(find.descendant(of: text, matching: find.byType(RichText)));
  expect(paragraph.didExceedMaxLines, isFalse, reason: 'ellipsis');
  expect(paragraph.size.width, greaterThanOrEqualTo(paragraph.getMaxIntrinsicWidth(double.infinity) - 0.5));
}

void main() {
  for (final width in [320.0, 360.0, 375.0, 412.0]) {
    testWidgets('the tab bar writes every section name whole at $width wide', (tester) async {
      final app = await pumpApp(tester, size: Size(width, 800));
      for (final (route, label) in [
        (Routes.home, 'Inicio'),
        (Routes.catalog, 'Catálogo'),
        (Routes.scan, 'Escanear'),
        (Routes.auctions, 'Subastas'),
        (Routes.communities, 'Comunidades'),
      ]) {
        app.container.read(routerProvider).go(route);
        await settle(tester);
        // The page title can carry the same word: the tab's is the lowest one.
        final all = find.widgetWithText(Tooltip, label);
        expect(all, findsWidgets, reason: label);
        expectWhole(tester, find.descendant(of: all.last, matching: find.text(label)));
        for (final other in find.byType(Tooltip).evaluate()) {
          final box = other.renderObject! as RenderBox;
          if (box.localToGlobal(Offset.zero).dy > 700) {
            expect(box.size.width, greaterThanOrEqualTo(44), reason: 'a tab stays big enough to tap');
          }
        }
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets("a collector's total value is not cut", (tester) async {
    final backend = Fixtures.standardBackend()
      ..json('GET', '/api/v1/users/2', Fixtures.user(id: 2))
      ..json('GET', '/api/v1/collectibles', [
        Fixtures.collectible(id: 1, value: 28640),
        Fixtures.collectible(id: 2, value: 100000),
      ]);
    final app = await pumpApp(tester, backend: backend, size: const Size(375, 1600));
    app.container.read(routerProvider).push(Routes.collector(2));
    await settle(tester);

    final total = find.descendant(of: find.byType(StatTile), matching: find.textContaining('128'));
    expect(total, findsOneWidget);
    expectWhole(tester, total);
  });

  /// Controls a screen reader would announce with no name.
  List<String> unnamed(WidgetTester tester) {
    final found = <String>[];
    void visit(SemanticsNode node) {
      final data = node.getSemanticsData();
      if (!node.isInvisible &&
          !node.isMergedIntoParent &&
          data.hasAction(SemanticsAction.tap) &&
          '${data.label}${data.tooltip}${data.value}${data.hint}'.trim().isEmpty) {
        found.add('at ${node.rect.size} ${data.flagsCollection.isButton ? "button" : "control"}');
      }
      node.visitChildren((child) {
        visit(child);
        return true;
      });
    }

    visit(tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!);
    return found;
  }

  for (final signedIn in [true, false]) {
    testWidgets('every control on a piece has a name (signed in: $signedIn)', (tester) async {
      final semantics = tester.ensureSemantics();
      final app = await pumpApp(tester, signedIn: signedIn, size: const Size(412, 2400));
      app.container.read(routerProvider).go(Routes.collectible(2));
      await settle(tester, 20);

      expect(unnamed(tester), isEmpty);
      semantics.dispose();
    });
  }

  testWidgets('help explains buying, selling and winning an auction', (tester) async {
    final app = await pumpApp(tester, size: const Size(412, 2400));
    app.container.read(routerProvider).push(Routes.help);
    await settle(tester);

    for (final question in ['¿Cómo compro una pieza?', '¿Cómo vendo una pieza?', '¿Qué pasa si gano una subasta?']) {
      expect(find.text(question), findsOneWidget, reason: question);
    }
    await tester.tap(find.text('¿Qué pasa si gano una subasta?'));
    await settle(tester);
    expect(find.textContaining('reservada'), findsOneWidget);
  });

  test('the app is called Collectioneer wherever people read it', () {
    for (final language in ['es', 'en']) {
      final texts = jsonDecode(File('lib/l10n/app_$language.arb').readAsStringSync()) as Map<String, dynamic>;
      expect(texts['appName'], 'Collectioneer');
      for (final entry in texts.entries) {
        expect('${entry.value}'.toLowerCase(), isNot(contains('collectionner')), reason: entry.key);
      }
    }
    expect(
      File('android/app/src/main/AndroidManifest.xml').readAsStringSync(),
      contains('android:label="Collectioneer"'),
    );
    final ios = File('ios/Runner/Info.plist').readAsStringSync();
    expect(ios, isNot(contains('Collectionner')));
    // Internal addresses stay: links and the Google sign-in return depend on them.
    expect(ios, contains('<string>collectionner</string>'));
  });
}
