import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/network/repositories.dart';
import '../domain/sale_models.dart';

final saleProvider = FutureProvider.autoDispose.family<Sale, int>(
  (ref, id) => ref.watch(saleRepositoryProvider).sale(id),
);

/// How many pages of the pieces on sale have been asked for.
final salePagesProvider = NotifierProvider.autoDispose<SalePages, int>(SalePages.new);

class SalePages extends Notifier<int> {
  @override
  int build() => 1;

  void more() => state++;
}

/// What anyone can buy right now, as far as it has been loaded; [hasMore] when the last page came
/// full, so there may be another.
final activeSalesProvider = FutureProvider.autoDispose<({List<Sale> sales, bool hasMore})>((ref) async {
  final repository = ref.watch(saleRepositoryProvider);
  final pages = ref.watch(salePagesProvider);
  final sales = <int, Sale>{};
  var hasMore = false;
  for (var page = 0; page < pages; page++) {
    final batch = await repository.active(page: page);
    final before = sales.length;
    for (final sale in batch) {
      sales[sale.id] = sale;
    }
    // A page that adds nothing ends the list, whatever its size.
    hasMore = batch.length >= SaleRepository.pageSize && sales.length > before;
    if (!hasMore) break;
  }
  return (sales: sales.values.toList(), hasMore: hasMore);
});

/// The signed-in user's operations; [role] is `buyer` or `seller`.
final mySalesProvider = FutureProvider.autoDispose.family<List<Sale>, String>(
  (ref, role) => ref.watch(saleRepositoryProvider).mine(role),
);
