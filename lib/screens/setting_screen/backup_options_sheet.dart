import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../database/database_helper.dart';
import '../../services/backup_service.dart';
import '../../theme/app_colors.dart';

class BackupOptionsSheet extends StatefulWidget {
  const BackupOptionsSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const BackupOptionsSheet(),
    );
  }

  @override
  State<BackupOptionsSheet> createState() => _BackupOptionsSheetState();
}

class _BackupOptionsSheetState extends State<BackupOptionsSheet> {
  final _backupService = BackupService();
  final _dbHelper = DatabaseHelper();

  BackupScope _selectedScope = BackupScope.all;

  List<int> _availableYears = [DateTime.now().year];
  int _startYear = DateTime.now().year;
  int _endYear = DateTime.now().year;

  int _monthYear = DateTime.now().year;
  int _selectedMonth = DateTime.now().month;

  DateTime _customStartDate =
      DateTime.now().subtract(const Duration(days: 30));
  DateTime _customEndDate = DateTime.now();

  int _matchingCount = 0;
  bool _isLoadingCount = true;
  bool _isExporting = false;

  @override
  void initState() {
    super.initState();
    _loadInitialData();
  }

  Future<void> _loadInitialData() async {
    final years = await _dbHelper.getYearsWithData();
    if (mounted) {
      setState(() {
        _availableYears = years;
        _startYear = years.first;
        _endYear = years.last;
        _monthYear = years.last;
      });
      _updateMatchingCount();
    }
  }

  BackupFilter _buildCurrentFilter() {
    switch (_selectedScope) {
      case BackupScope.all:
        return BackupFilter.all();
      case BackupScope.yearRange:
        return BackupFilter.yearRange(_startYear, _endYear);
      case BackupScope.month:
        return BackupFilter.month(_monthYear, _selectedMonth);
      case BackupScope.customRange:
        return BackupFilter.customRange(_customStartDate, _customEndDate);
    }
  }

  Future<void> _updateMatchingCount() async {
    setState(() {
      _isLoadingCount = true;
    });

    final filter = _buildCurrentFilter();
    final transactions = await _backupService.getFilteredTransactions(filter);

    if (mounted) {
      setState(() {
        _matchingCount = transactions.length;
        _isLoadingCount = false;
      });
    }
  }

  Future<void> _pickCustomDateRange() async {
    final picked = await showDateRangePicker(
      context: context,
      initialDateRange: DateTimeRange(
        start: _customStartDate,
        end: _customEndDate,
      ),
      firstDate: DateTime(1997),
      lastDate: DateTime(2101),
      helpText: 'backupSelectRange'.tr(),
      cancelText: 'Hủy',
      confirmText: 'Xác nhận',
      builder: (context, child) {
        return Theme(
          data: Theme.of(context),
          child: child!,
        );
      },
    );

    if (picked != null) {
      setState(() {
        _customStartDate = picked.start;
        _customEndDate = picked.end;
      });
      _updateMatchingCount();
    }
  }

  Future<void> _performBackup() async {
    if (_isExporting) return;

    setState(() {
      _isExporting = true;
    });

    try {
      final filter = _buildCurrentFilter();
      final transactions = await _backupService.getFilteredTransactions(filter);

      if (transactions.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Không có giao dịch nào trong khoảng thời gian đã chọn.'),
          ),
        );
        setState(() {
          _isExporting = false;
        });
        return;
      }

      final jsonString = _backupService.createJson(transactions, filter);
      final file = await _backupService.writeBackupToFile(jsonString, filter);

      if (!mounted) return;
      Navigator.of(context).pop(); // Close sheet

      await _backupService.shareBackupFile(
        file,
        description: 'Sao lưu Sổ Thu Chi (${filter.getDisplayDescription()})',
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Lỗi khi sao lưu: $e')),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isExporting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isDark = colors.brightness == Brightness.dark;

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF242426) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.only(
        top: 12,
        left: 20,
        right: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 28,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Drag handle
          Center(
            child: Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(bottom: 16),
              decoration: BoxDecoration(
                color: colors.bottomSheetHandle,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),

          // Header
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: colors.primary.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.cloud_upload_rounded,
                  color: colors.primary,
                  size: 24,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'backupData'.tr(),
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'backupDataSubtitle'.tr(),
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: Icon(Icons.close_rounded, color: colors.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Scope Choice Chips
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _buildScopeChip(
                scope: BackupScope.all,
                label: 'backupScopeAll'.tr(),
                colors: colors,
              ),
              _buildScopeChip(
                scope: BackupScope.yearRange,
                label: 'backupScopeYear'.tr(),
                colors: colors,
              ),
              _buildScopeChip(
                scope: BackupScope.month,
                label: 'backupScopeMonth'.tr(),
                colors: colors,
              ),
              _buildScopeChip(
                scope: BackupScope.customRange,
                label: 'backupScopeCustom'.tr(),
                colors: colors,
              ),
            ],
          ),
          const SizedBox(height: 18),

          // Scope specific controls
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: _buildScopeInputs(colors),
          ),
          const SizedBox(height: 20),

