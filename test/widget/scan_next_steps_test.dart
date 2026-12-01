import 'dart:convert';

import 'package:collectionner/app/router/app_router.dart';
import 'package:collectionner/core/widgets/collectible_image.dart';
import 'package:collectionner/features/catalog/presentation/publish_collectible_screen.dart';
import 'package:collectionner/features/favorites/favorites.dart';
import 'package:collectionner/features/recognition/application/scan_controller.dart';
import 'package:collectionner/features/recognition/application/scan_history.dart';
import 'package:collectionner/features/recognition/domain/recognition_models.dart';
import 'package:collectionner/features/recognition/presentation/camera_screen.dart';
import 'package:collectionner/features/recognition/presentation/scan_result_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_backend.dart';
import '../support/harness.dart';

/// What the server answers for one case of the scanner.
Map<String, Object?> _answer({
  required String status,
  required String action,
  required String reason,
  bool detected = true,
  Map<String, Object?>? match = const {},
}) {
  final json = Fixtures.recognition(status: status, action: action)
    ..['reason_code'] = reason
    ..['reason'] = 'motivo $reason'
    ..['detected'] = detected
    ..['alternatives'] = <Object>[];
  if (!detected) json['product_name'] = null;
  json['catalog_match'] = match == null
      ? null
      : {
          'collectible_id': 4,
          'name': 'Lego Millennium Falcon 75192',
          'category': 'Lego & Sets',
          'image_url': null,
          'score': 0.82,
          'auction_id': null,
          'auction_open': false,
          ...match,
        };
  return json;
}

Future<TestApp> _show(WidgetTester tester, Map<String, Object?> json, {Size size = const Size(412, 2600)}) async {
  final app = await pumpApp(tester, signedIn: true, size: size);
  app.container.read(scanControllerProvider.notifier).state = ScanState(
    stage: ScanStage.done,
    imagePath: '/tmp/photo.jpg',
    result: RecognitionResult.fromJson(json),
  );
  app.container.read(routerProvider).push(Routes.scanResult);
  await settle(tester);
  return app;
}

Future<void> _tap(WidgetTester tester, String label) async {
  final target = find.text(label);
  await tester.ensureVisible(target);
  await settle(tester, 2);
  await tester.tap(target);
  await settle(tester);
}

PublishPrefill _prefill(WidgetTester tester) =>
    tester.widget<PublishCollectibleScreen>(find.byType(PublishCollectibleScreen)).prefill!;

void _expectNone(List<String> labels) {
  for (final label in labels) {
    expect(find.text(label), findsNothing, reason: label);
  }
}

void _expectAll(List<String> labels) {
  for (final label in labels) {
    expect(find.text(label), findsOneWidget, reason: label);
  }
}

/// The result's actions are the full-width buttons, stacked: none may touch the next one.
void _expectSpacedButtons(WidgetTester tester) {
  final buttons = find.bySubtype<ButtonStyleButton>();
  final stacked = [
    for (var i = 0; i < buttons.evaluate().length; i++) tester.getRect(buttons.at(i)),
  ].where((rect) => rect.width > 300).toList()..sort((a, b) => a.top.compareTo(b.top));
  expect(stacked.length, greaterThanOrEqualTo(3));
  for (var i = 1; i < stacked.length; i++) {
    expect(stacked[i].top - stacked[i - 1].bottom, greaterThanOrEqualTo(8), reason: 'buttons ${i - 1} and $i');
  }
}

