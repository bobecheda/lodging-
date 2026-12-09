import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audit/audit_writer.dart';
import '../../core/auth/password_hasher.dart';
import '../../core/auth/user_account.dart';
import '../../core/database/database_provider.dart';
import '../../core/support_contact.dart';
import '../../core/sync/sync_providers.dart';
import '../../features/auth/presentation/auth_providers.dart';
import '../theme/theme.dart';
import '../widgets/buttons.dart';
import '../widgets/labeled_field.dart';
import '../widgets/notes.dart';
import '../widgets/split_gate_layout.dart';
import 'behind_cloud.dart';
import 'catch_up.dart';

/// This PC's data is older than the cloud (story/desk-db-guards-2): shown
/// instead of sign-in, at start and at every sign-in or lock, until the
/// data folder is replaced. Plain words, no raw errors; the owner may see
/// what proved it and copy it for the technician, then bring the records
/// back with the technician's one-time code (story/desk-db-guards-3), the
/// only way out.
class BehindCloudScreen extends ConsumerStatefulWidget {
  const BehindCloudScreen({super.key});

  @override
  ConsumerState<BehindCloudScreen> createState() => _BehindCloudScreenState();
}

class _BehindCloudScreenState extends ConsumerState<BehindCloudScreen> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _code = TextEditingController();
  final _cloudPassword = TextEditingController();
  var _busy = false;
  String? _error;
  String? _copyText;
  UserAccount? _owner;
  var _copied = false;
  var _catchingUp = false;
  String? _catchUpError;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    _code.dispose();
    _cloudPassword.dispose();
    super.dispose();
  }

  Future<void> _catchUp() async {
    final engine = ref.read(syncEngineProvider);
    final owner = _owner;
    if (engine == null || owner == null || _catchingUp) return;
    setState(() {
      _catchingUp = true;
      _catchUpError = null;
    });
    try {
      final report = await engine.catchUp(
        by: owner,
        password: _cloudPassword.text,
        code: _code.text.trim(),
      );
      ref.read(caughtUpProvider.notifier).show(report);
    } on Object catch (e) {
      clearRefusedField(e, code: _code, password: _cloudPassword);
      if (mounted) setState(() => _catchUpError = catchUpRefusedText(e));
    } finally {
      if (mounted) setState(() => _catchingUp = false);
    }
  }

  Future<void> _reveal() async {
    final evidence = ref.read(deskBehindProvider);
    if (evidence == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final details = await BehindDetailsService(
        ref.read(appDatabaseProvider),
        ref.read(auditWriterProvider),
        ref.read(userRepositoryProvider),
        ref.read(passwordHasherProvider),
      ).reveal(evidence, username: _username.text, password: _password.text);
      _cloudPassword.text = _password.text;
      if (mounted) {
        setState(() {
          _copyText = details.text;
          _owner = details.owner;
        });
      }
    } on BehindDetailsRefused catch (e) {
      _password.clear();
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copy() async {
    final text = _copyText;
    if (text == null) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final t = LodgingType.of(context);
    final c = LodgingColors.of(context);
    final evidence = ref.watch(deskBehindProvider);
    if (evidence == null) return const SizedBox.shrink();
    return SplitGateLayout(
      title: 'This PC’s data is older than the cloud',
      subtitle:
          'Nobody can sign in on this PC until $supportName has sorted it. '
          'Use the paper receipt book meanwhile; the entries are typed in '
          'afterwards.',
      showVersion: true,
      children: [
        Note.error(behindRefusalText, key: const ValueKey('behind.text')),
        formGap,
        if (_copyText == null) ...[
          Text(
            'For the owner: what the cloud has that this PC doesn’t.',
            style: t.secondary.copyWith(color: c.inkSoft),
          ),
          formGap,
          LabeledField(
            label: 'Owner username',
            controller: _username,
            fieldKey: const ValueKey('behind.username'),
            textInputAction: TextInputAction.next,
          ),
          formGap,
          LabeledField(
            label: 'Password',
            controller: _password,
            fieldKey: const ValueKey('behind.password'),
            obscureText: true,
            onSubmitted: (_) => _reveal(),
          ),
          formGap,
          if (_error != null) ...[
            Note.error(_error!, key: const ValueKey('behind.error')),
            formGap,
          ],
          AppButton.secondary(
            key: const ValueKey('behind.details'),
            label: 'Show the details',
            busy: _busy,
            onPressed: _reveal,
          ),
        ] else ...[
          Column(
            key: const ValueKey('behind.lines'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final line in evidence.lines())
                Padding(
                  padding: const EdgeInsets.only(bottom: Space.x8),
                  child: Text(line, style: t.body),
                ),
            ],
          ),
          formGap,
          AppButton.secondary(
            key: const ValueKey('behind.copy'),
            label: _copied ? 'Copied' : 'Copy for $supportName',
            onPressed: _copy,
          ),
          const SizedBox(height: Space.x24),
          Text('Bring the records back', style: t.sectionTitle),
          const SizedBox(height: Space.x8),
          Text(
            'Once $supportName has checked, they give you a 6-digit code. It '
            'works once, for 30 minutes. This PC then takes back everything '
            'the cloud has from this desk.',
            style: t.secondary.copyWith(color: c.inkSoft),
          ),
          formGap,
          LabeledField(
            label: 'Code from $supportName',
            controller: _code,
            fieldKey: const ValueKey('behind.code'),
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.next,
          ),
          formGap,
          LabeledField(
            label: 'Owner’s password (as on the phone)',
            controller: _cloudPassword,
            fieldKey: const ValueKey('behind.cloudPassword'),
            obscureText: true,
            onSubmitted: (_) => _catchUp(),
          ),
          formGap,
          if (_catchUpError != null) ...[
            Note.error(
              _catchUpError!,
              key: const ValueKey('behind.catchUpError'),
            ),
            formGap,
          ],
          AppButton.primary(
            key: const ValueKey('behind.catchUp'),
            label: 'Bring the records back',
            busy: _catchingUp,
            onPressed: _catchUp,
          ),
        ],
      ],
    );
  }
}
