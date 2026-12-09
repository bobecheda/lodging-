import 'package:flutter_test/flutter_test.dart';
import 'package:lodging_pos/core/auth/permissions.dart';
import 'package:lodging_pos/core/auth/user_account.dart';

UserAccount user(Role role, {bool isActive = true}) => UserAccount(
  id: role.name,
  fullName: role.name,
  username: role.name,
  role: role,
  isActive: isActive,
  mustChangePassword: false,
);

void main() {
  final owner = user(Role.owner);
  final supervisor = user(Role.supervisor);
  final desk = user(Role.receptionist);

  group('required test case 18: the permission map (BR-13)', () {
    test('a receptionist cannot edit prices, void, manage users or approve '
        'refunds; the supervisor voids and manages users; only the owner '
        'edits prices and approves refunds', () {
      for (final p in [
        Permission.editPrices,
        Permission.voidRecords,
        Permission.manageUsers,
        Permission.approveRefund,
      ]) {
        expect(can(desk, p), isFalse, reason: '$p');
        expect(() => requirePermission(desk, p), throwsA(isA<NotPermitted>()));
      }
      for (final p in [Permission.voidRecords, Permission.manageUsers]) {
        expect(can(supervisor, p), isTrue, reason: '$p');
        requirePermission(supervisor, p);
      }
      expect(can(owner, Permission.voidRecords), isTrue);
      for (final p in [Permission.editPrices, Permission.approveRefund]) {
        expect(can(supervisor, p), isFalse, reason: '$p');
        expect(can(owner, p), isTrue, reason: '$p');
      }
    });

    test('every Permission is assigned to at least one role', () {
      for (final p in Permission.values) {
        expect(permissionMap[p], isNotNull, reason: '$p is missing');
        expect(permissionMap[p], isNotEmpty, reason: '$p has no role');
      }
    });

    test('features call the map, never compare roles', () {
      // Enforced across lib/ by test/policy/no_role_checks_test.dart.
      expect(can(desk, Permission.checkIn), isTrue);
    });
  });

  test('the map as agreed with the owner (21 Oct 2026; owner sign-in; '
      'voids 7 Nov 2026)', () {
    const ownerOnly = {
      Permission.editPrices,
      Permission.approveRefund,
      Permission.decidePriceChange,
      Permission.viewBusinessDashboard,
      Permission.manageSupervisors,
      Permission.connectDesk,
      Permission.ownerCloudPassword,
      // Story B (10 Nov 2026): the count tolerance.
      Permission.setCashRules,
      Permission.reviewSupervisorCash,
      // Desk DB guards (24 Nov 2026): only the owner accepts a restore.
      Permission.acceptRestore,
      // Desk DB guards 2 (28 Nov 2026): only the owner sees why the desk's
      // data is older than the cloud.
      Permission.viewBehindEvidence,
      // Desk DB guards 3 (8 Dec 2026): only the owner, with the
      // technician's code, brings the records back from the cloud.
      Permission.catchUpWithCloud,
    };
    const ownerAndSupervisor = {
      Permission.viewAllReports,
      Permission.viewAuditTrail,
      Permission.workWithoutShift,
      // AD-7 voids (7 Nov 2026): the owner voids on the desk too.
      Permission.voidRecords,
      // Story B: the blind close's figures and counting the drawer.
      Permission.viewShiftTotals,
      Permission.checkDrawer,
      Permission.collectCash,
      Permission.reviewCash,
      // Desk DB guards: starting from a USB drive or another folder.
      Permission.acceptUnusualStart,
    };
    const supervisorOnly = {
      Permission.requestPriceChange,
      Permission.closeOtherShifts,
      Permission.manageBackups,
      Permission.manageRooms,
      Permission.editSettings,
      Permission.manageUsers,
      Permission.manageHousekeepers,
      Permission.manageInventoryItems,
      Permission.recordExpenses,
    };
    const desk = {
      Permission.openShift,
      Permission.closeShift,
      Permission.checkIn,
      Permission.extendStay,
      Permission.checkOut,
      Permission.requestRefund,
      Permission.payRefund,
      Permission.assignHousekeeping,
      Permission.markClean,
      Permission.recordStock,
      // Desk DB guards 4 (9 Dec 2026): whoever is at the desk checks a bed
      // let twice before a restore was caught up.
      Permission.checkRestoredBed,
      Permission.registerGuests,
      Permission.printReceipts,
    };
    const receptionistOnly = {
      // v2 PR 7b (decision 5): the receptionist who takes over the float
      // co-signs the starting cash.
      Permission.cosignStartingCash,
    };
    for (final p in receptionistOnly) {
      expect(permissionMap[p], {Role.receptionist}, reason: '$p');
    }
    const everyone = {
      // v2 PR 8a: the owner sees receipts too (and voids them), but never
      // prints them.
      Permission.viewReceipts,
    };
    for (final p in everyone) {
      expect(permissionMap[p], {
        Role.owner,
        Role.supervisor,
        Role.receptionist,
      }, reason: '$p');
    }
    expect(permissionMap[Permission.printReceipts], {
      Role.supervisor,
      Role.receptionist,
    });
    expect({
      ...ownerOnly,
      ...ownerAndSupervisor,
      ...supervisorOnly,
      ...desk,
      ...receptionistOnly,
      ...everyone,
    }, Permission.values.toSet());
    for (final p in ownerOnly) {
      expect(permissionMap[p], {Role.owner}, reason: '$p');
    }
    for (final p in ownerAndSupervisor) {
      expect(permissionMap[p], {Role.owner, Role.supervisor}, reason: '$p');
    }
    for (final p in supervisorOnly) {
      expect(permissionMap[p], {Role.supervisor}, reason: '$p');
    }
    for (final p in desk) {
      expect(permissionMap[p], {
        Role.supervisor,
        Role.receptionist,
      }, reason: '$p');
    }
  });

  test('the owner works from the business view, never the desk, and is '
      'never asked to open a shift', () {
    for (final p in [
      Permission.checkIn,
      Permission.openShift,
      Permission.payRefund,
    ]) {
      expect(can(owner, p), isFalse, reason: '$p');
    }
    expect(can(owner, Permission.workWithoutShift), isTrue);
  });

  test('a disabled user can do nothing', () {
    final disabled = user(Role.supervisor, isActive: false);
    for (final p in Permission.values) {
      expect(can(disabled, p), isFalse, reason: '$p');
    }
    expect(
      () => requirePermission(disabled, Permission.checkIn),
      throwsA(
        isA<NotPermitted>().having(
          (e) => e.permission,
          'permission',
          Permission.checkIn,
        ),
      ),
    );
  });
}
