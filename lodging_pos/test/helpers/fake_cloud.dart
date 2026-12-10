import 'package:lodging_pos/core/database/desk_startup.dart' show receiptSerial;
import 'package:lodging_pos/core/sync/desk_behind.dart' show recentAuditLimit;
import 'package:lodging_pos/core/sync/cloud.dart';
import 'package:lodging_pos/core/sync/sync_store.dart';

/// The owner's cloud email in tests (made up; the password is
/// `testOwner.password` from fixtures.dart).
const testOwnerEmail = 'owner@lodging.test';

/// The cloud in memory, with the rules of supabase/migrations that the
/// desk relies on: rows upserted only when newer, audit rows and decisions
/// insert-if-absent, a category's price never taken from a desk update,
/// the desk pushing only after its first upload and never the owner's
/// tables, the first decision winning; payments, charges and voids
/// insert-only (a payment's print_count only rises); the pull by
/// server_seq. Switches simulate trouble.
class FakeCloud implements Cloud {
  FakeCloud({this.serverNow});

  /// The server's clock, for the pull's `server_time` (set it to the
  /// test's clock, skewed to test the clock check).
  DateTime Function()? serverNow;

  /// table → key → row.
  final tables = <String, Map<String, Map<String, Object?>>>{};

  /// Valid one-time install codes.
  final installCodes = <String>{'ABCD-EFGH-JKLM'};
  final heartbeats = <DeskHeartbeat>[];
  final pushes = <List<CloudRow>>[];

  /// The owner account: email → password, and its desk user id.
  String? ownerEmail;
  String? ownerPassword;
  String? ownerUserId;

  /// device id → first upload finished.
  final devices = <String, bool>{};
  DeskCredentials? _deskKey;
  String? _deskDevice;

  // ── Switches ───────────────────────────────────────────────────────────

  /// Every call fails as if there were no internet.
  var offline = false;

  /// The next push (or import) is stored, then fails as if the answer was
  /// lost on the way back.
  var loseNextAnswer = false;

  /// After this many more desk calls, the network drops ([offline]).
  int? goOfflineAfter;

  /// Rows received by imports, counting repeats.
  var importedRows = 0;
  var _keys = 0;

  /// Refuses a row: (table, row) → a message, or null to accept.
  String? Function(String table, Map<String, Object?> row)? refuse;

  var _deskSignedIn = false;
  var _ownerSignedIn = false;

  /// The server_seq of each row's last write ("table/key").
  final _seqs = <String, int>{};
  var _seq = 0;

  /// Calls to [pullChanges], with the cursor each asked from.
  final pulls = <int>[];

  void _stamp(String table, String key) => _seqs['$table/$key'] = ++_seq;

  int count(String table) => tables[table]?.length ?? 0;
  Map<String, Object?>? row(String table, String key) => tables[table]?[key];

  void _online() {
    if (offline) throw const CloudOffline('no network');
  }

  void _asDesk() {
    if (goOfflineAfter case final n?) {
      if (n == 0) offline = true;
      goOfflineAfter = n - 1;
    }
    _online();
    if (!_deskSignedIn) throw const CloudSignInRefused('not signed in');
  }

  void _asOwner() {
    _online();
    if (!_ownerSignedIn) throw const CloudSignInRefused('owner not signed in');
  }

  static String _key(String table) => table == 'settings' ? 'key' : 'id';

  void _upsert(CloudRow r) {
    final rows = tables.putIfAbsent(r.table, () => {});
    final key = r.row[_key(r.table)]! as String;
    final existing = rows[key];
    if (existing == null) {
      rows[key] = {...r.row};
      _stamp(r.table, key);
      return;
    }
    if (r.table == 'audit_log' ||
        r.table == 'stay_charges' ||
        r.table == 'voids' ||
        SyncStore.ownerTables.contains(r.table)) {
      return;
    }
    if (r.table == 'payments') {
      final count = r.row['print_count']! as int;
      if (count > (existing['print_count']! as int)) {
        existing['print_count'] = count;
        _stamp(r.table, key);
      }
      return;
    }
    final incoming = DateTime.parse(r.row['updated_at']! as String);
    final stored = DateTime.parse(existing['updated_at']! as String);
    if (!incoming.isAfter(stored)) return;
    rows[key] = {
      ...r.row,
      'created_at': existing['created_at'],
      if (r.table == 'bed_categories') ...{
        'price_per_night': existing['price_per_night'],
        'price_updated_at': existing['price_updated_at'],
      },
    };
    _stamp(r.table, key);
  }

