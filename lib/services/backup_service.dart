import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import 'backup_cipher.dart';

import '../database/database_helper.dart';
import '../models/transaction.dart';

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

  factory BackupFilter.customRange(DateTime start, DateTime end) =>
      BackupFilter(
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

typedef BackupSettings = ({String language, String themeMode});

class BackupTotals {
  final int count;
  final double income;
  final double expense;
  double get balance => income - expense;

  const BackupTotals(this.count, this.income, this.expense);

  factory BackupTotals.of(Iterable<Transaction> items) {
    double income = 0, expense = 0;
    for (final tx in items) {
      if (tx.type == 'income') {
        income += tx.amount;
      } else {
        expense += tx.amount;
      }
    }
    if (!income.isFinite || !expense.isFinite) {
      throw const FormatException('backupInvalid');
    }
    return BackupTotals(items.length, income, expense);
  }
}

class BackupPayload {
  final int version;
  final DateTime? exportedAt;
  final BackupFilter? filter;
  final List<Transaction> transactions;
  final BackupSettings? settings;
  final BackupTotals totals;
  String get appName => 'so_thu_chi';
  bool get canReplace =>
      filter?.scope == BackupScope.all && transactions.isNotEmpty;

  BackupPayload._(this.version, this.exportedAt, this.filter,
      List<Transaction> items, this.settings)
      : transactions = List.unmodifiable(items),
        totals = BackupTotals.of(items);
}

typedef RestoreResult = ({
  int inserted,
  int skipped,
  int conflicts,
  BackupTotals totals
});

class BackupService {
  BackupService({DatabaseHelper? dbHelper})
      : _dbHelper = dbHelper ?? DatabaseHelper();

  final DatabaseHelper _dbHelper;
  static const _uuid = Uuid();
  static final _uuidPattern = RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');

  Future<List<Transaction>> getFilteredTransactions(BackupFilter filter) async {
    final bounds = filter.getDateBounds();
    if (bounds == null) return _dbHelper.getTransactions();
    return _dbHelper.getTransactionsBetween(bounds.start, bounds.end);
  }

  static Map<String, dynamic> _metadata(
          BackupFilter filter, int count, BackupSettings settings) =>
      {
        'version': 2,
        'appName': 'so_thu_chi',
        'backupId': _uuid.v4(),
        'exportedAt': DateTime.now().toUtc().toIso8601String(),
        'filter': filter.toMap(),
        'count': count,
        'settings': {
          'language': settings.language,
          'themeMode': settings.themeMode
        },
      };

  String createJson(List<Transaction> items, BackupFilter filter,
      {required BackupSettings settings}) {
    final map = {
      ..._metadata(filter, items.length, settings),
      'transactions': items.map((tx) => tx.toMap()).toList(),
    };
    _parse(map);
    return const JsonEncoder.withIndent('  ').convert(map);
  }

  Future<Uint8List> exportFile(
      BackupFilter filter, BackupSettings settings, String password) async {
    final items = await getFilteredTransactions(filter);
    if (items.isEmpty) throw const FormatException('backupEmpty');
    final json = await Isolate.run(
        () => BackupService().createJson(items, filter, settings: settings));
    return BackupCipher.seal(json, password);
  }

  Future<BackupPayload> readFile(Uint8List bytes, {String? password}) async {
    if (bytes.length > BackupCipher.maxBytes) {
      throw const FormatException('backupTooLarge');
    }
    final encrypted = BackupCipher.isEncrypted(bytes);
    final json = encrypted
        ? await BackupCipher.open(bytes, password ?? '')
        : utf8.decode(bytes);
    final payload =
        await Isolate.run(() => BackupService().parseBackupJson(json));
    _require(encrypted == (payload.version == 2));
    return payload;
  }

  BackupPayload parseBackupJson(String json) {
    try {
      return _parse(jsonDecode(json));
    } on FormatException catch (e) {
      if (e.message == 'backupVersion' || e.message == 'backupEmpty') rethrow;
      throw const FormatException('backupInvalid');
    } on TypeError {
      throw const FormatException('backupInvalid');
    } on ArgumentError {
      throw const FormatException('backupInvalid');
    }
  }

  static void _require(bool value) {
    if (!value) throw const FormatException('backupInvalid');
  }

  static DateTime _date(dynamic raw) {
    final date = DateTime.parse(raw as String);
    // DateTime.parse alone normalizes impossible dates such as February 31.
    _require(date.toIso8601String() == raw ||
        date.toIso8601String().replaceFirst('.000', '') == raw ||
        (raw.length == 10 && date.toIso8601String().startsWith(raw)));
    return date;
  }

  static BackupFilter _filter(Map<String, dynamic> map) {
    switch (map['scope']) {
      case 'all':
        _require([
          'year',
          'month',
          'startYear',
          'endYear',
          'startDate',
          'endDate'
        ].every((key) => map[key] == null));
        return BackupFilter.all();
      case 'yearRange':
        final first = map['startYear'] as int, last = map['endYear'] as int;
        _require(first > 0 && last >= first && last <= 9999);
        return BackupFilter.yearRange(first, last);
      case 'month':
        final year = map['year'] as int, month = map['month'] as int;
        _require(year > 0 && year <= 9999 && month >= 1 && month <= 12);
        return BackupFilter.month(year, month);
      case 'customRange':
        final start = _date(map['startDate']), end = _date(map['endDate']);
        _require(!end.isBefore(start));
        return BackupFilter.customRange(start, end);
      default:
        throw const FormatException('backupInvalid');
    }
  }

  static BackupPayload _parse(dynamic raw) {
    final bare = raw is List;
    final map = bare
        ? <String, dynamic>{'transactions': raw}
        : raw as Map<String, dynamic>;
    final version = bare ? 1 : map['version'] as int;
    if (version != 1 && version != 2) {
      throw const FormatException('backupVersion');
    }
    final list = map['transactions'] as List;
    if (list.isEmpty) throw const FormatException('backupEmpty');
    if (!bare) {
      _require(map['appName'] == 'so_thu_chi' &&
          map['count'] is int &&
          map['count'] == list.length);
    }
    final exportedAt = bare ? null : _date(map['exportedAt']);
    final filter = bare ? null : _filter(map['filter'] as Map<String, dynamic>);
    final bounds = filter?.getDateBounds();
    BackupSettings? settings;
    if (version == 2) {
      _require(_uuidPattern.hasMatch(map['backupId'] as String));
      final prefs = map['settings'] as Map<String, dynamic>;
      _require(['vi', 'en'].contains(prefs['language']) &&
          ['light', 'dark', 'system'].contains(prefs['themeMode']));
      settings = (
        language: prefs['language'] as String,
        themeMode: prefs['themeMode'] as String
      );
    }
    final ids = <String>{};
    final items = <Transaction>[];
    for (final item in list) {
      final row = item as Map<String, dynamic>;
      final amount = row['amount'] as num;
      _require(amount > 0 &&
          amount.isFinite &&
          ['income', 'expense'].contains(row['type']) &&
          (row['title'] is String || (version == 1 && row['title'] == null)));
      final date = _date(row['date']);
      if (bounds != null) {
        final day = DateTime(date.year, date.month, date.day);
        _require(!day.isBefore(bounds.start) && !day.isAfter(bounds.end));
      }
      if (version == 2) {
        final uuid = row['uuid'] as String;
        _require(_uuidPattern.hasMatch(uuid) &&
            ids.add(uuid) &&
            (row['category'] as String).trim().isNotEmpty);
      } else {
        _require(row['uuid'] == null);
      }
      items.add(Transaction.fromMap(row));
    }
    return BackupPayload._(version, exportedAt, filter, items, settings);
  }

  Future<BackupPayload?> previousBackup() async {
    final db = await _dbHelper.database;
    return db.transaction((txn) async {
      final meta = await txn.query('restore_metadata');
      if (meta.isEmpty) return null;
      final map =
          jsonDecode(meta.single['metadata'] as String) as Map<String, dynamic>;
      map['transactions'] = (await txn.query('restore_snapshot'))
          .map((row) => jsonDecode(row['payload'] as String))
          .toList();
      return _parse(map);
    });
  }

  static Object _content(Transaction tx) =>
      (tx.title, tx.amount, tx.date.toIso8601String(), tx.type, tx.category);

  Future<RestoreResult> restorePayload(
    BackupPayload payload, {
    required bool replaceAll,
    required BackupSettings currentSettings,
  }) async {
    _require(
        payload.transactions.isNotEmpty && (!replaceAll || payload.canReplace));
    final db = await _dbHelper.database;
    return db.transaction((txn) async {
      final existing =
          (await txn.query('transactions')).map(Transaction.fromMap).toList();
      if (replaceAll && existing.isNotEmpty) {
        final meta =
            _metadata(BackupFilter.all(), existing.length, currentSettings);
        // Fail before deletion if this snapshot could not itself be restored.
        _parse({
          ...meta,
          'transactions': existing.map((tx) => tx.toMap()).toList()
        });
        await txn.delete('restore_metadata');
        await txn.delete('restore_snapshot');
        await txn.insert(
            'restore_metadata', {'slot': 1, 'metadata': jsonEncode(meta)});
        final snapshot = txn.batch();
        for (final tx in existing) {
          snapshot.insert('restore_snapshot',
              {'uuid': tx.uuid, 'payload': jsonEncode(tx.toMap())});
        }
        await snapshot.commit(noResult: true);
        await txn.delete('transactions');
      }

      final expected = <String, Object>{};
      // Legacy files lack UUIDs. Match each existing occurrence at most once.
      final occurrences = <Object, int>{};
      if (!replaceAll) {
        for (final tx in existing) {
          final key = _content(tx);
          expected[tx.uuid!] = key;
          if (payload.version == 1) {
            occurrences[key] = (occurrences[key] ?? 0) + 1;
          }
        }
      }
      int inserted = 0, skipped = 0, conflicts = 0;
      final batch = txn.batch();
      for (final tx in payload.transactions) {
        final key = _content(tx);
        if (tx.uuid == null && (occurrences[key] ?? 0) > 0) {
          occurrences[key] = occurrences[key]! - 1;
          skipped++;
          continue;
        }
        final uuid = tx.uuid ?? _uuid.v4();
        if (expected.containsKey(uuid)) {
          if (expected[uuid] == key) {
            skipped++;
          } else {
            conflicts++;
          }
          continue;
        }
        expected[uuid] = key;
        batch.insert(
            'transactions', {...(tx.toMap()..remove('id')), 'uuid': uuid});
        inserted++;
      }
      await batch.commit(noResult: true);
      final saved =
          (await txn.query('transactions')).map(Transaction.fromMap).toList();
      if (saved.length != expected.length ||
          saved.any((tx) => expected[tx.uuid] != _content(tx))) {
        throw StateError('Restore verification failed');
      }
      return (
        inserted: inserted,
        skipped: skipped,
        conflicts: conflicts,
        totals: BackupTotals.of(saved)
      );
    });
  }
}
