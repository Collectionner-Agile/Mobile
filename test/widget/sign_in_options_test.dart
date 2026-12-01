import 'dart:async';

import 'package:collectionner/app/router/app_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import '../support/fake_backend.dart';
import '../support/harness.dart';

/// The sign-in screens only offer what the server can complete.
void main() {
  FakeBackend server({bool google = false, bool? passwordRecovery}) {
    final backend = Fixtures.standardBackend()
      ..json('GET', '/api/v1/auth/oauth/providers', {'google': google, 'github': google});
    if (passwordRecovery != null) {
      backend.json('GET', '/api/v1/auth/features', {'passwordRecovery': passwordRecovery});
    }
    return backend;
  }

  Future<void> open(WidgetTester tester, FakeBackend backend, String route) async {
    await pumpApp(tester, backend: backend);
    unawaited(GoRouter.of(tester.element(find.byType(Scaffold).first)).push(route));
    await settle(tester);
  }

  testWidgets('Google is not offered when the server cannot sign in with it', (tester) async {
    await open(tester, server(), Routes.login);

    expect(find.text('Iniciar sesión'), findsWidgets);
    expect(find.text('Continuar con Google'), findsNothing);
    expect(find.text('o con tu cuenta'), findsNothing);
  });

  testWidgets('Google is offered when the server has it', (tester) async {
    await open(tester, server(google: true), Routes.login);

    expect(find.text('Continuar con Google'), findsOneWidget);
  });

  testWidgets('registration follows the same rule for Google', (tester) async {
    await open(tester, server(), Routes.register);

    expect(find.text('Continuar con Google'), findsNothing);
  });

  testWidgets('password recovery is not offered when no code can be sent', (tester) async {
    await open(tester, server(passwordRecovery: false), Routes.login);

    expect(find.text('¿Olvidaste tu contraseña?'), findsNothing);
  });

  testWidgets('password recovery is offered when the server can send the code', (tester) async {
    await open(tester, server(passwordRecovery: true), Routes.login);

    expect(find.text('¿Olvidaste tu contraseña?'), findsOneWidget);
  });

  testWidgets('a server that does not say leaves both out', (tester) async {
    await open(tester, Fixtures.standardBackend()..routes.remove('GET /api/v1/auth/oauth/providers'), Routes.login);

    expect(find.text('Continuar con Google'), findsNothing);
    expect(find.text('¿Olvidaste tu contraseña?'), findsNothing);
  });
}
