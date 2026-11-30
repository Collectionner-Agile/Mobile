import 'package:collectionner/app/router/app_router.dart';
import 'package:collectionner/core/network/api_exception.dart';
import 'package:collectionner/core/utils/formatters.dart';
import 'package:collectionner/features/recognition/application/scan_controller.dart';
import 'package:collectionner/features/recognition/domain/recognition_models.dart';
import 'package:collectionner/features/recognition/presentation/scan_result_screen.dart';
import 'package:collectionner/l10n/generated/app_localizations.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_backend.dart';
import '../support/harness.dart';

/// What a real scan answered: attribute names come from the model, in English.
RecognitionResult _amiibo() => RecognitionResult.fromJson(
  Fixtures.recognition()
    ..['brand'] = 'Nintendo'
    ..['model'] = 'Link (Rider)'
    ..['attributes'] = {
      'packaging': 'blister pack',
      'character': 'Link',
      'franchise': 'The Legend of Zelda',
      'brand': 'Nintendo',
      'set_number': '12',
      'display_base': 'round',
    },
);

void main() {
  final spanish = lookupAppLocalizations(const Locale('es'));
  final english = lookupAppLocalizations(const Locale('en'));

  String shown(String? code, AppLocalizations l10n) => describeError(
    ApiException(ApiErrorKind.unavailable, statusCode: 503, errorCode: code, detail: 'texto del servidor'),
    l10n,
  );

  test('a scan that timed out or found the AI busy says so, in the app language', () {
    expect(shown('AI_TIMEOUT', spanish), 'La IA tardó demasiado en responder. Inténtalo de nuevo.');
    expect(shown('AI_TIMEOUT', english), 'The AI took too long to answer. Try again.');
    expect(shown('AI_PROVIDER_BUSY', spanish), 'La IA está ocupada. Inténtalo en unos minutos.');
    expect(shown('AI_PROVIDER_BUSY', english), 'The AI is busy. Try again in a few minutes.');
  });

  test('reaching the scan limit says when to come back', () {
    String limit(Duration? wait) => describeScanError(
      ApiException(ApiErrorKind.rateLimited, statusCode: 429, detail: 'texto del servidor', retryAfter: wait),
      spanish,
    );

    expect(limit(const Duration(seconds: 1510)), 'Llegaste al límite de análisis. Vuelve a intentarlo en 26 minutos.');
    expect(limit(const Duration(seconds: 40)), 'Llegaste al límite de análisis. Vuelve a intentarlo en 1 minuto.');
    expect(limit(null), 'texto del servidor');
  });

  test('other failures of the service keep the general message', () {
    expect(shown('AI_PROVIDER_AUTH', spanish), spanish.errorUnavailable);
    expect(shown(null, spanish), spanish.errorUnavailable);
    expect(shown('AI_NOT_CONFIGURED', spanish), spanish.scanUnavailable);
  });

  test('known attributes are named in the app language and the brand is not repeated', () {
    expect(
      prefillDescription(_amiibo(), spanish),
      'Marca: Nintendo\nModelo: Link (Rider)\nEmpaque: blister pack\nPersonaje: Link\n'
      'Franquicia: The Legend of Zelda\nNúmero de set: 12\nDisplay base: round',
    );
  });

  test('a brand the model only gave as an attribute is kept, under the usual name', () {
    final result = RecognitionResult.fromJson(
      Fixtures.recognition()
        ..['brand'] = null
        ..['model'] = null
        ..['attributes'] = {'Brand': 'Nintendo'},
    );

    expect(prefillDescription(result, spanish), 'Marca: Nintendo');
  });

  testWidgets('the result screen shows those names', (tester) async {
    final app = await pumpApp(tester, signedIn: true, size: const Size(412, 2400));
    app.container.read(scanControllerProvider.notifier).state = ScanState(stage: ScanStage.done, result: _amiibo());
    app.container.read(routerProvider).go(Routes.scanResult);
    await settle(tester);

    expect(find.text('Empaque'), findsOneWidget);
    expect(find.text('Franquicia'), findsOneWidget);
    expect(find.text('Marca'), findsOneWidget);
    for (final raw in ['packaging', 'character', 'franchise', 'brand', 'set_number']) {
      expect(find.text(raw), findsNothing, reason: raw);
    }
  });
}
