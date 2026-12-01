import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../catalog/application/catalog_providers.dart';
import '../domain/exchange_models.dart';

final exchangeProvider = FutureProvider.autoDispose.family<Exchange, int>(
  (ref, id) => ref.watch(exchangeRepositoryProvider).exchange(id),
);

/// The signed-in user's proposals, sent and received, newest first.
final myExchangesProvider = FutureProvider.autoDispose<List<Exchange>>(
  (ref) => ref.watch(exchangeRepositoryProvider).mine(),
);

/// Everything an exchange changes when it is proposed or answered: the lists of proposals, and
/// both pieces (who owns them and whether they are free).
void refreshAfterExchange(WidgetRef ref, Exchange exchange) {
  ref
    ..invalidate(exchangeProvider(exchange.id))
    ..invalidate(myExchangesProvider)
    ..invalidate(collectiblesProvider);
  for (final id in [exchange.offered.id, exchange.requested.id]) {
    if (id != null) ref.invalidate(collectibleProvider(id));
  }
}