          // Matching count card
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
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
            child: Row(
              children: [
                Icon(
                  Icons.receipt_long_rounded,
                  color: colors.primary,
                  size: 20,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _isLoadingCount
                      ? Text(
                          'Đang tính toán...',
                          style: TextStyle(
                            fontSize: 13,
                            color: colors.textSecondary,
                          ),
                        )
                      : Text(
                          'backupMatchingCount'.tr(args: ['$_matchingCount']),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                        ),
                ),
                if (_isLoadingCount)
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 22),

          // Action button
          SizedBox(
            height: 50,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.confirmButtonBg,
                foregroundColor: colors.confirmButtonText,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                elevation: 0,
              ),
              onPressed: _isExporting ? null : _performBackup,
              child: _isExporting
                  ? const SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: Colors.white,
                      ),
                    )
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.share_rounded, size: 20),
                        const SizedBox(width: 8),
                        Text(
                          'backupCreateAndShare'.tr(),
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildScopeChip({
    required BackupScope scope,
    required String label,
    required ColorScheme colors,
  }) {
    final isSelected = _selectedScope == scope;
    return ChoiceChip(
      label: Text(label),
      selected: isSelected,
      onSelected: (selected) {
        if (selected) {
          setState(() {
            _selectedScope = scope;
          });
          _updateMatchingCount();
        }
      },
      selectedColor: colors.primary,
      backgroundColor: colors.brightness == Brightness.dark
          ? Colors.white.withValues(alpha: 0.06)
          : Colors.grey.shade100,
      labelStyle: TextStyle(
        fontSize: 13,
        fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
        color: isSelected ? Colors.white : colors.textPrimary,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: isSelected
              ? colors.primary
              : (colors.brightness == Brightness.dark
                  ? Colors.white.withValues(alpha: 0.1)
                  : Colors.grey.shade300),
        ),
      ),
    );
  }

  Widget _buildScopeInputs(ColorScheme colors) {
    switch (_selectedScope) {
      case BackupScope.all:
        return const SizedBox.shrink();

      case BackupScope.yearRange:
        return Container(
          key: const ValueKey('yearRange'),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: colors.brightness == Brightness.dark
                ? Colors.white.withValues(alpha: 0.04)
                : Colors.grey.shade50,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: colors.subtleDivider),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'backupFromYear'.tr(),
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.textSecondary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 4),
                    DropdownButtonHideUnderline(
                      child: DropdownButton<int>(
                        value: _startYear,
                        isDense: true,
                        isExpanded: true,
                        dropdownColor: colors.settingsTileBg,
                        items: _availableYears.map((y) {
                          return DropdownMenuItem<int>(
                            value: y,
                            child: Text(
                              '$y',
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          );
                        }).toList(),
                        onChanged: (val) {
                          if (val != null) {
                            setState(() {
                              _startYear = val;
                              if (_startYear > _endYear) {
                                _endYear = _startYear;
                              }
                            });
                            _updateMatchingCount();
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Icon(Icons.arrow_forward_rounded, color: colors.textTertiary, size: 20),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'backupToYear'.tr(),
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.textSecondary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 4),
                    DropdownButtonHideUnderline(
                      child: DropdownButton<int>(
                        value: _endYear,
                        isDense: true,
                        isExpanded: true,
                        dropdownColor: colors.settingsTileBg,
                        items: _availableYears.map((y) {
                          return DropdownMenuItem<int>(
                            value: y,
                            child: Text(
                              '$y',
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          );
                        }).toList(),
                        onChanged: (val) {
                          if (val != null) {
                            setState(() {
                              _endYear = val;
                              if (_endYear < _startYear) {
                                _startYear = _endYear;
                              }
                            });
                            _updateMatchingCount();
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );

      case BackupScope.month:
        return Container(
          key: const ValueKey('month'),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: colors.brightness == Brightness.dark
                ? Colors.white.withValues(alpha: 0.04)
                : Colors.grey.shade50,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: colors.subtleDivider),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'backupSelectMonth'.tr(),
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.textSecondary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 4),
                    DropdownButtonHideUnderline(
                      child: DropdownButton<int>(
                        value: _selectedMonth,
                        isDense: true,
                        isExpanded: true,
                        dropdownColor: colors.settingsTileBg,
                        items: List.generate(12, (i) => i + 1).map((m) {
                          final mStr = m.toString().padLeft(2, '0');
                          return DropdownMenuItem<int>(
                            value: m,
                            child: Text(
                              'Tháng $mStr',
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          );
                        }).toList(),
                        onChanged: (val) {
                          if (val != null) {
                            setState(() {
                              _selectedMonth = val;
                            });
                            _updateMatchingCount();
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Năm',
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.textSecondary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 4),
                    DropdownButtonHideUnderline(
                      child: DropdownButton<int>(
                        value: _monthYear,
                        isDense: true,
                        isExpanded: true,
                        dropdownColor: colors.settingsTileBg,
                        items: _availableYears.map((y) {
                          return DropdownMenuItem<int>(
                            value: y,
                            child: Text(
                              '$y',
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          );
                        }).toList(),
                        onChanged: (val) {
                          if (val != null) {
                            setState(() {
                              _monthYear = val;
                            });
                            _updateMatchingCount();
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );

      case BackupScope.customRange:
        final df = DateFormat('dd/MM/yyyy');
        return GestureDetector(
          key: const ValueKey('customRange'),
          onTap: _pickCustomDateRange,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: colors.brightness == Brightness.dark
                  ? Colors.white.withValues(alpha: 0.04)
                  : Colors.grey.shade50,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: colors.subtleDivider),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.calendar_month_rounded,
                  color: colors.primary,
                  size: 22,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Khoảng ngày đã chọn',
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${df.format(_customStartDate)} - ${df.format(_customEndDate)}',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.edit_calendar_rounded,
                  color: colors.textSecondary,
                  size: 20,
                ),
              ],
            ),
          ),
        );
    }
  }
}
