import 'package:collectionner/app/router/app_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_backend.dart';
import '../support/harness.dart';

/// Browsing what other collectors sell at a fixed price.
void main() {
  Map<String, Object?> sale({
    int id = 30,
    int pieceId = 2,
    String name = 'Charizard Holo Base Set',
    String status = 'active',
  }) => {
    'id': id,
    'collectibleId': pieceId,
    'collectibleName': name,
    'collectibleImage': null,
    'sellerId': 2,
    'sellerName': 'galaxy_builder',
    'buyerId': status == 'active' ? null : 1,
    'price': 2100,
    'status': status,
    'sellerConfirmed': false,
    'buyerConfirmed': false,
    'createdAt': '2026-11-20T10:00:00Z',
  };

  testWidgets('a guest opens the pieces on sale from the catalogue and one of them', (tester) async {
    final backend = Fixtures.standardBackend()
      ..json('GET', '/api/v1/sales', [sale(), sale(id: 31, pieceId: 3, name: 'Reloj Omega Seamaster 1968')])
      ..json('GET', '/api/v1/collectibles/3', {
        ...Fixtures.collectible(id: 3, name: 'Reloj Omega Seamaster 1968'),
        'saleId': 31,
      })
      ..json('GET', '/api/v1/sales/31', sale(id: 31, pieceId: 3, name: 'Reloj Omega Seamaster 1968'));
    final app = await pumpApp(tester, backend: backend);
    app.container.read(routerProvider).go(Routes.catalog);
    await settle(tester);

    await tester.tap(find.byTooltip('Piezas en venta'));
    await settle(tester);

    expect(find.text('Charizard Holo Base Set'), findsOneWidget);
    expect(find.text('Reloj Omega Seamaster 1968'), findsOneWidget);
    expect(find.text('Vende galaxy_builder'), findsNWidgets(2));
    expect(find.textContaining('2.100'), findsNWidgets(2));
    final listing = app.backend.requests.lastWhere((request) => request.uri.path == '/api/v1/sales');
    expect(listing.uri.queryParameters, {'limit': '50', 'page': '0'});

    await tester.tap(find.text('Reloj Omega Seamaster 1968'));
    await settle(tester);
    expect(app.container.read(routerProvider).state.uri.path, Routes.overTabs(Routes.collectible(3)));
  });

  testWidgets('with nothing on sale the list says so', (tester) async {
    final backend = Fixtures.standardBackend()..json('GET', '/api/v1/sales', <Object>[]);
    final app = await pumpApp(tester, backend: backend);
    app.container.read(routerProvider).go(Routes.forSale);
    await settle(tester);

    expect(find.text('No hay piezas en venta por ahora'), findsOneWidget);
  });

  testWidgets('a failed load can be retried', (tester) async {
    var fail = true;
    final backend = Fixtures.standardBackend()
      ..on('GET', '/api/v1/sales', (_) => fail ? const FakeReply(500, {'status': 500}) : FakeReply(200, [sale()]));
    final app = await pumpApp(tester, backend: backend);
    app.container.read(routerProvider).go(Routes.forSale);
    await settle(tester);
    expect(find.text('Charizard Holo Base Set'), findsNothing);

    fail = false;
    await tester.tap(find.text('Reintentar'));
    await settle(tester);
    expect(find.text('Charizard Holo Base Set'), findsOneWidget);
  });

  testWidgets('a piece bought from the list is gone when the buyer comes back to it', (tester) async {
    var current = sale();
    final backend = Fixtures.standardBackend()
      ..on('GET', '/api/v1/sales', (_) => FakeReply(200, current['status'] == 'active' ? [current] : <Object>[]))
      ..json('GET', '/api/v1/collectibles/2', {
        ...Fixtures.collectible(id: 2, name: 'Charizard Holo Base Set'),
        'saleId': 30,
      })
      ..on('GET', '/api/v1/sales/30', (_) => FakeReply(200, current))
      ..on('POST', '/api/v1/sales/30/purchase', (_) {
        current = sale(status: 'reserved');
        return FakeReply(200, current);
      });
    final app = await pumpApp(tester, backend: backend, signedIn: true);
    app.container.read(routerProvider).go(Routes.forSale);
    await settle(tester);
    await tester.tap(find.text('Charizard Holo Base Set'));
    await settle(tester);

    await tester.scrollUntilVisible(find.byKey(const Key('sale-buy')), 300, scrollable: find.byType(Scrollable).first);
    await settle(tester, 4);
    await tester.tap(find.byKey(const Key('sale-buy')));
    await settle(tester, 4);
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.byType(FilledButton)));
    await settle(tester);
    app.container.read(routerProvider).pop();
    await settle(tester);

    expect(find.text('No hay piezas en venta por ahora'), findsOneWidget);
  });
}
