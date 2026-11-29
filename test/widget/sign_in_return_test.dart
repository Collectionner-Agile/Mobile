import 'package:collectionner/app/router/app_router.dart';
import 'package:collectionner/features/auth/presentation/auth_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../support/fake_backend.dart';
import '../support/harness.dart';

/// Signing in from a screen that opened the sign-in page on top of itself.
void main() {
  FakeBackend backend() => Fixtures.standardBackend()
    ..json('POST', '/api/v1/auth/login', {
      'token': fakeJwt(),
      'userId': 1,
      'username': 'collector_prime',
      'name': 'Diego Collector',
    })
    ..json('POST', '/api/v1/auth/register', {'token': fakeJwt(), 'user': Fixtures.user()}, status: 201)
    ..json('POST', '/api/v1/users/me/favorites/sync', {'ids': <int>[]})
    ..json('POST', '/api/v1/users/me/watchlist/sync', {'ids': <int>[]})
    ..json('GET', '/api/v1/users/me/notifications', {'items': <Object>[]});

  String location(TestApp app) {
    final config = app.container.read(routerProvider).routerDelegate.currentConfiguration;
    final last = config.matches.last;
    return last is ImperativeRouteMatch ? last.matches.uri.toString() : config.uri.toString();
  }

  Future<void> submitSignIn(WidgetTester tester) async {
    await tester.enterText(find.byType(TextFormField).at(0), 'collector_prime');
    await tester.enterText(find.byType(TextFormField).at(1), 'Password123!');
    await tester.tap(find.widgetWithText(FilledButton, 'Iniciar sesión').last);
    await settle(tester, 30);
  }

  for (final origin in ['/home', '/auctions/7', '/settings']) {
    testWidgets('signing in over $origin closes the sign-in page', (tester) async {
      final app = await pumpApp(tester, backend: backend(), size: const Size(412, 2400));
      final router = app.container.read(routerProvider);
      origin == '/settings' ? router.push(origin) : router.go(origin);
      await settle(tester);
      router.push(Routes.login);
      await settle(tester);

      await submitSignIn(tester);

      expect(app.store.token, isNotNull);
      expect(find.byType(LoginScreen), findsNothing);
      expect(location(app), origin);
    });
  }

  testWidgets('creating an account from there closes it too', (tester) async {
    final app = await pumpApp(tester, backend: backend(), size: const Size(412, 2400));
    final router = app.container.read(routerProvider)..go('/auctions/7');
    await settle(tester);
    router.push(Routes.login);
    await settle(tester);
    await tester.tap(find.widgetWithText(TextButton, 'Crear cuenta'));
    await settle(tester);

    final fields = find.byType(TextFormField);
    final values = ['Diego Collector', 'collector_prime', 'diego@example.pe', 'Password123!', 'Password123!'];
    for (final (index, value) in values.indexed) {
      await tester.enterText(fields.at(index), value);
    }
    final terms = find.byType(Checkbox);
    if (terms.evaluate().isNotEmpty) await tester.tap(terms.first);
    final submit = find.widgetWithText(FilledButton, 'Crear cuenta').last;
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await settle(tester, 30);

    expect(app.store.token, isNotNull);
    expect(find.byType(RegisterScreen), findsNothing);
    expect(location(app), '/auctions/7');
  });
}