  /// The unique rule [r] breaks against what is stored, if any:
  /// `payments_receipt_number_key`, `refunds_receipt_number_key`,
  /// `shifts_one_open_per_device` (story/desk-db-guards-2).
  String? _uniqueClash(CloudRow r) {
    final key = r.row[_key(r.table)];
    final others = [
      for (final MapEntry(key: k, value: row)
          in (tables[r.table] ?? const <String, Map<String, Object?>>{})
              .entries)
        if (k != key) row,
    ];
    switch (r.table) {
      case 'payments' || 'refunds':
        final number = r.row['receipt_number'];
        if (number != null &&
            others.any((o) => o['receipt_number'] == number)) {
          return '${r.table}_receipt_number_key';
        }
      case 'shifts':
        // A shift open after a restore is left out (guards-4).
        bool taking(Map<String, Object?> o) =>
            o['status'] == 'open' && o['after_restore'] != true;
        if (taking(r.row) &&
            others.any(
              (o) => taking(o) && o['device_id'] == r.row['device_id'],
            )) {
          return 'shifts_one_open_per_device';
        }
      case 'stays':
        if (r.row['status'] == 'active' &&
            others.any(
              (o) => o['status'] == 'active' && o['bed_id'] == r.row['bed_id'],
            )) {
          return 'stays_one_active_per_bed';
        }
    }
    return null;
  }

  /// The cloud's rule triggers that a push can break: a closed shift never
  /// changes (`shifts_closed_final`).
  String? _ruleBroken(CloudRow r) {
    final existing = tables[r.table]?[r.row[_key(r.table)]];
    if (existing == null) return null;
    final newer = DateTime.parse(r.row['updated_at']! as String)
        .isAfter(DateTime.parse(existing['updated_at']! as String));
    if (r.table == 'shifts' && existing['status'] == 'closed' && newer) {
      return 'a closed shift cannot be changed';
    }
    return null;
  }

  ({
    Map<String, Map<String, Map<String, Object?>>> tables,
    Map<String, int> seqs,
    int seq,
  })
  _snapshot() => (
    tables: {
      for (final MapEntry(key: t, value: rows) in tables.entries)
        t: {
          for (final MapEntry(key: k, value: row) in rows.entries) k: {...row},
        },
    },
    seqs: {..._seqs},
    seq: _seq,
  );

  void _restore(
    ({
      Map<String, Map<String, Map<String, Object?>>> tables,
      Map<String, int> seqs,
      int seq,
    })
    s,
  ) {
    tables
      ..clear()
      ..addAll(s.tables);
    _seqs
      ..clear()
      ..addAll(s.seqs);
    _seq = s.seq;
  }

  int _apply(List<CloudRow> rows, Set<String> allowed) {
    for (final (i, r) in rows.indexed) {
      if (!allowed.contains(r.table)) {
        throw CloudRefused('this sign-in can’t write ${r.table}', index: i);
      }
      final message = refuse?.call(r.table, r.row);
      if (message != null) {
        throw CloudRefused(
          '${r.table} ${r.row[_key(r.table)]}: $message',
          index: i,
        );
      }
    }
    // The cloud's unique rules, row by row as Postgres checks them: the
    // batch is all or nothing.
    final before = _snapshot();
    for (final (i, r) in rows.indexed) {
      if (_ruleBroken(r) case final message?) {
        _restore(before);
        throw CloudRefused(
          '${r.table} ${r.row[_key(r.table)]}: $message',
          index: i,
        );
      }
      if (_uniqueClash(r) case final constraint?) {
        _restore(before);
        throw CloudRefused(
          '${r.table} ${r.row[_key(r.table)]}: duplicate key value violates '
          'unique constraint "$constraint"',
          index: i,
        );
      }
      _upsert(r);
    }
    if (loseNextAnswer) {
      loseNextAnswer = false;
      throw const CloudOffline('answer lost');
    }
    return rows.length;
  }

