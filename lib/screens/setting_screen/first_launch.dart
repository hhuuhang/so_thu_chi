import 'package:easy_localization/easy_localization.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../database/database_helper.dart';
import 'restore_dialog.dart';

class FirstLaunch extends StatefulWidget {
  const FirstLaunch({super.key, required this.child});
  final Widget child;
  @override
  State<FirstLaunch> createState() => _FirstLaunchState();
}

class _FirstLaunchState extends State<FirstLaunch> {
  static const _key = 'transferWelcomeCompleted';
  bool? _completed;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_key) == true) {
        if (mounted) setState(() => _completed = true);
        return;
      }
      final db = await DatabaseHelper().database;
      final rows = await db.query('transactions', columns: ['id'], limit: 1);
      if (rows.isNotEmpty) {
        await _finish();
      } else if (mounted) {
        setState(() => _completed = false);
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _finish() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_key, true);
    } finally {
      if (mounted) setState(() => _completed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_completed == true) return widget.child;
    return Scaffold(
        body: SafeArea(
            child: Center(
                child: SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (_failed) ...[
          Text('backupFailed'.tr()),
          TextButton(
              onPressed: () {
                setState(() => _failed = false);
                _load();
              },
              child: Text('actionRetry'.tr())),
        ] else if (_completed == null)
          const CircularProgressIndicator()
        else ...[
          Icon(Icons.account_balance_wallet_rounded,
              size: 68, color: Theme.of(context).colorScheme.primary),
          const SizedBox(height: 20),
          Text('appTitle'.tr(),
              style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 12),
          Text('transferWelcome'.tr(), textAlign: TextAlign.center),
          const SizedBox(height: 28),
          FilledButton.icon(
            onPressed: () async {
              if (await RestoreDialog.show(context) && mounted) await _finish();
            },
            icon: const Icon(Icons.file_open_outlined),
            label: Text('transferOpen'.tr()),
          ),
          TextButton(onPressed: _finish, child: Text('transferNew'.tr())),
        ],
      ]),
    ))));
  }
}
