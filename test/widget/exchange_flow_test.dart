import 'dart:async';

import 'package:collectionner/app/router/app_router.dart';
import 'package:collectionner/features/auth/presentation/auth_screens.dart';
import 'package:collectionner/features/catalog/presentation/publish_collectible_screen.dart';
import 'package:collectionner/features/notifications/notices.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_backend.dart';
import '../support/harness.dart';

/// HU07: proposing, answering and following exchanges from the phone.
void main() {
  const tall = Size(412, 2400);
  const wanted = 'Charizard Holo Base Set';
  const offered = 'Walkman Sony TPS-L2';

  Map<String, Object?> own(int id, String name, {int? saleId, int? exchangeId}) => {
    ...Fixtures.collectible(id: id, name: name),
    'ownerId': 1,
    'ownerName': 'collector_prime',
    'saleId': saleId,
    'exchangeId': exchangeId,
    'isLinkedToProcess': saleId != null || exchangeId != null,
  };

  Map<String, Object?> theirs({int? saleId, int? auctionId, int? exchangeId}) => {
    ...Fixtures.collectible(id: 2, name: wanted, category: 'TCG & Cartas'),
    'saleId': saleId,
    'auctionId': auctionId,
    'exchangeId': exchangeId,
    'isLinkedToProcess': saleId != null || auctionId != null || exchangeId != null,
  };

  /// The standard backend with piece 2 of another collector and these pieces of mine.
  FakeBackend backendWith({Map<String, Object?>? piece, List<Map<String, Object?>>? mine}) {
    final requested = piece ?? theirs();
    final myPieces = mine ?? [own(10, offered)];
    final backend = Fixtures.standardBackend()
      ..json('GET', '/api/v1/collectibles', [requested, ...myPieces])
      ..json('GET', '/api/v1/collectibles/2', requested)
      ..json('GET', '/api/v1/collectibles/2/reviews', <Object>[])
      ..json('GET', '/api/v1/collectibles/2/comments', <Object>[]);
    for (final item in myPieces) {
      backend
        ..json('GET', '/api/v1/collectibles/${item['id']}', item)
        ..json('GET', '/api/v1/collectibles/${item['id']}/reviews', <Object>[])
        ..json('GET', '/api/v1/collectibles/${item['id']}/comments', <Object>[]);
    }
    return backend;
  }

  Future<TestApp> open(
    WidgetTester tester,
    String route, {
    required FakeBackend backend,
    bool signedIn = true,
    Size size = tall,
  }) async {
    final app = await pumpApp(tester, backend: backend, signedIn: signedIn, size: size);
    app.container.read(routerProvider).go(route);
    await settle(tester);
    return app;
  }

  Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await settle(tester, 3);
    await tester.tap(finder);
    await settle(tester);
  }

  Future<void> confirmInDialog(WidgetTester tester) =>
      tapAndSettle(tester, find.descendant(of: find.byType(AlertDialog), matching: find.byType(FilledButton)));

  Iterable<Object?> posts(FakeBackend backend, String path) =>
      backend.requests.where((r) => r.method == 'POST' && r.uri.path == path).map((r) => r.data);

  bool enabled(WidgetTester tester, Key key) =>
      tester
          .widget<FilledButton>(find.descendant(of: find.byKey(key), matching: find.byType(FilledButton)))
          .onPressed !=
      null;

  const propose = Key('exchange-propose');
  const submit = Key('exchange-submit');
  const accept = Key('exchange-accept');
  const reject = Key('exchange-reject');
  const cancel = Key('exchange-cancel');

  testWidgets('HU07: another collector’s free piece can be proposed for, my own cannot', (tester) async {
    final app = await open(tester, Routes.collectible(2), backend: backendWith());
    expect(find.byKey(propose), findsOneWidget);
    expect(find.text('Proponer intercambio'), findsOneWidget);

    app.container.read(routerProvider).go(Routes.collectible(10));
    await settle(tester);
    expect(find.byKey(propose), findsNothing);
  });

  testWidgets('HU07: a signed-out person is sent to sign in and comes back to the piece', (tester) async {
    final backend = backendWith()
      ..json('POST', '/api/v1/auth/login', {'token': fakeJwt(), 'userId': 1, 'username': 'collector_prime'})
      ..json('POST', '/api/v1/users/me/favorites/sync', {'ids': <int>[]})
      ..json('POST', '/api/v1/users/me/watchlist/sync', {'ids': <int>[]})
      ..json('GET', '/api/v1/users/me/notifications', {'items': <Object>[]});
    await open(tester, Routes.collectible(2), backend: backend, signedIn: false);

    await tapAndSettle(tester, find.byKey(propose));
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byKey(submit), findsNothing);

    await tester.enterText(find.byType(TextFormField).at(0), 'collector_prime');
    await tester.enterText(find.byType(TextFormField).at(1), 'Password123!');
    await tester.tap(find.widgetWithText(FilledButton, 'Iniciar sesión').last);
    await settle(tester, 30);

    expect(find.byType(LoginScreen), findsNothing);
    expect(find.byKey(propose), findsOneWidget);
    await tapAndSettle(tester, find.byKey(propose));
    expect(find.byKey(submit), findsOneWidget);
  });

  testWidgets('HU07-E1: I pick one of my free pieces, add a message and send the proposal', (tester) async {
    final backend =
        backendWith(
            mine: [
              own(10, offered),
              own(11, 'Polaroid en venta', saleId: 31),
              own(12, 'Vinilo comprometido', exchangeId: 60),
            ],
          )
          ..json('POST', '/api/v1/exchanges', Fixtures.exchange(), status: 201)
          ..json('GET', '/api/v1/exchanges/50', Fixtures.exchange());
    await open(tester, Routes.collectible(2), backend: backend);
    await tapAndSettle(tester, find.byKey(propose));

    // Only free pieces can be offered.
    expect(find.byKey(const Key('offer-10')), findsOneWidget);
    expect(find.byKey(const Key('offer-11')), findsNothing);
    expect(find.byKey(const Key('offer-12')), findsNothing);
    expect(enabled(tester, submit), isFalse);

    await tapAndSettle(tester, find.byKey(const Key('offer-10')));
    await tester.enterText(find.byKey(const Key('exchange-message')), '  ¿Te interesa el cambio?  ');
    await settle(tester, 3);
    await tapAndSettle(tester, find.byKey(submit));

    expect(posts(backend, '/api/v1/exchanges'), [
      {'offeredCollectibleId': 10, 'requestedCollectibleId': 2, 'message': '¿Te interesa el cambio?'},
    ]);
    expect(find.text('Propuesta enviada.'), findsOneWidget);
    // The person lands on the proposal and sees where it stands.
    expect(find.text('Pendiente'), findsOneWidget);
    expect(find.text('Esperando la respuesta de @galaxy_builder. Puedes anular la propuesta.'), findsOneWidget);
  });

  testWidgets('HU07: the message is optional and left out when empty', (tester) async {
    final backend = backendWith()
      ..json('POST', '/api/v1/exchanges', Fixtures.exchange(message: null), status: 201)
      ..json('GET', '/api/v1/exchanges/50', Fixtures.exchange(message: null));
    await open(tester, Routes.collectible(2), backend: backend);
    await tapAndSettle(tester, find.byKey(propose));
    await tapAndSettle(tester, find.byKey(const Key('offer-10')));
    await tapAndSettle(tester, find.byKey(submit));

    expect(posts(backend, '/api/v1/exchanges'), [
      {'offeredCollectibleId': 10, 'requestedCollectibleId': 2},
    ]);
  });

  testWidgets('HU07: with no free piece the sheet leads to publishing one', (tester) async {
    await open(tester, Routes.collectible(2), backend: backendWith(mine: [own(11, 'Polaroid en venta', saleId: 31)]));
    await tapAndSettle(tester, find.byKey(propose));

    expect(find.text('No tienes piezas libres para ofrecer'), findsOneWidget);
    expect(find.byKey(submit), findsNothing);
    await tapAndSettle(tester, find.widgetWithText(OutlinedButton, 'Registrar pieza'));
    expect(find.byType(PublishCollectibleScreen), findsOneWidget);
  });

  for (final (code, status, message) in [
    (
      'EXCHANGE_PIECE_COMMITTED',
      409,
      'Una de las piezas está comprometida en una venta, una subasta o un intercambio pendiente. '
          'Elige otra o vuelve a intentarlo cuando se libere.',
    ),
    ('EXCHANGE_OWN_PIECE', 400, 'Esa pieza es tuya. Elige en el catálogo la pieza de otro coleccionista.'),
    ('EXCHANGE_NOT_OWNER', 403, 'La pieza que ofreces ya no es tuya. Elige otra de tu colección.'),
  ]) {
    testWidgets('HU07-E3: a proposal refused with $code says why and what to do', (tester) async {
      final backend = backendWith()
        ..json('POST', '/api/v1/exchanges', {'detail': 'texto del servidor', 'errorCode': code}, status: status);
      await open(tester, Routes.collectible(2), backend: backend);
      await tapAndSettle(tester, find.byKey(propose));
      await tapAndSettle(tester, find.byKey(const Key('offer-10')));
      await tapAndSettle(tester, find.byKey(submit));

      expect(find.text(message), findsOneWidget);
      expect(find.text('Propuesta enviada.'), findsNothing);
    });
  }

  testWidgets('HU07-E3: a piece taken meanwhile leaves my list of offers', (tester) async {
    var mine = own(10, offered);
    final backend = backendWith()
      ..on('GET', '/api/v1/collectibles', (_) => FakeReply(200, [theirs(), mine, own(13, 'Libro firmado')]))
      ..on('POST', '/api/v1/exchanges', (_) {
        mine = own(10, offered, saleId: 31);
        return const FakeReply(409, {'errorCode': 'EXCHANGE_PIECE_COMMITTED'});
      });
    await open(tester, Routes.collectible(2), backend: backend);
    await tapAndSettle(tester, find.byKey(propose));
    await tapAndSettle(tester, find.byKey(const Key('offer-10')));
    await tapAndSettle(tester, find.byKey(submit));

    expect(find.byKey(const Key('offer-10')), findsNothing);
    expect(find.byKey(const Key('offer-13')), findsOneWidget);
    expect(enabled(tester, submit), isFalse);
  });

  testWidgets('HU07: my committed piece offers no sell, auction, edit or delete, and says why', (tester) async {
    final backend = backendWith(mine: [own(10, offered, exchangeId: 50)])
      ..json('GET', '/api/v1/exchanges/50', Fixtures.exchange());
    await open(tester, Routes.collectible(10), backend: backend);

    expect(find.text('En un intercambio pendiente'), findsOneWidget);
    expect(
      find.text(
        'Ofreces esta pieza en un intercambio pendiente. No puedes editarla, venderla, subastarla, ofrecerla en '
        'otro intercambio ni eliminarla hasta que respondan o anules la propuesta.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.byType(PopupMenuButton<String>));
    await settle(tester, 4);
    expect(find.text('Añadir foto'), findsOneWidget);
    for (final label in ['Editar pieza', 'Vender a precio fijo', 'Subastar pieza', 'Eliminar pieza']) {
      expect(find.text(label), findsNothing, reason: label);
    }
    await tester.tapAt(const Offset(5, 500));
    await settle(tester, 4);

    await tapAndSettle(tester, find.text('Ver el intercambio'));
    expect(find.text('Pendiente'), findsOneWidget);
  });

  testWidgets('HU07: an exchange commitment alone is enough to hide sell and auction', (tester) async {
    final piece = own(10, offered, exchangeId: 50)..['isLinkedToProcess'] = false;
    await open(tester, Routes.collectible(10), backend: backendWith(mine: [piece]));
    await tester.tap(find.byType(PopupMenuButton<String>));
    await settle(tester, 4);

    expect(find.text('Vender a precio fijo'), findsNothing);
    expect(find.text('Subastar pieza'), findsNothing);
    expect(find.text('Editar pieza'), findsNothing);
  });

  testWidgets('HU07: a committed piece cannot be edited through a link, and says why', (tester) async {
    await open(tester, Routes.editCollectible(10), backend: backendWith(mine: [own(10, offered, exchangeId: 50)]));

    expect(
      find.text(
        'No puedes editar una pieza mientras la ofreces en un intercambio pendiente. '
        'Anula la propuesta o espera la respuesta.',
      ),
      findsOneWidget,
    );
    expect(find.byType(TextFormField), findsNothing);
  });

  testWidgets('HU07-E3: a piece its owner offers elsewhere cannot be proposed for, and says why', (tester) async {
    await open(tester, Routes.collectible(2), backend: backendWith(piece: theirs(exchangeId: 61)));

    expect(find.byKey(propose), findsNothing);
    expect(
      find.text(
        'Su dueño ofrece esta pieza en un intercambio pendiente, así que por ahora no se puede proponer por ella.',
      ),
      findsOneWidget,
    );
    expect(find.text('Ver el intercambio'), findsNothing);
  });

  for (final (state, piece) in [('on sale', theirs(saleId: 30)), ('in an auction', theirs(auctionId: 7))]) {
    testWidgets('HU07-E3: a piece $state cannot be proposed for, and says why', (tester) async {
      await open(tester, Routes.collectible(2), backend: backendWith(piece: piece));

      expect(find.byKey(propose), findsNothing);
      expect(
        find.text('Mientras está en venta o en subasta no se puede proponer un intercambio por esta pieza.'),
        findsOneWidget,
      );
    });
  }

  testWidgets('HU07: "Mis intercambios" opens from the profile with received and sent proposals', (tester) async {
    final backend = backendWith()
      ..json('GET', '/api/v1/exchanges/mine', [
        Fixtures.exchange(id: 51, status: 'rejected'),
        Fixtures.exchange(id: 52, proposerId: 2, recipientId: 1),
      ])
      ..json('GET', '/api/v1/exchanges/52', Fixtures.exchange(id: 52, proposerId: 2, recipientId: 1));
    await open(tester, Routes.profile, backend: backend);
    await tapAndSettle(tester, find.text('Mis intercambios'));

    // Received first: what is waiting for my answer.
    expect(find.text('De @galaxy_builder'), findsOneWidget);
    expect(find.text('Pendiente'), findsOneWidget);
    expect(find.text('Ofrecida: $offered'), findsOneWidget);
    expect(find.text('A cambio de: $wanted'), findsOneWidget);
    expect(find.text('Para @galaxy_builder'), findsNothing);

    await tapAndSettle(tester, find.text('Enviadas'));
    expect(find.text('Para @galaxy_builder'), findsOneWidget);
    expect(find.text('Rechazado'), findsOneWidget);

    await tapAndSettle(tester, find.text('Recibidas'));
    await tapAndSettle(tester, find.text('De @galaxy_builder'));
    expect(find.byKey(accept), findsOneWidget);
  });

  testWidgets('HU07: each empty list says what will show up there', (tester) async {
    final backend = backendWith()..json('GET', '/api/v1/exchanges/mine', <Object>[]);
    await open(tester, '/profile/exchanges', backend: backend);

    expect(find.text('Aún no recibiste propuestas'), findsOneWidget);
    await tapAndSettle(tester, find.text('Enviadas'));
    expect(find.text('Aún no enviaste propuestas'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Catálogo'), findsOneWidget);
  });

  testWidgets('HU07: a list that cannot load offers to try again', (tester) async {
    var fail = true;
    final backend = backendWith()
      ..on('GET', '/api/v1/exchanges/mine', (_) => fail ? const FakeReply(500) : const FakeReply(200, <Object>[]));
    await open(tester, '/profile/exchanges', backend: backend);
    fail = false;
    await tapAndSettle(tester, find.text('Reintentar'));

    expect(find.text('Aún no recibiste propuestas'), findsOneWidget);
  });

  /// The detail of exchange 50 as the recipient or the proposer; the server applies [action].
  FakeBackend answering(String action, String result, {int proposerId = 2, int recipientId = 1}) {
    var current = Fixtures.exchange(proposerId: proposerId, recipientId: recipientId);
    return backendWith()
      ..on('GET', '/api/v1/exchanges/50', (_) => FakeReply(200, current))
      ..on('POST', '/api/v1/exchanges/50/$action', (_) {
        current = Fixtures.exchange(status: result, proposerId: proposerId, recipientId: recipientId);
        return FakeReply(200, current);
      });
  }

  testWidgets('HU07-E1: the recipient accepts after confirming and sees it accepted', (tester) async {
    final backend = answering('accept', 'accepted');
    await open(tester, '/exchanges/50', backend: backend);

    expect(find.text('@galaxy_builder te propone este intercambio. Acepta o rechaza.'), findsOneWidget);
    expect(find.text('¿Te interesa el cambio?'), findsOneWidget);
    expect(find.text('Pieza que recibes'), findsOneWidget);
    expect(find.text('Pieza que entregas'), findsOneWidget);
    expect(find.byKey(cancel), findsNothing);

    await tapAndSettle(tester, find.byKey(accept));
    expect(
      find.text('Entregarás «$wanted» y recibirás «$offered». Las piezas cambian de dueño y no se puede deshacer.'),
      findsOneWidget,
    );
    await tapAndSettle(tester, find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextButton)));
    expect(posts(backend, '/api/v1/exchanges/50/accept'), isEmpty);

    await tapAndSettle(tester, find.byKey(accept));
    await confirmInDialog(tester);

    expect(posts(backend, '/api/v1/exchanges/50/accept'), hasLength(1));
    expect(find.text('Aceptado'), findsOneWidget);
    expect(find.text('Intercambio aceptado.'), findsOneWidget);
    expect(find.byKey(accept), findsNothing);
    expect(find.byKey(reject), findsNothing);
    expect(find.text('Pieza que recibiste'), findsOneWidget);
  });

  testWidgets('HU07-E2: the recipient rejects and the status updates', (tester) async {
    final backend = answering('reject', 'rejected');
    await open(tester, '/exchanges/50', backend: backend);

    await tapAndSettle(tester, find.byKey(reject));
    await confirmInDialog(tester);

    expect(posts(backend, '/api/v1/exchanges/50/reject'), hasLength(1));
    expect(find.text('Rechazado'), findsOneWidget);
    expect(find.text('La propuesta fue rechazada. La pieza ofrecida quedó libre.'), findsOneWidget);
    expect(find.byKey(accept), findsNothing);
  });

  testWidgets('HU07-E2: the proposer sees a rejection and has nothing left to answer', (tester) async {
    final backend = backendWith()..json('GET', '/api/v1/exchanges/50', Fixtures.exchange(status: 'rejected'));
    await open(tester, '/exchanges/50', backend: backend);

    expect(find.text('Rechazado'), findsOneWidget);
    for (final key in [accept, reject, cancel]) {
      expect(find.byKey(key), findsNothing);
    }
    expect(find.text('Ver mis intercambios'), findsOneWidget);
  });

  testWidgets('HU07: the proposer can only cancel, and the piece is released', (tester) async {
    final backend = answering('cancel', 'cancelled', proposerId: 1, recipientId: 2);
    await open(tester, '/exchanges/50', backend: backend);

    expect(find.byKey(accept), findsNothing);
    expect(find.byKey(reject), findsNothing);
    await tapAndSettle(tester, find.byKey(cancel));
    await confirmInDialog(tester);

    expect(posts(backend, '/api/v1/exchanges/50/cancel'), hasLength(1));
    expect(find.text('Anulado'), findsOneWidget);
    expect(find.byKey(cancel), findsNothing);
  });

  testWidgets('HU07-E3: accepting is blocked when a piece got committed, and rejecting stays possible', (tester) async {
    final backend = answering('accept', 'accepted')
      ..json('POST', '/api/v1/exchanges/50/accept', {'errorCode': 'EXCHANGE_PIECE_COMMITTED'}, status: 409);
    await open(tester, '/exchanges/50', backend: backend);

    await tapAndSettle(tester, find.byKey(accept));
    await confirmInDialog(tester);

    expect(
      find.text(
        'Una de las dos piezas está ahora en una venta, una subasta u otro intercambio. Si es la tuya, retírala de '
        'allí y acepta de nuevo; si no, espera o rechaza la propuesta.',
      ),
      findsOneWidget,
    );
    expect(find.text('Pendiente'), findsOneWidget);
    expect(find.byKey(reject), findsOneWidget);
  });

  testWidgets('HU07: answering a proposal already closed says so and shows its real status', (tester) async {
    var current = Fixtures.exchange(proposerId: 2, recipientId: 1);
    final backend = backendWith()
      ..on('GET', '/api/v1/exchanges/50', (_) => FakeReply(200, current))
      ..on('POST', '/api/v1/exchanges/50/reject', (_) {
        current = Fixtures.exchange(status: 'cancelled', proposerId: 2, recipientId: 1);
        return const FakeReply(409, {'errorCode': 'EXCHANGE_NOT_PENDING'});
      });
    await open(tester, '/exchanges/50', backend: backend);

    await tapAndSettle(tester, find.byKey(reject));
    await confirmInDialog(tester);

    expect(find.text('Esta propuesta ya fue respondida o anulada. Revisa su estado actualizado.'), findsOneWidget);
    expect(find.text('Anulado'), findsOneWidget);
    expect(find.byKey(reject), findsNothing);
  });

  testWidgets('HU07: an exchange notification opens its detail and back returns', (tester) async {
    final backend = backendWith()
      ..json('GET', '/api/v1/exchanges/50', Fixtures.exchange(proposerId: 2, recipientId: 1))
      ..json('GET', '/api/v1/users/me/notifications', {
        'items': [
          {
            'id': 7,
            'type': 'EXCHANGE_PROPOSED',
            'title': 'Te propusieron un intercambio',
            'body': 'galaxy_builder quiere tu pieza.',
            'createdAt': DateTime.now().toUtc().toIso8601String(),
            'read': false,
            'targetType': 'exchange',
            'targetId': 50,
          },
        ],
      });
    final app = await open(tester, Routes.home, backend: backend);
    unawaited(app.container.read(routerProvider).push(Routes.notifications));
    await settle(tester);

    await tapAndSettle(tester, find.text('Te propusieron un intercambio'));
    expect(find.byKey(accept), findsOneWidget);

    app.container.read(routerProvider).pop();
    await settle(tester);
    expect(find.text('Te propusieron un intercambio'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('HU07: news of an exchange reloads the catalogue, where pieces may have changed owner', (tester) async {
    var items = <Map<String, Object?>>[];
    final backend = backendWith()..on('GET', '/api/v1/users/me/notifications', (_) => FakeReply(200, {'items': items}));
    final app = await open(tester, Routes.home, backend: backend);
    int reads() => backend.requests.where((r) => r.uri.path == '/api/v1/collectibles').length;
    final before = reads();

    items = [
      {
        'id': 8,
        'type': 'EXCHANGE_ACCEPTED',
        'title': 'Aceptaron tu intercambio',
        'body': 'galaxy_builder aceptó tu propuesta.',
        'createdAt': DateTime.now().toUtc().toIso8601String(),
        'read': false,
        'targetType': 'exchange',
        'targetId': 50,
      },
    ];
    await tester.pump(serverNoticesRefreshEvery);
    await settle(tester);

    expect(reads(), greaterThan(before));
    expect(app.container.read(noticesProvider).map((n) => n.route), contains('/exchanges/50'));
  });

  testWidgets('HU07: a signed-out person following an exchange link is asked to sign in', (tester) async {
    await open(tester, '/exchanges/50', backend: backendWith(), signedIn: false);
    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets('HU07: the sheet and the detail fit a small phone with large text', (tester) async {
    final backend = backendWith(
      mine: [own(10, 'Una pieza propia con un nombre larguísimo que no cabe en una sola línea del teléfono')],
    )..json('GET', '/api/v1/exchanges/50', Fixtures.exchange(proposerId: 2, recipientId: 1));
    final app = await pumpApp(tester, backend: backend, signedIn: true, size: const Size(320, 568), textScale: 2);
    app.container.read(routerProvider).go(Routes.collectible(2));
    await settle(tester);
    await tester.scrollUntilVisible(find.byKey(propose), 250, scrollable: find.byType(Scrollable).first);
    await settle(tester, 4);
    // Further down, the reviews header ("Escribir reseña") already overflowed at this size before
    // HU07, by 174 px. Only that one is let through: a second overflow would report as several.
    expect('${tester.takeException()}', anyOf('null', contains('overflowed by 174 pixels')));
    await tapAndSettle(tester, find.byKey(propose));
    await tapAndSettle(tester, find.byKey(const Key('offer-10')));
    await tester.ensureVisible(find.byKey(submit));
    await settle(tester, 3);
    expect(tester.takeException(), isNull);

    app.container.read(routerProvider).go('/exchanges/50');
    await settle(tester);
    await tester.scrollUntilVisible(find.byKey(reject), 200, scrollable: find.byType(Scrollable).first);
    expect(tester.takeException(), isNull);
  });
}