void main() {
  for (final available in [true, false]) {
    testWidgets('the photo preview offers cropping only where it works: $available', (tester) async {
      final app = await pumpApp(
        tester,
        signedIn: true,
        overrides: [photoCropAvailableProvider.overrideWithValue(available)],
      );
      app.container.read(scanControllerProvider.notifier).state = const ScanState(
        stage: ScanStage.preview,
        imagePath: '/tmp/photo.jpg',
      );
      app.container.read(routerProvider).go(Routes.scan);
      await settle(tester);

      expect(find.text('Girar'), findsOneWidget);
      expect(find.text('Recortar'), available ? findsOneWidget : findsNothing);
    });
  }

  group('a match to be verified', () {
    Map<String, Object?> weak() =>
        _answer(status: 'requires_verification', action: 'review_matches', reason: 'WEAK_MATCH');

    testWidgets('shows what to do before the details of the photo', (tester) async {
      await _show(tester, weak(), size: const Size(412, 915));

      final details = tester.getTopLeft(find.text('Texto visible', skipOffstage: false)).dy;
      for (final label in ['Elige la pieza correcta para continuar.', 'Ver ficha', 'Ninguna es: registrar mi pieza']) {
        expect(tester.getTopLeft(find.text(label, skipOffstage: false)).dy, lessThan(details), reason: label);
      }
    });

    testWidgets('leaves room between its buttons', (tester) async {
      await _show(tester, weak());

      _expectSpacedButtons(tester);
    });

    testWidgets('offers registering your own piece when none of them is it', (tester) async {
      final app = await _show(tester, weak());

      await _tap(tester, 'Ninguna es: registrar mi pieza');

      expect(_prefill(tester).name, 'Lego Millennium Falcon');
      expect(_prefill(tester).photoPath, '/tmp/photo.jpg');
      expect(_prefill(tester).analysisId, 'a1');
      final sent = app.backend.requests.lastWhere((r) => r.uri.path == '/api/v1/recognition/a1/feedback').data;
      expect(sent, {'verdict': 'incorrect', 'implicit': true});
    });
  });

  group('a photo that was not enough', () {
    for (final reason in ['IMAGE_NOT_USABLE', 'LOW_CONFIDENCE']) {
      testWidgets('$reason offers another photo or typing it in', (tester) async {
        await _show(
          tester,
          _answer(status: 'requires_verification', action: 'retake_photo', reason: reason, match: null),
        );

        _expectAll(['Tomar otra foto', 'Elegir de la galería', 'Registrar a mano', 'Nuevo escaneo']);
      });
    }

    testWidgets('taking another photo opens the camera and returns with the new one', (tester) async {
      final app = await _show(
        tester,
        _answer(status: 'requires_verification', action: 'retake_photo', reason: 'LOW_CONFIDENCE', match: null),
      );

      await _tap(tester, 'Tomar otra foto');
      expect(find.byType(CameraScreen), findsOneWidget);
      app.container.read(routerProvider).pop('/tmp/second.jpg');
      await settle(tester);

      expect(app.container.read(scanControllerProvider).imagePath, '/tmp/second.jpg');
      expect(app.container.read(scanControllerProvider).stage, ScanStage.preview);
      expect(find.byType(ScanResultScreen), findsNothing);
    });

    testWidgets('closing the camera without a photo keeps the result', (tester) async {
      final app = await _show(
        tester,
        _answer(status: 'requires_verification', action: 'retake_photo', reason: 'LOW_CONFIDENCE', match: null),
      );

      await _tap(tester, 'Tomar otra foto');
      app.container.read(routerProvider).pop();
      await settle(tester);

      expect(find.byType(ScanResultScreen), findsOneWidget);
    });

    for (final reason in ['NOT_A_COLLECTIBLE', 'NO_PRODUCT_DETECTED']) {
      testWidgets('$reason lets the person say it is a collectible after all', (tester) async {
        await _show(
          tester,
          _answer(
            status: 'unsupported_product',
            action: 'retake_photo',
            reason: reason,
            detected: reason == 'NOT_A_COLLECTIBLE',
            match: null,
          ),
        );

        await _tap(tester, 'Sí es coleccionable: registrar a mano');

        expect(_prefill(tester).photoPath, '/tmp/photo.jpg');
      });
    }
  });

  group('how the piece is offered', () {
    testWidgets('on sale: says so, with the price, and leads to buying it', (tester) async {
      await _show(
        tester,
        _answer(
          status: 'available',
          action: 'view_record',
          reason: 'ON_SALE',
          match: {'sale_id': 12, 'sale_status': 'active', 'sale_price': 350},
        ),
      );

      expect(find.text('En venta'), findsOneWidget);
      expect(find.text('En venta · S/ 350'), findsOneWidget);
      _expectAll(['Ver y comprar', 'Tengo una igual: registrarla']);
      _expectNone(['Disponible en subasta', 'Ver subasta y pujar']);
    });

    testWidgets('reserved: says someone is buying it', (tester) async {
      await _show(
        tester,
        _answer(
          status: 'unavailable',
          action: 'view_record',
          reason: 'SALE_RESERVED',
          match: {'sale_id': 12, 'sale_status': 'reserved', 'sale_price': 350},
        ),
      );

      expect(find.text('Reservada'), findsWidgets);
      _expectAll(['Ver ficha', 'Guardar en favoritos', 'Tengo una igual: registrarla']);
      _expectNone(['Ver y comprar', 'Registrada, no ofertada']);
    });

    testWidgets('in an auction: bid, or register the one you also have', (tester) async {
      await _show(
        tester,
        _answer(
          status: 'available',
          action: 'place_bid',
          reason: 'OPEN_AUCTION',
          match: {'auction_id': 7, 'auction_open': true},
        ),
      );

      _expectAll(['Ver subasta y pujar', 'Tengo una igual: registrarla']);
    });

    testWidgets('not offered: says what to expect and saves it for later', (tester) async {
      final app = await _show(tester, _answer(status: 'unavailable', action: 'view_record', reason: 'NOT_OFFERED'));

      expect(find.textContaining('la app no envía avisos'), findsOneWidget);
      await _tap(tester, 'Guardar en favoritos');

      expect(app.container.read(favoritesProvider), contains(4));
      expect(find.text('Quitar de favoritos'), findsOneWidget);
    });

    for (final (reason, action, button, extra) in [
      ('OWN_NOT_OFFERED', 'view_record', 'Ver mi pieza', <String, Object?>{}),
      ('OWN_ON_SALE', 'view_record', 'Ver mi pieza', {'sale_id': 12, 'sale_status': 'active', 'sale_price': 350}),
      ('OWN_OPEN_AUCTION', 'view_record', 'Ver mi subasta', {'auction_id': 7, 'auction_open': true}),
    ]) {
      testWidgets('$reason: says it is yours and never offers to buy, bid or copy it', (tester) async {
        await _show(
          tester,
          _answer(
            status: reason == 'OWN_NOT_OFFERED' ? 'unavailable' : 'available',
            action: action,
            reason: reason,
            match: {...extra, 'owned_by_me': true},
          ),
        );

        expect(find.text('Tu pieza'), findsOneWidget);
        expect(find.text(button), findsOneWidget);
        _expectNone(['Ver subasta y pujar', 'Ver y comprar', 'Tengo una igual: registrarla', 'Guardar en favoritos']);
        expect(find.textContaining('la app no envía avisos'), findsNothing);
      });
    }
  });

  group('a confirmed match that is wrong', () {
    const wrong = 'No es esta: registrar mi pieza';

    for (final (reason, status, action, extra) in [
      ('OWN_NOT_OFFERED', 'unavailable', 'view_record', <String, Object?>{'owned_by_me': true}),
      ('OWN_ON_SALE', 'available', 'view_record', {'owned_by_me': true, 'sale_id': 12, 'sale_status': 'active'}),
      ('OWN_OPEN_AUCTION', 'available', 'view_record', {'owned_by_me': true, 'auction_id': 7, 'auction_open': true}),
      ('NOT_OFFERED', 'unavailable', 'view_record', <String, Object?>{}),
      ('ON_SALE', 'available', 'view_record', {'sale_id': 12, 'sale_status': 'active'}),
      ('SALE_RESERVED', 'unavailable', 'view_record', {'sale_id': 12, 'sale_status': 'reserved'}),
      ('OPEN_AUCTION', 'available', 'place_bid', {'auction_id': 7, 'auction_open': true}),
    ]) {
      testWidgets('$reason still lets you register what you scanned', (tester) async {
        final app = await _show(tester, _answer(status: status, action: action, reason: reason, match: extra));

        await _tap(tester, wrong);

        // What the camera saw, not the record it was mistaken for.
        expect(_prefill(tester).name, 'Lego Millennium Falcon');
        expect(_prefill(tester).photoPath, '/tmp/photo.jpg');
        final sent = app.backend.requests.lastWhere((r) => r.uri.path == '/api/v1/recognition/a1/feedback').data;
        expect(sent, {'verdict': 'incorrect', 'implicit': true});
      });
    }

    testWidgets('is offered next to the other steps, before the details of the photo', (tester) async {
      await _show(
        tester,
        _answer(status: 'unavailable', action: 'view_record', reason: 'OWN_NOT_OFFERED', match: {'owned_by_me': true}),
        size: const Size(412, 915),
      );

      final details = tester.getTopLeft(find.text('Texto visible', skipOffstage: false)).dy;
      expect(tester.getTopLeft(find.text(wrong, skipOffstage: false)).dy, lessThan(details));
    });

    testWidgets('is not repeated while the match is still being chosen', (tester) async {
      await _show(tester, _answer(status: 'requires_verification', action: 'review_matches', reason: 'WEAK_MATCH'));

      _expectAll(['Ninguna es: registrar mi pieza']);
      _expectNone([wrong]);
    });
  });

  testWidgets('after saying it is wrong, the corrected piece can be registered', (tester) async {
    await _show(tester, _answer(status: 'unavailable', action: 'view_record', reason: 'NOT_OFFERED'));

    await _tap(tester, 'No, corregir');
    await tester.enterText(find.widgetWithText(TextField, 'Nombre correcto'), 'Lego Falcon 7965');
    await tester.enterText(find.widgetWithText(TextField, 'Categoría correcta'), 'Lego');
    await tester.tap(find.text('Enviar corrección'));
    await settle(tester);
    await _tap(tester, 'Registrar mi pieza');

    expect(_prefill(tester).name, 'Lego Falcon 7965');
    expect(_prefill(tester).category, 'Lego');
  });

  group('from the history', () {
    Map<String, Object?> unknown() =>
        _answer(status: 'not_in_catalog', action: 'register_item', reason: 'NO_CATALOG_MATCH', match: null);

    Future<void> openHistory(WidgetTester tester, TestApp app) async {
      app.container.read(routerProvider).push(Routes.scanHistory);
      await settle(tester);
    }

    testWidgets('a scan with no match opens its result again, with the same next steps', (tester) async {
      final app = await pumpApp(tester, signedIn: true, size: const Size(412, 2600));
      await app.container.read(scanHistoryProvider.notifier).record(RecognitionResult.fromJson(unknown()));
      await openHistory(tester, app);

      await _tap(tester, 'Lego Millennium Falcon');

      expect(find.byType(ScanResultScreen), findsOneWidget);
      expect(find.textContaining('La disponibilidad pudo cambiar'), findsOneWidget);
      await _tap(tester, 'Registrar esta pieza');
      expect(_prefill(tester).analysisId, 'a1');
      expect(_prefill(tester).photoPath, isNull, reason: 'the photo of a past scan may be gone');
    });

    // A 1x1 PNG: pieces' own photos travel inside the answer, and are too big to keep in the history.
    const photo =
        'data:image/png;base64,'
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';

    Map<String, Object?> withPhotos() {
      final json = _answer(
        status: 'requires_verification',
        action: 'review_matches',
        reason: 'AMBIGUOUS_MATCH',
        match: {'image_url': photo},
      );
      json['alternatives'] = [
        {'collectible_id': 2, 'name': 'Charizard Holo Base Set', 'score': 0.74, 'image_url': photo},
      ];
      return json;
    }

    Finder showing(String url) => find.byWidgetPredicate((widget) => widget is CollectibleImage && widget.url == url);

    Iterable<String> pieceRequests(TestApp app) => app.backend.requests
        .map((request) => request.uri.path)
        .where((path) => RegExp(r'^/api/v1/collectibles/\d+$').hasMatch(path));

    testWidgets("a past result shows the pieces' photos again", (tester) async {
      final app = await pumpApp(tester, signedIn: true, size: const Size(412, 2600));
      for (final id in [4, 2]) {
        app.backend.json('GET', '/api/v1/collectibles/$id', Fixtures.collectible(id: id)..['primaryImageUrl'] = photo);
      }
      await app.container.read(scanHistoryProvider.notifier).record(RecognitionResult.fromJson(withPhotos()));
      expect(jsonEncode(app.container.read(scanHistoryProvider).first.result), isNot(contains('data:')));
      await openHistory(tester, app);

      await _tap(tester, 'Lego Millennium Falcon');

      expect(showing(photo), findsNWidgets(2));
    });

    testWidgets('a piece that cannot be loaded any more keeps an illustration', (tester) async {
      final app = await pumpApp(tester, signedIn: true, size: const Size(412, 2600));
      for (final id in [4, 2]) {
        app.backend.json('GET', '/api/v1/collectibles/$id', {'detail': 'gone'}, status: 404);
      }
      await app.container.read(scanHistoryProvider.notifier).record(RecognitionResult.fromJson(withPhotos()));
      await openHistory(tester, app);

      await _tap(tester, 'Lego Millennium Falcon');

      expect(tester.takeException(), isNull);
      expect(showing(photo), findsNothing);
      expect(showing('/assets/collectibles/records/star-destroyer-model.webp'), findsOneWidget);
    });

    testWidgets('a result just scanned already has its photos and asks for nothing', (tester) async {
      final app = await _show(tester, withPhotos());

      expect(showing(photo), findsNWidgets(2));
      expect(pieceRequests(app), isEmpty);
    });

    testWidgets('a weak match is verified again instead of opening the piece as if confirmed', (tester) async {
      final app = await pumpApp(tester, signedIn: true, size: const Size(412, 2600));
      await app.container
          .read(scanHistoryProvider.notifier)
          .record(
            RecognitionResult.fromJson(
              _answer(status: 'requires_verification', action: 'review_matches', reason: 'WEAK_MATCH'),
            ),
          );
      await openHistory(tester, app);

      await _tap(tester, 'Lego Millennium Falcon');

      expect(find.text('Ninguna es: registrar mi pieza'), findsOneWidget);
    });

    testWidgets('once registered it leads to your piece, not to registering it twice', (tester) async {
      final app = await pumpApp(tester, signedIn: true, size: const Size(412, 2600));
      final history = app.container.read(scanHistoryProvider.notifier);
      await history.record(RecognitionResult.fromJson(unknown()));
      await history.markPublished('a1', 2);
      await openHistory(tester, app);

      await _tap(tester, 'Lego Millennium Falcon');

      _expectAll(['Ya registraste esta pieza desde este escaneo.', 'Ver mi pieza']);
      expect(find.text('Registrar esta pieza'), findsNothing);
    });

    for (final way in ['Nuevo escaneo', 'Tomar otra foto']) {
      testWidgets('"$way" on a past result goes back to the scanner', (tester) async {
        final app = await pumpApp(tester, signedIn: true, size: const Size(412, 2600));
        await app.container.read(scanHistoryProvider.notifier).record(RecognitionResult.fromJson(unknown()));
        await openHistory(tester, app);
        await _tap(tester, 'Lego Millennium Falcon');

        await _tap(tester, way);
        if (way == 'Tomar otra foto') {
          expect(find.byType(CameraScreen), findsOneWidget);
          app.container.read(routerProvider).pop('/tmp/again.jpg');
          await settle(tester);
          expect(app.container.read(scanControllerProvider).imagePath, '/tmp/again.jpg');
        }

        expect(tester.takeException(), isNull);
        expect(find.byType(ScanResultScreen), findsNothing);
        expect(app.container.read(routerProvider).state.uri.path, Routes.scan);
      });
    }

    testWidgets('publishing from a scan marks that scan as registered', (tester) async {
      final backend = Fixtures.standardBackend()
        ..json('POST', '/api/v1/collectibles', Fixtures.collectible(id: 99, value: 100), status: 201);
      final app = await pumpApp(tester, backend: backend, signedIn: true, size: const Size(412, 2600));
      await app.container.read(scanHistoryProvider.notifier).record(RecognitionResult.fromJson(unknown()));
      await openHistory(tester, app);
      await _tap(tester, 'Lego Millennium Falcon');
      await _tap(tester, 'Registrar esta pieza');

      await tester.enterText(find.widgetWithText(TextFormField, 'Valor declarado (S/)'), '100');
      await tester.tap(find.byType(DropdownButtonFormField<int>));
      await settle(tester);
      await tester.tap(find.text('Retro Gaming Preservation').last);
      await settle(tester);
      await _tap(tester, 'Publicar en el archivo');

      expect(app.container.read(scanHistoryProvider).single.publishedCollectibleId, 99);
    });

    testWidgets('a scan of which only the summary is left says what to do', (tester) async {
      final app = await pumpApp(
        tester,
        signedIn: true,
        prefs: {
          'pref.scanHistory': '[{"id":"old","at":"2026-11-01T10:00:00Z","detected":true,"status":"notInCatalog","name":"Pieza antigua"}]',
        },
      );
      await openHistory(tester, app);

      await _tap(tester, 'Pieza antigua');

      expect(find.text('De este escaneo solo queda el resumen. Escanea la pieza otra vez.'), findsOneWidget);
    });

    testWidgets('keeps the result without the photos that came inside it', (tester) async {
      final app = await pumpApp(tester, signedIn: true);
      await app.container
          .read(scanHistoryProvider.notifier)
          .record(
            RecognitionResult.fromJson(
              _answer(
                status: 'unavailable',
                action: 'view_record',
                reason: 'NOT_OFFERED',
                match: {'image_url': 'data:image/jpeg;base64,${'A' * 5000}'},
              ),
            ),
          );

      final stored = app.container.read(scanHistoryProvider).single.toJson().toString();

      expect(stored, isNot(contains('AAAAAAAAAA')));
      expect(stored, contains('NOT_OFFERED'));
    });
  });
}
