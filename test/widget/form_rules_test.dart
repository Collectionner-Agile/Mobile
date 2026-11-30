import 'package:collectionner/app/router/app_router.dart';
import 'package:collectionner/core/network/api_exception.dart';
import 'package:collectionner/core/utils/formatters.dart';
import 'package:collectionner/core/utils/validators.dart';
import 'package:collectionner/features/catalog/domain/catalog_models.dart';
import 'package:collectionner/l10n/generated/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_backend.dart';
import '../support/harness.dart';

/// The app's rules are the server's rules.
void main() {
  final spanish = lookupAppLocalizations(const Locale('es'));

  test('a new username takes letters, numbers and underscore only', () {
    final validators = Validators(spanish);

    expect(validators.username('ana_perez9'), isNull);
    expect(validators.username('ana.perez'), spanish.errUsername);
    expect(validators.username('ana-perez'), spanish.errUsername);
    expect(spanish.errUsername, isNot(contains('punto')));
  });

  test('what the server says about a field is shown', () {
    const refused = ApiException(
      ApiErrorKind.validation,
      statusCode: 400,
      errorCode: 'VALIDATION_FAILED',
      detail: 'Los datos enviados no superaron las validaciones requeridas.',
      fieldErrors: {'price': 'El precio admite 2 decimales.', 'name': 'El nombre es muy corto.'},
    );

    final shown = describeError(refused, spanish);

    expect(shown, contains('El precio admite 2 decimales.'));
    expect(shown, contains('El nombre es muy corto.'));
  });

  testWidgets('the location stops at the 100 characters the server keeps', (tester) async {
    await pumpApp(tester, signedIn: true, size: const Size(412, 2400)).then((app) async {
      app.container.read(routerProvider).push(Routes.editProfile);
      await settle(tester);
    });
    final location = find.widgetWithText(TextFormField, 'Ubicación · Opcional');

    await tester.enterText(location, 'L' * 120);

    expect(tester.widget<TextFormField>(location).controller!.text, hasLength(100));
  });

  Collectible rated(int id, String name, double rating, int reviews) => Collectible.fromJson(
    Fixtures.collectible(id: id, name: name)..addAll({'rating': rating, 'reviewCount': reviews}),
  );

  test('sorting by rating leaves pieces nobody reviewed at the end', () {
    // The server gives an unreviewed piece 5.0.
    final sorted = applyCatalogQuery([
      rated(1, 'Sin reseñas', 5, 0),
      rated(2, 'Buena', 4.2, 3),
      rated(3, 'Mejor', 4.9, 1),
    ], sort: CatalogSort.rating);

    expect(sorted.map((piece) => piece.name), ['Mejor', 'Buena', 'Sin reseñas']);
  });

  Future<void> openRatedBoard(WidgetTester tester, List<Map<String, Object?>> pieces) async {
    final backend = Fixtures.standardBackend()..json('GET', '/api/v1/collectibles', pieces);
    final app = await pumpApp(tester, backend: backend, size: const Size(412, 2400));
    app.container.read(routerProvider).push(Routes.trending);
    await settle(tester);
    await tester.tap(find.text('Mejor valoradas'));
    await settle(tester);
  }

  testWidgets('"best rated" lists only reviewed pieces', (tester) async {
    await openRatedBoard(tester, [
      Fixtures.collectible(id: 1, name: 'Sin reseñas')..addAll({'rating': 5.0, 'reviewCount': 0}),
      Fixtures.collectible(id: 2, name: 'Con reseñas')..addAll({'rating': 4.1, 'reviewCount': 2}),
    ]);

    expect(find.text('Con reseñas'), findsOneWidget);
    expect(find.text('Sin reseñas'), findsNothing);
  });

  testWidgets('"best rated" says so when nothing has been reviewed', (tester) async {
    await openRatedBoard(tester, [
      Fixtures.collectible(id: 1, name: 'Sin reseñas')..addAll({'rating': 5.0, 'reviewCount': 0}),
    ]);

    expect(find.text('Todavía no hay piezas con reseñas.'), findsOneWidget);
  });

  /// An auction nobody has bid on: the server accepts the starting price as the first bid.
  Future<TestApp> openBidSheet(WidgetTester tester) async {
    final untouched = Fixtures.auction()..addAll({'bidCount': 0, 'currentHighestBid': 500, 'bids': <Object>[]});
    final backend = Fixtures.standardBackend()
      ..json('GET', '/api/v1/auctions/7', untouched)
      ..json('POST', '/api/v1/auctions/bids', {
        'id': 9,
        'auctionId': 7,
        'amount': 500,
        'bidderId': 1,
        'bidderName': 'collector_prime',
        'createdAt': '2026-10-05T10:00:00Z',
      }, status: 201);
    final app = await pumpApp(tester, backend: backend, signedIn: true, size: const Size(412, 2400));
    app.container.read(routerProvider).go(Routes.auction(7));
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Pujar'));
    await settle(tester);
    return app;
  }

  testWidgets('the first bid can be the starting price', (tester) async {
    final app = await openBidSheet(tester);
    expect(tester.widget<TextFormField>(find.byType(TextFormField)).controller!.text, '500');

    await tester.tap(find.widgetWithText(FilledButton, 'Pujar').last);
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Pujar').last); // confirmation
    await settle(tester, 25);

    final bids = app.backend.requests.where((r) => r.path.endsWith('/auctions/bids'));
    expect(bids, hasLength(1));
    expect((bids.single.data as Map)['amount'], 500);
  });

  testWidgets('before the first bid each quick amount is different', (tester) async {
    await openBidSheet(tester);
    final amounts = <String>{};

    for (var chip = 0; chip < 3; chip++) {
      await tester.tap(find.byType(ActionChip).at(chip));
      await settle(tester);
      amounts.add(tester.widget<TextFormField>(find.byType(TextFormField)).controller!.text);
    }

    expect(amounts, {'510', '520', '550'});
  });
}
