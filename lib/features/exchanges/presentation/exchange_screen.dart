import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/providers.dart';
import '../../../app/router/app_router.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/kit.dart' show AppCard;
import '../../../core/widgets/ui.dart';
import '../../auth/application/session_controller.dart';
import '../../ratings/domain/rating_models.dart';
import '../../ratings/presentation/rating_section.dart';
import '../application/exchange_providers.dart';
import '../domain/exchange_models.dart';
import 'exchange_widgets.dart';

/// HU07: one proposal, opened from "My exchanges", from a notification or right after sending it.
class ExchangeScreen extends ConsumerWidget {
  const ExchangeScreen({super.key, required this.id});
  final int id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final exchange = ref.watch(exchangeProvider(id));
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.exchangeDetailTitle)),
      body: AsyncSwitch(
        value: exchange,
        onRetry: () => ref.invalidate(exchangeProvider(id)),
        data: (value) => _ExchangeBody(exchange: value),
      ),
    );
  }
}

class _ExchangeBody extends ConsumerWidget {
  const _ExchangeBody({required this.exchange});
  final Exchange exchange;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final brand = context.brand;
    final role = exchange.roleOf(ref.watch(currentUserProvider)?.id);
    final muted = context.text.bodySmall?.copyWith(color: brand.muted);

    final note = switch (exchange.status) {
      ExchangeStatus.pending => switch (role) {
        ExchangeRole.recipient => l10n.exchangeNoteToAnswer(exchange.proposerName),
        ExchangeRole.proposer => l10n.exchangeNoteWaiting(exchange.recipientName),
        ExchangeRole.outsider => null,
      },
      ExchangeStatus.accepted => l10n.exchangeNoteAccepted,
      ExchangeStatus.rejected => l10n.exchangeNoteRejected,
      ExchangeStatus.cancelled => l10n.exchangeNoteCancelled,
    };

    // While it can happen, or once it did, each side reads what they get and what they give.
    final mine = role == ExchangeRole.outsider
        ? null
        : role == ExchangeRole.recipient
        ? (get: exchange.offered, give: exchange.requested)
        : (get: exchange.requested, give: exchange.offered);
    final sides = switch ((exchange.status, mine)) {
      (ExchangeStatus.pending, final mine?) => [(l10n.exchangeGet, mine.get), (l10n.exchangeGive, mine.give)],
      (ExchangeStatus.accepted, final mine?) => [(l10n.exchangeGot, mine.get), (l10n.exchangeGave, mine.give)],
      _ => [(l10n.exchangeOfferedPiece, exchange.offered), (l10n.exchangeRequestedPiece, exchange.requested)],
    };

    // A Column, not a lazy list: the actions keep their error while the proposal reloads.
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        Space.gutter,
        Space.md,
        Space.gutter,
        Space.xxl + MediaQuery.paddingOf(context).bottom,
      ),
      child: ContentWidth(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: ExchangeStatusChip(status: exchange.status),
            ),
            if (note != null) ...[const SizedBox(height: Space.sm), Text(note, style: context.text.bodyLarge)],
            const SizedBox(height: Space.md),
            for (final (label, piece) in sides) ...[
              _Side(label: label, piece: piece),
              const SizedBox(height: Space.sm),
            ],
            if (exchange.message case final message?) ...[
              const SizedBox(height: Space.xs),
              Text(l10n.exchangeMessage, style: context.text.titleSmall),
              const SizedBox(height: Space.xxs),
              Text(message, style: context.text.bodyMedium),
              const SizedBox(height: Space.sm),
            ],
            if (exchange.createdAt case final sent?)
              Text(l10n.exchangeSentOn(formatDate(sent, context.languageCode)), style: muted),
            if (exchange.resolvedAt case final closed?)
              Text(l10n.exchangeClosedOn(formatDate(closed, context.languageCode)), style: muted),
            _ExchangeActions(key: const ValueKey('exchange-actions'), exchange: exchange, role: role),
            if (exchange.status.isPending) ...[
              const SizedBox(height: Space.sm),
              Text(l10n.exchangeNoMoney, style: muted),
            ],
            // HU09: once accepted, each of the two can rate the other.
            if (exchange.status == ExchangeStatus.accepted && role != ExchangeRole.outsider) ...[
              const SizedBox(height: Space.lg),
              RatingSection(operation: RatingOperation.exchange, operationId: exchange.id),
            ],
            const SizedBox(key: ValueKey('exchange-footer'), height: Space.lg),
            OutlinedButton.icon(
              onPressed: () => context.push(Routes.myExchanges),
              icon: const Icon(Icons.swap_horiz_rounded, size: 18),
              label: Text(l10n.exchangeAllMine),
            ),
          ],
        ),
      ),
    );
  }
}

