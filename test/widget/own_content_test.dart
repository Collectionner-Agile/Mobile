import 'package:collectionner/app/router/app_router.dart';
import 'package:collectionner/features/auth/presentation/auth_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_backend.dart';
import '../support/harness.dart';

/// Correcting and removing what the signed-in person (user 1) wrote.
void main() {
  Map<String, Object?> comment(int id, int authorId, String body) => {
    'id': id,
    'authorId': authorId,
    'authorName': authorId == 1 ? 'collector_prime' : 'galaxy_builder',
    'body': body,
    'createdAt': '2026-11-20T10:00:00Z',
  };

  Map<String, Object?> review(int id, int userId, String content) => {
    'id': id,
    'userId': userId,
    'userName': userId == 1 ? 'collector_prime' : 'galaxy_builder',
    'content': content,
    'rating': 4,
    'createdAt': '2026-11-20T10:00:00Z',
  };

  Map<String, Object?> post({int authorId = 1}) => {
    'id': 50,
    'title': 'Guía de cartuchos',
    'content': 'Cómo reconocer una etiqueta original.',
    'authorId': authorId,
    'authorName': 'collector_prime',
    'communityId': 1,
    'createdAt': '2026-11-20T10:00:00Z',
    'commentsCount': 2,
  };

  Future<void> open(TestApp app, WidgetTester tester, String route) async {
    app.container.read(routerProvider).go(route);
    await settle(tester);
  }

  Future<void> reveal(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(finder, 300, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(finder);
    await settle(tester, 4);
  }

  Future<void> confirm(WidgetTester tester) async {
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.byType(FilledButton)));
    await settle(tester);
  }

  Iterable<String> deletions(FakeBackend backend) =>
      backend.requests.where((r) => r.method == 'DELETE').map((r) => r.uri.path);

  testWidgets('only my own comment can be removed, after confirming', (tester) async {
    final comments = [comment(7, 1, 'Mi comentario'), comment(8, 2, 'Comentario ajeno')];
    final backend = Fixtures.standardBackend()
      ..json('GET', '/api/v1/posts/50', post(authorId: 2))
      ..on('GET', '/api/v1/posts/50/comments', (_) => FakeReply(200, comments))
      ..on('DELETE', '/api/v1/comments/7', (_) {
        comments.removeWhere((c) => c['id'] == 7);
        return const FakeReply(204);
      });
    final app = await pumpApp(tester, backend: backend, signedIn: true);
    await open(app, tester, Routes.post(50));

    expect(find.byTooltip('Eliminar comentario'), findsOneWidget);
    await reveal(tester, find.byTooltip('Eliminar comentario'));
    await tester.tap(find.byTooltip('Eliminar comentario'));
    await settle(tester, 4);
    expect(deletions(backend), isEmpty);
    await confirm(tester);

    expect(deletions(backend), ['/api/v1/comments/7']);
    expect(find.text('Comentario eliminado.'), findsOneWidget);
    expect(find.text('Mi comentario'), findsNothing);
    expect(find.text('Comentario ajeno'), findsOneWidget);
  });

  testWidgets('a comment on a piece can be removed too, and cancelling keeps it', (tester) async {
    final backend = Fixtures.standardBackend()
      ..json('GET', '/api/v1/collectibles/2', Fixtures.collectible(id: 2))
      ..json('GET', '/api/v1/collectibles/2/comments', [comment(7, 1, 'Mi comentario')])
      ..json('GET', '/api/v1/collectibles/2/reviews', <Object>[]);
    final app = await pumpApp(tester, backend: backend, signedIn: true);
    await open(app, tester, Routes.collectible(2));

    await reveal(tester, find.byTooltip('Eliminar comentario'));
    await tester.tap(find.byTooltip('Eliminar comentario'));
    await settle(tester, 4);
    await tester.tap(find.text('Cancelar'));
    await settle(tester);

    expect(deletions(backend), isEmpty);
    expect(find.text('Mi comentario'), findsOneWidget);
  });

  testWidgets('only my own review can be removed', (tester) async {
    final reviews = [review(11, 1, 'Mi reseña'), review(12, 3, 'Reseña ajena')];
    final backend = Fixtures.standardBackend()
      ..json('GET', '/api/v1/collectibles/2', Fixtures.collectible(id: 2))
      ..on('GET', '/api/v1/collectibles/2/reviews', (_) => FakeReply(200, reviews))
      ..json('GET', '/api/v1/collectibles/2/comments', <Object>[])
      ..on('DELETE', '/api/v1/reviews/11', (_) {
        reviews.removeWhere((r) => r['id'] == 11);
        return const FakeReply(204);
      });
    final app = await pumpApp(tester, backend: backend, signedIn: true);
    await open(app, tester, Routes.collectible(2));

    await reveal(tester, find.byTooltip('Eliminar reseña'));
    expect(find.byTooltip('Eliminar reseña'), findsOneWidget);
    await tester.tap(find.byTooltip('Eliminar reseña'));
    await settle(tester, 4);
    await confirm(tester);

    expect(deletions(backend), ['/api/v1/reviews/11']);
    expect(find.text('Reseña eliminada.'), findsOneWidget);
    expect(find.text('Mi reseña'), findsNothing);
  });

  testWidgets('a non-member is asked to join before commenting on a note', (tester) async {
    final backend = Fixtures.standardBackend()
      ..json('GET', '/api/v1/communities/1', Fixtures.community())
      ..json('GET', '/api/v1/posts/50', post(authorId: 2))
      ..json('GET', '/api/v1/posts/50/comments', <Object>[]);
    final app = await pumpApp(tester, backend: backend, signedIn: true);
    await open(app, tester, Routes.post(50));

    await reveal(tester, find.text('Únete a la comunidad para comentar.'));
    expect(find.byKey(const Key('comment-composer')), findsNothing);

    await tester.tap(find.text('Ver comunidad'));
    await settle(tester);
    expect(find.text('Retro Gaming Preservation'), findsWidgets);
  });

  testWidgets('a member can comment on a note', (tester) async {
    final backend = Fixtures.standardBackend()
      ..json('GET', '/api/v1/communities/1', Fixtures.community(joined: true))
      ..json('GET', '/api/v1/posts/50', post(authorId: 2))
      ..json('GET', '/api/v1/posts/50/comments', <Object>[]);
    final app = await pumpApp(tester, backend: backend, signedIn: true);
    await open(app, tester, Routes.post(50));

    await reveal(tester, find.byKey(const Key('comment-composer')));
    expect(find.text('Únete a la comunidad para comentar.'), findsNothing);
  });

  testWidgets('a guest is offered no delete buttons', (tester) async {
    final backend = Fixtures.standardBackend()
      ..json('GET', '/api/v1/posts/50', post())
      ..json('GET', '/api/v1/posts/50/comments', [comment(7, 1, 'Mi comentario')]);
    final app = await pumpApp(tester, backend: backend);
    await open(app, tester, Routes.post(50));

    expect(find.byTooltip('Eliminar comentario'), findsNothing);
    expect(find.byTooltip('Editar nota'), findsNothing);
  });

  testWidgets('the author corrects a note and sees the change', (tester) async {
    final current = post();
    final backend = Fixtures.standardBackend()
      ..on('GET', '/api/v1/posts/50', (_) => FakeReply(200, current))
      ..json('GET', '/api/v1/posts/50/comments', <Object>[])
      ..on('PUT', '/api/v1/posts/50', (request) {
        current.addAll(Map<String, Object?>.from(request.data as Map));
        return FakeReply(200, current);
      });
    final app = await pumpApp(tester, backend: backend, signedIn: true);
    await open(app, tester, Routes.post(50));

    await tester.tap(find.byTooltip('Editar nota'));
    await settle(tester);
    expect(find.widgetWithText(TextFormField, 'Guía de cartuchos'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, 'Guía de cartuchos'), 'Guía corregida');
    await tester.ensureVisible(find.text('Guardar cambios'));
    await settle(tester, 4);
    await tester.tap(find.text('Guardar cambios'));
    await settle(tester);

    final edit = backend.requests.singleWhere((r) => r.method == 'PUT');
    expect(edit.data, {'title': 'Guía corregida', 'content': 'Cómo reconocer una etiqueta original.'});
    expect(find.text('Cambios guardados'), findsOneWidget);
    expect(find.text('Guía corregida'), findsOneWidget);
    expect(find.text('Guardar cambios'), findsNothing);
  });

  testWidgets('someone else’s note cannot be edited through a link', (tester) async {
    final backend = Fixtures.standardBackend()..json('GET', '/api/v1/posts/50', post(authorId: 2));
    final app = await pumpApp(tester, backend: backend, signedIn: true);
    await open(app, tester, Routes.editPost(50));

    expect(find.text('Solo quien escribió la nota puede editarla.'), findsOneWidget);
    expect(find.byType(TextFormField), findsNothing);
  });

  testWidgets('a guest is sent to sign in before editing a note', (tester) async {
    final app = await pumpApp(tester, backend: Fixtures.standardBackend()..json('GET', '/api/v1/posts/50', post()));
    await open(app, tester, Routes.editPost(50));

    expect(find.byType(LoginScreen), findsOneWidget);
  });
}
