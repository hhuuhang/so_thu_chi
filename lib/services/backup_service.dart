import 'dart:convert';
import 'dart:io';

import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../database/database_helper.dart';
import '../models/transaction.dart' as mymodel;

enum BackupScope {
  all,
  yearRange,
  month,
  customRange,
}

class BackupFilter {
  const BackupFilter({
    required this.scope,
    this.startYear,
    this.endYear,
    this.year,
    this.month,
    this.startDate,
    this.endDate,
  });

  final BackupScope scope;
  final int? startYear;
  final int? endYear;
  final int? year;
  final int? month;
  final DateTime? startDate;
  final DateTime? endDate;

  factory BackupFilter.all() => const BackupFilter(scope: BackupScope.all);

  factory BackupFilter.yearRange(int startYear, int endYear) => BackupFilter(
        scope: BackupScope.yearRange,
        startYear: startYear <= endYear ? startYear : endYear,
        endYear: startYear <= endYear ? endYear : startYear,
      );

  factory BackupFilter.month(int year, int month) => BackupFilter(
        scope: BackupScope.month,
        year: year,
        month: month,
      );

  factory BackupFilter.customRange(DateTime start, DateTime end) => BackupFilter(
        scope: BackupScope.customRange,
        startDate: start.isBefore(end) ? start : end,
        endDate: start.isBefore(end) ? end : start,
      );

  ({DateTime start, DateTime end})? getDateBounds() {
    switch (scope) {
      case BackupScope.all:
        return null;
      case BackupScope.yearRange:
        final sYear = startYear ?? DateTime.now().year;
        final eYear = endYear ?? DateTime.now().year;
        return (
          start: DateTime(sYear, 1, 1),
          end: DateTime(eYear, 12, 31, 23, 59, 59, 999),
        );
      case BackupScope.month:
        final y = year ?? DateTime.now().year;
        final m = month ?? DateTime.now().month;
        final daysInMonth = DateTime(y, m + 1, 0).day;
        return (
          start: DateTime(y, m, 1),
          end: DateTime(y, m, daysInMonth, 23, 59, 59, 999),
        );
      case BackupScope.customRange:
        final s = startDate ?? DateTime.now();
        final e = endDate ?? DateTime.now();
        return (
          start: DateTime(s.year, s.month, s.day, 0, 0, 0),
          end: DateTime(e.year, e.month, e.day, 23, 59, 59, 999),
        );
    }
  }

  String getDisplayDescription() {
    switch (scope) {
      case BackupScope.all:
        return 'Tất cả thời gian';
      case BackupScope.yearRange:
        if (startYear == endYear) {
          return 'Năm $startYear';
        }
        return 'Từ năm $startYear đến $endYear';
      case BackupScope.month:
        final mStr = (month ?? 1).toString().padLeft(2, '0');
        return 'Tháng $mStr/$year';
      case BackupScope.customRange:
        final df = DateFormat('dd/MM/yyyy');
        return '${df.format(startDate ?? DateTime.now())} - ${df.format(endDate ?? DateTime.now())}';
    }
  }

  Map<String, dynamic> toMap() {
    return {
      'scope': scope.name,
      'startYear': startYear,
      'endYear': endYear,
      'year': year,
      'month': month,
      'startDate': startDate?.toIso8601String(),
      'endDate': endDate?.toIso8601String(),
    };
  }
}

class BackupPayload {
  const BackupPayload({
    required this.version,
    required this.appName,
    required this.exportedAt,
    required this.scopeDescription,
    required this.transactions,
  });

  final int version;
  final String appName;
  final DateTime exportedAt;
  final String scopeDescription;
  final List<mymodel.Transaction> transactions;

  Map<String, dynamic> toMap(BackupFilter filter) {
    return {
      'version': version,
      'appName': appName,
      'exportedAt': exportedAt.toIso8601String(),
      'scopeDescription': scopeDescription,
      'filter': filter.toMap(),
      'count': transactions.length,
      'transactions': transactions.map((t) => t.toMap()).toList(),
    };
  }

  static BackupPayload fromJsonMap(Map<String, dynamic> map) {
    final rawList = map['transactions'] as List<dynamic>? ?? [];
    final txList = rawList
        .map((item) => mymodel.Transaction.fromMap(Map<String, dynamic>.from(item as Map)))
        .toList();

    DateTime expAt;
    try {
      expAt = DateTime.parse(map['exportedAt'] as String);
    } catch (_) {
      expAt = DateTime.now();
    }

    return BackupPayload(
      version: (map['version'] as num?)?.toInt() ?? 1,
      appName: (map['appName'] as String?) ?? 'so_thu_chi',
      exportedAt: expAt,
      scopeDescription: (map['scopeDescription'] as String?) ?? 'Sao lưu',
      transactions: txList,
    );
  }
}

class BackupService {
  BackupService({DatabaseHelper? dbHelper})
      : _dbHelper = dbHelper ?? DatabaseHelper();

  final DatabaseHelper _dbHelper;

  Future<List<mymodel.Transaction>> getFilteredTransactions(BackupFilter filter) async {
    final bounds = filter.getDateBounds();
    if (bounds == null) {
      return _dbHelper.getTransactions();
    }
    return _dbHelper.getTransactionsBetween(bounds.start, bounds.end);
  }

  String createJson(List<mymodel.Transaction> transactions, BackupFilter filter) {
    final payload = BackupPayload(
      version: 1,
      appName: 'so_thu_chi',
      exportedAt: DateTime.now(),
      scopeDescription: filter.getDisplayDescription(),
      transactions: transactions,
    );

    return const JsonEncoder.withIndent('  ').convert(payload.toMap(filter));
  }

  Future<File> writeBackupToFile(String jsonContent, BackupFilter filter) async {
    final tempDir = await getTemporaryDirectory();
    final nowStr = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
    final fileName = 'so_thu_chi_backup_$nowStr.json';
    final filePath = p.join(tempDir.path, fileName);

    final file = File(filePath);
    return file.writeAsString(jsonContent, flush: true);
  }

  Future<void> shareBackupFile(File file, {String? description}) async {
    final xFile = XFile(file.path, mimeType: 'application/json');
    await SharePlus.instance.share(
      ShareParams(
        files: [xFile],
        text: description ?? 'Bản sao lưu dữ liệu Sổ Thu Chi',
        subject: 'Sao lưu Sổ Thu Chi',
      ),
    );
  }

  BackupPayload parseBackupJson(String jsonString) {
    final dynamic decoded = jsonDecode(jsonString);
    if (decoded is! Map<String, dynamic>) {
      // If someone exported a raw list of transactions
      if (decoded is List) {
        final txList = decoded
            .map((item) =>
                mymodel.Transaction.fromMap(Map<String, dynamic>.from(item as Map)))
            .toList();
        return BackupPayload(
          version: 1,
          appName: 'so_thu_chi',
          exportedAt: DateTime.now(),
          scopeDescription: 'Tất cả',
          transactions: txList,
        );
      }
      throw const FormatException('Định dạng file sao lưu không hợp lệ.');
    }

    return BackupPayload.fromJsonMap(decoded);
  }

  Future<({int inserted, int skipped, int total})> restorePayload(
    BackupPayload payload, {
    required bool replaceAll,
  }) async {
    return _dbHelper.insertTransactionsBatch(
      payload.transactions,
      replaceAll: replaceAll,
    );
  }
}
