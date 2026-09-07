import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../services/backup_service.dart';
import '../../theme/app_colors.dart';

class RestoreDialog extends StatefulWidget {
  const RestoreDialog({
    super.key,
    required this.payload,
  });

  final BackupPayload payload;

  static Future<({int inserted, int skipped, int total})?> show(
    BuildContext context,
    BackupPayload payload,
  ) {
    return showDialog<({int inserted, int skipped, int total})>(
      context: context,
      barrierDismissible: false,
      builder: (_) => RestoreDialog(payload: payload),
    );
  }

  @override
  State<RestoreDialog> createState() => _RestoreDialogState();
}

class _RestoreDialogState extends State<RestoreDialog> {
  final _backupService = BackupService();
  bool _replaceAll = false;
  bool _isRestoring = false;

  Future<void> _handleRestore() async {
    setState(() {
      _isRestoring = true;
    });

    try {
      final result = await _backupService.restorePayload(
        widget.payload,
        replaceAll: _replaceAll,
      );

      if (!mounted) return;
      Navigator.of(context).pop(result);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isRestoring = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Lỗi khi khôi phục: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isDark = colors.brightness == Brightness.dark;
    final df = DateFormat('dd/MM/yyyy HH:mm');

    return AlertDialog(
      backgroundColor: isDark ? const Color(0xFF242426) : Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
      contentPadding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      actionsPadding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
      title: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: colors.primary.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.restore_page_rounded,
              color: colors.primary,
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'restoreConfirmTitle'.tr(),
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Backup summary info card
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.05)
                    : Colors.grey.shade100,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.08)
                      : Colors.grey.shade300,
                ),
              ),
              child: Column(
                children: [
                  _buildSummaryRow(
                    label: 'Thời gian sao lưu',
                    value: df.format(widget.payload.exportedAt),
                    colors: colors,
                  ),
                  const SizedBox(height: 6),
                  _buildSummaryRow(
                    label: 'Phạm vi',
                    value: widget.payload.scopeDescription,
                    colors: colors,
                  ),
                  const SizedBox(height: 6),
                  _buildSummaryRow(
                    label: 'Số giao dịch',
                    value: '${widget.payload.transactions.length}',
                    colors: colors,
                    isHighlight: true,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            Text(
              'Chọn chế độ khôi phục:',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: 10),

            // Mode 1: Merge
            _buildModeOption(
              title: 'restoreModeMerge'.tr(),
              subtitle: 'restoreModeMergeDesc'.tr(),
              isSelected: !_replaceAll,
              colors: colors,
              onTap: () {
                if (!_isRestoring) {
                  setState(() => _replaceAll = false);
                }
              },
            ),
            const SizedBox(height: 8),

            // Mode 2: Replace
            _buildModeOption(
              title: 'restoreModeReplace'.tr(),
              subtitle: 'restoreModeReplaceDesc'.tr(),
              isSelected: _replaceAll,
              isWarning: true,
              colors: colors,
              onTap: () {
                if (!_isRestoring) {
                  setState(() => _replaceAll = true);
                }
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isRestoring ? null : () => Navigator.of(context).pop(),
          child: Text(
            'Hủy',
            style: TextStyle(color: colors.textSecondary),
          ),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: _replaceAll ? colors.error : colors.confirmButtonBg,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            elevation: 0,
          ),
          onPressed: _isRestoring ? null : _handleRestore,
          child: _isRestoring
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Text(
                  'Xác nhận khôi phục',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
        ),
      ],
    );
  }

  Widget _buildSummaryRow({
    required String label,
    required String value,
    required ColorScheme colors,
    bool isHighlight = false,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 13, color: colors.textSecondary),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 13,
            fontWeight: isHighlight ? FontWeight.w700 : FontWeight.w500,
            color: isHighlight ? colors.primary : colors.textPrimary,
          ),
        ),
      ],
    );
  }

  Widget _buildModeOption({
    required String title,
    required String subtitle,
    required bool isSelected,
    required ColorScheme colors,
    required VoidCallback onTap,
    bool isWarning = false,
  }) {
    final borderColor = isSelected
        ? (isWarning ? Colors.redAccent : colors.primary)
        : (colors.brightness == Brightness.dark
            ? Colors.white.withValues(alpha: 0.1)
            : Colors.grey.shade300);

    final bgColor = isSelected
        ? (isWarning
            ? Colors.red.withValues(alpha: 0.08)
            : colors.primary.withValues(alpha: 0.08))
        : Colors.transparent;

    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: borderColor, width: isSelected ? 1.5 : 1),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              isSelected
                  ? Icons.radio_button_checked_rounded
                  : Icons.radio_button_off_rounded,
              color: isSelected
                  ? (isWarning ? Colors.redAccent : colors.primary)
                  : colors.textTertiary,
              size: 20,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: isWarning && isSelected
                          ? Colors.redAccent
                          : colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 11,
                      color: colors.textSecondary,
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
