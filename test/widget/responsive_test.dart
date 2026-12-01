import 'package:collectionner/app/router/app_router.dart';
import 'package:collectionner/features/recognition/application/scan_controller.dart';
import 'package:collectionner/features/recognition/domain/recognition_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_backend.dart';
import '../support/harness.dart';

/// Renders every main route across phone sizes, landscape, text scales and
/// both themes/languages. Any RenderFlex overflow or build error fails the test.
void main() {
  const sizes = {
    'small 320x568': Size(320, 568),
    'S26 Ultra 412x915': Size(412, 915),
    'landscape 915x412': Size(915, 412),
  };
  const routes = [
    Routes.onboarding,
    Routes.favorites,
    Routes.activity,
    Routes.search,
    Routes.insights,
    Routes.home,
    Routes.catalog,
    Routes.auctions,
    Routes.communities,
    Routes.scan,
    Routes.scanResult,
    Routes.settings,
    Routes.profile,
    Routes.publishCollectible,
    Routes.login,
    Routes.register,
    '/catalog/item/1',
    // The edit form (piece 9 is the signed-in user's) and its refusal.
    '/catalog/item/9/edit',
    '/catalog/item/1/edit',
    '/auctions/7',
    '/communities/1',
    '/communities/1/edit',
    // Another person's note: the edit form is refused.
    '/posts/1/edit',
    // Full-screen route opened over a tab whose stack holds grid + detail.
    Routes.scanResult,
    Routes.notifications,
    Routes.watchlist,
    Routes.myBids,
    Routes.myCollection,
    Routes.forSale,
    Routes.mySales,
    '/sales/30',
    Routes.myExchanges,
    // A proposal to answer, and an accepted one with its rating.
    '/exchanges/51',
    '/exchanges/50',
    Routes.auctionCalendar,
    Routes.auctionResults,
    Routes.categories,
    '/categories/Relojer%C3%ADa%20Vintage',
    Routes.help,
    Routes.howItWorks,
    Routes.appearance,
    Routes.about,
    Routes.trending,
    Routes.achievements,
    '/collectors/1',
    // Another collector's page, with a long reputation.
    '/collectors/2',
    Routes.compare,
    Routes.scanHistory,
    '/share/1',
  ];

  const longName = 'coleccionista_con_un_nombre_bastante_largo';
  const longPiece = 'The Legend of Zelda: Ocarina of Time, edición de coleccionista';
  Map<String, Object?> longExchange(int id, String status) => {
    ...Fixtures.exchange(id: id, status: status, proposerId: 2, recipientId: 1),
    'proposerName': longName,
    'offeredName': longPiece,
    'requestedName': longPiece,
    'message': 'Un mensaje largo. ' * 20,
  };

  for (final entry in sizes.entries) {
    for (final scale in [1.0, 1.5, 2.0]) {
      for (final (language, theme) in [('es', 'light'), ('en', 'dark')]) {
        testWidgets('${entry.key} · text ${scale}x · $language/$theme: no overflow', (tester) async {
          final app = await pumpApp(
            tester,
            backend: Fixtures.standardBackend()
              ..json('GET', '/api/v1/collectibles/9', {...Fixtures.collectible(id: 9), 'ownerId': 1})
              ..json('GET', '/api/v1/sales', [
                {
                  'id': 30,
                  'collectibleId': 2,
                  'collectibleName': 'The Legend of Zelda: Ocarina of Time, edición de coleccionista',
                  'sellerId': 2,
                  'sellerName': 'coleccionista_con_un_nombre_bastante_largo',
                  'price': 123456.5,
                  'status': 'active',
                },
              ])
              ..json('GET', '/api/v1/exchanges/mine', [longExchange(51, 'pending'), longExchange(50, 'accepted')])
              ..json('GET', '/api/v1/exchanges/51', longExchange(51, 'pending'))
              ..json('GET', '/api/v1/exchanges/50', longExchange(50, 'accepted'))
              ..json('GET', '/api/v1/ratings/eligibility', {
                'eligible': false,
                'reason': 'RATING_DUPLICATE',
                'counterpartId': 2,
                'counterpartName': longName,
                'rating': Fixtures.rating(operationType: 'exchange', operationId: 50, comment: 'Todo bien. ' * 20),
              })
              ..json('GET', '/api/v1/users/2/reputation', {
                'userId': 2,
                'average': 4.5,
                'count': 12345,
                'ratings': [Fixtures.rating(raterName: longName, comment: 'Todo bien. ' * 20)],
              })
              ..json('GET', '/api/v1/users/1/reputation', {
                'userId': 1,
                'average': null,
                'count': 0,
                'ratings': <Object>[],
              }),
            signedIn: true,
            size: entry.value,
            textScale: scale,
            prefs: {'pref.locale': language, 'pref.themeMode': theme},
          );
          app.container.read(scanControllerProvider.notifier).state = ScanState(
            stage: ScanStage.done,
            result: RecognitionResult.fromJson(Fixtures.recognition(withAlternatives: true)),
          );
          final router = app.container.read(routerProvider);
          for (final route in routes) {
            router.go(route);
            await settle(tester, 6);
            final error = tester.takeException();
            expect(error, isNull, reason: 'route $route threw $error');
          }
        });
      }
    }
  }

  testWidgets('keyboard open on login keeps the form scrollable without overflow', (tester) async {
    final app = await pumpApp(tester, size: const Size(360, 640));
    app.container.read(routerProvider).go(Routes.login);
    await settle(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 600);
    addTearDown(tester.view.resetViewInsets);
    await tester.showKeyboard(find.byType(TextFormField).first);
    await settle(tester, 3);
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(
      find.widgetWithText(FilledButton, 'Iniciar sesión'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
  });
}