  @override
  Future<DeskCredentials> connectDesk(ConnectRequest r) async {
    _online();
    if (ownerEmail != null) {
      if (ownerEmail != r.ownerEmail || ownerPassword != r.ownerPassword) {
        throw const CloudRefused(
          'Wrong email or password for the owner’s cloud account.',
        );
      }
    } else if (r.reconnect) {
      throw const CloudRefused('This desk has never been connected.');
    }
    if (!r.reconnect && !installCodes.remove(r.installCode)) {
      throw const CloudRefused(
        'That install code isn’t valid, has expired or has been used.',
      );
    }
    if (r.reconnect && !devices.containsKey(r.deviceId)) {
      throw const CloudRefused('This desk has never been connected.');
    }
    ownerEmail ??= r.ownerEmail;
    ownerPassword ??= r.ownerPassword;
    ownerUserId ??= r.ownerUserId;
    devices.putIfAbsent(r.deviceId, () => false);
    _deskDevice = r.deviceId;
    return _deskKey = DeskCredentials(
      email: '${r.deviceId}@desk.lodging.invalid',
      secret: 'secret-${++_keys}',
    );
  }

  @override
  Future<void> signInDesk(DeskCredentials credentials) async {
    _online();
    if (credentials.secret != _deskKey?.secret) {
      throw const CloudSignInRefused('Invalid login credentials');
    }
    _deskSignedIn = true;
  }

  @override
  bool get deskSignedIn => _deskSignedIn;

  /// The desk's session lapsed (it signs in again from its key).
  void dropDeskSession() => _deskSignedIn = false;

  @override
  Future<bool> firstUploadDone() async {
    _asDesk();
    return devices[_deskDevice] ?? false;
  }

  static final _deskTables = {...SyncStore.deskTables};

  @override
  Future<int> importDeskRows(List<CloudRow> rows) async {
    _asDesk();
    if (devices[_deskDevice] == true) {
      throw const CloudRefused('the first upload is already finished');
    }
    importedRows += rows.length;
    return _apply(rows, _deskTables);
  }

  @override
  Future<int> pushChanges(List<CloudRow> rows) async {
    _asDesk();
    if (devices[_deskDevice] != true) {
      throw const CloudRefused('the first upload is not finished');
    }
    if (rows.any((r) => r.row['device_id'] != _deskDevice)) {
      throw const CloudRefused('a desk pushes only its own rows');
    }
    pushes.add(rows);
    return _apply(rows, _deskTables);
  }

  @override
  Future<CloudDecision> withdrawPriceRequest({
    required String requestId,
    required String by,
    required String? reason,
    required DateTime at,
  }) async {
    _asDesk();
    final request = row('price_requests', requestId);
    if (request == null) return const MissingInCloud();
    final decision = _decisionFor('price_decisions', 'request_id', requestId);
    if (decision != null) return _already(decision);
    if (request['withdrawn_at'] != null) return const AlreadyWithdrawn();
    request
      ..['withdrawn_at'] = at.toIso8601String()
      ..['withdrawn_by'] = by
      ..['withdraw_reason'] = reason
      ..['updated_at'] = at.toIso8601String();
    _stamp('price_requests', requestId);
    return const Decided();
  }

  @override
  Future<void> heartbeat(DeskHeartbeat heartbeat) async {
    _asDesk();
    heartbeats.add(heartbeat);
  }

  @override
  Future<void> signInOwner(String email, String password) async {
    _online();
    if (email != ownerEmail || password != ownerPassword) {
      throw const CloudSignInRefused('Invalid login credentials');
    }
    _ownerSignedIn = true;
  }

  @override
  bool get ownerSignedIn => _ownerSignedIn;

  @override
  Future<void> signOutOwner() async => _ownerSignedIn = false;

  /// Calls to [deskCloudState].
  final cloudStateAsks = <Object>[];

  @override
  Future<DeskCloudState> deskCloudState() async {
    _asDesk();
    cloudStateAsks.add(Object());
    Iterable<Map<String, Object?>> mine(String table) =>
        (tables[table]?.values ?? const <Map<String, Object?>>[]).where(
          (r) => r['device_id'] == _deskDevice,
        );
    final audits = [
      for (final r in mine('audit_log'))
        (
          id: r['id']! as String,
          at: DateTime.parse(r['created_at']! as String).toUtc(),
        ),
    ]..sort((a, b) => b.at.compareTo(a.at));
    final receipts = [
      for (final r in [...mine('payments'), ...mine('refunds')])
        if (r['receipt_number'] case final String n) n,
    ]..sort((a, b) => receiptSerial(b).compareTo(receiptSerial(a)));
    return DeskCloudState(
      recentAuditIds: [for (final a in audits.take(recentAuditLimit)) a.id],
      lastAuditAt: audits.firstOrNull?.at,
      topReceipt: receipts.firstOrNull,
      // The one taking money first, as desk_cloud_state orders them.
      openShiftId:
          ([
                    for (final r in mine('shifts'))
                      if (r['status'] == 'open') r,
                  ]..sort(
                    (a, b) => (a['after_restore'] == true ? 1 : 0).compareTo(
                      b['after_restore'] == true ? 1 : 0,
                    ),
                  ))
                  .firstOrNull?['id']
              as String?,
    );
  }

