import 'package:collectionner/app/router/app_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../support/fake_backend.dart';
import '../support/harness.dart';

/// A piece listed at a fixed price, as a community feed shows it.
void main() {
  Map<String, Object?> item(int id, String type, String title, num value) => {
    'id': id,
    'title': title,
    'description': 'x',
    'createdAt': '2026-10-01T10:00:00Z',
    'username': 'galaxy_builder',
    'userId': 2,
    'communityId': 1,
    'communityName': 'Retro',
    'itemType': type,
    'value': value,
  };

  Future<TestApp> openFeed(WidgetTester tester) async {
    final backend = Fixtures.standardBackend()
      ..json('GET', '/api/v1/communities/1/feed', [
        item(2, 'sale', 'Charizard en venta', 2100),
        item(7, 'auction', 'Falcon en subasta', 780),
      ]);
    final app = await pumpApp(tester, backend: backend, signedIn: true, size: const Size(412, 2400));
    app.container.read(routerProvider).go(Routes.community(1));
    await settle(tester);
    return app;
  }

  testWidgets('it is labelled as on sale and opens the piece', (tester) async {
    final app = await openFeed(tester);
    expect(find.text('En venta'), findsOneWidget);

    await tester.tap(find.text('Charizard en venta'));
    await settle(tester);

    expect(app.backend.requests.map((r) => r.uri.path), contains('/api/v1/collectibles/2'));
    String location() {
      final config = app.container.read(routerProvider).routerDelegate.currentConfiguration;
      final last = config.matches.last;
      return last is ImperativeRouteMatch ? last.matches.uri.toString() : config.uri.toString();
    }

    // On top of the community, so that back returns to it.
    expect(location(), Routes.overTabs(Routes.collectible(2)));
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(location(), Routes.community(1));
  });

  testWidgets('it is listed with the pieces, not with the auctions', (tester) async {
    await openFeed(tester);

    // The row of filters scrolls sideways: bring the chip into view before tapping it.
    Future<void> filter(String label) async {
      final chip = find.widgetWithText(ChoiceChip, label);
      await tester.ensureVisible(chip);
      await settle(tester);
      await tester.tap(chip);
      await settle(tester);
    }

    await filter('Piezas');
    expect(find.text('Charizard en venta'), findsOneWidget);
    expect(find.text('Falcon en subasta'), findsNothing);

    await filter('Subastas');
    expect(find.text('Charizard en venta'), findsNothing);
    expect(find.text('Falcon en subasta'), findsOneWidget);
  });
}
