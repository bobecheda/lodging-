import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/theme/theme.dart';
import '../../../app/widgets/buttons.dart';
import '../../../app/widgets/labeled_field.dart';
import '../../../app/widgets/notes.dart';
import '../../../app/widgets/side_panel.dart';
import '../../../core/auth/permissions.dart';
import '../../../core/auth/session.dart';
import '../../../core/clock/nairobi.dart';
import '../../../core/contacts/phone.dart';
import '../../../core/money/kes.dart';
import '../../voids/presentation/void_dialog.dart';
import '../data/receipts_repository.dart';
import '../domain/receipt_list.dart';
import 'receipt_view.dart';
import 'receipts_providers.dart';

/// Receipts (v2 PR 8a, brief "Receipts and voids (PR 8)"; FD-6): a
/// full-width table, newest first, found by receipt number or the guest's
/// phone (never by name). 30 rows, then "Show older" (keyset). Each row
/// prints straight away ("Print", then "Print copy"; desk users only), and
/// opens the receipt in the side panel. The owner sees receipts too, but
/// never prints them. No page title.
class ReceiptsScreen extends ConsumerStatefulWidget {
  const ReceiptsScreen({super.key, this.query, this.receiptId});

  /// `/receipts?q=…&receipt=…`: what to search for and which receipt to
  /// open in the side panel.
  final String? query;
  final String? receiptId;

  @override
  ConsumerState<ReceiptsScreen> createState() => _ReceiptsScreenState();
}

class _ReceiptsScreenState extends ConsumerState<ReceiptsScreen> {
  late final _search = TextEditingController(text: widget.query ?? '');
  ReceiptKey? _until;
  var _loadingOlder = false;