  // ── Catching up (story/desk-db-guards-3) ───────────────────────────────

  /// The technician's codes, newest last, as `new_catch_up_code()` makes
  /// them in the SQL editor: one live code per desk.
  final _codes = <_CatchUpCode>[];

  /// While a catch-up is open: until when.
  DateTime? catchUpOpenUntil;

  /// How long an opened catch-up answers [ownRows].
  static const catchUpWindow = Duration(minutes: 60);

  /// Calls to [ownRows].
  var ownRowsAsks = 0;

  DateTime _now() => (serverNow ?? DateTime.now)().toUtc();

  /// `select public.new_catch_up_code();`: 6 digits for the connected desk
  /// ([deviceId], default the one connected); an older live code dies.
  String newCatchUpCode({String? deviceId}) {
    final device = deviceId ?? _deskDevice!;
    for (final c in _codes) {
      if (c.deviceId == device) c.dead = true;
    }
    final code = (100000 + _codes.length * 7919 % 900000).toString();
    _codes.add(_CatchUpCode(code, device, _now()));
    return code;
  }

  @override
  Future<void> openCatchUp(String code) async {
    _asDesk();
    _claim(_deskDevice!, code);
  }

  @override
  Future<RestoredDesk> restoreDesk({
    required String code,
    required String ownerEmail,
    required String ownerPassword,
  }) async {
    _online();
    if (this.ownerEmail == null ||
        ownerEmail.trim().toLowerCase() != this.ownerEmail ||
        ownerPassword != this.ownerPassword) {
      throw const CloudSignInRefused('Invalid login credentials');
    }
    // The code names the desk: the one whose live code it is, or else the
    // one desk with a live code (a wrong try counts there).
    final live = [
      for (final c in _codes)
        if (!c.dead && (c.usedAt == null || c.code == code)) c,
    ];
    final device =
        live.where((c) => c.code == code).firstOrNull?.deviceId ??
        live.lastOrNull?.deviceId;
    if (device == null) {
      throw const CatchUpCodeRefused(CatchUpCodeProblem.none);
    }
    _claim(device, code);
    _deskDevice = device;
    _deskSignedIn = false;
    return RestoredDesk(
      credentials: _deskKey = DeskCredentials(
        email: '$device@desk.lodging.invalid',
        secret: 'secret-${++_keys}',
      ),
      deviceId: device,
      ownerUserId: ownerUserId!,
    );
  }

  /// `desk_catch_up`'s rules for [device]'s newest code.
  void _claim(String device, String code) {
    final live = _codes.lastWhere(
      (c) => c.deviceId == device && !c.dead,
      orElse: () => _CatchUpCode('', '', DateTime.utc(1970))..dead = true,
    );
    if (live.dead) {
      throw CatchUpCodeRefused(
        _codes.any((c) => c.deviceId == device)
            ? CatchUpCodeProblem.used
            : CatchUpCodeProblem.none,
      );
    }
    final now = _now();
    if (live.usedAt != null) {
      final open = catchUpOpenUntil;
      if (live.code == code && open != null && now.isBefore(open)) return;
      throw const CatchUpCodeRefused(CatchUpCodeProblem.used);
    }
    if (now.isAfter(live.createdAt.add(catchUpCodeLife))) {
      throw const CatchUpCodeRefused(CatchUpCodeProblem.expired);
    }
    if (live.code != code) {
      live.tries++;
      if (live.tries >= catchUpCodeTries) live.dead = true;
      throw CatchUpCodeRefused(
        live.dead ? CatchUpCodeProblem.used : CatchUpCodeProblem.wrong,
        triesLeft: catchUpCodeTries - live.tries,
      );
    }
    live.usedAt = now;
    catchUpOpenUntil = now.add(catchUpWindow);
  }

