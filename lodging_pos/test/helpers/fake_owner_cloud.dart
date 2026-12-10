import 'package:flutter_test/flutter_test.dart';
import 'package:lodging_pos/core/contacts/phone.dart';
import 'package:lodging_pos/features/owner_app/data/owner_cloud.dart';

import 'fake_cloud.dart';
import 'fixtures.dart';

export 'fake_cloud.dart' show testOwnerEmail;

/// The audit entities whose before/after details the phone may read
/// (owner-app-3); `refunds` is not one: its rows carry `payout_phone`.
const auditDetailEntitiesAllowed = {
  'bed_categories',
  'refund_decisions',
  'price_decisions',
  'voids',
  'shifts',
  'drawer_events',
};

/// Columns the owner's phone must never download: guests' full phones and
/// ID numbers, the M-Pesa payout phone, and password hashes.
const forbiddenOwnerColumns = {
  'phone',
  'id_number',
  'id_type',
  'payout_phone',
  'password_hash',
};

/// The cloud as the owner's phone sees it, in memory. Like the privacy
/// rule, it refuses `*`, an empty column list, any column in
/// [forbiddenOwnerColumns] and the `guests` table (the phone reads
/// `owner_guests`, which it computes here from [guests]).
class FakeOwnerCloud implements OwnerCloud {
  FakeOwnerCloud({required this.serverNow});

  /// The cloud as a desk filled it (the rows [desk] holds after a push),
  /// read by the owner, signed in.
  factory FakeOwnerCloud.fromDesk(
    FakeCloud desk, {
    required DateTime Function() serverNow,
  }) {
    final cloud = FakeOwnerCloud(serverNow: serverNow)..stored = owner;
    for (final MapEntry(:key, :value) in desk.tables.entries) {
      if (key == 'guests') {
        cloud.guests.addAll([for (final r in value.values) Map.of(r)]);
      } else {
        cloud.tables[key] = [for (final r in value.values) Map.of(r)];
      }
    }
    cloud._session = owner;
    return cloud;
  }

  /// The cloud's clock, for `server_time`.
  DateTime Function() serverNow;

  /// Tables by name, rows as the cloud returns them (timestamps as ISO
  /// strings).
  final tables = <String, List<Map<String, Object?>>>{};

  /// Guests with their full phones, as the cloud keeps them.
  final guests = <Map<String, Object?>>[];

  /// The phone can't reach the cloud.
  var offline = false;

  /// Every read and call fails with this refusal (not a network problem),
  /// e.g. a server error; null for none.
  String? refuseWith;

  /// Every read and call waits this long first (a slow connection).
  Duration? delay;

  /// The cloud stops renewing the session (e.g. the password was changed
  /// elsewhere): the next read or call is refused for the sign-in.
  void endSession() => _session = stored = null;

  OwnerSignIn? _session;

  /// The sign-in kept on the phone from an earlier run.
  OwnerSignIn? stored;

  /// Every table read, in order.
  final reads = <String>[];

  /// Every RPC call, in order: (name, params).
  final calls = <(String, Map<String, Object?>)>[];

  /// The password calls, in order: verify, update, signOutOthers.
  final passwordSteps = <String>[];

  /// The owner's cloud password.
  String password = testOwner.password;

  /// The next password update fails.
  var failPasswordUpdate = false;

  @override
  Future<void> verifyPassword(String password) async {
    _online();
    _signedIn();
    passwordSteps.add('verify');
    if (password != this.password) {
      throw const OwnerSignInRefused('That isn’t your current password.');
    }
  }

  @override
  Future<void> updatePassword(String password) async {
    _online();
    _signedIn();
    passwordSteps.add('update');
    if (failPasswordUpdate) {
      failPasswordUpdate = false;
      throw const OwnerCloudRefused('The password could not be updated.');
    }
    this.password = password;
  }

  @override
  Future<void> signOutOtherSessions() async {
    _online();
    _signedIn();
    passwordSteps.add('signOutOthers');
  }

  static const owner = OwnerSignIn(userId: 'u-owner', email: testOwnerEmail);

  /// Where each category's price was last edited: (device id, time). A
  /// device starting `dev-` is a desk.
  final priceEdits = <String, (String, String)>{};