/// One of the two pieces; tapping it opens its page.
class _Side extends StatelessWidget {
  const _Side({required this.label, required this.piece});
  final String label;
  final ExchangePiece piece;

  @override
  Widget build(BuildContext context) => AppCard(
    onTap: piece.id == null ? null : () => context.push(Routes.overTabs(Routes.collectible(piece.id!))),
    padding: const EdgeInsets.all(Space.sm),
    child: Row(
      children: [
        ExchangeThumbnail(piece: piece),
        const SizedBox(width: Space.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: context.text.bodySmall?.copyWith(color: context.brand.muted)),
              Text(piece.name, style: context.text.titleSmall, maxLines: 3, overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
        if (piece.id != null) Icon(Icons.chevron_right_rounded, color: context.brand.muted),
      ],
    ),
  );
}

enum _Answer { accept, reject, cancel }

/// Accepting or rejecting (the recipient) and cancelling (the proposer), each confirmed first.
class _ExchangeActions extends ConsumerStatefulWidget {
  const _ExchangeActions({super.key, required this.exchange, required this.role});
  final Exchange exchange;
  final ExchangeRole role;

  @override
  ConsumerState<_ExchangeActions> createState() => _ExchangeActionsState();
}

class _ExchangeActionsState extends ConsumerState<_ExchangeActions> {
  _Answer? _busy;
  String? _error;

  Future<void> _answer(_Answer answer) async {
    final l10n = context.l10n;
    final exchange = widget.exchange;
    final (title, body, confirm, done) = switch (answer) {
      _Answer.accept => (
        l10n.exchangeAcceptTitle,
        // Only the recipient accepts: they give the requested piece and get the offered one.
        l10n.exchangeAcceptBody(exchange.requested.name, exchange.offered.name),
        l10n.exchangeAccept,
        l10n.exchangeAcceptedToast,
      ),
      _Answer.reject => (
        l10n.exchangeRejectTitle,
        l10n.exchangeRejectBody,
        l10n.exchangeReject,
        l10n.exchangeRejectedToast,
      ),
      _Answer.cancel => (
        l10n.exchangeCancel,
        l10n.exchangeCancelBody,
        l10n.exchangeCancel,
        l10n.exchangeCancelledToast,
      ),
    };
    final ok = await confirmDialog(
      context,
      title: title,
      body: body,
      confirmLabel: confirm,
      destructive: answer != _Answer.accept,
    );
    if (!ok || !mounted) return;
    setState(() {
      _busy = answer;
      _error = null;
    });
    try {
      final repository = ref.read(exchangeRepositoryProvider);
      final updated = await switch (answer) {
        _Answer.accept => repository.accept(exchange.id),
        _Answer.reject => repository.reject(exchange.id),
        _Answer.cancel => repository.cancel(exchange.id),
      };
      if (!mounted) return;
      refreshAfterExchange(ref, updated);
      showToast(context, done);
    } catch (error) {
      if (!mounted) return;
      final committed =
          answer == _Answer.accept && error is ApiException && error.errorCode == 'EXCHANGE_PIECE_COMMITTED';
      setState(() => _error = committed ? l10n.exchangeAcceptCommitted : describeError(error, l10n));
      // Whatever was refused, the proposal may have moved on: show where it stands now.
      refreshAfterExchange(ref, exchange);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final pending = widget.exchange.status.isPending;
    Widget button(_Answer answer, String key, String label, IconData icon, {bool outlined = false}) => BusyButton(
      key: Key(key),
      label: label,
      icon: icon,
      outlined: outlined,
      busy: _busy == answer,
      onPressed: _busy == null ? () => _answer(answer) : null,
    );
    final actions = <Widget>[
      if (pending && widget.role == ExchangeRole.recipient) ...[
        button(_Answer.accept, 'exchange-accept', l10n.exchangeAccept, Icons.check_rounded),
        button(_Answer.reject, 'exchange-reject', l10n.exchangeReject, Icons.close_rounded, outlined: true),
      ],
      if (pending && widget.role == ExchangeRole.proposer)
        button(_Answer.cancel, 'exchange-cancel', l10n.exchangeCancel, Icons.close_rounded, outlined: true),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (actions.isNotEmpty) ...[
          const SizedBox(height: Space.lg),
          for (final (index, action) in actions.indexed) ...[if (index > 0) const SizedBox(height: Space.xs), action],
        ],
        if (_error != null) ...[
          const SizedBox(height: Space.sm),
          Semantics(
            liveRegion: true,
            child: Text(
              _error!,
              key: const Key('exchange-error'),
              style: context.text.bodyMedium?.copyWith(color: context.brand.danger),
            ),
          ),
        ],
      ],
    );
  }
}