  @override
  Future<List<Map<String, Object?>>> ownRows(
    String table, {
    String? after,
    required int limit,
  }) async {
    _asDesk();
    ownRowsAsks++;
    final open = catchUpOpenUntil;
    if (open == null || _now().isAfter(open)) {
      throw const CloudRefused('No catch-up is open for this desk.');
    }
    if (!_deskTables.contains(table) &&
        !SyncStore.ownerTables.contains(table)) {
      throw CloudRefused('No catch-up rows of $table.');
    }
    final key = _key(table);
    final rows = [
      for (final r in tables[table]?.values ?? const <Map<String, Object?>>[])
        if ((table != 'audit_log' || r['device_id'] == _deskDevice) &&
            (r[key]! as String).compareTo(after ?? '') > 0)
          {
            for (final MapEntry(:key, :value) in r.entries)
              if (key != 'password_hash') key: value,
          },
    ]..sort((a, b) => (a[key]! as String).compareTo(b[key]! as String));
    return rows.take(limit).toList();
  }

  @override
  Future<void> finishCatchUp() async {
    _asDesk();
    catchUpOpenUntil = null;
  }

  @override
  Future<DeskInCloud> deskInCloud(String deviceId) async {
    _online();
    if (!_ownerSignedIn) throw const CloudSignInRefused('owner not signed in');
    Iterable<Map<String, Object?>> from(String table) =>
        (tables[table]?.values ?? const <Map<String, Object?>>[]).where(
          (r) => r['device_id'] == deviceId,
        );
    final audits = [
      for (final r in from('audit_log'))
        DateTime.parse(r['created_at']! as String).toUtc(),
    ]..sort();
    final receipts = [
      for (final r in [...from('payments'), ...from('refunds')])
        if (r['receipt_number'] case final String n) n,
    ]..sort((a, b) => receiptSerial(b).compareTo(receiptSerial(a)));
    return DeskInCloud(
      lastAuditAt: audits.lastOrNull,
      lastReceipt: receipts.firstOrNull,
    );
  }

  /// The next password update fails (after the change was recorded).
  var failPasswordUpdate = false;

  @override
  Future<DateTime> recordPasswordChange({
    required String id,
    required String deviceId,
  }) async {
    _asOwner();
    final rows = tables.putIfAbsent('owner_password_changes', () => {});
    final existing = rows[id];
    if (existing != null) {
      return DateTime.parse(existing['changed_at']! as String);
    }
    final now = serverNow!().toUtc();
    rows[id] = {
      'id': id,
      'created_at': now.toIso8601String(),
      'updated_at': now.toIso8601String(),
      'device_id': deviceId,
      'user_id': ownerUserId,
      'changed_at': now.toIso8601String(),
    };
    _stamp('owner_password_changes', id);
    return now;
  }

  @override
  Future<void> updateOwnerPassword(String password) async {
    _asOwner();
    if (failPasswordUpdate) {
      failPasswordUpdate = false;
      throw const CloudRefused('the password could not be updated');
    }
    ownerPassword = password;
  }

  /// The owner changes their password on the phone: recorded, set, and
  /// their other sessions (the desk's owner sign-in) ended. The desk's own
  /// sign-in is untouched.
  void phoneChangesPassword(String password) {
    final now = serverNow!().toUtc().toIso8601String();
    final id = 'pc-${count('owner_password_changes') + 1}';
    tables.putIfAbsent('owner_password_changes', () => {})[id] = {
      'id': id,
      'created_at': now,
      'updated_at': now,
      'device_id': 'phone-1',
      'user_id': ownerUserId,
      'changed_at': now,
    };
    _stamp('owner_password_changes', id);
    ownerPassword = password;
    _ownerSignedIn = false;
  }

  @override
  Future<int> importOwnerRows(String deviceId, List<CloudRow> rows) async {
    _asOwner();
    if (devices[deviceId] != false) {
      throw const CloudRefused('no first upload is waiting for this desk');
    }
    importedRows += rows.length;
    return _apply(rows, {...SyncStore.ownerTables});
  }

  @override
  Future<void> finishFirstUpload(String deviceId) async {
    _asOwner();
    devices[deviceId] = true;
  }

  @override
  Future<void> setPrices(Map<String, int> prices, DateTime at) async {
    _asOwner();
    for (final MapEntry(:key, :value) in prices.entries) {
      final category = row('bed_categories', key);
      if (category == null) throw CloudRefused('category $key is missing');
      _price(key, value, at);
    }
  }

