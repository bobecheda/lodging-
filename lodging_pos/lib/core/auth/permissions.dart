import 'user_account.dart';

/// Every protected action (BR-13). Access is always checked through
/// [permissionMap], never by comparing roles, so a new role (e.g. a
/// supervisor) only needs an edit to the map. Each story wires its own check.
enum Permission {
  // Setup and oversight.
  manageRooms,
  editPrices,
  editSettings,
  manageUsers,
  manageHousekeepers,
  voidRecords,
  approveRefund,
  viewAllReports,
  viewAuditTrail,
  manageInventoryItems,
  recordExpenses,

  /// Setup work without opening a shift. Money still needs an open shift.
  workWithoutShift,

  // Front desk.
  openShift,
  closeShift,
  checkIn,
  extendStay,
  checkOut,
  requestRefund,
  payRefund,
  assignHousekeeping,
  markClean,
  recordStock,

  /// Clear a bed's red warning once someone has checked who is in it: the
  /// bed was let here and in the cloud before a restore was caught up
  /// (story/desk-db-guards-4).
  checkRestoredBed,

  /// Find, register and correct guests (FD-3). Exporting guest data will be
  /// a separate permission.
  registerGuests,

  /// Find receipts and print or save them; after the first, they print as
  /// COPY (FD-6).
  printReceipts,

  /// Close someone else's shift with a cash count (FD-11), e.g. one left
  /// open by a receptionist who went home. Supervisor only for now; a
  /// receptionist "handover close" later only needs this map changed.
  closeOtherShifts,

  /// "Back up now" and the backup folders on the Backups card. The daily
  /// backups themselves run for everyone, signed in or not.
  manageBackups,

  /// See a shift's or the drawer's figures: expected cash, takings, the
  /// variance, the drawer's chain (Story B). A receptionist never does:
  /// the close is blind.
  viewShiftTotals,

  /// Count the drawer: the starting cash before the first shift (B1), a
  /// drawer check at any time (B2).
  checkDrawer,

  /// Collect cash from the drawer (weekly): a blind count, then the amount
  /// taken away (B2).
  collectCash,

  /// See the Receipts table and open a receipt (v2 PR 8a): everyone. The
  /// owner sees and voids receipts but never prints them
  /// ([printReceipts] stays the desk's).
  viewReceipts,

  /// Co-sign the starting cash with your own password: the receptionist
  /// who takes over that float (v2 PR 7b, decision 5).
  cosignStartingCash,

  /// Approve or reject a shift close or drawer count that needs review
  /// (B3), when it doesn't name you or a supervisor.
  reviewCash,

  /// Decide the reviews that name a supervisor, and the gaps from the
  /// owner's own counts (B3).
  reviewSupervisorCash,

  /// The cash rules: the count tolerance and (later) the reminder days.
  /// Owner only, not under `editSettings`.
  setCashRules,

  // The owner's business view (sprint 2). Mapped now; their screens and
  // flows are separate stories.

  /// Ask the owner to change a category's price (BR-2).
  requestPriceChange,

  /// Approve or reject a requested price change (BR-2).
  decidePriceChange,

  /// The owner's dashboard: takings, beds, alerts, profit.
  viewBusinessDashboard,

  /// Create, reset and disable supervisors.
  manageSupervisors,

  /// Connect (or reconnect) this desk to the cloud: with the owner's email
  /// and password and a one-time install code (sync-1, docs/sync.md).
  connectDesk,

  /// The password that is also a cloud sign-in: changed from the sidebar's
  /// "Change my password" (cloud first), and followed at sign-in when it
  /// was changed on the phone (owner-app-3).
  ownerCloudPassword,

  /// Start the desk from a removable drive or another folder than the one
  /// it was installed in, after the warning (story/desk-db-guards).
  acceptUnusualStart,

  /// Accept an older backup as the live database after the "older than
  /// the last backup" refusal (story/desk-db-guards). Owner only; if the
  /// owner isn't at the desk, it waits.
  acceptRestore,

  /// See what proved this PC's data older than the cloud, on the refusal
  /// screen, and copy it for the technician (story/desk-db-guards-2). It unlocks
  /// nothing.
  viewBehindEvidence,

