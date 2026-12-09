import 'package:drift/drift.dart';

import '../../../core/audit/audit_writer.dart';
import '../../../core/auth/permissions.dart';
import '../../../core/auth/user_account.dart';
import '../../../core/database/database.dart';

/// A bed let here and in the cloud before a restore was caught up carries a
/// red warning (story/desk-db-guards-4) until someone at the desk has
/// checked who is in it.
class BedChecks {
  BedChecks(this._db, this._audit);

  final AppDatabase _db;
  final AuditWriter _audit;

  /// [user] has checked [bedId]: its warning goes (`bed.restore_checked`,
  /// the warning kept in the audit). Nothing happens if it has none.
  Future<void> checked(UserAccount user, String bedId) async {
    requirePermission(user, Permission.checkRestoredBed);
    final bed = await (_db.select(
      _db.beds,
    )..where((b) => b.id.equals(bedId))).getSingle();
    if (bed.restoreWarning == null) return;
    await _audit.writeWithAudit(
      action: 'bed.restore_checked',
      userId: user.id,
      body: (w) => w.update(
        _db.beds,
        bedId,
        const BedsCompanion(restoreWarning: Value(null)),
      ),
    );
  }
}