  @override
  void initState() {
    super.initState();
    if (widget.receiptId case final id?) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _open(id);
      });
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _open(String key) => showSidePanel(
    context,
    barrierLabel: 'Close the receipt',
    child: ReceiptSidePanel(paymentId: key),
  );

  Future<void> _showOlder(ReceiptKey after) async {
    setState(() => _loadingOlder = true);
    try {
      final end = await ref
          .read(receiptsRepositoryProvider)
          .olderPageEnd(_search.text, after: after);
      if (mounted && end != null) setState(() => _until = end);
    } finally {
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    final user = ref.watch(sessionProvider);
    final canPrint = user != null && can(user, Permission.printReceipts);
    final narrow = MediaQuery.sizeOf(context).width < 1024;
    final page = ref.watch(receiptPageProvider(_search.text, _until));

    Widget message(String text, {String key = 'receipts.none'}) => Padding(
      padding: const EdgeInsets.all(Space.x20),
      child: Text(
        text,
        key: ValueKey(key),
        style: t.secondary.copyWith(color: c.muted),
      ),
    );

    final Widget table = switch (page) {
      AsyncError() => Padding(
        padding: const EdgeInsets.all(Space.x20),
        child: Note.error(
          'Search again, or restart the app if it keeps happening.',
          title: 'Receipts could not be loaded.',
          key: const ValueKey('receipts.error'),
        ),
      ),
      AsyncData(:final value) when value.rows.isEmpty => message(
        _search.text.trim().isEmpty
            ? 'No receipts yet. Each check-in issues one.'
            : 'No receipt matches. Search by receipt number or phone.',
      ),
      AsyncData(:final value) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _HeaderRow(narrow: narrow, canPrint: canPrint),
          for (final r in value.rows) ...[
            Divider(height: 1, color: c.lineSoft),
            _ReceiptRow(
              r,
              narrow: narrow,
              canPrint: canPrint,
              onOpen: () => _open(r.paymentId),
            ),
          ],
        ],
      ),
      _ => const SizedBox(
        height: 120,
        child: Center(child: CircularProgressIndicator()),
      ),
    };

    final older = switch (page) {
      AsyncData(:final value) when value.hasOlder && value.rows.isNotEmpty =>
        value.rows.last.key,
      _ => null,
    };

    return SingleChildScrollView(
      key: const ValueKey('receipts.page'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: LabeledField(
                label: 'Find by receipt number or phone',
                controller: _search,
                fieldKey: const ValueKey('receipts.search'),
                hintText: 'R-000041 or 0722 418 905',
                prefix: Padding(
                  padding: const EdgeInsets.only(
                    left: Space.x12,
                    right: Space.x8,
                  ),
                  child: Icon(LucideIcons.search, size: 18, color: c.muted),
                ),
                onChanged: (_) => setState(() => _until = null),
              ),
            ),
          ),
          const SizedBox(height: Space.x16),
          Container(
            key: const ValueKey('receipts.table'),
            decoration: BoxDecoration(
              color: c.white,
              borderRadius: BorderRadius.circular(Radii.card),
              border: Border.all(color: c.line),
            ),
            clipBehavior: Clip.antiAlias,
            child: table,
          ),
          if (older != null) ...[
            const SizedBox(height: Space.x12),
            Align(
              alignment: Alignment.centerLeft,
              child: AppButton.secondary(
                key: const ValueKey('receipts.showOlder'),
                label: 'Show older',
                busy: _loadingOlder,
                onPressed: () => _showOlder(older),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The columns' widths; Guest takes the rest.
abstract final class _Col {
  // The number and its tag ("Void", "Refund") on one line (brief, 3 Dec).
  static const receipt = 140.0;
  static const bed = 150.0;
  static const method = 90.0;
  static const amount = 120.0;
  static const time = 150.0;
  static const print = 130.0;
}

class _HeaderRow extends StatelessWidget {
  const _HeaderRow({required this.narrow, required this.canPrint});

  final bool narrow;
  final bool canPrint;

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    final s = t.meta.copyWith(color: c.muted);
    return Container(
      color: c.surface,
      padding: const EdgeInsets.symmetric(
        horizontal: Space.x16,
        vertical: Space.x10,
      ),
      child: Row(
        children: [
          SizedBox(
            width: _Col.receipt,
            child: Text('Receipt', style: s),
          ),
          Expanded(child: Text('Guest', style: s)),
          SizedBox(
            width: _Col.bed,
            child: Text('Bed', style: s),
          ),
          if (!narrow)
            SizedBox(
              width: _Col.method,
              child: Text('Method', style: s),
            ),
          SizedBox(
            width: _Col.amount,
            child: Text('Amount', textAlign: TextAlign.end, style: s),
          ),
          if (!narrow) ...[
            const SizedBox(width: Space.x16),
            SizedBox(
              width: _Col.time,
              child: Text('Time', style: s),
            ),
          ],
          if (canPrint) const SizedBox(width: _Col.print),
        ],
      ),
    );
  }
}

/// One receipt: number (and a Refund tag or VOID), guest with the masked
/// phone, bed, method, amount, time, and Print. Below 1024 wide, Method and
/// Time move under the guest's name.
class _ReceiptRow extends ConsumerStatefulWidget {
  const _ReceiptRow(
    this.receipt, {
    required this.narrow,
    required this.canPrint,
    required this.onOpen,
  });

  final ReceiptSummary receipt;
  final bool narrow;
  final bool canPrint;
  final VoidCallback onOpen;

  @override
  ConsumerState<_ReceiptRow> createState() => _ReceiptRowState();
}

class _ReceiptRowState extends ConsumerState<_ReceiptRow> {
  var _printing = false;
  String? _error;

  Future<void> _print() async {
    final user = ref.read(sessionProvider);
    if (user == null) return;
    setState(() {
      _printing = true;
      _error = null;
    });
    try {
      await printReceiptNow(ref, user, widget.receipt.paymentId);
    } on NotPermitted {
      if (mounted) setState(() => _error = 'You can’t print receipts.');
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not print: $e');
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = LodgingColors.of(context);
    final t = LodgingType.of(context);
    final r = widget.receipt;
    final number = r.receiptNumber;
    final when = '${formatDayDate(r.receivedAt)} ${formatTime(r.receivedAt)}';
    final muted = t.secondary.copyWith(color: c.muted);
    return InkWell(
      key: ValueKey('receipts.item.$number'),
      onTap: widget.onOpen,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Space.x16,
            vertical: Space.x8,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  SizedBox(
                    width: _Col.receipt,
                    child: Wrap(
                      spacing: Space.x6,
                      runSpacing: Space.x4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(number, style: t.moneySmall),
                        // In words, not colour alone (v2 PR 8b).
                        if (r.isRefund)
                          StatusBadge(
                            'Refund',
                            key: ValueKey('receipts.refund.$number'),
                          ),
                        if (r.isVoid)
                          StatusBadge(
                            'Void',
                            key: ValueKey('receipts.void.$number'),
                            tone: BadgeTone.danger,
                          ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(r.guestName, style: t.bodyMedium),
                        Text(
                          [
                            maskPhone(r.guestPhone),
                            if (widget.narrow) ...[r.method.label, when],
                          ].join(' · '),
                          key: ValueKey('receipts.meta.$number'),
                          style: muted,
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: _Col.bed,
                    child: Text(r.roomAndBed, style: t.secondary),
                  ),
                  if (!widget.narrow)
                    SizedBox(
                      width: _Col.method,
                      child: Text(r.method.label, style: t.secondary),
                    ),
                  SizedBox(
                    width: _Col.amount,
                    child: Text(
                      formatKes(r.total),
                      key: ValueKey('receipts.amount.$number'),
                      textAlign: TextAlign.end,
                      style: t.moneySmall.copyWith(
                        color: r.isVoid ? c.muted : c.ink,
                      ),
                    ),
                  ),
                  if (!widget.narrow) ...[
                    const SizedBox(width: Space.x16),
                    SizedBox(
                      width: _Col.time,
                      child: Text(when, style: muted),
                    ),
                  ],
                  if (widget.canPrint)
                    SizedBox(
                      width: _Col.print,
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: AppButton.secondary(
                          key: ValueKey('receipts.print.$number'),
                          label: printLabel(printCount: r.printCount),
                          compact: true,
                          busy: _printing,
                          onPressed: _printing ? null : _print,
                        ),
                      ),
                    ),
                ],
              ),
              if (_error case final e?)
                Padding(
                  padding: const EdgeInsets.only(top: Space.x4),
                  child: Text(
                    e,
                    key: ValueKey('receipts.printError.$number'),
                    style: t.meta.copyWith(color: c.redText),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A receipt in the 440 px side panel: the receipt, then Print and Save PDF
/// for desk users (`printReceipts`) and Void… for `voidRecords` (v2 PR 8b).
class ReceiptSidePanel extends StatelessWidget {
  const ReceiptSidePanel({super.key, required this.paymentId});

  final String paymentId;

  @override
  Widget build(BuildContext context) {
    final t = LodgingType.of(context);
    return Column(
      key: const ValueKey('receipts.panel'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.x24, Space.x16, Space.x8, 0),
          child: Row(
            children: [
              Expanded(child: Text('Receipt', style: t.sectionTitle)),
              IconButton(
                key: const ValueKey('receipts.panel.close'),
                tooltip: 'Close',
                icon: const Icon(LucideIcons.x),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(Space.x24),
            child: ReceiptPanel(
              paymentId: paymentId,
              actions: [ReceiptVoidAction(paymentId: paymentId)],
            ),
          ),
        ),
      ],
    );
  }
}
