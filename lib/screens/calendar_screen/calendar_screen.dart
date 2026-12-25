// table_calendar 3.3 still requires Flutter's Material ancestor for InkWell.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' as flutter show Material, MaterialType;
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:table_calendar/table_calendar.dart';
import 'package:vnlunar/vnlunar.dart' as vn;

import '../../database/database_helper.dart';
import '../../models/transaction.dart';
import '../../theme/app_colors.dart';
import '../input_screen/input_controller.dart';
import '../input_screen/input_screen.dart';

class CalendarScreen extends StatefulWidget {
  const CalendarScreen({
    super.key,
    this.transactionLoader,
    this.initialDay,
  });

  final Future<List<Transaction>> Function()? transactionLoader;
  final DateTime? initialDay;

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  static final NumberFormat _amountFormatter =
      NumberFormat.decimalPattern('vi_VN');
  static final DateFormat _dayHeaderFormatter = DateFormat('dd/MM/yyyy');
  static final DateFormat _dayOfWeekFormatter = DateFormat('EEE', 'vi_VN');

  final DatabaseHelper _dbHelper = DatabaseHelper();
  final Map<DateTime, double> _dailyBalances = <DateTime, double>{};
  final Map<DateTime, List<Transaction>> _transactionsByDay =
      <DateTime, List<Transaction>>{};

