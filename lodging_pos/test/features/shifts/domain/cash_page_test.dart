import 'package:flutter_test/flutter_test.dart';
import 'package:lodging_pos/core/auth/user_account.dart';
import 'package:lodging_pos/core/clock/nairobi.dart';
import 'package:lodging_pos/features/shifts/domain/cash_page.dart';
import 'package:lodging_pos/features/shifts/domain/cash_review.dart';
import 'package:lodging_pos/features/shifts/domain/drawer.dart';
import 'package:lodging_pos/features/shifts/domain/shift_rules.dart';

DateTime nov(int day, int hour, [int minute = 0]) =>
    nairobiInstant(2026, 11, day, hour, minute);

/// Starting cash 3,000 (Sun 22 Nov); Akinyi's shift closes short and needs
/// review, with KES 500 voided after; Mary checks the drawer (needs review,
/// Akinyi present), collects 18,000; Akinyi opens again with a float that
/// isn't the last count (a break).
List<ChainEntry> sampleChain() => drawerChain(
  starts: [
    DrawerStartRecord(
      id: 'd-0',
      at: nov(22, 7),
      counted: 3000,
      by: 'Grace Supervisor',
    ),
  ],
  shifts: [
    ChainShift(
      id: 's-1',
      userName: 'Akinyi Wanjiru',
      openedAt: nov(22, 8),
      openingFloat: 3000,
      closedAt: nov(22, 20),
      expectedCash: 5000,
      firstCount: 4700,
      counted: 4800,
      needsReview: true,
      note: 'Gave change from my pocket',
      closedByName: 'Mary Kamau',
      expectedPaybill: 6500,
      cashTaken: 2000,
      voided: const VoidedAfterClose(
        cash: 500,
        paybill: 0,
        receipts: ['p-1', 'p-2'],
      ),
    ),
    ChainShift(
      id: 's-2',
      userName: 'Akinyi Wanjiru',
      openedAt: nov(24, 8),
      openingFloat: 2500,
    ),
  ],
  counts: [
    DrawerCountRecord(
      id: 'd-1',
      kind: DrawerCountKind.check,
      at: nov(23, 14, 10),
      expected: 4800,
      firstCount: 4900,
      counted: 4850,
      needsReview: true,
      note: 'Miscounted the coins',
      by: 'Mary Kamau',
      present: 'Akinyi Wanjiru',
    ),
    DrawerCountRecord(
      id: 'd-2',
      kind: DrawerCountKind.collect,
      at: nov(23, 21),
      expected: 21000,
      firstCount: 21000,
      counted: 21000,
      removed: 18000,
      by: 'Mary Kamau',
      present: 'Akinyi Wanjiru',
    ),
  ],
);

