import 'dart:io';
import 'dart:typed_data';

import 'package:collectionner/core/media/image_pipeline.dart';
import 'package:collectionner/core/media/jpeg_encoder.dart';
import 'package:collectionner/core/network/api_client.dart';
import 'package:collectionner/core/network/api_exception.dart';
import 'package:collectionner/core/network/repositories.dart';
import 'package:collectionner/core/utils/formatters.dart';
import 'package:collectionner/features/catalog/domain/catalog_models.dart';
import 'package:collectionner/features/condition/application/condition_photo.dart';
import 'package:collectionner/features/condition/domain/condition_models.dart';
import 'package:collectionner/features/exchanges/domain/exchange_models.dart';
import 'package:collectionner/features/ratings/domain/rating_models.dart';
import 'package:collectionner/l10n/generated/app_localizations.dart';
import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import '../support/fake_backend.dart';

/// The app's side of the API contract for HU07, HU09 and HU11.
void main() {
  late FakeBackend backend;
  late ApiClient api;

  setUp(() {
    backend = FakeBackend();
    api = ApiClient(
      dio: Dio(BaseOptions(baseUrl: 'http://127.0.0.1:8080'))..httpClientAdapter = backend,
      readToken: () => 'token',
      readLanguage: () => 'es',
      onUnauthorized: () {},
    );
  });

  test('HU07: each exchange call goes to its path and reads the exchange back', () async {
    final repository = ExchangeRepository(api);
    backend
      ..json('GET', '/api/v1/exchanges/mine', [Fixtures.exchange()])
      ..json('GET', '/api/v1/exchanges/50', Fixtures.exchange())
      ..json('POST', '/api/v1/exchanges', Fixtures.exchange(), status: 201)
      ..json('POST', '/api/v1/exchanges/50/accept', Fixtures.exchange(status: 'accepted'))
      ..json('POST', '/api/v1/exchanges/50/reject', Fixtures.exchange(status: 'rejected'))
      ..json('POST', '/api/v1/exchanges/50/cancel', Fixtures.exchange(status: 'cancelled'));

    expect((await repository.mine()).single.requested.name, 'Charizard Holo Base Set');
    expect((await repository.exchange(50)).status, ExchangeStatus.pending);
    expect((await repository.propose(offeredCollectibleId: 10, requestedCollectibleId: 2)).id, 50);
    expect((await repository.accept(50)).status, ExchangeStatus.accepted);
    expect((await repository.reject(50)).status, ExchangeStatus.rejected);
    expect((await repository.cancel(50)).status, ExchangeStatus.cancelled);
  });

  test('HU07: my role decides which side of the exchange I am on', () {
    final exchange = Exchange.fromJson(Fixtures.exchange());

    expect(exchange.roleOf(1), ExchangeRole.proposer);
    expect(exchange.roleOf(2), ExchangeRole.recipient);
    expect(exchange.roleOf(3), ExchangeRole.outsider);
    expect(exchange.roleOf(null), ExchangeRole.outsider);
  });

  test('HU07: a status the app does not know offers no action', () {
    expect(Exchange.fromJson(Fixtures.exchange(status: 'expired')).status.isPending, isFalse);
  });

  test('HU07: a piece offered in a pending exchange is in a process', () {
    final piece = Collectible.fromJson({...Fixtures.collectible(), 'exchangeId': 50});

    expect(piece.exchangeId, 50);
    expect(piece.isInProcess, isTrue);
  });

  test('HU07: the error code is read under either name the server may use', () {
    for (final name in ['errorCode', 'code']) {
      final error = ApiClient.fromResponse(409, {name: 'EXCHANGE_NOT_PENDING'}, null);
      expect(error.errorCode, 'EXCHANGE_NOT_PENDING', reason: name);
    }
  });

  const codes = {
    'HU07': ['EXCHANGE_PIECE_COMMITTED', 'EXCHANGE_OWN_PIECE', 'EXCHANGE_NOT_OWNER', 'EXCHANGE_NOT_PENDING'],
    'HU09': ['RATING_NOT_ELIGIBLE', 'RATING_NOT_PARTICIPANT', 'RATING_DUPLICATE', 'RATING_EDIT_WINDOW_CLOSED'],
    'HU11': ['CONDITION_FIVE_PHOTOS_REQUIRED', 'CONDITION_UNAVAILABLE', 'CONDITION_ASSESSMENT_INVALID'],
  };
  for (final entry in codes.entries) {
    test('${entry.key}: every error code has its own message in Spanish and in English', () {
      final seen = <String>{};
      for (final language in ['es', 'en']) {
        final l10n = lookupAppLocalizations(Locale(language));
        final generic = [for (final kind in ApiErrorKind.values) describeError(ApiException(kind), l10n)];
        for (final code in entry.value) {
          for (final kind in [ApiErrorKind.validation, ApiErrorKind.conflict, ApiErrorKind.unavailable]) {
            final message = describeError(ApiException(kind, errorCode: code, detail: 'texto del servidor'), l10n);
            expect(message, isNot('texto del servidor'), reason: '$language $code');
            expect(generic, isNot(contains(message)), reason: '$language $code');
            seen.add(message);
          }
        }
      }
      expect(seen, hasLength(entry.value.length * 2), reason: 'one message per code and language');
    });
  }

  test('HU09: each rating call sends what the contract asks', () async {
    final repository = RatingRepository(api);
    backend
      ..json('GET', '/api/v1/ratings/eligibility', {
        'eligible': true,
        'reason': null,
        'counterpartId': 2,
        'counterpartName': 'galaxy_builder',
        'rating': null,
      })
      ..json('POST', '/api/v1/ratings', Fixtures.rating(), status: 201)
      ..json('PUT', '/api/v1/ratings/80', Fixtures.rating(score: 2))
      ..json('GET', '/api/v1/users/2/reputation', {'userId': 2, 'average': null, 'count': 0, 'ratings': <Object>[]});

    final eligibility = await repository.eligibility(RatingOperation.exchange, 50);
    expect((eligibility.eligible, eligibility.counterpartName, eligibility.rating), (true, 'galaxy_builder', null));
    expect(backend.requests.last.uri.queryParameters, {'operationType': 'exchange', 'operationId': '50'});

    await repository.create(operation: RatingOperation.sale, operationId: 30, score: 4);
    expect(backend.requests.last.data, {'operationType': 'sale', 'operationId': 30, 'score': 4});

    expect((await repository.update(80, score: 2, comment: 'Mejor')).score, 2);
    expect(backend.requests.last.data, {'score': 2, 'comment': 'Mejor'});

    final reputation = await repository.reputation(2);
    expect((reputation.average, reputation.count), (null, 0));
    expect(reputation.ratings, isEmpty);
    expect(backend.requests.last.headers.containsKey('Authorization'), isTrue);
  });

  test('HU09: a rating can be edited only while its window is open', () {
    expect(Rating.fromJson(Fixtures.rating()).canEdit(DateTime.now()), isTrue);
    expect(Rating.fromJson(Fixtures.rating(editable: false)).canEdit(DateTime.now()), isFalse);
    expect(Rating.fromJson({...Fixtures.rating(), 'editableUntil': null}).canEdit(DateTime.now()), isFalse);
  });

  Map<String, Object?> assessment(Object? score) => {
    'assessment_id': '0b3f9a52-6d0c-4a57-9a2e-6a5b3a1c2d4e',
    'score': score,
    'label': 'x',
    'observations': null,
    'model_version': 'm',
    'assessed_at': '2026-11-29T10:00:00Z',
  };

  test('HU11: only the five scores of the closed scale are accepted, never rounded into it', () {
    for (final score in [10, 8, 6, 4, 2]) {
      expect(ConditionAssessment.fromJson(assessment(score)).score.value, score);
    }
    for (final score in <Object?>[0, 1, 7, 9, 11, 8.4, 7.9, '8', null]) {
      expect(() => ConditionAssessment.fromJson(assessment(score)), throwsFormatException, reason: '$score');
    }
  });

  test('HU11: a piece reads its AI condition, and none when it has none', () {
    final scored = Collectible.fromJson({
      ...Fixtures.collectible(),
      'aiCondition': {'score': 6, 'label': 'Bueno', 'assessedAt': '2026-11-29T10:00:00Z'},
    });

    expect(scored.aiCondition?.score, ConditionScore.good);
    expect(Collectible.fromJson(Fixtures.collectible()).aiCondition, isNull);
    expect(
      Collectible.fromJson({
        ...Fixtures.collectible(),
        'aiCondition': {'score': 7, 'label': 'x'},
      }).aiCondition,
      isNull,
      reason: 'a score outside the scale is never shown',
    );
  });

  test('HU11: the assessment sends exactly the five photos as repeated "images" parts', () async {
    backend.json('POST', '/api/v1/recognition/condition', assessment(8));

    await RecognitionRepository(api).assessCondition([
      for (var i = 0; i < 5; i++) Uint8List.fromList([i]),
    ], idempotencyKey: 'k1');

    final form = backend.requests.single.data as FormData;
    expect(form.files.map((file) => file.key), List.filled(5, 'images'));
    expect(form.fields, isEmpty);
    expect(backend.requests.single.headers['Idempotency-Key'], 'k1');
  });

  test('HU11: publishing sends the assessment id and never a score', () async {
    backend.json('POST', '/api/v1/collectibles', Fixtures.collectible(), status: 201);

    await CatalogRepository(api)
        .create(name: 'Pieza', description: 'Descripción', value: 1, communityId: 1, conditionAssessmentId: 'a-uuid');

    final body = backend.requests.single.data as Map;
    expect(body['conditionAssessmentId'], 'a-uuid');
    expect(body.keys, isNot(contains('score')));
  });

  test('HU11: a picked photo is prepared off the screen thread, from bytes or from its file', () async {
    final photo = img.encodePng(img.Image(width: 2000, height: 1000));
    final folder = Directory.systemTemp.createTempSync('hu11');
    addTearDown(() => folder.deleteSync(recursive: true));
    final file = File('${folder.path}/photo.png')..writeAsBytesSync(photo);

    for (final bytes in [await prepareJpegBytes(photo), await prepareJpeg(file.path)]) {
      final decoded = img.decodeJpg(bytes)!;
      expect((decoded.width, decoded.height), (1600, 800));
    }
    await expectLater(
      prepareJpegBytes(Uint8List.fromList([1, 2, 3])),
      throwsA(isA<ImageProcessingException>().having((e) => e.reason, 'reason', ImageProcessingFailure.unreadable)),
    );
  });

  test('HU11: photos for the assessment are shrunk so five of them fit one request', () {
    final noisy = img.Image(width: 2400, height: 1800);
    for (final pixel in noisy) {
      pixel.setRgb((pixel.x * 31 + pixel.y * 17) % 256, (pixel.x * 7) % 256, (pixel.y * 13) % 256);
    }

    final bytes = encodeUploadJpeg(img.encodePng(noisy), maxBytes: conditionPhotoMaxBytes);

    expect(bytes.length, lessThanOrEqualTo(conditionPhotoMaxBytes));
    expect(conditionPhotoMaxBytes * 5, lessThan(10 * 1000 * 1000));
    final decoded = img.decodeJpg(bytes)!;
    expect(decoded.width, lessThanOrEqualTo(1600));
    expect(
      () => encodeUploadJpeg(Uint8List.fromList([1, 2, 3]), maxBytes: 1000),
      throwsA(isA<ImageProcessingException>()),
    );
  });
}
