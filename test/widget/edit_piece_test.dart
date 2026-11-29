import 'package:collectionner/app/router/app_router.dart';
import 'package:collectionner/features/auth/presentation/auth_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_backend.dart';
import '../support/harness.dart';

/// Correcting a published piece from the phone.
void main() {
  const path = '/api/v1/collectibles/3';

  Map<String, Object?> piece({int ownerId = 1, int? auctionId, int? saleId}) => {
    ...Fixtures.collectible(id: 3, name: 'Reloj Omega Seamaster 1968', category: 'Relojería Vintage', value: 640.5),
    'ownerId': ownerId,
    'auctionId': auctionId,
    'saleId': saleId,
    'isLinkedToProcess': auctionId != null || saleId != null,
  };

  /// The standard backend, serving [current] as piece 3 and storing the edits sent to it.
  FakeBackend backendWith(Map<String, Object?> current) {
    final backend = Fixtures.standardBackend();
    backend
      ..on('GET', path, (_) => FakeReply(200, current))
      ..on('PUT', path, (request) {
        final body = Map<String, Object?>.from(request.data as Map);
        // Like the server, a missing main image keeps the stored one.
        if (body['primaryImageUrl'] == null) body.remove('primaryImageUrl');
        current.addAll(body);
        return FakeReply(200, current);
      });
    return backend;
  }

  Future<void> open(TestApp app, WidgetTester tester, String route) async {
    app.container.read(routerProvider).go(route);
    await settle(tester);
  }

  Future<void> openMenu(WidgetTester tester) async {
    await tester.tap(find.byType(PopupMenuButton<String>));
    await settle(tester, 4);
  }

  Finder field(String label) => find.widgetWithText(TextFormField, label);

  String textOf(WidgetTester tester, String label) => tester
      .widget<EditableText>(find.descendant(of: field(label), matching: find.byType(EditableText)))
      .controller
      .text;

  Future<void> save(WidgetTester tester) async {
    final button = find.text('Guardar cambios');
    await tester.scrollUntilVisible(button, 300, scrollable: find.byType(Scrollable).first);
    await settle(tester, 4);
    await tester.tap(button);
    await settle(tester);
  }

  Iterable<Object?> sentEdits(FakeBackend backend) =>
      backend.requests.where((request) => request.method == 'PUT').map((request) => request.data);

  testWidgets('the owner corrects a piece and sees the change on its page', (tester) async {
    final app = await pumpApp(tester, backend: backendWith(piece()), signedIn: true);
    await open(app, tester, Routes.collectible(3));
    await openMenu(tester);
    await tester.tap(find.text('Editar pieza'));
    await settle(tester);

    expect(textOf(tester, 'Nombre de la pieza'), 'Reloj Omega Seamaster 1968');
    expect(textOf(tester, 'Descripción'), 'Cartucho original con caja y manual en muy buen estado.');
    expect(textOf(tester, 'Valor declarado (S/)'), '640.50');
    expect(textOf(tester, 'Categoría · Opcional'), 'Relojería Vintage');
    expect(textOf(tester, 'Año · Opcional'), '1998');

    await tester.enterText(field('Nombre de la pieza'), '  Omega Seamaster 300  ');
    await save(tester);

    expect(sentEdits(app.backend), [
      {
        'name': 'Omega Seamaster 300',
        'description': 'Cartucho original con caja y manual en muy buen estado.',
        'value': 640.5,
        'category': 'Relojería Vintage',
        'eraYear': 1998,
        // The stored photo is kept, not sent back.
        'primaryImageUrl': null,
      },
    ]);
    expect(find.text('Cambios guardados'), findsOneWidget);
    expect(find.text('Omega Seamaster 300'), findsWidgets);
    expect(find.text('Guardar cambios'), findsNothing);
  });

  testWidgets('a whole amount is shown without decimals and an emptied year is cleared', (tester) async {
    final app = await pumpApp(tester, backend: backendWith(piece()..['value'] = 890), signedIn: true);
    await open(app, tester, Routes.editCollectible(3));

    expect(textOf(tester, 'Valor declarado (S/)'), '890');
    await tester.scrollUntilVisible(field('Año · Opcional'), 200, scrollable: find.byType(Scrollable).first);
    await tester.enterText(field('Año · Opcional'), '');
    await save(tester);

    expect((sentEdits(app.backend).single! as Map)['eraYear'], isNull);
  });

  testWidgets('a rejected edit keeps what was typed and says why', (tester) async {
    final backend = backendWith(piece())
      ..json('PUT', path, {'status': 400, 'detail': 'El nombre no es válido.'}, status: 400);
    final app = await pumpApp(tester, backend: backend, signedIn: true);
    await open(app, tester, Routes.editCollectible(3));

    await tester.enterText(field('Nombre de la pieza'), 'Otro nombre');
    await save(tester);

    expect(find.text('El nombre no es válido.'), findsOneWidget);
    expect(find.text('Cambios guardados'), findsNothing);
    await tester.scrollUntilVisible(field('Nombre de la pieza'), -300, scrollable: find.byType(Scrollable).first);
    expect(textOf(tester, 'Nombre de la pieza'), 'Otro nombre');
  });

  for (final (reason, linked) in [('in an auction', piece(auctionId: 7)), ('on sale', piece(saleId: 30))]) {
    testWidgets('a piece $reason cannot be edited', (tester) async {
      final backend = backendWith(linked)..json('GET', '/api/v1/sales/30', {'detail': 'not needed here'}, status: 404);
      final app = await pumpApp(tester, backend: backend, signedIn: true);
      await open(app, tester, Routes.collectible(3));
      await openMenu(tester);
      expect(find.text('Añadir foto'), findsOneWidget);
      expect(find.text('Editar pieza'), findsNothing);

      await open(app, tester, Routes.editCollectible(3));
      expect(find.text('No puedes editar una pieza mientras está en venta o en subasta.'), findsOneWidget);
      expect(find.byType(TextFormField), findsNothing);
    });
  }

  testWidgets('someone else’s piece cannot be edited through a link', (tester) async {
    final app = await pumpApp(tester, backend: backendWith(piece(ownerId: 2)), signedIn: true);
    await open(app, tester, Routes.editCollectible(3));

    expect(find.text('Solo quien publicó la pieza puede editarla.'), findsOneWidget);
    expect(find.byType(TextFormField), findsNothing);
  });

  testWidgets('a guest is sent to sign in before editing', (tester) async {
    final app = await pumpApp(tester, backend: backendWith(piece()));
    await open(app, tester, Routes.editCollectible(3));

    expect(find.byType(LoginScreen), findsOneWidget);
  });
}
