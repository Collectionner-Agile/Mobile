import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../domain/rating_models.dart';

/// A finished operation, as the key of what can be done about rating it.
typedef RatedOperation = ({RatingOperation operation, int id});

final ratingEligibilityProvider = FutureProvider.autoDispose.family<RatingEligibility, RatedOperation>(
  (ref, key) => ref.watch(ratingRepositoryProvider).eligibility(key.operation, key.id),
);

final reputationProvider = FutureProvider.autoDispose.family<Reputation, int>(
  (ref, userId) => ref.watch(ratingRepositoryProvider).reputation(userId),
);