  /// Where each category's price was last edited: (device id, time).
  final priceEdits = <String, (String, DateTime)>{};

  @override
  Future<PriceChangeAnswer> changePrices(
    List<PriceEdit> edits,
    DateTime at, {
    required String deviceId,
  }) async {
    _asOwner();
    for (final e in edits) {
      final category = row('bed_categories', e.categoryId);
      if (category == null) return const PriceCategoryMissing();
      final current = category['price_per_night']! as int;
      if (current != e.expected) {
        final (device, editedAt) =
            priceEdits[e.categoryId] ??
            ('', DateTime.parse(category['price_updated_at']! as String));
        return PriceMovedOn(
          categoryId: e.categoryId,
          currentPrice: current,
          changedAt: editedAt,
          changedOn: device.isEmpty
              ? null
              : devices.containsKey(device)
              ? 'desk'
              : 'phone',
        );
      }
    }
    for (final e in edits) {
      _price(e.categoryId, e.price, at);
      priceEdits[e.categoryId] = (deviceId, at);
    }
    return const PricesChanged();
  }

  /// The owner's path sets a price: pulled afterwards.
  void _price(String categoryId, int price, DateTime at) {
    row('bed_categories', categoryId)!
      ..['price_per_night'] = price
      ..['price_updated_at'] = at.toIso8601String();
    _stamp('bed_categories', categoryId);
  }

  Map<String, Object?>? _decisionFor(String table, String column, String id) {
    for (final d in tables[table]?.values ?? const <Map<String, Object?>>[]) {
      if (d[column] == id) return d;
    }
    return null;
  }

  CloudDecision _already(Map<String, Object?> d) => AlreadyDecided(
    decision: d['decision']! as String,
    decidedByName:
        row('users', d['decided_by']! as String)?['full_name'] as String?,
    decidedAt: DateTime.parse(d['decided_at']! as String),
  );

  Map<String, Object?> _decision(
    String id,
    String column,
    String target,
    String decision,
    String? note,
    DateTime at,
    String deviceId,
  ) => {
    'id': id,
    'created_at': at.toIso8601String(),
    'updated_at': at.toIso8601String(),
    'device_id': deviceId,
    column: target,
    'decision': decision,
    'note': note,
    'decided_by': ownerUserId,
    'decided_at': at.toIso8601String(),
  };

  @override
  Future<CloudDecision> decideRefund({
    required String id,
    required String refundId,
    required String decision,
    required String? note,
    required DateTime at,
    required String deviceId,
  }) async {
    _asOwner();
    final existing = _decisionFor('refund_decisions', 'refund_id', refundId);
    if (existing != null) {
      return existing['id'] == id ? const Decided() : _already(existing);
    }
    if (row('refunds', refundId) == null) return const MissingInCloud();
    tables.putIfAbsent('refund_decisions', () => {})[id] = _decision(
      id,
      'refund_id',
      refundId,
      decision,
      note,
      at,
      deviceId,
    );
    _stamp('refund_decisions', id);
    return const Decided();
  }

  @override
  Future<CloudDecision> decideCashReview({
    required String id,
    required String targetType,
    required String targetId,
    required String decision,
    required String? reason,
    required String decidedBy,
    required bool asOwner,
    required DateTime at,
    required String deviceId,
  }) async {
    asOwner ? _asOwner() : _asDesk();
    final rows = tables['cash_reviews']?.values ?? const [];
    for (final d in rows) {
      if (d['target_type'] == targetType && d['target_id'] == targetId) {
        return d['id'] == id ? const Decided() : _already(d);
      }
    }
    final table = targetType == 'shift' ? 'shifts' : 'drawer_events';
    if (row(table, targetId) == null) return const MissingInCloud();
    tables.putIfAbsent('cash_reviews', () => {})[id] = {
      'id': id,
      'created_at': at.toIso8601String(),
      'updated_at': at.toIso8601String(),
      'device_id': deviceId,
      'target_type': targetType,
      'target_id': targetId,
      'decision': decision,
      'reason': reason,
      'decided_by': asOwner ? ownerUserId : decidedBy,
      'decided_at': at.toIso8601String(),
    };
    _stamp('cash_reviews', id);
    return const Decided();
  }

