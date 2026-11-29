import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:collectionner/app/router/app_router.dart';
import 'package:collectionner/core/widgets/kit.dart';
import 'package:collectionner/features/auth/application/session_controller.dart';
import 'package:collectionner/features/profile/application/avatar_photo.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

import '../support/fake_backend.dart';
import '../support/harness.dart';

/// Changing the profile picture. The camera and gallery are replaced by fixed bytes.
void main() {
  // A 1x1 PNG: enough for the picture to be drawn.
  const pixel = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhWMjWgAAAABJRU5ErkJggg==';
  const stored = 'data:image/jpeg;base64,$pixel';

  Future<TestApp> openEditProfile(
    WidgetTester tester, {
    required FakeBackend backend,
    required Future<Uint8List?> Function(ImageSource) pick,
  }) async {
    final app = await pumpApp(
      tester,
      backend: backend,
      signedIn: true,
      overrides: [avatarPhotoProvider.overrideWithValue(pick)],
    );
    unawaited(app.container.read(routerProvider).push(Routes.editProfile));
    await settle(tester);
    return app;
  }

  Future<void> chooseFromGallery(WidgetTester tester) async {
    await tester.tap(find.text('Cambiar foto'));
    await settle(tester, 4);
    await tester.tap(find.text('Elegir de la galería'));
    await settle(tester);
  }

  testWidgets('a picked photo is uploaded, shown and kept when the profile is saved', (tester) async {
    final sources = <ImageSource>[];
    final backend = Fixtures.standardBackend()
      ..json('PUT', '/api/v1/users/me/avatar', {...Fixtures.user(), 'avatarUrl': stored})
      ..on('PUT', '/api/v1/users/me', (request) => FakeReply(200, {...Fixtures.user(), ...request.data as Map}));
    final app = await openEditProfile(
      tester,
      backend: backend,
      pick: (source) async {
        sources.add(source);
        return base64Decode(pixel);
      },
    );

    await chooseFromGallery(tester);

    expect(sources, [ImageSource.gallery]);
    final upload = app.backend.requests.singleWhere((r) => r.uri.path == '/api/v1/users/me/avatar');
    expect(upload.data, {'contentType': 'image/jpeg', 'content': pixel});
    expect(find.text('Foto actualizada'), findsOneWidget);
    expect(app.container.read(currentUserProvider)?.avatarUrl, stored);
    expect(tester.widget<UserAvatar>(find.byType(UserAvatar)).url, stored);

    await tester.scrollUntilVisible(find.text('Guardar'), 200, scrollable: find.byType(Scrollable).first);
    await settle(tester, 4);
    await tester.tap(find.text('Guardar'));
    await settle(tester);
    final save = app.backend.requests.singleWhere((r) => r.method == 'PUT' && r.uri.path == '/api/v1/users/me');
    expect((save.data as Map)['avatarUrl'], stored);
  });

  testWidgets('closing the picker uploads nothing', (tester) async {
    final app = await openEditProfile(tester, backend: Fixtures.standardBackend(), pick: (_) async => null);

    await chooseFromGallery(tester);

    expect(app.backend.requests.where((r) => r.method == 'PUT'), isEmpty);
    expect(find.text('Foto actualizada'), findsNothing);
  });

  testWidgets('a rejected photo says why and keeps the old picture', (tester) async {
    final backend = Fixtures.standardBackend()
      ..json('PUT', '/api/v1/users/me/avatar', {'status': 400, 'detail': 'La imagen supera 2 MB.'}, status: 400);
    final app = await openEditProfile(tester, backend: backend, pick: (_) async => base64Decode(pixel));

    await chooseFromGallery(tester);

    expect(find.text('La imagen supera 2 MB.'), findsOneWidget);
    expect(app.container.read(currentUserProvider)?.avatarUrl, isNull);
    expect(find.text('Cambiar foto'), findsOneWidget);
  });
}