  Map<String, Object?>? _row(String table, String id) =>
      this.table(table).where((r) => r['id'] == id).firstOrNull;

  String? _userName(Object? id) =>
      _row('users', '$id')?['full_name'] as String?;

  void _audit(Object? rows) {
    for (final a in (rows as List?) ?? const []) {
      table('audit_log').add(Map.of(a as Map<String, Object?>));
    }
  }

  List<Map<String, Object?>> table(String name) =>
      tables.putIfAbsent(name, () => []);

  void _online() {
    if (offline) throw const OwnerCloudOffline('no network');
    if (refuseWith case final message?) throw OwnerCloudRefused(message);
  }

  void _signedIn() {
    if (_session == null) throw const OwnerSignInRefused('Sign in again.');
  }

  @override
  Future<OwnerSignIn?> restore() async => _session = stored;

  @override
  Future<OwnerSignIn> signIn({
    required String email,
    required String password,
  }) async {
    _online();
    if (email.trim() != testOwnerEmail || password != this.password) {
      throw const OwnerSignInRefused('Wrong email or password.');
    }
    return _session = stored = owner;
  }

  @override
  Future<void> signOut() async => _session = stored = null;

  @override
  Future<List<Map<String, Object?>>> rows(
    String table,
    List<String> columns, {
    List<Where> where = const [],
    String? orderBy,
    bool newestFirst = false,
    int? limit,
  }) async {
    if (columns.isEmpty || columns.contains('*')) {
      fail('The phone read $table without naming its columns.');
    }
    if (columns.contains('before_json') || columns.contains('after_json')) {
      final entities = where
          .whereType<InList>()
          .where((w) => w.column == 'entity')
          .firstOrNull;
      if (table != 'audit_log' ||
          entities == null ||
          !auditDetailEntitiesAllowed.containsAll(entities.values)) {
        fail('The phone read audit details beyond the allowed entities.');
      }
    }
    final forbidden = columns.toSet().intersection(forbiddenOwnerColumns);
    if (forbidden.isNotEmpty) fail('The phone read $forbidden from $table.');
    if (table == 'guests') fail('The phone read guests; use owner_guests.');
    if (delay case final d?) await Future<void>.delayed(d);
    _online();
    _signedIn();
    reads.add(table);
    final source = table == 'owner_guests'
        ? [
            for (final g in guests)
              {
                'id': g['id'],
                'full_name': g['full_name'],
                'phone_masked': maskPhone(g['phone']! as String),
              },
          ]
        : this.table(table);
    final out = [
      for (final row in source)
        if (where.every((w) => _matches(row, w)))
          {
            for (final c in columns)
              c: row.containsKey(c)
                  ? row[c]
                  : _cloudDefaults[(table, c)] ??
                        fail('$table has no column $c in the fake.'),
          },
    ];
    if (orderBy != null) {
      out.sort((a, b) => '${a[orderBy]}'.compareTo('${b[orderBy]}'));
      if (newestFirst) {
        final reversed = out.reversed.toList();
        out
          ..clear()
          ..addAll(reversed);
      }
    }
    return limit == null ? out : out.take(limit).toList();
  }

  /// Columns the cloud fills with a default when a row has none, as for
  /// rows seeded before the column (guards-4).
  static const _cloudDefaults = {('shifts', 'after_restore'): false};

  static bool _matches(Map<String, Object?> row, Where w) {
    final v = row[w.column];
    return switch (w) {
      // A flag the cloud defaults to false (shifts.after_restore).
      Eq(:final value) => (v ?? (value is bool ? false : null)) == value,
      Gte(:final value) =>
        v != null &&
            (v is String
                ? DateTime.parse(v).compareTo(DateTime.parse('$value')) >= 0
                : (v as num) >= (value as num)),
      Lt(:final value) =>
        v != null &&
            (v is String
                ? DateTime.parse(v).compareTo(DateTime.parse('$value')) < 0
                : (v as num) < (value as num)),
      IsNull() => v == null,
      InList(:final values) => values.contains(v),
    };
  }