  @override
  Future<CloudDecision> decidePriceRequest({
    required String id,
    required String requestId,
    required String decision,
    required String? note,
    required DateTime at,
    required String deviceId,
  }) async {
    _asOwner();
    final existing = _decisionFor('price_decisions', 'request_id', requestId);
    if (existing != null) {
      return existing['id'] == id ? const Decided() : _already(existing);
    }
    final request = row('price_requests', requestId);
    if (request == null) return const MissingInCloud();
    if (request['withdrawn_at'] != null) return const AlreadyWithdrawn();
    final category = row('bed_categories', request['category_id']! as String)!;
    if (decision == 'approved' &&
        category['price_per_night'] != request['old_price']) {
      return StaleInCloud(category['price_per_night']! as int);
    }
    tables.putIfAbsent('price_decisions', () => {})[id] = _decision(
      id,
      'request_id',
      requestId,
      decision,
      note,
      at,
      deviceId,
    );
    _stamp('price_decisions', id);
    if (decision == 'approved') {
      _price(category['id']! as String, request['new_price']! as int, at);
    }
    return const Decided();
  }

  /// Another device (the phone) decides first; approving a price request
  /// sets its price too.
  void decideElsewhere(
    String table,
    String column,
    String target, {
    required String decision,
    required DateTime at,
    String? note,
  }) {
    final id = 'elsewhere-$target';
    tables.putIfAbsent(table, () => {})[id] = _decision(
      id,
      column,
      target,
      decision,
      note ?? (decision == 'rejected' ? 'Decided on the phone' : null),
      at,
      'phone',
    );
    _stamp(table, id);
    if (table == 'price_decisions' && decision == 'approved') {
      final request = row('price_requests', target)!;
      _price(
        request['category_id']! as String,
        request['new_price']! as int,
        at,
      );
    }
  }

  /// The owner changes a price on the phone.
  /// The owner changes a price on the phone.
  void setPriceElsewhere(String categoryId, int price, DateTime at) {
    _price(categoryId, price, at);
    priceEdits[categoryId] = ('phone-1', at);
  }

  /// An audit row written on the phone (the owner's action).
  /// A row the cloud already holds, as if sent earlier (e.g. by a copy of
  /// this desk's file that was later replaced; story/desk-db-guards-2).
  void holdsAlready(String table, Map<String, Object?> row) {
    final key = row[_key(table)]! as String;
    tables.putIfAbsent(table, () => {})[key] = {...row};
    _stamp(table, key);
  }

  void phoneAudit(String id, {required String action, required DateTime at}) {
    tables.putIfAbsent('audit_log', () => {})[id] = {
      'id': id,
      'created_at': at.toIso8601String(),
      'updated_at': at.toIso8601String(),
      'device_id': 'phone',
      'at': at.toIso8601String(),
      'operation_id': 'op-$id',
      'user_id': ownerUserId,
      'action': action,
      'entity': 'refund_decisions',
      'entity_id': id,
      'before_json': null,
      'after_json': '{}',
    };
    _stamp('audit_log', id);
  }

  @override
  Future<PullPage> pullChanges(int after, {required int limit}) async {
    _asDesk();
    pulls.add(after);
    final now = serverNow;
    if (now == null) throw StateError('Set FakeCloud.serverNow.');
    final rows = <PulledRow>[];
    for (final MapEntry(key: tag, value: seq) in _seqs.entries) {
      if (seq <= after) continue;
      final [table, key] = tag.split('/');
      final r = row(table, key)!;
      switch (table) {
        case 'refund_decisions' ||
            'price_decisions' ||
            'cash_reviews' ||
            'owner_password_changes':
          rows.add(PulledRow(table, seq, {...r}));
        case 'bed_categories' when r['price_updated_at'] != null:
          rows.add(
            PulledRow(table, seq, {
              'id': r['id'],
              'price_per_night': r['price_per_night'],
              'price_updated_at': r['price_updated_at'],
            }),
          );
        case 'audit_log' when r['device_id'] != _deskDevice:
          rows.add(PulledRow(table, seq, {...r}));
      }
    }
    rows.sort((a, b) => a.seq.compareTo(b.seq));
    return PullPage(
      serverTime: now(),
      rows: rows.take(limit).toList(),
      more: rows.length > limit,
    );
  }

  @override
  Future<void> close() async {}
}

final class _CatchUpCode {
  _CatchUpCode(this.code, this.deviceId, this.createdAt);

  final String code;
  final String deviceId;
  final DateTime createdAt;
  var tries = 0;
  DateTime? usedAt;
  var dead = false;
}
