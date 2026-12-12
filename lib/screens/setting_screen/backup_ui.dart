import 'package:easy_localization/easy_localization.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../providers/theme_provider.dart';
import '../../services/backup_cipher.dart';
import '../../services/backup_service.dart';

BackupSettings currentSettings(BuildContext context) => (
      language: context.locale.languageCode,
      themeMode: context.read<ThemeProvider>().themeMode.name,
    );

String backupError(Object error) {
  if (error is FormatException &&
      const {
        'backupVersion',
        'backupEmpty',
        'backupTooLarge',
        'backupLocked',
        'passwordShort',
        'backupInvalid'
      }.contains(error.message)) {
    return error.message.tr();
  }
  return 'backupFailed'.tr();
}

class PasswordDialog extends StatefulWidget {
  final bool creating;
  const PasswordDialog({super.key, required this.creating});

  static Future<String?> ask(BuildContext context, {required bool creating}) =>
      showDialog<String>(
          context: context, builder: (_) => PasswordDialog(creating: creating));

  @override
  State<PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<PasswordDialog> {
  final _password = TextEditingController();
  final _repeat = TextEditingController();
  bool _hidden = true;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    _repeat.dispose();
    super.dispose();
  }

  void _submit() {
    if (widget.creating &&
        _password.text.trim().length < BackupCipher.minPasswordLength) {
      setState(() => _error = 'passwordShort'.tr());
    } else if (widget.creating && _repeat.text != _password.text) {
      setState(() => _error = 'passwordMismatch'.tr());
    } else if (_password.text.isNotEmpty) {
      Navigator.pop(context, _password.text);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        scrollable: true,
        title: Text((widget.creating ? 'passwordCreate' : 'passwordOpen').tr()),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          if (widget.creating) Text('passwordHint'.tr()),
          TextField(
            controller: _password,
            autofocus: true,
            obscureText: _hidden,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction:
                widget.creating ? TextInputAction.next : TextInputAction.done,
            onSubmitted: widget.creating ? null : (_) => _submit(),
            decoration: InputDecoration(
                labelText: 'passwordLabel'.tr(),
                suffixIcon: ExcludeFocus(
                    child: IconButton(
                        icon: Icon(
                            _hidden ? Icons.visibility : Icons.visibility_off),
                        onPressed: () => setState(() => _hidden = !_hidden)))),
          ),
          if (widget.creating)
            TextField(
              controller: _repeat,
              obscureText: _hidden,
              autocorrect: false,
              enableSuggestions: false,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(labelText: 'passwordRepeat'.tr()),
            ),
          if (_error != null)
            Text(_error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text('actionCancel'.tr())),
          FilledButton(onPressed: _submit, child: Text('actionContinue'.tr())),
        ],
      );
}
