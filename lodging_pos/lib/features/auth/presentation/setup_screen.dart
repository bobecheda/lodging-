import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/startup/catch_up.dart';
import '../../../app/widgets/buttons.dart';
import '../../../app/widgets/labeled_field.dart';
import '../../../app/widgets/notes.dart';
import '../../../app/widgets/split_gate_layout.dart';
import '../../../core/auth/password_hasher.dart';
import '../../../core/settings/settings_repository.dart';
import '../../../core/support_contact.dart';
import '../../../core/sync/sync_providers.dart';
import '../data/user_repository.dart';
import '../domain/setup.dart';
import 'auth_providers.dart';

/// First run: creates the owner's account and names the lodging; the owner
/// then adds the supervisor. On a database from before the owner role, the
/// same screen asks only for the owner's account, before anyone may sign in
/// ([SetupState.needsOwner]). Unreachable once the owner exists (see the
/// router). On a new disk after the old one died, the owner instead brings
/// this desk back from the cloud with the technician's code
/// (story/desk-db-guards-3, [SyncEngine.restoreFromCloud]).
class SetupScreen extends ConsumerStatefulWidget {
  const SetupScreen({super.key});

  @override
  ConsumerState<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends ConsumerState<SetupScreen> {
  final _fields = {
    for (final f in SetupField.values) f: TextEditingController(),
  };
  var _errors = <SetupField, String>{};
  String? _formError;
  var _busy = false;

  /// Bringing a dead disk's desk back instead of setting up a new one.
  var _restoring = false;
  final _email = TextEditingController();
  final _cloudPassword = TextEditingController();
  final _code = TextEditingController();
  String? _restoreError;

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    _email.dispose();
    _cloudPassword.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _restore() async {
    final engine = ref.read(syncEngineProvider);
    if (engine == null || _busy) return;
    setState(() {
      _busy = true;
      _restoreError = null;
    });
    try {
      final report = await engine.restoreFromCloud(
        code: _code.text.trim(),
        ownerEmail: _email.text.trim(),
        ownerPassword: _cloudPassword.text,
        ownerPasswordHash: await ref
            .read(passwordHasherProvider)
            .hash(_cloudPassword.text),
      );
      ref.read(caughtUpProvider.notifier).show(report);
      _done();
    } on Object catch (e) {
      clearRefusedField(e, code: _code, password: _cloudPassword);
      if (mounted) setState(() => _restoreError = catchUpRefusedText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<Widget> _restoreForm() => [
    LabeledField(
      label: 'Owner’s email',
      controller: _email,
      fieldKey: const ValueKey('setup.restore.email'),
      keyboardType: TextInputType.emailAddress,
      textInputAction: TextInputAction.next,
    ),
    formGap,
    LabeledField(
      label: 'Owner’s password (as on the phone)',
      controller: _cloudPassword,
      fieldKey: const ValueKey('setup.restore.password'),
      obscureText: true,
      textInputAction: TextInputAction.next,
    ),
    formGap,
    LabeledField(
      label: 'Code from $supportName',
      controller: _code,
      fieldKey: const ValueKey('setup.restore.code'),
      keyboardType: TextInputType.number,
      onSubmitted: (_) => _restore(),
    ),
    formGap,
    if (_restoreError != null) ...[
      Note.error(_restoreError!, key: const ValueKey('setup.restore.error')),
      formGap,
    ],
    AppButton.primary(
      key: const ValueKey('setup.restore.submit'),
      label: 'Bring this desk back',
      large: true,
      busy: _busy,
      onPressed: _restore,
    ),
    formGap,
    AppButton.secondary(
      key: const ValueKey('setup.restore.cancel'),
      label: 'Set up a new lodging instead',
      onPressed: _busy ? null : () => setState(() => _restoring = false),
    ),
  ];

  SetupInput get _input => SetupInput(
    fullName: _fields[SetupField.fullName]!.text,
    username: _fields[SetupField.username]!.text,
    password: _fields[SetupField.password]!.text,
    confirmPassword: _fields[SetupField.confirmPassword]!.text,
    lodgingName: _fields[SetupField.lodgingName]!.text,
  );

  /// Only the owner's account is missing: the lodging is already named.
  bool get _ownerOnly =>
      ref.read(setupStatusProvider).value == SetupState.needsOwner;

  Future<void> _submit() async {
    final ownerOnly = _ownerOnly;
    final errors = validateSetup(_input, withLodgingName: !ownerOnly);
    setState(() {
      _errors = errors;
      _formError = null;
    });
    if (errors.isNotEmpty) return;

    setState(() => _busy = true);
    try {
      final users = ref.read(userRepositoryProvider);
      if (ownerOnly) {
        await users.createMissingOwner(_input);
      } else {
        await users.createFirstOwner(_input);
      }
      _done();
    } on SetupAlreadyDone {
      _done();
    } on UsernameTaken catch (e) {
      if (mounted) {
        setState(() => _errors = {SetupField.username: e.toString()});
      }
    } catch (e) {
      if (mounted) setState(() => _formError = 'Could not save: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The router moves on to sign-in.
  void _done() {
    ref.invalidate(lodgingNameProvider);
    ref.read(setupStatusProvider.notifier).markDone();
  }

  Widget _field(
    SetupField field,
    String label, {
    bool obscure = false,
    bool last = false,
    String? helper,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: LabeledField(
      label: label,
      controller: _fields[field]!,
      fieldKey: ValueKey('setup.${field.name}'),
      obscureText: obscure,
      errorText: _errors[field],
      helperText: helper,
      textInputAction: last ? TextInputAction.done : TextInputAction.next,
      onSubmitted: last ? (_) => _submit() : null,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final ownerOnly =
        ref.watch(setupStatusProvider).value == SetupState.needsOwner;
    final canRestore = !ownerOnly && ref.watch(syncEngineProvider) != null;
    if (_restoring && canRestore) {
      return SplitGateLayout(
        title: 'Bring this desk back from the cloud',
        subtitle:
            'For a desk whose disk died: everything it sent comes back from '
            'the cloud. You need a code from $supportName; it works once, for '
            '30 minutes. Staff come back without passwords: you give them new '
            'ones in Staff.',
        showVersion: true,
        children: _restoreForm(),
      );
    }
    return SplitGateLayout(
      title: ownerOnly ? "Create the owner's account" : 'Set up this lodging',
      subtitle: ownerOnly
          ? 'This lodging now has an owner above the supervisor. The owner '
                'sets prices, approves refunds and adds supervisors. Nobody '
                'can sign in until the owner\'s account exists.'
          : "Create the owner's account. You then add the supervisor, who "
                'adds receptionists.',
      children: [
        if (!ownerOnly)
          _field(
            SetupField.lodgingName,
            'Lodging name',
            helper: 'Printed at the top of every receipt',
          ),
        _field(SetupField.fullName, "Owner's full name"),
        _field(SetupField.username, 'Username'),
        _field(
          SetupField.password,
          'Password',
          obscure: true,
          helper: 'At least 8 characters',
        ),
        _field(
          SetupField.confirmPassword,
          'Confirm password',
          obscure: true,
          last: true,
        ),
        if (_formError != null) ...[Note.error(_formError!), formGap],
        AppButton.primary(
          key: const ValueKey('setup.submit'),
          label: 'Create owner account',
          large: true,
          busy: _busy,
          onPressed: _submit,
        ),
        if (canRestore) ...[
          formGap,
          AppButton.secondary(
            key: const ValueKey('setup.restore'),
            label: 'Bring this desk back from the cloud',
            onPressed: _busy ? null : () => setState(() => _restoring = true),
          ),
        ],
      ],
    );
  }
}
