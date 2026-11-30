import 'package:collectionner/app/router/app_router.dart';
import 'package:collectionner/features/sales/presentation/my_sales_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_backend.dart';
import '../support/harness.dart';

/// Lists the server cuts into pages, and the auction label in a community.
void main() {
  Map<String, Object?> feedAuction(int id, String title, bool? open) => {
    'id': id,
    'title': title,
    'description': 'x',
    'communityId': 1,
    'itemType': 'auction',
    'value': 780,
    'auctionOpen': ?open,
  };

  for (final (open, label, name) in [
    (true, 'Subasta', 'a running auction'),
    (false, 'Subasta · Cerrada', 'an ended auction'),
    (null, 'Subasta', 'an auction the server says nothing about'),
  ]) {
    testWidgets('$name is only shown as live when it takes bids', (tester) async {
      final backend = Fixtures.standardBackend()
        ..json('GET', '/api/v1/communities/1/feed', [feedAuction(7, 'Falcon del muro', open)]);
      final app = await pumpApp(tester, backend: backend, size: const Size(412, 2400));
      app.container.read(routerProvider).go(Routes.community(1));
      await settle(tester);

      // The filter chip says "Subastas"; the card's label is the exact text.
      expect(find.text(label), findsOneWidget);
      expect(find.byKey(const Key('feed-live-badge')), open == true ? findsOneWidget : findsNothing);
    });
  }

  List<Map<String, Object?>> salesFrom(int first, int count) => [
    for (var i = first; i < first + count; i++)
      Fixtures.sale(id: i, status: 'active')..addAll({'collectibleName': 'Venta $i', 'buyerId': null}),
  ];

  testWidgets('pieces on sale load 50 at a time', (tester) async {
    final backend = Fixtures.standardBackend()
      ..on('GET', '/api/v1/sales', (request) {
        final page = request.uri.queryParameters['page'];
        return FakeReply(200, page == '0' ? salesFrom(100, 50) : salesFrom(200, 3));
      });
    final app = await pumpApp(tester, backend: backend, size: const Size(412, 9000));
    app.container.read(routerProvider).push(Routes.forSale);
    await settle(tester);
    expect(find.byType(SaleRow), findsNWidgets(50));

    await tester.ensureVisible(find.text('Cargar más'));
    await tester.tap(find.text('Cargar más'));
    await settle(tester, 25);

    expect(find.byType(SaleRow), findsNWidgets(53));
    expect(find.text('Cargar más'), findsNothing);
  });

  testWidgets('a short list of sales offers nothing more', (tester) async {
    final backend = Fixtures.standardBackend()..json('GET', '/api/v1/sales', salesFrom(100, 2));
    final app = await pumpApp(tester, backend: backend, size: const Size(412, 2400));
    app.container.read(routerProvider).push(Routes.forSale);
    await settle(tester);

    expect(find.byType(SaleRow), findsNWidgets(2));
    expect(find.text('Cargar más'), findsNothing);
  });

  testWidgets('older notices can be loaded', (tester) async {
    Map<String, Object?> notice(int id) => {
      'id': id,
      'type': 'NEW_BID',
      'title': 'Aviso $id',
      'body': 'Texto',
      'createdAt': '2026-10-${(20 - id % 10).toString().padLeft(2, '0')}T10:00:00Z',
      'read': false,
    };
    final backend = Fixtures.standardBackend()
      ..on('GET', '/api/v1/users/me/notifications', (request) {
        final first = request.uri.queryParameters['page'] == '0';
        return FakeReply(200, {
          'items': first ? [notice(1), notice(2)] : [notice(3)],
          'hasNext': first,
        });
      });
    final app = await pumpApp(tester, backend: backend, signedIn: true, size: const Size(412, 4000));
    app.container.read(routerProvider).push(Routes.notifications);
    await settle(tester);
    expect(find.text('Aviso 3'), findsNothing);

    await tester.ensureVisible(find.text('Cargar más'));
    await tester.tap(find.text('Cargar más'));
    await settle(tester, 25);

    expect(find.text('Aviso 1'), findsOneWidget);
    expect(find.text('Aviso 3'), findsOneWidget);
    expect(find.text('Cargar más'), findsNothing);
  });
}
