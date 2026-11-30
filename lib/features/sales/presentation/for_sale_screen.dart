import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_router.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/widgets/ui.dart';
import '../application/sale_providers.dart';
import '../domain/sale_models.dart';
import 'my_sales_screen.dart';

/// The pieces anyone can buy at a fixed price. Each one opens the piece, where it is bought.
class ForSaleScreen extends ConsumerWidget {
  const ForSaleScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.forSaleTitle)),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(activeSalesProvider);
          await ref.read(activeSalesProvider.future).catchError((Object _) => (sales: <Sale>[], hasMore: false));
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            Space.gutter,
            Space.xs,
            Space.gutter,
            Space.xxl + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            AsyncSwitch(
              value: ref.watch(activeSalesProvider),
              onRetry: () => ref.invalidate(activeSalesProvider),
              data: (loaded) => loaded.sales.isEmpty
                  ? EmptyState(
                      icon: Icons.sell_outlined,
                      message: l10n.forSaleEmpty,
                      body: l10n.forSaleEmptyBody,
                      actionLabel: l10n.navCatalog,
                      onAction: () => context.go(Routes.catalog),
                    )
                  : Column(
                      children: [
                        for (final sale in loaded.sales)
                          Padding(
                            padding: const EdgeInsets.only(bottom: Space.sm),
                            child: ContentWidth(
                              child: SaleRow(
                                sale: sale,
                                caption: sale.sellerName == null ? null : l10n.saleSoldBy(sale.sellerName!),
                                onTap: () => context.push(Routes.overTabs(Routes.collectible(sale.collectibleId))),
                              ),
                            ),
                          ),
                        if (loaded.hasMore)
                          TextButton(
                            onPressed: () => ref.read(salePagesProvider.notifier).more(),
                            child: Text(l10n.loadMore),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
