import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../database/database_helper.dart';
import '../../providers/theme_provider.dart';
import '../../services/backup_cipher.dart';
import '../../services/backup_service.dart';
import '../input_screen/input_controller.dart';
import 'backup_ui.dart';

class RestoreDialog extends StatefulWidget {
  const RestoreDialog({super.key, this.previous = false});
  final bool previous;

  static Future<bool> show(BuildContext context,
          {bool previous = false}) async =>
      await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => RestoreDialog(previous: previous),
      ) ??
      false;

  @override
  State<RestoreDialog> createState() => _RestoreDialogState();
}

class _RestoreDialogState extends State<RestoreDialog> {
  final _service = BackupService();
  BackupPayload? _payload;
  BackupTotals? _current;
  RestoreResult? _result;
  String? _error;
  bool _replace = false;
  bool _applySettings = false;
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  Future<BackupPayload?> _pick() async {
    // Custom extensions can be hidden by Android/iOS file type filters.
    final picked = await FilePicker.pickFiles(type: FileType.any);
    if (!mounted || picked == null) return null;
    final file = picked.files.single;
    if (file.size > BackupCipher.maxBytes) {
      throw const FormatException('backupTooLarge');
    }
    final bytes = file.bytes ?? await File(file.path!).readAsBytes();
    if (!mounted) return null;
    if (!BackupCipher.isEncrypted(bytes)) return _service.readFile(bytes);
    final password = await PasswordDialog.ask(context, creating: false);
    if (password == null) return null;
    return _service.readFile(bytes, password: password);
  }

  Future<void> _load() async {
    try {
      final payload =
          widget.previous ? await _service.previousBackup() : await _pick();
      if (!mounted) return;
      if (payload == null) {
        if (widget.previous) {
          setState(() {
            _error = 'restoreNoSnapshot'.tr();
            _busy = false;
          });
        } else {
          Navigator.pop(context, false);
        }
        return;
      }
      final current = BackupTotals.of(await DatabaseHelper().getTransactions());
      if (!mounted) return;
      setState(() {
        _current = current;
        _payload = payload;
        _applySettings = current.count == 0 &&
            payload.settings != null &&
            payload.canReplace;
        _busy = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = backupError(e);
          _busy = false;
        });
      }
    }
  }

  Future<void> _restore() async {
    if (_busy) return;
    final payload = _payload!;
    setState(() {
      _busy = true;
      _error = null;
    });
    final RestoreResult result;
    try {
      result = await _service.restorePayload(payload,
          replaceAll: _replace, currentSettings: currentSettings(context));
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = backupError(e);
        });
      }
      return;
    }
    if (!mounted) return;
    if (_replace) context.read<InputController>().resetToCreateMode();
    // Preferences live outside SQLite. Never repeat a committed import on a settings failure.
    String? warning;
    if (_applySettings && payload.settings != null) {
      try {
        final settings = payload.settings!;
        final theme = context.read<ThemeProvider>();
        await context.setLocale(Locale(settings.language));
        await theme.setThemeMode(ThemeMode.values.byName(settings.themeMode));
        final prefs = await SharedPreferences.getInstance();
        if (!await prefs.setString('langCode', settings.language)) {
          throw StateError('preferences');
        }
      } catch (_) {
        warning = 'restorePrefsError'.tr();
      }
    }
    if (mounted) {
      setState(() {
        _result = result;
        _error = warning;
        _busy = false;
      });
    }
  }

  String _scope(BackupFilter? filter) {
    if (filter == null) return 'restoreLegacy'.tr();
    switch (filter.scope) {
      case BackupScope.all:
        return 'backupScopeAll'.tr();
      case BackupScope.month:
        return '${filter.month}/${filter.year}';
      case BackupScope.yearRange:
        return '${filter.startYear} – ${filter.endYear}';
      case BackupScope.customRange:
        return filter.getDisplayDescription();
    }
  }

  @override
  Widget build(BuildContext context) {
    final payload = _payload;
    final result = _result;
    final colors = Theme.of(context).colorScheme;
    return PopScope(
      canPop: !_busy && result == null,
      child: AlertDialog(
        scrollable: true,
        title: Text((result != null
                ? 'restoreSuccess'
                : widget.previous
                    ? 'restoreSnapshot'
                    : 'restoreConfirmTitle')
            .tr()),
        content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_busy) ...[
                const LinearProgressIndicator(),
                const SizedBox(height: 12),
                Text('backupLoading'.tr()),
              ] else if (result != null) ...[
                Text('restoreSuccessDesc'
                    .tr(args: ['${result.inserted}', '${result.skipped}'])),
                if (result.conflicts > 0)
                  Text('restoreConflicts'.tr(args: ['${result.conflicts}']),
                      style: TextStyle(color: colors.error)),
                _Summary('restoreAfter'.tr(), result.totals),
                if (_replace) Text('restoreSnapshotSaved'.tr()),
              ] else if (payload != null) ...[
                if (payload.exportedAt != null)
                  Text(DateFormat('dd/MM/yyyy HH:mm')
                      .format(payload.exportedAt!.toLocal())),
                _Summary(_scope(payload.filter), payload.totals),
                if (_current!.count > 0) ...[
                  _Summary('restoreCurrent'.tr(), _current!),
                  if (!_replace) Text('restoreModeMergeDesc'.tr()),
                  if (payload.canReplace)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text('restoreModeReplace'.tr(),
                          style: TextStyle(color: colors.error)),
                      value: _replace,
                      onChanged: (v) => setState(() => _replace = v!),
                    ),
                  if (_replace)
                    Text('restoreModeReplaceDesc'.tr(),
                        style: TextStyle(color: colors.error)),
                ],
                if (!payload.canReplace) Text('restoreMergeOnly'.tr()),
                if (payload.version == 1) Text('restoreLegacyNote'.tr()),
                if (payload.settings != null)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Text('restoreSettings'.tr()),
                    value: _applySettings,
                    onChanged: (v) => setState(() => _applySettings = v!),
                  ),
              ],
              if (_error != null)
                Text(_error!, style: TextStyle(color: colors.error)),
            ]),
        actions: _busy
            ? null
            : [
                if (result == null)
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: Text('actionCancel'.tr())),
                if (result != null)
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: Text('actionDone'.tr()))
                else if (payload != null)
                  FilledButton(
                    style: _replace
                        ? FilledButton.styleFrom(backgroundColor: colors.error)
                        : null,
                    onPressed: _restore,
                    child: Text(
                        (_replace ? 'restoreModeReplace' : 'restoreData').tr()),
                  ),
              ],
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary(this.title, this.totals);
  final String title;
  final BackupTotals totals;

  @override
  Widget build(BuildContext context) {
    final money =
        NumberFormat.currency(locale: 'vi_VN', symbol: '₫', decimalDigits: 2)
          ..minimumFractionDigits = 0;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 10),
      child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleSmall),
              Text('${totals.count} ${'reportTransactionsLabel'.tr()}'),
              for (final entry in {
                'income': totals.income,
                'expense': totals.expense,
                'balance': totals.balance
              }.entries)
                Text('${entry.key.tr()}  ${money.format(entry.value)}'),
            ],
          )),
    );
  }
}