  @override
  Future<Object?> rpc(String name, Map<String, Object?> params) async {
    if (delay case final d?) await Future<void>.delayed(d);
    _online();
    _signedIn();
    calls.add((name, params));
    switch (name) {
      case 'server_time':
        return serverNow().toUtc().toIso8601String();
      case 'decide_refund':
        final refundId = params['p_refund_id']! as String;
        final decisions = table('refund_decisions');
        for (final d in decisions) {
          if (d['refund_id'] != refundId) continue;
          if (d['id'] == params['p_id']) return {'status': 'decided'};
          return {
            'status': 'already_decided',
            'decision': d['decision'],
            'decided_at': d['decided_at'],
            'decided_by_name': [
              for (final u in table('users'))
                if (u['id'] == d['decided_by']) u['full_name'],
            ].firstOrNull,
          };
        }
        if (!table('refunds').any((r) => r['id'] == refundId)) {
          return {'status': 'missing'};
        }
        decisions.add({
          'id': params['p_id'],
          'refund_id': refundId,
          'decision': params['p_decision'],
          'note': params['p_note'],
          'decided_by': owner.userId,
          'decided_at': params['p_at'],
          'device_id': params['p_device_id'],
        });
        _audit(params['p_audit']);
        return {'status': 'decided'};
      case 'decide_price_request':
        final requestId = params['p_request_id']! as String;
        final decisions = table('price_decisions');
        for (final d in decisions) {
          if (d['request_id'] != requestId) continue;
          if (d['id'] == params['p_id']) return {'status': 'decided'};
          return {
            'status': 'already_decided',
            'decision': d['decision'],
            'decided_at': d['decided_at'],
            'decided_by_name': _userName(d['decided_by']),
          };
        }
        final request = _row('price_requests', requestId);
        if (request == null) return {'status': 'missing'};
        if (request['withdrawn_at'] != null) return {'status': 'withdrawn'};
        final category = _row(
          'bed_categories',
          request['category_id']! as String,
        )!;
        final approve = params['p_decision'] == 'approved';
        if (approve && category['price_per_night'] != request['old_price']) {
          return {
            'status': 'stale',
            'current_price': category['price_per_night'],
          };
        }
        decisions.add({
          'id': params['p_id'],
          'request_id': requestId,
          'decision': params['p_decision'],
          'note': params['p_note'],
          'decided_by': owner.userId,
          'decided_at': params['p_at'],
          'device_id': params['p_device_id'],
        });
        if (approve) {
          category
            ..['price_per_night'] = request['new_price']
            ..['price_updated_at'] = params['p_at'];
        }
        _audit(params['p_audit']);
        return {'status': 'decided'};
      case 'decide_cash_review':
        final type = params['p_target_type']! as String;
        final targetId = params['p_target_id']! as String;
        final reviews = table('cash_reviews');
        for (final r in reviews) {
          if (r['target_type'] != type || r['target_id'] != targetId) continue;
          if (r['id'] == params['p_id']) return {'status': 'decided'};
          return {
            'status': 'already_decided',
            'decision': r['decision'],
            'decided_at': r['decided_at'],
            'decided_by_name': _userName(r['decided_by']),
          };
        }
        final target = _row(
          type == 'shift' ? 'shifts' : 'drawer_events',
          targetId,
        );
        if (target == null) return {'status': 'missing'};
        if (target['needs_review'] != true) {
          throw const OwnerCloudRefused('nothing to review here');
        }
        final named = type == 'shift'
            ? [target['user_id'], target['closed_by']]
            : [target['counted_by'], target['present_user']];
        final ownCount =
            type == 'drawer_event' && target['counted_by'] == owner.userId;
        if (!ownCount && named.contains(owner.userId)) {
          throw const OwnerCloudRefused(
            'nobody decides an item that names them',
          );
        }
        reviews.add({
          'id': params['p_id'],
          'target_type': type,
          'target_id': targetId,
          'decision': params['p_decision'],
          'reason': params['p_reason'],
          'decided_by': owner.userId,
          'decided_at': params['p_at'],
          'device_id': params['p_device_id'],
        });
        _audit(params['p_audit']);
        return {'status': 'decided'};
      case 'record_password_change':
        final rows = table('owner_password_changes');
        final id = params['p_id']! as String;
        final existing = rows.where((r) => r['id'] == id).firstOrNull;
        if (existing != null) return existing['changed_at'];
        final at = serverNow().toUtc().toIso8601String();
        rows.add({
          'id': id,
          'device_id': params['p_device_id'],
          'user_id': owner.userId,
          'changed_at': at,
        });
        _audit(params['p_audit']);
        return at;
      case 'change_prices':
        final changes = [
          for (final c in params['p_changes']! as List)
            (c as Map).cast<String, Object?>(),
        ];
        for (final c in changes) {
          final category = _row('bed_categories', c['category_id']! as String);
          if (category == null) {
            return {'status': 'missing', 'category_id': c['category_id']};
          }
          if (category['price_per_night'] != c['expected']) {
            final (device, at) =
                priceEdits[category['id']] ??
                ('', category['price_updated_at']! as String);
            return {
              'status': 'stale',
              'category_id': category['id'],
              'current_price': category['price_per_night'],
              'changed_at': at,
              'changed_on': device.isEmpty
                  ? null
                  : device.startsWith('dev-')
                  ? 'desk'
                  : 'phone',
            };
          }
        }
        for (final c in changes) {
          _row('bed_categories', c['category_id']! as String)!
            ..['price_per_night'] = c['price']
            ..['price_updated_at'] = params['p_at'];
          priceEdits[c['category_id']! as String] = (
            params['p_device_id']! as String,
            params['p_at']! as String,
          );
        }
        _audit(params['p_audit']);
        return {'status': 'changed'};
    }
    fail('No fake for $name.');
  }

