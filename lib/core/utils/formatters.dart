import 'package:intl/intl.dart';

import '../../l10n/generated/app_localizations.dart';
import '../network/api_exception.dart';

/// Collectioneer prices are in Peruvian soles. The symbol always leads, as on
/// the web ("S/ 1,200"); `NumberFormat.currency` with es_PE would print it
/// after the number on some ICU data sets ("1.200 S/").
String formatMoney(num amount, String languageCode) {
  final number = NumberFormat.decimalPatternDigits(
    locale: languageCode == 'en' ? 'en_US' : 'es_PE',
    decimalDigits: amount % 1 == 0 ? 0 : 2,
  );
  return 'S/ ${number.format(amount)}';
}

String formatDate(DateTime date, String languageCode) =>
    DateFormat.yMMMd(languageCode == 'en' ? 'en_US' : 'es_PE').format(date);

String formatDateTime(DateTime date, String languageCode) =>
    DateFormat.yMMMd(languageCode == 'en' ? 'en_US' : 'es_PE').add_Hm().format(date);

/// Compact remaining time, e.g. "2 d 4 h", "3 h 12 min", "45 s".
String formatRemaining(Duration remaining) {
  if (remaining.isNegative) return '0 s';
  final days = remaining.inDays;
  final hours = remaining.inHours % 24;
  final minutes = remaining.inMinutes % 60;
  final seconds = remaining.inSeconds % 60;
  if (days > 0) return '$days d $hours h';
  if (hours > 0) return '$hours h $minutes min';
  if (minutes > 0) return '$minutes min $seconds s';
  return '$seconds s';
}

/// [describeError] for the scanner, which knows how long the analysis limit lasts.
String describeScanError(Object error, AppLocalizations l10n) {
  if (error is ApiException && error.kind == ApiErrorKind.rateLimited) {
    if (error.retryAfter case final wait?) return l10n.scanLimitWait((wait.inSeconds / 60).ceil().clamp(1, 1440));
  }
  return describeError(error, l10n);
}

/// The app's own words for a code of the contract (HU07, HU09, HU11): in the person's language and
/// saying what to do next. Null for any other code.
String? describeErrorCode(String? code, AppLocalizations l10n) => switch (code) {
  'EXCHANGE_PIECE_COMMITTED' => l10n.errExchangeCommitted,
  'EXCHANGE_OWN_PIECE' => l10n.errExchangeOwnPiece,
  'EXCHANGE_NOT_OWNER' => l10n.errExchangeNotOwner,
  'EXCHANGE_NOT_PENDING' => l10n.errExchangeNotPending,
  'EXCHANGE_OWNER_UNAVAILABLE' => l10n.errExchangeOwnerUnavailable,
  'COMMUNITY_MEMBERSHIP_REQUIRED' => l10n.errCommunityMembership,
  'RATING_NOT_ELIGIBLE' => l10n.errRatingNotEligible,
  'RATING_NOT_PARTICIPANT' => l10n.errRatingNotParticipant,
  'RATING_DUPLICATE' => l10n.errRatingDuplicate,
  'RATING_EDIT_WINDOW_CLOSED' => l10n.errRatingWindowClosed,
  'CONDITION_FIVE_PHOTOS_REQUIRED' => l10n.errConditionFivePhotos,
  'CONDITION_UNAVAILABLE' => l10n.errConditionUnavailable,
  'CONDITION_ASSESSMENT_INVALID' => l10n.errConditionInvalid,
  _ => null,
};

String describeError(Object error, AppLocalizations l10n) {
  if (error is! ApiException) return l10n.errorUnknown;
  if (describeErrorCode(error.errorCode, l10n) case final message?) return message;
  // Which field was refused and why says more than "the data did not pass validation".
  if (error.kind == ApiErrorKind.validation) {
    final fields = error.fieldErrors.values.where((message) => message.isNotEmpty).toSet().take(3);
    if (fields.isNotEmpty) return fields.join('\n');
  }
  if (error.hasUserFacingDetail && error.kind != ApiErrorKind.unavailable) return error.detail!;
  return switch (error.kind) {
    ApiErrorKind.network => l10n.errorNetwork,
    ApiErrorKind.timeout => l10n.errorTimeout,
    ApiErrorKind.unauthorized => l10n.errorUnauthorized,
    ApiErrorKind.forbidden => l10n.errorForbidden,
    ApiErrorKind.notFound => l10n.errorNotFound,
    ApiErrorKind.validation => l10n.errorValidation,
    ApiErrorKind.conflict => l10n.errorConflict,
    ApiErrorKind.tooLarge => l10n.errorTooLarge,
    ApiErrorKind.unsupportedMedia => l10n.errorUnsupportedMedia,
    ApiErrorKind.rateLimited => l10n.errorRateLimited,
    ApiErrorKind.unavailable => switch (error.errorCode) {
      'AI_NOT_CONFIGURED' => l10n.scanUnavailable,
      'AI_TIMEOUT' => l10n.scanTimedOut,
      'AI_PROVIDER_BUSY' => l10n.scanBusy,
      _ => l10n.errorUnavailable,
    },
    ApiErrorKind.server => l10n.errorServer,
    ApiErrorKind.invalidResponse => l10n.errorInvalidResponse,
    ApiErrorKind.cancelled => l10n.errorUnknown,
  };
}
