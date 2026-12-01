import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:collectionner/app/router/app_router.dart';
import 'package:collectionner/core/media/image_pipeline.dart';
import 'package:collectionner/features/condition/application/condition_photo.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

import '../support/fake_backend.dart';
import '../support/harness.dart';

/// Holds the answer to the condition request until [release] completes, to act while it is in flight.
class _SlowCondition extends FakeBackend {
  _SlowCondition(super.routes);

  final release = Completer<void>();

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.uri.path == '/api/v1/recognition/condition') await release.future;
    return super.fetch(options, requestStream, cancelFuture);
  }
}

/// HU11: the optional AI condition score while publishing, and how it is shown.
void main() {
  const tall = Size(412, 3200);
  // A 1x1 PNG: enough for a thumbnail. The camera and gallery are replaced by it.
  final pixel = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhWMjWgAAAABJRU5ErkJggg==',
  );
  const conditionPath = '/api/v1/recognition/condition';
  const toggle = Key('condition-switch');
  const assess = Key('condition-assess');
  const result = Key('condition-result');
  Key slot(int number) => Key('condition-slot-$number');

  Map<String, Object?> assessment({Object? score = 8, String label = 'Muy bueno', String id = 'a-uuid-1'}) => {
    'assessment_id': id,
    'score': score,
    'label': label,
    'observations': 'Leve desgaste en las esquinas.',
    'model_version': 'gemini-3.8-flash',
    'assessed_at': '2026-11-29T10:00:00Z',
  };

  FakeBackend backendWith({Map<String, Object?>? answer, int status = 200, Map<String, String> headers = const {}}) {
    final created = {...Fixtures.collectible(id: 90, name: 'Walkman TPS-L2'), 'ownerId': 1};
    return Fixtures.standardBackend()
      ..on('POST', conditionPath, (_) => FakeReply(status, answer ?? assessment(), headers))
      ..json('POST', '/api/v1/collectibles', created, status: 201)
      ..json('GET', '/api/v1/collectibles/90', created);
  }

  final sources = <ImageSource>[];
  setUp(sources.clear);

  Future<TestApp> openForm(
    WidgetTester tester, {
    required FakeBackend backend,
    Future<Uint8List?> Function(ImageSource)? pick,
    Size size = tall,
    double textScale = 1,
    String locale = 'es',
  }) async {
    final app = await pumpApp(
      tester,
      backend: backend,
      signedIn: true,
      size: size,
      textScale: textScale,
      prefs: {'pref.locale': locale},
      overrides: [
        conditionPhotoProvider.overrideWithValue(
          pick ??
              (source) async {
                sources.add(source);
                return pixel;
              },
        ),
      ],
    );
    app.container.read(routerProvider).go(Routes.publishCollectible);
    await settle(tester);
    return app;
  }

  Future<void> show(WidgetTester tester, Finder finder) async {
    if (finder.evaluate().isEmpty) {
      await tester.scrollUntilVisible(finder, 200, scrollable: find.byType(Scrollable).first);
    }
    await tester.ensureVisible(finder);
    await settle(tester, 3);
  }

  Future<void> tapAndSettle(WidgetTester tester, Finder finder) async {
    await show(tester, finder);
    await tester.tap(finder);
    await settle(tester);
  }

  Future<void> fillSlot(WidgetTester tester, int number, {String source = 'Elegir de la galería'}) async {
    await tapAndSettle(tester, find.byKey(slot(number)));
    await tapAndSettle(tester, find.widgetWithText(ListTile, source));
  }

  Future<void> fillFive(WidgetTester tester) async {
    for (var number = 1; number <= 5; number++) {
      await fillSlot(tester, number);
    }
  }

  Future<void> turnOn(WidgetTester tester) => tapAndSettle(tester, find.byKey(toggle));

  bool canAssess(WidgetTester tester) =>
      tester
          .widget<OutlinedButton>(find.descendant(of: find.byKey(assess), matching: find.byType(OutlinedButton)))
          .onPressed !=
      null;

  Future<void> fillForm(WidgetTester tester) async {
    Future<void> type(String label, String text) async {
      final field = find.widgetWithText(TextFormField, label);
      await show(tester, field);
      await tester.enterText(field, text);
    }

    await type('Nombre de la pieza', 'Walkman TPS-L2');
    await type('Descripción', 'Primer modelo, con su funda original.');
    await type('Valor declarado (S/)', '900');
    await tapAndSettle(tester, find.byType(DropdownButtonFormField<int>));
    await tester.tap(find.text('Retro Gaming Preservation').last);
    await settle(tester);
  }

  Future<Map<Object?, Object?>> publish(WidgetTester tester, FakeBackend backend) async {
    await tapAndSettle(tester, find.widgetWithText(FilledButton, 'Publicar en el archivo'));
    final sent = backend.requests.where((r) => r.method == 'POST' && r.uri.path == '/api/v1/collectibles');
    return sent.last.data as Map<Object?, Object?>;
  }

  Iterable<RequestOptions> assessments(FakeBackend backend) =>
      backend.requests.where((r) => r.uri.path == conditionPath);

  testWidgets('HU11: valuation is off by default and publishing sends no assessment', (tester) async {
    final backend = backendWith();
    await openForm(tester, backend: backend);

    await show(tester, find.byKey(toggle));
    expect(tester.widget<SwitchListTile>(find.byKey(toggle)).value, isFalse);
    expect(find.byKey(slot(1)), findsNothing);
    expect(find.byKey(assess), findsNothing);
    expect(find.text('Opcional. Sin esto, la pieza se publica como «No valorizado por IA».'), findsOneWidget);

    await fillForm(tester);
    final sent = await publish(tester, backend);

    expect(sent.containsKey('conditionAssessmentId'), isFalse);
    expect(assessments(backend), isEmpty);
    expect(find.text('No valorizado por IA'), findsOneWidget);
  });

  testWidgets('HU11: turned on, it asks for five photos and states the quality rules', (tester) async {
    await openForm(tester, backend: backendWith());
    await turnOn(tester);

    for (var number = 1; number <= 5; number++) {
      expect(find.byKey(slot(number)), findsOneWidget);
    }
    expect(find.byKey(slot(6)), findsNothing);
    for (final rule in [
      'Fotos nítidas, sin movimiento.',
      'Buena iluminación, sin reflejos fuertes.',
      'Cinco ángulos distintos de la pieza.',
      'Nada que tape la pieza.',
    ]) {
      expect(find.text(rule), findsOneWidget, reason: rule);
    }
    expect(
      find.text(
        'Es una estimación a partir de las fotos. No autentica ni certifica la pieza, y el precio referencial no es una tasación.',
      ),
      findsOneWidget,
    );
    expect(find.text('0 de 5 fotos'), findsOneWidget);
    expect(canAssess(tester), isFalse);
  });

  testWidgets('HU11: the button works only with exactly five photos, from camera or gallery', (tester) async {
    await openForm(tester, backend: backendWith());
    await turnOn(tester);

    await fillSlot(tester, 1, source: 'Tomar foto');
    for (var number = 2; number <= 4; number++) {
      await fillSlot(tester, number);
    }
    expect(find.text('4 de 5 fotos'), findsOneWidget);
    expect(canAssess(tester), isFalse);

    await fillSlot(tester, 5);
    expect(find.text('5 de 5 fotos'), findsOneWidget);
    expect(canAssess(tester), isTrue);
    expect(sources.first, ImageSource.camera);
    expect(sources.last, ImageSource.gallery);

    await tapAndSettle(tester, find.byKey(const Key('condition-remove-3')));
    expect(find.text('4 de 5 fotos'), findsOneWidget);
    expect(canAssess(tester), isFalse);
  });

  testWidgets('HU11: closing the picker leaves the slot empty', (tester) async {
    await openForm(tester, backend: backendWith(), pick: (_) async => null);
    await turnOn(tester);
    await fillSlot(tester, 1);

    expect(find.text('0 de 5 fotos'), findsOneWidget);
  });

  for (final (error, source, message) in [
    (
      const PickException(PickFailure.permissionDenied),
      'Tomar foto',
      'Sin permiso de cámara. Actívalo en los ajustes del sistema.',
    ),
    (const ImageProcessingException(ImageProcessingFailure.unreadable), 'Elegir de la galería', ''),
  ]) {
    testWidgets('HU11: a photo that fails (${error.runtimeType}) is reported', (tester) async {
      await openForm(tester, backend: backendWith(), pick: (_) async => throw error);
      await turnOn(tester);
      await fillSlot(tester, 1, source: source);

      expect(find.byType(SnackBar), findsOneWidget);
      if (message.isNotEmpty) expect(find.text(message), findsOneWidget);
      expect(find.text('0 de 5 fotos'), findsOneWidget);
    });
  }

  testWidgets('HU11-E1: five photos give a read-only score that is published by its id', (tester) async {
    final backend = backendWith();
    await openForm(tester, backend: backend);
    await turnOn(tester);
    await fillFive(tester);
    await tapAndSettle(tester, find.byKey(assess));

    final form = assessments(backend).single.data as FormData;
    expect(form.files.map((file) => file.key), List.filled(5, 'images'));
    expect(form.files.map((file) => file.value.contentType?.mimeType).toSet(), {'image/jpeg'});

    final card = find.byKey(result);
    await show(tester, card);
    expect(find.descendant(of: card, matching: find.text('Valorizado por IA')), findsOneWidget);
    expect(find.descendant(of: card, matching: find.text('8 de 10 · Muy bueno')), findsOneWidget);
    expect(find.descendant(of: card, matching: find.text('Leve desgaste en las esquinas.')), findsOneWidget);
    // Nothing in the result can be edited.
    expect(find.descendant(of: card, matching: find.byType(EditableText)), findsNothing);
    expect(find.descendant(of: card, matching: find.byType(Slider)), findsNothing);

    await fillForm(tester);
    final sent = await publish(tester, backend);
    expect(sent['conditionAssessmentId'], 'a-uuid-1');
    expect(sent.keys, isNot(contains('score')));
  });

  testWidgets('HU11: changing a photo discards the old score', (tester) async {
    final backend = backendWith();
    await openForm(tester, backend: backend);
    await turnOn(tester);
    await fillFive(tester);
    await tapAndSettle(tester, find.byKey(assess));
    expect(find.byKey(result), findsOneWidget);

    await fillSlot(tester, 2);
    expect(find.byKey(result), findsNothing);
    expect(find.text('Cambiaste las fotos: el puntaje anterior se descartó.'), findsOneWidget);
    expect(canAssess(tester), isTrue);

    await fillForm(tester);
    expect((await publish(tester, backend)).containsKey('conditionAssessmentId'), isFalse);
  });

  testWidgets('HU11: removing a photo discards the score too', (tester) async {
    await openForm(tester, backend: backendWith());
    await turnOn(tester);
    await fillFive(tester);
    await tapAndSettle(tester, find.byKey(assess));

    await tapAndSettle(tester, find.byKey(const Key('condition-remove-5')));
    expect(find.byKey(result), findsNothing);
    expect(canAssess(tester), isFalse);
  });

  testWidgets('HU11: turning valuation off publishes without the score', (tester) async {
    final backend = backendWith();
    await openForm(tester, backend: backend);
    await turnOn(tester);
    await fillFive(tester);
    await tapAndSettle(tester, find.byKey(assess));
    await turnOn(tester); // off again

    await fillForm(tester);
    expect((await publish(tester, backend)).containsKey('conditionAssessmentId'), isFalse);
  });

  for (final (name, status, answer, message) in [
    (
      'the AI is unavailable',
      503,
      {'errorCode': 'CONDITION_UNAVAILABLE', 'detail': 'texto del servidor'},
      'La valorización por IA no está disponible ahora. Vuelve a intentarlo más tarde o publica sin puntaje.',
    ),
    (
      'the server wants five photos',
      400,
      {'errorCode': 'CONDITION_FIVE_PHOTOS_REQUIRED'},
      'La valorización necesita exactamente cinco fotos. Completa los cinco espacios y envíalas otra vez.',
    ),
    (
      'the AI answers outside the scale',
      200,
      assessment(score: 7, label: 'Casi muy bueno'),
      'La valorización por IA no está disponible ahora. Vuelve a intentarlo más tarde o publica sin puntaje.',
    ),
    (
      'the AI answers with a fraction',
      200,
      assessment(score: 8.4),
      'La valorización por IA no está disponible ahora. Vuelve a intentarlo más tarde o publica sin puntaje.',
    ),
  ]) {
    testWidgets('HU11-E3: when $name, the form says so and publishes without a score', (tester) async {
      final backend = backendWith(answer: answer, status: status);
      await openForm(tester, backend: backend);
      await turnOn(tester);
      await fillFive(tester);
      await tapAndSettle(tester, find.byKey(assess));

      expect(find.text(message), findsOneWidget);
      expect(find.text('Puedes publicar la pieza sin puntaje.'), findsOneWidget);
      expect(find.byKey(result), findsNothing);
      expect(canAssess(tester), isTrue, reason: 'it can be retried');

      await fillForm(tester);
      expect((await publish(tester, backend)).containsKey('conditionAssessmentId'), isFalse);
      expect(find.text('Pieza registrada.'), findsOneWidget);
    });
  }

  testWidgets('HU11-E3: reaching the limit says how long to wait', (tester) async {
    await openForm(
      tester,
      backend: backendWith(answer: {'errorCode': 'RATE_LIMITED'}, status: 429, headers: {'retry-after': '300'}),
    );
    await turnOn(tester);
    await fillFive(tester);
    await tapAndSettle(tester, find.byKey(assess));

    expect(find.text('Llegaste al límite de análisis. Vuelve a intentarlo en 5 minutos.'), findsOneWidget);
    expect(find.text('Puedes publicar la pieza sin puntaje.'), findsOneWidget);
  });

  testWidgets('HU11: retrying the same photos reuses the request key, new photos get another', (tester) async {
    final backend = backendWith(answer: {'errorCode': 'CONDITION_UNAVAILABLE'}, status: 503);
    await openForm(tester, backend: backend);
    await turnOn(tester);
    await fillFive(tester);
    await tapAndSettle(tester, find.byKey(assess));
    await tapAndSettle(tester, find.byKey(assess));
    await fillSlot(tester, 1);
    await tapAndSettle(tester, find.byKey(assess));

    final keys = assessments(backend).map((r) => r.headers['Idempotency-Key']).toList();
    expect(keys, hasLength(3));
    expect(keys[0], keys[1]);
    expect(keys[2], isNot(keys[0]));
  });

  testWidgets('HU11: while waiting, switching valuation off lets me publish without a score', (tester) async {
    final backend = _SlowCondition(backendWith().routes);
    await openForm(tester, backend: backend);
    await turnOn(tester);
    await fillFive(tester);
    await tapAndSettle(tester, find.byKey(assess));

    expect(find.text('Espera el resultado o desactiva la valorización para publicar sin puntaje.'), findsOneWidget);
    await turnOn(tester); // off
    await fillForm(tester);
    final sent = await publish(tester, backend);
    expect(sent.containsKey('conditionAssessmentId'), isFalse);

    backend.release.complete();
    await settle(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('HU11: an assessment the server no longer accepts is dropped and nothing is stuck', (tester) async {
    var refuse = true;
    final created = {...Fixtures.collectible(id: 90), 'ownerId': 1};
    final backend = backendWith()
      ..on(
        'POST',
        '/api/v1/collectibles',
        (_) => refuse
            ? const FakeReply(400, {'errorCode': 'CONDITION_ASSESSMENT_INVALID', 'detail': 'texto del servidor'})
            : FakeReply(201, created),
      );
    await openForm(tester, backend: backend);
    await turnOn(tester);
    await fillFive(tester);
    await tapAndSettle(tester, find.byKey(assess));
    await fillForm(tester);
    expect((await publish(tester, backend))['conditionAssessmentId'], 'a-uuid-1');

    expect(
      find.text(
        'Esa valorización ya no sirve para esta publicación. Valoriza las fotos otra vez o publica sin puntaje.',
      ),
      findsOneWidget,
    );
    expect(find.byKey(result), findsNothing);
    refuse = false;
    expect((await publish(tester, backend)).containsKey('conditionAssessmentId'), isFalse);
    expect(find.text('Pieza registrada.'), findsOneWidget);
  });

  testWidgets('HU11: editing a piece offers no valuation and never sends a score', (tester) async {
    final backend = backendWith()
      ..json('GET', '/api/v1/collectibles/9', {...Fixtures.collectible(id: 9), 'ownerId': 1});
    final app = await openForm(tester, backend: backend);
    app.container.read(routerProvider).go(Routes.editCollectible(9));
    await settle(tester);

    expect(find.byKey(toggle), findsNothing);
  });

  Future<void> openPiece(WidgetTester tester, Map<String, Object?>? condition) async {
    final backend = Fixtures.standardBackend()
      ..json('GET', '/api/v1/collectibles/1', {...Fixtures.collectible(), 'aiCondition': condition});
    final app = await pumpApp(tester, backend: backend, size: tall);
    app.container.read(routerProvider).go(Routes.collectible(1));
    await settle(tester);
  }

  for (final (score, label) in [(10, 'Excelente'), (8, 'Muy bueno'), (6, 'Bueno'), (4, 'Regular'), (2, 'Deficiente')]) {
    testWidgets('HU11-E1: a piece scored $score shows "Valorizado por IA", $label and the scale', (tester) async {
      await openPiece(tester, {'score': score, 'label': label, 'assessedAt': '2026-11-29T10:00:00Z'});

      expect(find.text('Valorizado por IA'), findsOneWidget);
      expect(find.text('$score de 10 · $label'), findsOneWidget);
      expect(find.text('Escala: 10 Excelente, 8 Muy bueno, 6 Bueno, 4 Regular, 2 Deficiente.'), findsOneWidget);
      expect(
        find.text(
          'Es una estimación a partir de las fotos. No autentica ni certifica la pieza, y el precio referencial no es una tasación.',
        ),
        findsOneWidget,
      );
      expect(find.text('No valorizado por IA'), findsNothing);
    });
  }

  testWidgets('HU11-E2: a piece without assessment shows "No valorizado por IA"', (tester) async {
    await openPiece(tester, null);

    expect(find.text('No valorizado por IA'), findsOneWidget);
    expect(find.text('Valorizado por IA'), findsNothing);
  });

  const priceNote = 'Estimación de la IA, no es una tasación. No consulta precios del mercado.';
  Map<String, Object?> priced(Object? min, Object? max) => {
    ...assessment(),
    'price_estimate': {'min': min, 'max': max, 'currency': 'PEN'},
  };

  testWidgets('HU11: the result shows a reference price that fills in nothing', (tester) async {
    final backend = backendWith(answer: priced(120, 180));
    await openForm(tester, backend: backend);
    await turnOn(tester);
    await fillFive(tester);
    await tapAndSettle(tester, find.byKey(assess));

    final card = find.byKey(result);
    await show(tester, card);
    expect(find.descendant(of: card, matching: find.text('Precio referencial (IA)')), findsOneWidget);
    expect(find.descendant(of: card, matching: find.textContaining('120')), findsOneWidget);
    expect(find.descendant(of: card, matching: find.textContaining('180')), findsOneWidget);
    expect(find.descendant(of: card, matching: find.text(priceNote)), findsOneWidget);

    await fillForm(tester);
    final sent = await publish(tester, backend);
    // The declared value is the one the person typed, and the app never sends a price of the AI's.
    expect(sent['value'], 900);
    expect(sent.keys.where((key) => '$key'.toLowerCase().contains('price')), isEmpty);
  });

  for (final (name, answer) in [
    ('no price came', null),
    ('the range is upside down', (180, 120)),
    ('a bound is not positive', (0, 50)),
    ('a bound is missing', (120, null)),
  ]) {
    testWidgets('HU11: when $name, the score stands and the form says there is no price', (tester) async {
      await openForm(
        tester,
        backend: backendWith(answer: answer == null ? assessment() : priced(answer.$1, answer.$2)),
      );
      await turnOn(tester);
      await fillFive(tester);
      await tapAndSettle(tester, find.byKey(assess));
      await show(tester, find.byKey(result));

      expect(find.text('8 de 10 · Muy bueno'), findsOneWidget);
      expect(find.text('La IA no pudo estimar un precio.'), findsOneWidget);
      expect(find.text('Precio referencial (IA)'), findsNothing);
    });
  }

  testWidgets('HU11: a published piece shows its reference price and that it is not an appraisal', (tester) async {
    await openPiece(tester, {
      'score': 6,
      'label': 'Bueno',
      'assessedAt': '2026-11-29T10:00:00Z',
      'priceEstimate': {'min': 120, 'max': 180, 'currency': 'PEN'},
    });

    expect(find.text('Precio referencial (IA)'), findsOneWidget);
    expect(find.text(priceNote), findsOneWidget);
  });

  testWidgets('HU11: a piece scored without a price shows only the score', (tester) async {
    await openPiece(tester, {'score': 6, 'label': 'Bueno', 'assessedAt': '2026-11-29T10:00:00Z'});

    expect(find.text('6 de 10 · Bueno'), findsOneWidget);
    expect(find.text('Precio referencial (IA)'), findsNothing);
    expect(find.text('La IA no pudo estimar un precio.'), findsNothing);
  });

  testWidgets('HU11: in English the closed scale is translated', (tester) async {
    final backend = backendWith();
    await openForm(tester, backend: backend, locale: 'en');
    await turnOn(tester);
    for (var number = 1; number <= 5; number++) {
      await fillSlot(tester, number, source: 'Choose from gallery');
    }
    await tapAndSettle(tester, find.byKey(assess));

    expect(find.text('8 out of 10 · Very good'), findsOneWidget);
    expect(find.text('AI condition score'), findsOneWidget);
  });

  testWidgets('HU11: the whole section fits a small phone with large text', (tester) async {
    await openForm(
      tester,
      backend: backendWith(answer: priced(1200, 18000)),
      size: const Size(320, 568),
      textScale: 2,
    );
    await turnOn(tester);
    await fillFive(tester);
    await tapAndSettle(tester, find.byKey(assess));
    await show(tester, find.byKey(result));
    expect(tester.takeException(), isNull);
  });
}