  late DateTime _focusedDay;
  late DateTime _selectedDay;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    final today = _normalizeDay(widget.initialDay ?? DateTime.now());
    _focusedDay = today;
    _selectedDay = today;
    _loadCalendarData();
  }

  Future<void> _loadCalendarData() async {
    try {
      final transactions = await (widget.transactionLoader?.call() ??
          _dbHelper.getTransactions());
      final balances = <DateTime, double>{};
      final transactionsByDay = <DateTime, List<Transaction>>{};

      for (final transaction in transactions) {
        final dateKey = _normalizeDay(transaction.date);
        final signedAmount = _toSignedAmount(transaction);

        balances.update(
          dateKey,
          (currentTotal) => currentTotal + signedAmount,
          ifAbsent: () => signedAmount,
        );
        transactionsByDay.putIfAbsent(dateKey, () => <Transaction>[]).add(
              transaction,
            );
      }

      for (final dayTransactions in transactionsByDay.values) {
        dayTransactions.sort((a, b) => a.date.compareTo(b.date));
      }

      if (!mounted) {
        return;
      }

      setState(() {
        _dailyBalances
          ..clear()
          ..addAll(balances);
        _transactionsByDay
          ..clear()
          ..addAll(transactionsByDay);
        _isLoading = false;
      });
    } catch (error, stackTrace) {
      debugPrint('CalendarScreen._loadCalendarData failed: $error');
      debugPrintStack(stackTrace: stackTrace);

      if (!mounted) {
        return;
      }

      setState(() {
        _isLoading = false;
      });
    }
  }

  DateTime _normalizeDay(DateTime date) =>
      DateTime(date.year, date.month, date.day);

  double _toSignedAmount(Transaction transaction) {
    return transaction.type == 'income'
        ? transaction.amount
        : -transaction.amount;
  }

  double _balanceForDay(DateTime day) {
    return _dailyBalances[_normalizeDay(day)] ?? 0;
  }


  /// Tất cả giao dịch trong tháng của [month], sắp xếp mới nhất trước.
  List<Transaction> _transactionsForMonth(DateTime month) {
    final result = <Transaction>[];
    for (final entry in _transactionsByDay.entries) {
      if (entry.key.year == month.year && entry.key.month == month.month) {
        result.addAll(entry.value);
      }
    }
    result.sort((a, b) => b.date.compareTo(a.date));
    return result;
  }

  String _formatCompactAmount(double amount) {
    final sign = amount < 0
        ? '-'
        : amount > 0
            ? '+'
            : '';
    final formattedAmount = _amountFormatter.format(amount.abs().round());
    return '$sign$formattedAmountđ';
  }

  Color _amountColor(double amount, ColorScheme colors) {
    if (amount > 0) {
      return colors.incomeColor;
    }

    if (amount < 0) {
      return colors.expenseColor;
    }

    return colors.textTertiary;
  }

  Widget _buildDayCell(
    BuildContext context,
    DateTime day, {
    required bool isOutside,
    bool isSelected = false,
    bool isToday = false,
  }) {
    final colors = Theme.of(context).colorScheme;
    final balance = _balanceForDay(day);
    final baseAmountColor = _amountColor(balance, colors);
    final amountColor = isOutside
        ? baseAmountColor.withValues(alpha: 0.55)
        : baseAmountColor;
    final borderColor = isSelected
        ? Colors.blue.shade300
        : isToday
            ? Colors.lightBlue.shade200
            : isOutside
                ? colors.calendarOutsideBorder
                : colors.calendarNormalBorder;
    final backgroundColor = isSelected
        ? Colors.blue.withValues(alpha: 0.18)
        : isToday
            ? Colors.lightBlue.withValues(alpha: 0.1)
            : isOutside
                ? colors.calendarOutsideBg
                : colors.calendarNormalBg;
    final dayTextColor = isSelected
        ? colors.primary
        : isOutside
            ? colors.calendarOutsideText
            : colors.textPrimary;

    // Calculate Lunar Date using the vnlunar package
    final solar = vn.Solar(day);
    final lunar = vn.Lunar.fromSolar(solar);
    final String lunarText;
    if (day.day == 1) {
      // First day of solar month: show day/month of lunar calendar
      lunarText = '${lunar.day}/${lunar.month}${lunar.leapMonth == true ? 'n' : ''}';
    } else {
      // Subsequent days: show only lunar day
      lunarText = '${lunar.day}';
    }

    final baseLunarColor = isSelected
        ? colors.primary
        : colors.textSecondary;
    final lunarTextColor = isOutside
        ? baseLunarColor.withValues(alpha: 0.55)
        : baseLunarColor;
    final lunarFontWeight = day.day == 1 ? FontWeight.w700 : FontWeight.w500;

    return Container(
      margin: const EdgeInsets.all(1),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isCompact =
              constraints.maxWidth < 38 || constraints.maxHeight < 38;
          final dayFontSize = isCompact ? 12.0 : 15.0;
          final amountFontSize = isCompact ? 8.0 : 11.0;
          final lunarFontSize = isCompact ? 8.0 : 10.0;

          return Padding(
            padding: EdgeInsets.all(isCompact ? 2 : 4),
            child: Stack(
              children: [
                Align(
                  alignment: Alignment.topLeft,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.topLeft,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${day.day}',
                          style: TextStyle(
                            color: dayTextColor,
                            fontSize: dayFontSize,
                            fontWeight: FontWeight.w700,
                            height: 1,
                          ),
                        ),
                        if (!isCompact) const SizedBox(height: 2),
                        Text(
                          lunarText,
                          style: TextStyle(
                            color: lunarTextColor,
                            fontSize: lunarFontSize,
                            fontWeight: lunarFontWeight,
                            height: 1,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.bottomRight,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      _formatCompactAmount(balance),
                      maxLines: 1,
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        color: amountColor,
                        fontSize: amountFontSize,
                        fontWeight: FontWeight.w700,
                        height: 1,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  // ---------- Transaction card (no time subtitle) ----------
  Widget _buildTransactionCard(Transaction transaction) {
    final colors = Theme.of(context).colorScheme;
    final isIncome = transaction.type == 'income';
    final signedAmount = _toSignedAmount(transaction);
    final amountColor = isIncome ? colors.incomeColor : colors.expenseColor;
    final note = transaction.title.trim();

    return GestureDetector(
      onTap: () => _openEditScreen(transaction),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: colors.cardBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: amountColor.withValues(alpha: 0.18),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: amountColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                isIncome ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
                color: amountColor,
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    transaction.category,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                    ),
                  ),
                  if (note.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      note,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 12,
                        height: 1.3,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(
              _formatCompactAmount(signedAmount),
              style: TextStyle(
                color: amountColor,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Opens InputScreen pre-loaded with [transaction] for editing.
  Future<void> _openEditScreen(Transaction transaction) async {
    final controller =
        Provider.of<InputController>(context, listen: false);
    controller.loadForEdit(transaction);

    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ChangeNotifierProvider<InputController>.value(
          value: controller,
          child: const InputScreen(),
        ),
      ),
    );

    // After returning, reset and reload calendar data.
    controller.resetToCreateMode();
    await _loadCalendarData();
  }

  // ---------- Day header row ----------
  Widget _buildDayHeader(DateTime day) {
    final colors = Theme.of(context).colorScheme;
    final balance = _balanceForDay(day);
    final balanceColor = _amountColor(balance, colors);
    final dayLabel =
        '${_dayHeaderFormatter.format(day)} (${_dayOfWeekFormatter.format(day)})';

    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              dayLabel,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            _formatCompactAmount(balance),
            style: TextStyle(
              color: balanceColor,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  // ---------- Grouped transaction list ----------
  Widget _buildTransactionList() {
    final colors = Theme.of(context).colorScheme;

    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    // Collect days that belong to the focused month, sorted newest first.
    final days = _transactionsByDay.keys
        .where((d) =>
            d.year == _focusedDay.year && d.month == _focusedDay.month)
        .toList()
      ..sort((a, b) => b.compareTo(a));

    if (days.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          const SizedBox(height: 80),
          Icon(
            Icons.event_note_rounded,
            size: 40,
            color: colors.textTertiary,
          ),
          const SizedBox(height: 12),
          Center(
            child: Text(
              'Không có giao dịch trong tháng này.',
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: 14,
              ),
            ),
          ),
        ],
      );
    }

    // Build flat list of items: header + transactions per day.
    final items = <_ListItem>[];
    for (final day in days) {
      items.add(_DayHeaderItem(day));
      final txs = _transactionsByDay[day]!;
      // Within a day show newest first.
      final sorted = txs.toList()
        ..sort((a, b) => b.date.compareTo(a.date));
      for (final tx in sorted) {
        items.add(_TransactionItem(tx));
      }
    }

    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 16),
      physics: const AlwaysScrollableScrollPhysics(),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        if (item is _DayHeaderItem) {
          return _buildDayHeader(item.day);
        } else if (item is _TransactionItem) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _buildTransactionCard(item.transaction),
          );
        }
        return const SizedBox.shrink();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final rowHeight = constraints.maxWidth / 7;

                  final calendar = TableCalendar<Transaction>(
                    firstDay: DateTime.utc(2000, 1, 1),
                    lastDay: DateTime.utc(3000, 1, 1),
                    focusedDay: _focusedDay,
                    currentDay: _normalizeDay(DateTime.now()),
                    locale: 'vi_VN',
                    calendarFormat: CalendarFormat.month,
                    availableGestures: AvailableGestures.horizontalSwipe,
                    sixWeekMonthsEnforced: true,
                    rowHeight: rowHeight,
                    daysOfWeekHeight: 28,
                    headerStyle: HeaderStyle(
                      formatButtonVisible: false,
                      titleCentered: true,
                      titleTextStyle: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                      leftChevronIcon: Icon(
                        Icons.chevron_left,
                        color: colors.textPrimary,
                      ),
                      rightChevronIcon: Icon(
                        Icons.chevron_right,
                        color: colors.textPrimary,
                      ),
                    ),
                    calendarStyle: const CalendarStyle(
                      outsideDaysVisible: true,
                      isTodayHighlighted: false,
                      cellMargin: EdgeInsets.zero,
                      cellPadding: EdgeInsets.zero,
                      defaultDecoration: BoxDecoration(),
                      outsideDecoration: BoxDecoration(),
                      todayDecoration: BoxDecoration(),
                      selectedDecoration: BoxDecoration(),
                    ),
                    daysOfWeekStyle: DaysOfWeekStyle(
                      weekdayStyle: TextStyle(
                        color: colors.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                      weekendStyle: TextStyle(
                        color: Colors.red.shade300,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    calendarBuilders: CalendarBuilders<Transaction>(
                      defaultBuilder: (context, day, focusedDay) {
                        return _buildDayCell(
                          context,
                          day,
                          isOutside: day.month != focusedDay.month,
                        );
                      },
                      outsideBuilder: (context, day, focusedDay) {
                        return _buildDayCell(
                          context,
                          day,
                          isOutside: true,
                        );
                      },
                      todayBuilder: (context, day, focusedDay) {
                        return _buildDayCell(
                          context,
                          day,
                          isOutside: day.month != focusedDay.month,
                          isToday: true,
                        );
                      },
                      selectedBuilder: (context, day, focusedDay) {
                        return _buildDayCell(
                          context,
                          day,
                          isOutside: day.month != focusedDay.month,
                          isSelected: true,
                        );
                      },
                    ),
                    selectedDayPredicate: (day) {
                      return isSameDay(_selectedDay, day);
                    },
                    onDaySelected: (selectedDay, focusedDay) {
                      setState(() {
                        _selectedDay = _normalizeDay(selectedDay);
                        _focusedDay = _normalizeDay(focusedDay);
                      });
                    },
                    onPageChanged: (focusedDay) {
                      setState(() {
                        _focusedDay = _normalizeDay(focusedDay);
                      });
                    },
                  );
                  return flutter.Material(
                    type: flutter.MaterialType.transparency,
                    child: calendar,
                  );
                },
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Chi tiết tháng ${DateFormat('MM/yyyy').format(_focusedDay)}',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${_transactionsForMonth(_focusedDay).length} giao dịch',
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: _buildTransactionList(),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Helper classes for the grouped list
// ---------------------------------------------------------------------------

/// Base class for list items used in the transaction list.
abstract class _ListItem {}

/// Represents a day header in the grouped list.
class _DayHeaderItem extends _ListItem {
  _DayHeaderItem(this.day);
  final DateTime day;
}

/// Represents a transaction entry in the grouped list.
class _TransactionItem extends _ListItem {
  _TransactionItem(this.transaction);
  final Transaction transaction;
}
