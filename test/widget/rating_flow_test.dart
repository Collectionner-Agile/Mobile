import 'package:collectionner/app/router/app_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_backend.dart';
import '../support/harness.dart';

/// HU09: rating the counterpart of a finished operation and reading reputation.
void main() {
  const tall = Size(412, 2400);
  const create = Key('rating-create');
  const edit = Key('rating-edit');
  const submit = Key('rating-submit');
  const comment = Key('rating-comment');

  Map<String, Object?> sale(String status, {int sellerId = 2, int? buyerId = 1}) => {
    ...Fixtures.sale(status: status),
    'sellerId': sellerId,
    'buyerId': buyerId,
    'sellerConfirmed': status == 'completed',
    'buyerConfirmed': status == 'completed',
  };

  Map<String, Object?> eligibility({bool eligible = true, String? reason, Map<String, Object?>? rating}) => {
    'eligible': eligible,
    'reason': reason,
    'counterpartId': 2,
    'counterpartName': 'galaxy_builder',
    'rating': rating,
  };

  /// Sale 30 completed; [current] answers what the server says about rating it.
  FakeBackend backendWith(Map<String, Object?> Function() current, {String saleStatus = 'completed'}) =>
      Fixtures.standardBackend()
        ..json('GET', '/api/v1/sales/30', sale(saleStatus))
        ..on('GET', '/api/v1/ratings/eligibility', (_) => FakeReply(200, current()));

  Future<TestApp> open(WidgetTester tester, String route, {required FakeBackend backend, Size size = tall}) async {
    final app = await pumpApp(tester, backend: backend, signedIn: true, size: size);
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

  bool enabled(WidgetTester tester, Key key) =>
      tester
          .widget<FilledButton>(find.descendant(of: find.byKey(key), matching: find.byType(FilledButton)))
          .onPressed !=
      null;

  testWidgets('HU09-E1: after a completed sale I rate the other side with stars and a comment', (tester) async {
    Map<String, Object?>? saved;
    final backend = backendWith(() => eligibility(eligible: saved == null, rating: saved))
      ..on('POST', '/api/v1/ratings', (_) => FakeReply(201, saved = Fixtures.rating()));
    await open(tester, Routes.sale(30), backend: backend);

    final asked = backend.requests.singleWhere((r) => r.uri.path == '/api/v1/ratings/eligibility');
    expect(asked.uri.queryParameters, {'operationType': 'sale', 'operationId': '30'});
    await tapAndSettle(tester, find.text('Valorar a @galaxy_builder'));

    expect(enabled(tester, submit), isFalse, reason: 'a score is required');
    await tapAndSettle(tester, find.byKey(const Key('star-4')));
    await tester.enterText(find.byKey(comment), ' Entrega puntual. ');
    await settle(tester, 3);
    await tapAndSettle(tester, find.byKey(submit));

    final post = backend.requests.singleWhere((r) => r.method == 'POST' && r.uri.path == '/api/v1/ratings');
    expect(post.data, {'operationType': 'sale', 'operationId': 30, 'score': 4, 'comment': 'Entrega puntual.'});
    expect(find.text('Valoración enviada.'), findsOneWidget);
    expect(find.text('Tu valoración a @galaxy_builder'), findsOneWidget);
    expect(find.text('Entrega puntual.'), findsOneWidget);
    expect(find.byKey(create), findsNothing);
    expect(find.byKey(edit), findsOneWidget);
    expect(find.textContaining('Puedes editarla hasta el'), findsOneWidget);
  });

  testWidgets('HU09: the comment is optional', (tester) async {
    final backend = backendWith(eligibility)
      ..json('POST', '/api/v1/ratings', Fixtures.rating(comment: null), status: 201);
    await open(tester, Routes.sale(30), backend: backend);
    await tapAndSettle(tester, find.byKey(create));
    await tapAndSettle(tester, find.byKey(const Key('star-5')));
    await tapAndSettle(tester, find.byKey(submit));

    final post = backend.requests.singleWhere((r) => r.method == 'POST' && r.uri.path == '/api/v1/ratings');
    expect(post.data, {'operationType': 'sale', 'operationId': 30, 'score': 5});
  });

  testWidgets('HU09-E1: an accepted exchange also lets me rate the other side', (tester) async {
    final backend = backendWith(eligibility)
      ..json('GET', '/api/v1/exchanges/50', Fixtures.exchange(status: 'accepted'))
      ..json('POST', '/api/v1/ratings', Fixtures.rating(operationType: 'exchange', operationId: 50), status: 201);
    await open(tester, '/exchanges/50', backend: backend);

    final asked = backend.requests.singleWhere((r) => r.uri.path == '/api/v1/ratings/eligibility');
    expect(asked.uri.queryParameters, {'operationType': 'exchange', 'operationId': '50'});
    await tapAndSettle(tester, find.text('Valorar a @galaxy_builder'));
    await tapAndSettle(tester, find.byKey(const Key('star-3')));
    await tapAndSettle(tester, find.byKey(submit));

    final post = backend.requests.singleWhere((r) => r.method == 'POST' && r.uri.path == '/api/v1/ratings');
    expect(post.data, {'operationType': 'exchange', 'operationId': 50, 'score': 3});
  });

  for (final status in ['active', 'reserved', 'cancelled']) {
    testWidgets('HU09-E2: a sale still $status offers no rating', (tester) async {
      final backend = backendWith(eligibility, saleStatus: status);
      await open(tester, Routes.sale(30), backend: backend);

      expect(find.byKey(create), findsNothing);
      expect(backend.requests.where((r) => r.uri.path.startsWith('/api/v1/ratings')), isEmpty);
    });
  }

  for (final status in ['pending', 'rejected', 'cancelled']) {
    testWidgets('HU09-E2: a $status exchange offers no rating', (tester) async {
      final backend = backendWith(eligibility)..json('GET', '/api/v1/exchanges/50', Fixtures.exchange(status: status));
      await open(tester, '/exchanges/50', backend: backend);

      expect(find.byKey(create), findsNothing);
      expect(backend.requests.where((r) => r.uri.path.startsWith('/api/v1/ratings')), isEmpty);
    });
  }

  testWidgets('HU09: someone who took no part in a completed sale is offered no rating', (tester) async {
    final backend = backendWith(eligibility)..json('GET', '/api/v1/sales/30', sale('completed', buyerId: 3));
    await open(tester, Routes.sale(30), backend: backend);

    expect(find.byKey(create), findsNothing);
    expect(backend.requests.where((r) => r.uri.path.startsWith('/api/v1/ratings')), isEmpty);
  });

  for (final (reason, message) in [
    (
      'RATING_NOT_ELIGIBLE',
      'Solo se puede valorar una operación completada. Termina la operación y vuelve a intentarlo.',
    ),
    (
      'RATING_NOT_PARTICIPANT',
      'Solo quienes participaron en la operación pueden valorarse. Abre una de tus operaciones desde tu perfil.',
    ),
  ]) {
    testWidgets('HU09-E2: when the server says $reason there is no button, only the reason', (tester) async {
      await open(tester, Routes.sale(30), backend: backendWith(() => eligibility(eligible: false, reason: reason)));

      expect(find.byKey(create), findsNothing);
      expect(find.text(message), findsOneWidget);
    });
  }

  testWidgets('HU09-E3: a second rating of the same operation is refused and the first one shows', (tester) async {
    var rated = false;
    final backend = backendWith(() => eligibility(eligible: !rated, rating: rated ? Fixtures.rating(score: 2) : null))
      ..on('POST', '/api/v1/ratings', (_) {
        rated = true;
        return const FakeReply(409, {'errorCode': 'RATING_DUPLICATE'});
      });
    await open(tester, Routes.sale(30), backend: backend);
    await tapAndSettle(tester, find.byKey(create));
    await tapAndSettle(tester, find.byKey(const Key('star-5')));
    await tapAndSettle(tester, find.byKey(submit));

    expect(
      find.text('Ya valoraste esta operación. Cierra y revisa tu valoración; durante 7 días puedes editarla.'),
      findsOneWidget,
    );
    expect(find.byKey(submit), findsNothing);
    await tapAndSettle(tester, find.byKey(const Key('rating-close')));
    expect(find.byKey(create), findsNothing);
    expect(find.text('Tu valoración a @galaxy_builder'), findsOneWidget);
    expect(backend.requests.where((r) => r.method == 'POST' && r.uri.path == '/api/v1/ratings'), hasLength(1));
  });

  testWidgets('HU09: within 7 days I can edit my rating', (tester) async {
    var current = Fixtures.rating();
    final backend = backendWith(() => eligibility(eligible: false, reason: 'RATING_DUPLICATE', rating: current))
      ..on('PUT', '/api/v1/ratings/80', (_) => FakeReply(200, current = Fixtures.rating(score: 2, comment: null)));
    await open(tester, Routes.sale(30), backend: backend);
    await tapAndSettle(tester, find.byKey(edit));

    // The form starts from what I said before.
    expect(tester.widget<TextField>(find.byKey(comment)).controller!.text, 'Entrega puntual.');
    expect(enabled(tester, submit), isTrue);
    await tapAndSettle(tester, find.byKey(const Key('star-2')));
    await tester.enterText(find.byKey(comment), '');
    await settle(tester, 3);
    await tapAndSettle(tester, find.byKey(submit));

    final put = backend.requests.singleWhere((r) => r.method == 'PUT');
    expect(put.data, {'score': 2, 'comment': null});
    expect(find.text('Valoración actualizada.'), findsOneWidget);
    expect(find.text('Entrega puntual.'), findsNothing);
  });

  testWidgets('HU09: after 7 days my rating is read-only', (tester) async {
    await open(
      tester,
      Routes.sale(30),
      backend: backendWith(() => eligibility(eligible: false, rating: Fixtures.rating(editable: false))),
    );

    expect(find.text('Tu valoración a @galaxy_builder'), findsOneWidget);
    expect(find.text('El plazo para editarla terminó.'), findsOneWidget);
    expect(find.byKey(edit), findsNothing);
  });

  testWidgets('HU09: an edit the server finds too late says so', (tester) async {
    final backend = backendWith(() => eligibility(eligible: false, rating: Fixtures.rating()))
      ..json('PUT', '/api/v1/ratings/80', {'errorCode': 'RATING_EDIT_WINDOW_CLOSED'}, status: 409);
    await open(tester, Routes.sale(30), backend: backend);
    await tapAndSettle(tester, find.byKey(edit));
    await tapAndSettle(tester, find.byKey(submit));

    expect(find.text('El plazo de 7 días para editar la valoración terminó. Queda como está.'), findsOneWidget);
    expect(find.byKey(const Key('rating-close')), findsOneWidget);
  });

  testWidgets('HU09: a failure that may pass keeps what I wrote and lets me try again', (tester) async {
    final backend = backendWith(eligibility)..json('POST', '/api/v1/ratings', null, status: 500);
    await open(tester, Routes.sale(30), backend: backend);
    await tapAndSettle(tester, find.byKey(create));
    await tapAndSettle(tester, find.byKey(const Key('star-4')));
    await tester.enterText(find.byKey(comment), 'Todo bien');
    await settle(tester, 3);
    await tapAndSettle(tester, find.byKey(submit));

    expect(find.text('Ocurrió un error en el servidor. Inténtalo más tarde.'), findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(comment)).controller!.text, 'Todo bien');
    expect(enabled(tester, submit), isTrue);
  });

  Map<String, Object?> reputation({List<Map<String, Object?>> ratings = const [], num? average, int? count}) => {
    'userId': 2,
    'average': average,
    'count': count ?? ratings.length,
    'ratings': ratings,
  };

  testWidgets('HU09: a collector’s public page shows average, count and recent ratings', (tester) async {
    final backend = Fixtures.standardBackend()
      ..json(
        'GET',
        '/api/v1/users/2/reputation',
        reputation(
          average: 4.5,
          count: 2,
          ratings: [
            Fixtures.rating(id: 82, score: 5, comment: 'Muy cuidadoso.', raterName: 'poke_vault', raterId: 3),
            Fixtures.rating(id: 81, score: 4, comment: null, operationType: 'exchange'),
          ],
        ),
      );
    await pumpApp(tester, backend: backend, size: tall).then((app) async {
      app.container.read(routerProvider).go(Routes.collector(2, name: 'galaxy_builder'));
      await settle(tester);
    });

    expect(find.text('Reputación'), findsOneWidget);
    final section = find.byKey(const Key('reputation-section'));
    expect(find.descendant(of: section, matching: find.text('4.5')), findsOneWidget);
    expect(find.text('2 valoraciones'), findsOneWidget);
    expect(find.text('Valoraciones recientes'), findsOneWidget);
    expect(find.text('@poke_vault'), findsOneWidget);
    expect(find.text('Muy cuidadoso.'), findsOneWidget);
    expect(find.text('@collector_prime'), findsOneWidget);
  });

  testWidgets('HU09: a long reputation shows the three newest, and the rest on request', (tester) async {
    final backend = Fixtures.standardBackend()
      ..json(
        'GET',
        '/api/v1/users/2/reputation',
        reputation(
          average: 4,
          count: 31,
          ratings: [for (var i = 1; i <= 20; i++) Fixtures.rating(id: i, comment: 'Comentario $i.')],
        ),
      );
    await open(tester, Routes.collector(2), backend: backend);

    expect(find.text('31 valoraciones'), findsOneWidget);
    expect(find.text('Comentario 3.'), findsOneWidget);
    expect(find.text('Comentario 4.'), findsNothing);
    await tapAndSettle(tester, find.text('Ver las 20 valoraciones recientes'));
    expect(find.text('Comentario 4.'), findsOneWidget);
  });

  for (final (state, answer) in [
    ('an empty', const FakeReply(200, {'userId': 2, 'average': null, 'count': 0, 'ratings': <Object>[]})),
    ('a failed', const FakeReply(500)),
  ]) {
    testWidgets('HU09: $state reputation stays compact, so the pieces are not pushed away', (tester) async {
      final backend = Fixtures.standardBackend()..on('GET', '/api/v1/users/2/reputation', (_) => answer);
      await open(tester, Routes.collector(2), backend: backend);

      expect(tester.getSize(find.byKey(const Key('reputation-section'))).height, lessThan(200));
    });
  }

  testWidgets('HU09: a collector nobody rated has no invented score', (tester) async {
    final backend = Fixtures.standardBackend()..json('GET', '/api/v1/users/2/reputation', reputation());
    await open(tester, Routes.collector(2), backend: backend);

    expect(find.text('Aún no tiene valoraciones'), findsOneWidget);
    expect(find.text('Aparecen cuando completa una venta o un intercambio y la otra parte lo valora.'), findsOneWidget);
    expect(find.textContaining('0.0'), findsNothing);
  });

  testWidgets('HU09: reputation that cannot load does not hide the page and can be retried', (tester) async {
    var fail = true;
    final backend = Fixtures.standardBackend()
      ..on('GET', '/api/v1/users/2/reputation', (_) => fail ? const FakeReply(500) : FakeReply(200, reputation()));
    await open(tester, Routes.collector(2, name: 'galaxy_builder'), backend: backend);

    expect(find.text('Sus piezas'), findsOneWidget);
    fail = false;
    await tapAndSettle(tester, find.text('Reintentar'));
    expect(find.text('Aún no tiene valoraciones'), findsOneWidget);
  });

  testWidgets('HU09: a "rating received" notification opens the rated person’s page', (tester) async {
    final backend = Fixtures.standardBackend()
      ..json('GET', '/api/v1/users/1', Fixtures.user())
      ..json('GET', '/api/v1/users/1/reputation', {
        'userId': 1,
        'average': 5.0,
        'count': 1,
        'ratings': [Fixtures.rating(raterId: 2, raterName: 'galaxy_builder', ratedId: 1, score: 5)],
      })
      ..json('GET', '/api/v1/users/me/notifications', {
        'items': [
          {
            'id': 9,
            'type': 'RATING_RECEIVED',
            'title': 'Recibiste una valoración',
            'body': 'galaxy_builder te valoró con 5 estrellas.',
            'createdAt': DateTime.now().toUtc().toIso8601String(),
            'read': false,
            'targetType': 'profile',
            'targetId': 1,
          },
        ],
      });
    await open(tester, Routes.notifications, backend: backend);

    await tapAndSettle(tester, find.text('Recibiste una valoración'));
    expect(find.text('Reputación'), findsOneWidget);
    expect(find.text('1 valoración'), findsOneWidget);
    expect(find.text('@galaxy_builder'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('HU09: rating and reputation fit a small phone with large text', (tester) async {
    const longName = 'coleccionista_con_un_nombre_bastante_largo';
    final backend = backendWith(() => {...eligibility(), 'counterpartName': longName})
      ..json('GET', '/api/v1/users/2/reputation', {
        'userId': 2,
        'average': 3.7,
        'count': 12345,
        'ratings': [Fixtures.rating(raterName: longName, comment: 'Palabras ' * 40)],
      });
    final app = await pumpApp(tester, backend: backend, signedIn: true, size: const Size(320, 568), textScale: 2);
    app.container.read(routerProvider).go(Routes.sale(30));
    await settle(tester);
    await tester.scrollUntilVisible(find.byKey(create), 200, scrollable: find.byType(Scrollable).first);
    await settle(tester, 4);
    await tapAndSettle(tester, find.byKey(create));
    await tapAndSettle(tester, find.byKey(const Key('star-5')));
    await tester.ensureVisible(find.byKey(submit));
    await settle(tester, 3);
    expect(tester.takeException(), isNull);

    app.container.read(routerProvider).go(Routes.collector(2));
    await settle(tester);
    await tester.scrollUntilVisible(find.text('@$longName'), 200, scrollable: find.byType(Scrollable).first);
    expect(tester.takeException(), isNull);
  });
}
