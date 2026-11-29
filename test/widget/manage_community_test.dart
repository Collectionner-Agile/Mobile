import 'package:collectionner/app/router/app_router.dart';
import 'package:collectionner/features/auth/presentation/auth_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_backend.dart';
import '../support/harness.dart';

/// The founder (user 1) corrects and deletes a community.
void main() {
  const path = '/api/v1/communities/1';

  Map<String, Object?> community({int? founderId = 1}) => {
    'id': 1,
    'name': 'Relojeros de Lima',
    'description': 'Relojes antiguos y su restauración.',
    'memberCount': 4,
    'postCount': 0,
    'isJoined': true,
    'founderId': founderId,
  };

  FakeBackend backendWith(Map<String, Object?> current) => Fixtures.standardBackend()
    ..on('GET', path, (_) => FakeReply(200, current))
    ..json('GET', '$path/feed', <Object>[])
    ..on('PUT', path, (request) {
      final body = Map<String, Object?>.from(request.data as Map);
      current.addAll(body);
      return FakeReply(200, current);
    });

  Future<void> open(TestApp app, WidgetTester tester, String route) async {
    app.container.read(routerProvider).go(route);
    await settle(tester);
  }

  Future<void> choose(WidgetTester tester, String option) async {
    await tester.tap(find.byType(PopupMenuButton<String>));
    await settle(tester, 4);
    await tester.tap(find.text(option));
    await settle(tester);
  }

  Future<void> confirm(WidgetTester tester) async {
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.byType(FilledButton)));
    await settle(tester);
  }

  testWidgets('the founder corrects the community', (tester) async {
    final app = await pumpApp(tester, backend: backendWith(community()), signedIn: true);
    await open(app, tester, Routes.community(1));
    await choose(tester, 'Editar comunidad');

    await tester.enterText(find.widgetWithText(TextFormField, 'Relojeros de Lima'), 'Relojeros del Perú');
    await tester.ensureVisible(find.text('Guardar cambios'));
    await settle(tester, 4);
    await tester.tap(find.text('Guardar cambios'));
    await settle(tester);

    final edit = app.backend.requests.singleWhere((r) => r.method == 'PUT');
    expect(edit.data, {'name': 'Relojeros del Perú', 'description': 'Relojes antiguos y su restauración.'});
    expect(find.text('Cambios guardados'), findsOneWidget);
    expect(find.text('Relojeros del Perú'), findsWidgets);
    expect(find.text('Guardar cambios'), findsNothing);
  });

  testWidgets('the founder deletes it after confirming and lands on the list', (tester) async {
    final backend = backendWith(community())..on('DELETE', path, (_) => const FakeReply(204));
    final app = await pumpApp(tester, backend: backend, signedIn: true);
    await open(app, tester, Routes.community(1));
    await choose(tester, 'Eliminar comunidad');
    expect(backend.requests.where((r) => r.method == 'DELETE'), isEmpty);
    await confirm(tester);

    expect(backend.requests.where((r) => r.method == 'DELETE').single.uri.path, path);
    expect(find.text('Comunidad eliminada.'), findsOneWidget);
    expect(app.container.read(routerProvider).state.uri.path, Routes.communities);
  });

  testWidgets('a community with auctions stays, and the server says why', (tester) async {
    final backend = backendWith(community())
      ..json('DELETE', path, {
        'status': 400,
        'detail': 'No se puede eliminar una comunidad que tiene subastas, aunque ya hayan terminado.',
        'errorCode': 'COMMUNITY_HAS_AUCTIONS',
      }, status: 400);
    final app = await pumpApp(tester, backend: backend, signedIn: true);
    await open(app, tester, Routes.community(1));
    await choose(tester, 'Eliminar comunidad');
    await confirm(tester);

    expect(
      find.text('No se puede eliminar una comunidad que tiene subastas, aunque ya hayan terminado.'),
      findsOneWidget,
    );
    expect(app.container.read(routerProvider).state.uri.path, Routes.community(1));
  });

  for (final (who, founder) in [
    ('another member', 2),
    // A server that does not say who founded it: nothing is offered.
    ('an older server', null),
  ]) {
    testWidgets('$who is offered nothing, also through a link', (tester) async {
      final app = await pumpApp(tester, backend: backendWith(community(founderId: founder)), signedIn: true);
      await open(app, tester, Routes.community(1));
      expect(find.byType(PopupMenuButton<String>), findsNothing);

      await open(app, tester, Routes.editCommunity(1));
      expect(find.text('Solo quien fundó la comunidad puede editarla.'), findsOneWidget);
      expect(find.byType(TextFormField), findsNothing);
    });
  }

  testWidgets('a guest is sent to sign in before editing', (tester) async {
    final app = await pumpApp(tester, backend: backendWith(community()));
    await open(app, tester, Routes.editCommunity(1));

    expect(find.byType(LoginScreen), findsOneWidget);
  });
}