  /// Bring this desk's records back from the cloud with the technician's
  /// one-time code, after the cloud proved its data behind or a disk died
  /// (story/desk-db-guards-3). Owner only, with the owner's cloud password.
  catchUpWithCloud,
}

const _ownerOnly = {Role.owner};
const _supervisorOnly = {Role.supervisor};
const _ownerAndSupervisor = {Role.owner, Role.supervisor};
const _receptionistOnly = {Role.receptionist};
const _everyone = {Role.owner, Role.supervisor, Role.receptionist};

/// The front desk: supervisors and receptionists. The owner works from the
/// business view (Today, Prices, Staff), not the bed board.
const _desk = {Role.supervisor, Role.receptionist};

/// Who may do what. The only place roles are named for access.
const permissionMap = <Permission, Set<Role>>{
  // The owner: money decisions and the business view.
  Permission.approveRefund: _ownerOnly,
  Permission.decidePriceChange: _ownerOnly,
  Permission.viewBusinessDashboard: _ownerOnly,
  Permission.manageSupervisors: _ownerOnly,
  Permission.connectDesk: _ownerOnly,
  Permission.ownerCloudPassword: _ownerOnly,
  Permission.setCashRules: _ownerOnly,
  Permission.reviewSupervisorCash: _ownerOnly,
  Permission.acceptRestore: _ownerOnly,
  Permission.viewBehindEvidence: _ownerOnly,
  Permission.catchUpWithCloud: _ownerOnly,
  Permission.acceptUnusualStart: _ownerAndSupervisor,
  // Prices and adding or closing categories (BR-2); the supervisor asks.
  Permission.editPrices: _ownerOnly,
  Permission.viewAllReports: _ownerAndSupervisor,
  Permission.viewAuditTrail: _ownerAndSupervisor,
  // Neither works shifts: the owner never takes money at the desk.
  Permission.workWithoutShift: _ownerAndSupervisor,
  Permission.viewShiftTotals: _ownerAndSupervisor,
  Permission.checkDrawer: _ownerAndSupervisor,
  Permission.collectCash: _ownerAndSupervisor,
  Permission.reviewCash: _ownerAndSupervisor,
  Permission.cosignStartingCash: _receptionistOnly,
  Permission.viewReceipts: _everyone,
  // The supervisor: setup, staff, settings, shift oversight.
  Permission.requestPriceChange: _supervisorOnly,
  Permission.manageRooms: _supervisorOnly,
  Permission.editSettings: _supervisorOnly,
  Permission.manageUsers: _supervisorOnly,
  Permission.manageHousekeepers: _supervisorOnly,
  Permission.voidRecords: _ownerAndSupervisor,
  Permission.manageInventoryItems: _supervisorOnly,
  Permission.recordExpenses: _supervisorOnly,
  Permission.closeOtherShifts: _supervisorOnly,
  Permission.manageBackups: _supervisorOnly,
  // The front desk.
  Permission.openShift: _desk,
  Permission.closeShift: _desk,
  Permission.checkIn: _desk,
  Permission.extendStay: _desk,
  Permission.checkOut: _desk,
  Permission.requestRefund: _desk,
  Permission.payRefund: _desk,
  Permission.assignHousekeeping: _desk,
  Permission.markClean: _desk,
  Permission.checkRestoredBed: _desk,
  Permission.recordStock: _desk,
  Permission.registerGuests: _desk,
  Permission.printReceipts: _desk,
};

/// Whether [user] may do [permission]. A disabled user may do nothing.
bool can(UserAccount user, Permission permission) =>
    user.isActive && (permissionMap[permission]?.contains(user.role) ?? false);

/// [user] tried an action their role doesn't allow. Screens hide what a user
/// can't do; this is the check that can't be bypassed by reaching a
/// repository directly.
class NotPermitted implements Exception {
  const NotPermitted(this.permission);
  final Permission permission;

  @override
  String toString() => 'You are not allowed to do this.';
}

/// Throws [NotPermitted] unless [user] may do [permission].
void requirePermission(UserAccount user, Permission permission) {
  if (!can(user, permission)) throw NotPermitted(permission);
}