  /// The owner changes a price at the desk first (not yet seen here).
  void setPriceAtDesk(String categoryId, int price, DateTime at) {
    _row('bed_categories', categoryId)!
      ..['price_per_night'] = price
      ..['price_updated_at'] = at.toIso8601String();
    priceEdits[categoryId] = ('dev-1', at.toIso8601String());
  }

  @override
  Future<String> deviceId() async => 'phone-install-1';

  // ── Data ────────────────────────────────────────────────────────────────

  /// A decision someone else made first (the desk).
  void decideElsewhere(String refundId, {required DateTime at}) =>
      table('refund_decisions').add({
        'id': 'rd-desk',
        'refund_id': refundId,
        'decision': 'approved',
        'note': null,
        'decided_by': 'u-owner',
        'decided_at': at.toIso8601String(),
        'device_id': 'dev-1',
      });
}

/// What the owner's phone tests start from, at [now] (Nairobi 09:30 on a
/// Saturday): the owner and two staff, Deluxe, room 5 with beds A and B, a
/// guest who left early with a refund to decide, a price request, a shift
/// closed KES 300 short (needing review), the starting cash, a voided
/// payment, and the desk heard from 2 minutes ago with 3 changes waiting.
void seedOwnerLodging(FakeOwnerCloud cloud, DateTime now) {
  String at(Duration ago) => now.subtract(ago).toIso8601String();
  cloud.tables.addAll({
    'users': [
      for (final (id, name, username, role, active) in [
        ('u-owner', 'Amina Owner', 'owner', 'owner', true),
        ('u-sup', 'Grace Akinyi', 'grace', 'supervisor', true),
        ('u-desk', 'John Otieno', 'john', 'receptionist', true),
        ('u-old', 'Peter Mwangi', 'peter', 'receptionist', false),
      ])
        {
          'id': id,
          'full_name': name,
          'username': username,
          'role': role,
          'is_active': active,
        },
    ],
    'settings': [
      {'key': 'lodging_name', 'value': 'UB40'},
      {'key': 'grace_minutes', 'value': '30'},
    ],
    'desk_status': [
      {
        'device_id': 'dev-1',
        'reported_at': at(const Duration(minutes: 2)),
        'last_push_at': at(const Duration(minutes: 3)),
        'pending': 3,
        'problem': null,
        'voids_held': 0,
      },
    ],
    'bed_categories': [
      {
        'id': 'c-1',
        'name': 'Deluxe',
        'colour': 'violet',
        'price_per_night': 700,
        'sort_order': 1,
        'is_active': true,
        'price_updated_at': at(const Duration(days: 30)),
      },
      {
        'id': 'c-2',
        'name': 'VIP',
        'colour': 'gold',
        'price_per_night': 1000,
        'sort_order': 0,
        'is_active': true,
        'price_updated_at': at(const Duration(days: 30)),
      },
      {
        'id': 'c-3',
        'name': 'Normal',
        'colour': 'slate',
        'price_per_night': 500,
        'sort_order': 3,
        'is_active': false,
        'price_updated_at': at(const Duration(days: 30)),
      },
    ],
    'rooms': [
      {'id': 'r-5', 'room_number': '5', 'is_active': true},
    ],
    'beds': [
      for (final (id, label, clean) in [
        ('b-5a', 'A', 'clean'),
        ('b-5b', 'B', 'not_cleaned'),
      ])
        {
          'id': id,
          'room_id': 'r-5',
          'label': label,
          'category_id': 'c-1',
          'cleanliness': clean,
          'is_active': true,
        },
    ],
    'stays': [
      {
        'id': 'st-1',
        'guest_id': 'g-1',
        'bed_id': 'b-5b',
        'room_number': '5',
        'bed_label': 'B',
        'status': 'closed',
        'check_in_at': at(const Duration(days: 1, hours: 15)),
        'checked_out_at': at(const Duration(hours: 1)),
        'paid_until': at(const Duration(days: -2, hours: -1)),
      },
      {
        'id': 'st-2',
        'guest_id': 'g-2',
        'bed_id': 'b-5a',
        'room_number': '5',
        'bed_label': 'A',
        'status': 'active',
        'check_in_at': at(const Duration(hours: 20)),
        'checked_out_at': null,
        'paid_until': at(const Duration(hours: -24, minutes: -30)),
      },
    ],
    'payments': [
      {
        'id': 'p-1',
        'shift_id': 's-2',
        'receipt_number': 'R-000041',
        'received_at': at(const Duration(days: 1, hours: 15)),
        'amount': 2800,
        'method': 'cash',
      },
      {
        'id': 'p-2',
        'shift_id': 's-3',
        'receipt_number': 'R-000042',
        'received_at': at(const Duration(hours: 2)),
        'amount': 1400,
        'method': 'paybill',
      },
      {
        'id': 'p-3',
        'shift_id': 's-3',
        'receipt_number': 'R-000043',
        'received_at': at(const Duration(hours: 1)),
        'amount': 700,
        'method': 'cash',
      },
    ],
    'stay_charges': [
      {
        'stay_id': 'st-1',
        'payment_id': 'p-1',
        'kind': 'check_in',
        'created_at': at(const Duration(days: 1, hours: 15)),
        'nights': 4,
        'price_per_night': 700,
        'category_name': 'Deluxe',
        'period_start': at(const Duration(days: 1, hours: 23, minutes: 30)),
        'period_end': at(const Duration(days: -2, hours: -1)),
      },
      {
        'stay_id': 'st-2',
        'payment_id': 'p-2',
        'kind': 'check_in',
        'created_at': at(const Duration(hours: 20)),
        'nights': 2,
        'price_per_night': 700,
        'category_name': 'Deluxe',
        'period_start': at(const Duration(hours: 23, minutes: 30)),
        'period_end': at(const Duration(hours: -24, minutes: -30)),
      },
    ],
    'refunds': [
      {
        'id': 'rf-1',
        'stay_id': 'st-1',
        'nights': 2,
        'price_per_night': 700,
        'amount': 1400,
        'requested_by': 'u-desk',
        'requested_at': at(const Duration(hours: 1)),
        'method': null,
        'mpesa_code': null,
        'shift_id': null,
        'paid_by': null,
        'paid_at': null,
        'receipt_number': null,
      },
    ],
    'refund_decisions': [],
    'price_requests': [
      {
        'id': 'pr-1',
        'category_id': 'c-1',
        'old_price': 700,
        'new_price': 750,
        'reason': 'Other lodgings nearby charge 800.',
        'requested_by': 'u-sup',
        'requested_at': at(const Duration(minutes: 15)),
        'withdrawn_at': null,
      },
    ],
    'price_decisions': [],
    'shifts': [
      {
        'id': 's-1',
        'user_id': 'u-desk',
        'status': 'closed',
        'opened_at': at(const Duration(hours: 13)),
        'closed_at': at(const Duration(hours: 3)),
        'opening_float': 500,
        'expected_cash': 5000,
        'expected_paybill': 1400,
        'counted_cash': 4700,
        'variance': -300,
        'close_note': 'Gave change from my pocket',
        'closed_by': 'u-desk',
        'first_count': 4600,
        'needs_review': true,
      },
      {
        'id': 's-2',
        'user_id': 'u-desk',
        'status': 'closed',
        'opened_at': at(const Duration(days: 1, hours: 10)),
        'closed_at': at(const Duration(days: 1)),
        'opening_float': 500,
        'expected_cash': 3000,
        'expected_paybill': 0,
        'counted_cash': 3200,
        'variance': 200,
        'close_note': null,
        'closed_by': 'u-sup',
        'first_count': 3200,
        'needs_review': false,
      },
      {
        'id': 's-3',
        'user_id': 'u-sup',
        'status': 'open',
        'opened_at': at(const Duration(hours: 3)),
        'closed_at': null,
        'opening_float': 1000,
        'expected_cash': null,
        'expected_paybill': null,
        'counted_cash': null,
        'variance': null,
        'close_note': null,
        'closed_by': null,
        'first_count': null,
        'needs_review': false,
      },
    ],
    // The starting cash, counted by Grace before John's first shift.
    'drawer_events': [
      {
        'id': 'd-0',
        'kind': 'start',
        'counted_at': at(const Duration(days: 1, hours: 11)),
        'expected': null,
        'first_count': null,
        'counted': 500,
        'removed': 0,
        'counted_by': 'u-sup',
        'present_user': null,
        'shift_id': null,
        'needs_review': false,
        'note': null,
      },
    ],
    'cash_reviews': [],
    'voids': [
      {
        'id': 'v-1',
        'target_type': 'payment',
        'target_id': 'p-3',
        'reason': 'Wrong bed',
        'voided_by': 'u-sup',
        'voided_at': at(const Duration(minutes: 30)),
      },
    ],
  });
  cloud.guests.addAll([
    {
      'id': 'g-1',
      'full_name': 'Peter Kamau',
      'phone': '0711000482',
      'id_number': '12343921',
    },
    {'id': 'g-2', 'full_name': 'Jane Okello', 'phone': '+256712345678'},
  ]);
}

