import 'dart:async';

import 'package:collectionner/app/router/app_router.dart';
import 'package:collectionner/features/auctions/presentation/auction_detail_screen.dart';
import 'package:collectionner/features/catalog/presentation/collectible_detail_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_backend.dart';
import '../support/harness.dart';

/// Screens that cover the tabs open pieces and auctions on top of themselves, and "back" returns.
void main() {
  const piece = 'Charizard Holo Base Set';
  final mine = {...Fixtures.collectible(id: 2, name: piece), 'ownerId': 1};

  for (final (from, screen, label, opens) in [
    ('my collection', Routes.myCollection, piece, CollectibleDetailScreen),
    ('a sale', '/sales/30', 'Ver pieza', CollectibleDetailScreen),
    ('a category', '/categories/Videojuegos%20Retro', piece, CollectibleDetailScreen),
    ('the auction calendar', Routes.auctionCalendar, 'Lego Millennium Falcon 75192', AuctionDetailScreen),
  ]) {
    testWidgets('from $from, over the tabs', (tester) async {
      final backend = Fixtures.standardBackend()
        ..json('GET', '/api/v1/collectibles', [
          {...mine, 'category': 'Videojuegos Retro'},
        ])
        ..json('GET', '/api/v1/collectibles/2', mine)
        ..json('GET', '/api/v1/sales/30', {
          'id': 30,
          'collectibleId': 2,
          'collectibleName': piece,
          'sellerId': 1,
          'price': 10,
          'status': 'active',
        });
      final app = await pumpApp(tester, backend: backend, signedIn: true);
      final router = app.container.read(routerProvider);
      router.go(Routes.catalog);
      await settle(tester);
      unawaited(router.push(screen));
      await settle(tester);

      final target = find.text(label).last;
      await tester.ensureVisible(target);
      await settle(tester, 4);
      await tester.tap(target);
      await settle(tester);

      expect(tester.takeException(), isNull);
      expect(find.byType(opens), findsOneWidget);

      router.pop();
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.byType(opens), findsNothing);
      expect(find.text(label), findsWidgets);
    });
  }
}