void main() {
  final chain = sampleChain();

  test('every entry has one key and one place in the chain', () {
    expect(
      [for (final e in chain) e.key],
      [
        'open.s-2',
        'collect.d-2',
        'check.d-1',
        'close.s-1',
        'open.s-1',
        'start.d-0',
      ],
    );
    final shuffled = [...chain.reversed]..sort(compareChain);
    expect([for (final e in shuffled) e.key], [for (final e in chain) e.key]);
  });

  group('History filter chips (decision 8)', () {
    List<String> keys(HistoryFilter f) => [
      for (final e in chain)
        if (shownUnder(e, f)) e.key,
    ];

    test('the chips in order, All first', () {
      expect(
        [for (final f in HistoryFilter.values) f.label],
        ['All', 'Shift closes', 'Checks', 'Collections', 'Needs review'],
      );
    });

    test('All shows everything, the starting cash and openings too', () {
      expect(keys(HistoryFilter.all), hasLength(chain.length));
    });

    test('each kind under its own chip; starting cash and openings only '
        'under All', () {
      expect(keys(HistoryFilter.closes), ['close.s-1']);
      expect(keys(HistoryFilter.checks), ['check.d-1']);
      expect(keys(HistoryFilter.collections), ['collect.d-2']);
    });

    test('Needs review: closes and counts needing review, and a break', () {
      expect(keys(HistoryFilter.needsReview), [
        'open.s-2',
        'check.d-1',
        'close.s-1',
      ]);
    });
  });

  group('History paging: 30 rows, then Show older (keyset)', () {
    // 70 closed shifts, one an hour.
    final long = drawerChain(
      starts: const [],
      shifts: [
        for (var i = 0; i < 35; i++)
          ChainShift(
            id: 's-${i.toString().padLeft(2, '0')}',
            userName: 'Akinyi Wanjiru',
            openedAt: nov(1, 0).add(Duration(hours: 2 * i)),
            openingFloat: 0,
            closedAt: nov(1, 1).add(Duration(hours: 2 * i)),
            expectedCash: 0,
            firstCount: 0,
            counted: 0,
          ),
      ],
    );

    test('the first page is the newest 30', () {
      final v = historyView(long);
      expect(v.rows, hasLength(historyPageSize));
      expect(v.rows.first.key, 'close.s-34');
      expect(v.older, isNotNull);
    });

    test('Show older adds the next 30, then the last 10', () {
      final first = historyView(long);
      final second = historyView(long, until: first.older);
      expect(second.rows, hasLength(60));
      expect(
        second.rows.take(30).map((e) => e.key),
        first.rows.map((e) => e.key),
      );
      final third = historyView(long, until: second.older);
      expect(third.rows, hasLength(70));
      expect(third.older, isNull);
    });

    test('a new entry at the top never pushes a shown row off the page', () {
      final first = historyView(long);
      final second = historyView(long, until: first.older);
      final newer = drawerChain(
        starts: const [],
        shifts: [
          ChainShift(
            id: 's-new',
            userName: 'Mary Kamau',
            openedAt: nov(30, 8),
            openingFloat: 0,
          ),
        ],
      );
      final grown = [...newer, ...long]..sort(compareChain);
      final again = historyView(grown, until: first.older);
      expect(again.rows, hasLength(second.rows.length + 1));
      expect(again.rows.last.key, second.rows.last.key);
    });

    test('paging follows the filter', () {
      final v = historyView(long, filter: HistoryFilter.closes);
      expect(v.rows.every((e) => e is ShiftClosedEntry), isTrue);
      expect(v.rows, hasLength(30));
      expect(historyView(long, filter: HistoryFilter.checks).rows, isEmpty);
    });
  });

  group('the hero', () {
    test('the last check and the last collection', () {
      expect(lastCheckLine(chain), 'Last check · Mon 23 Nov 14:10 · Mary');
      expect(
        lastCollectionLine(chain),
        'Last collection · Mon 23 Nov · KES 18,000 taken',
      );
    });

    test('missing ones are omitted', () {
      final onlyStart = drawerChain(
        starts: [
          DrawerStartRecord(
            id: 'd-0',
            at: nov(22, 7),
            counted: 3000,
            by: 'Grace Supervisor',
          ),
        ],
        shifts: const [],
      );
      expect(lastCheckLine(onlyStart), isNull);
      expect(lastCollectionLine(onlyStart), isNull);
    });
  });

  group('History rows', () {
    HistoryRow row(String key, {ReviewInfo? decision}) =>
        historyRowOf(chain.firstWhere((e) => e.key == key), decision: decision);

    test('starting cash: amount on the right, who counted it', () {
      final r = row('start.d-0');
      expect(r.kind, HistoryRowKind.start);
      expect(r.title, 'Starting cash');
      expect(r.result, 'KES 3,000');
      expect(r.meta, 'Sun 22 Nov 07:00 · Grace');
      expect(r.detail, [('Counted by', 'Grace Supervisor')]);
    });

    test('starting cash co-signed: present (decision 5)', () {
      final c = drawerChain(
        starts: [
          DrawerStartRecord(
            id: 'd-0',
            at: nov(22, 7),
            counted: 3000,
            by: 'Grace Supervisor',
            present: 'Akinyi Wanjiru',
          ),
        ],
        shifts: const [],
      );
      expect(historyRowOf(c.single).detail, [
        ('Counted by', 'Grace Supervisor'),
        ('Present', 'Akinyi Wanjiru'),
      ]);
    });

    test('a shift opened from the last count: its float, no detail', () {
      final r = row('open.s-1');
      expect(r.kind, HistoryRowKind.opened);
      expect(r.title, 'Akinyi opened a shift');
      expect(r.result, 'Float KES 3,000');
      expect(r.isBreak, isFalse);
      expect(r.detail, isEmpty);
    });

    test('a break: the red pill and what the drawer should hold', () {
      final r = row('open.s-2');
      expect(r.kind, HistoryRowKind.openedBreak);
      expect(r.isBreak, isTrue);
      expect(r.result, isNull);
      expect(r.detail, [('Float', 'KES 2,500 · drawer should hold KES 3,000')]);
      final none = historyRowOf(
        drawerChain(
          starts: const [],
          shifts: [
            ChainShift(
              id: 's-0',
              userName: 'Akinyi Wanjiru',
              openedAt: nov(20, 8),
              openingFloat: 500,
            ),
          ],
        ).single,
      );
      expect(none.detail, [('Float', 'KES 500 · no count before it')]);
    });

    test('a shift closed after a restore says so, and its count is no '
        'anchor: the next shift opened from the starting cash', () {
      final chain = drawerChain(
        starts: [
          DrawerStartRecord(
            id: 'd-0',
            at: nov(20, 7),
            counted: 1000,
            by: 'Grace',
          ),
        ],
        shifts: [
          ChainShift(
            id: 's-lost',
            userName: 'Akinyi Wanjiru',
            openedAt: nov(20, 8),
            openingFloat: 1000,
            closedAt: nov(20, 12),
            expectedCash: 1700,
            firstCount: 1700,
            counted: 1700,
            needsReview: true,
            afterRestore: true,
          ),
          ChainShift(
            id: 's-next',
            userName: 'Mary Wanjiku',
            openedAt: nov(20, 13),
            openingFloat: 1000,
          ),
        ],
      );
      final closed = historyRowOf(
        chain.singleWhere((e) => e.key == 'close.s-lost'),
      );
      expect(closed.title, 'Akinyi’s shift closed after the restore');
      final next = historyRowOf(
        chain.singleWhere((e) => e.key == 'open.s-next'),
      );
      expect(next.isBreak, isFalse);
    });

    test('a close: the gap, and everything Shifts showed', () {
      final r = row('close.s-1');
      expect(r.kind, HistoryRowKind.closedMissed);
      expect(r.title, 'Akinyi closed the shift');
      expect(r.result, 'Short KES 200');
      expect(r.tone, ResultTone.bad);
      expect(r.needsReview, isTrue);
      expect(r.detail, [
        ('Expected', 'KES 5,000'),
        ('Counted', 'KES 4,800'),
        ('First count', 'KES 4,700 → recount KES 4,800'),
        ('M-Pesa', 'KES 6,500'),
        ('Cash taken', 'KES 2,000'),
        ('Reason', '“Gave change from my pocket”'),
        ('Closed by', 'Mary Kamau'),
        ('Voided after close', '2 · now Over KES 300'),
      ]);
    });

    test('an exact close is good, and matched on recount says so', () {
      final c = drawerChain(
        starts: const [],
        shifts: [
          ChainShift(
            id: 's-9',
            userName: 'Akinyi Wanjiru',
            openedAt: nov(20, 8),
            openingFloat: 0,
            closedAt: nov(20, 20),
            expectedCash: 900,
            firstCount: 800,
            counted: 900,
            closedByName: 'Akinyi Wanjiru',
            expectedPaybill: 0,
            cashTaken: 900,
          ),
        ],
      );
      final r = historyRowOf(c.first);
      expect(r.kind, HistoryRowKind.closed);
      expect((r.result, r.tone), ('Exact', ResultTone.good));
      expect(r.matchedOnRecount, isTrue);
      expect(
        r.detail.map((d) => d.$1),
        isNot(contains('Closed by')),
        reason: 'closed by the shift’s own user',
      );
    });

    test('a drawer check: present, counted, expected, reason', () {
      final r = row('check.d-1');
      expect(r.kind, HistoryRowKind.check);
      expect(r.title, 'Mary checked the drawer');
      expect(r.result, 'Over KES 50');
      expect(r.meta, 'Mon 23 Nov 14:10 · Mary');
      expect(r.detail, [
        ('Present', 'Akinyi Wanjiru'),
        ('Counted', 'KES 4,850'),
        ('Expected', 'KES 4,800'),
        ('First count', 'KES 4,900 → recount KES 4,850'),
        ('Reason', '“Miscounted the coins”'),
      ]);
    });

    test('a collection: taken on the right; gap and what was left', () {
      final r = row('collect.d-2');
      expect(r.kind, HistoryRowKind.collect);
      expect(r.title, 'Mary collected cash');
      expect(r.result, 'KES 18,000 taken');
      expect(r.detail, [
        ('Present', 'Akinyi Wanjiru'),
        ('Counted', 'KES 21,000'),
        ('Expected', 'KES 21,000'),
        ('Gap', 'Exact'),
        ('Left in the drawer', 'KES 3,000'),
      ]);
    });

    test('a decided item says who decided, by first name', () {
      final approved = row(
        'check.d-1',
        decision: ReviewInfo(
          decision: ReviewDecision.approved,
          decidedBy: 'Amina Owner',
          decidedAt: nov(24, 9),
        ),
      );
      expect(approved.decision, 'Approved by Amina');
      final rejected = row(
        'close.s-1',
        decision: ReviewInfo(
          decision: ReviewDecision.rejected,
          decidedBy: 'Amina Owner',
          decidedAt: nov(24, 9),
          reason: 'Count it with me',
        ),
      );
      expect(rejected.decision, 'Rejected by Amina: Count it with me');
    });

    test('decided on the phone: "· on the phone" after the name (9c)', () {
      final approved = row(
        'check.d-1',
        decision: ReviewInfo(
          decision: ReviewDecision.approved,
          decidedBy: 'Amina Owner',
          decidedAt: nov(24, 9),
          onPhone: true,
        ),
      );
      expect(approved.decision, 'Approved by Amina · on the phone');
      final rejected = row(
        'close.s-1',
        decision: ReviewInfo(
          decision: ReviewDecision.rejected,
          decidedBy: 'Amina Owner',
          decidedAt: nov(24, 9),
          reason: 'Count it with me',
          onPhone: true,
        ),
      );
      expect(
        rejected.decision,
        'Rejected by Amina · on the phone: Count it with me',
      );
    });
  });

  group('the page: one builder for the desk and the phone (9c)', () {
    UserAccount account(String id, Role role) => UserAccount(
      id: id,
      fullName: id,
      username: id,
      role: role,
      isActive: true,
      mustChangePassword: false,
    );
    final owner = account('u-owner', Role.owner);
    final supervisor = account('u-mary', Role.supervisor);
    final akinyi = account('u-akinyi', Role.receptionist);
    final targets = {
      'shift:s-1': ReviewTarget(
        kind: ReviewTargetKind.shift,
        id: 's-1',
        needsReview: true,
        named: [akinyi, supervisor],
      ),
      'drawer_event:d-1': ReviewTarget(
        kind: ReviewTargetKind.drawerEvent,
        id: 'd-1',
        needsReview: true,
        named: [supervisor, akinyi],
        counter: supervisor,
      ),
    };

    test('undecided items with why this user can’t decide them', () {
      final forOwner = cashPageOf(
        chain: chain,
        decisions: const {},
        targets: targets,
        by: owner,
      );
      expect(
        [for (final r in forOwner.reviews) (r.item.key, r.blocker)],
        [('shift:s-1', null), ('drawer_event:d-1', null)],
      );
      final forMary = cashPageOf(
        chain: chain,
        decisions: const {},
        targets: targets,
        by: supervisor,
      );
      expect(
        [for (final r in forMary.reviews) r.blocker],
        [
          'You’re named in this — someone else decides.',
          'You’re named in this — someone else decides.',
        ],
      );
    });

    test('a decided item leaves To review and its row says so', () {
      final page = cashPageOf(
        chain: chain,
        decisions: {
          'shift:s-1': ReviewInfo(
            decision: ReviewDecision.approved,
            decidedBy: 'Amina Owner',
            decidedAt: nov(24, 9),
          ),
        },
        targets: targets,
        by: owner,
      );
      expect([for (final r in page.reviews) r.item.key], ['drawer_event:d-1']);
      final close = chain.firstWhere((e) => e.key == 'close.s-1');
      expect(page.decisionOf(close)?.line, 'Approved by Amina');
    });

    test('an entry by its review key: what Today’s rows open', () {
      expect(entryForReview(chain, 'shift:s-1')?.key, 'close.s-1');
      expect(entryForReview(chain, 'drawer_event:d-1')?.key, 'check.d-1');
      expect(entryForReview(chain, 'shift:nope'), isNull);
      expect(
        reviewKeyOf(chain.firstWhere((e) => e.key == 'close.s-1')),
        'shift:s-1',
      );
      expect(reviewKeyOf(chain.firstWhere((e) => e.key == 'open.s-1')), isNull);
    });
  });

  group('To review: undecided items, oldest first', () {
    test('only what needs review and isn’t decided', () {
      final items = reviewItems(chain, decided: const {});
      expect([for (final i in items) i.key], ['shift:s-1', 'drawer_event:d-1']);
      final rest = reviewItems(chain, decided: const {'shift:s-1'});
      expect([for (final i in rest) i.key], ['drawer_event:d-1']);
    });

    test('a shift close: head, figures, gap, voids, reason, closed by', () {
      final i = reviewItems(chain, decided: const {}).first;
      expect(i.kind, ReviewTargetKind.shift);
      expect(i.id, 's-1');
      expect(i.head, 'Shift close · Akinyi');
      expect(i.when, 'Sun 22 Nov 20:00');
      expect(i.figures, [
        ('Expected', 'KES 5,000'),
        ('Counted', 'KES 4,800'),
        ('First count', 'KES 4,700'),
      ]);
      expect(i.gapLine, 'Short KES 200');
      expect(i.voidedLine, '2 voided after close · now Over KES 300');
      expect(i.note, 'Gave change from my pocket');
      expect(i.closedBy, 'closed by Mary');
    });

    test('a drawer check: who counted and who was present', () {
      final i = reviewItems(chain, decided: const {}).last;
      expect(i.kind, ReviewTargetKind.drawerEvent);
      expect(i.head, 'Drawer check · Mary, Akinyi present');
      expect(i.gapLine, 'Over KES 50');
      expect(i.voidedLine, isNull);
      expect(i.closedBy, isNull);
    });

    test('a collection is headed as one', () {
      final c = drawerChain(
        starts: const [],
        shifts: const [],
        counts: [
          DrawerCountRecord(
            id: 'd-5',
            kind: DrawerCountKind.collect,
            at: nov(23, 21),
            expected: 1000,
            firstCount: 900,
            counted: 900,
            needsReview: true,
            note: 'x',
            by: 'Mary Kamau',
            present: 'Akinyi Wanjiru',
          ),
        ],
      );
      expect(
        reviewItems(c, decided: const {}).single.head,
        'Collection · Mary, Akinyi present',
      );
    });

    test('one voided payment reads in the singular count', () {
      final c = drawerChain(
        starts: const [],
        shifts: [
          ChainShift(
            id: 's-1',
            userName: 'Akinyi Wanjiru',
            openedAt: nov(22, 8),
            openingFloat: 0,
            closedAt: nov(22, 20),
            expectedCash: 1000,
            firstCount: 900,
            counted: 900,
            needsReview: true,
            note: 'x',
            closedByName: 'Akinyi Wanjiru',
            voided: const VoidedAfterClose(
              cash: 0,
              paybill: 600,
              receipts: ['p-1'],
            ),
          ),
        ],
      );
      expect(
        reviewItems(c, decided: const {}).single.voidedLine,
        '1 voided after close · now Short KES 100',
      );
    });
  });

  test('first names', () {
    expect(firstNameOf('Akinyi Wanjiru'), 'Akinyi');
    expect(firstNameOf('  Mary  '), 'Mary');
    expect(firstNameOf(''), '');
  });
}