/// Audit entries for More → Audit trail, at [now] (as [seedOwnerLodging]):
/// a check-in and a guest at the desk, a price changed on the phone, a
/// refund asked for and a payment voided.
void seedAuditTrail(FakeOwnerCloud cloud, DateTime now) {
  String at(Duration ago) => now.subtract(ago).toIso8601String();
  cloud.table('audit_log').addAll([
    for (final (id, ago, user, action, entity, entityId, device, before, after)
        in [
          (
            'a-1',
            50,
            'u-desk',
            'stay.check_in',
            'stays',
            'st-2',
            'dev-1',
            null,
            '{}',
          ),
          (
            'a-2',
            40,
            'u-desk',
            'guest.create',
            'guests',
            'g-2',
            'dev-1',
            null,
            '{"full_name":"[redacted]","phone":"+2567•••678"}',
          ),
          (
            'a-3',
            30,
            'u-owner',
            'price.update',
            'bed_categories',
            'c-1',
            'phone-install-1',
            '{"name":"Deluxe","price_per_night":650}',
            '{"name":"Deluxe","price_per_night":700}',
          ),
          (
            'a-4',
            20,
            'u-desk',
            'refund.request',
            'refunds',
            'rf-1',
            'dev-1',
            null,
            '{"payout_phone":null}',
          ),
          (
            'a-5',
            10,
            'u-sup',
            'void.create',
            'voids',
            'v-1',
            'dev-1',
            null,
            '{"target_type":"payment","reason":"Wrong bed"}',
          ),
        ])
      {
        'id': id,
        'at': at(Duration(minutes: ago)),
        'user_id': user,
        'action': action,
        'entity': entity,
        'entity_id': entityId,
        'device_id': device,
        'before_json': before,
        'after_json': after,
      },
  ]);
}
