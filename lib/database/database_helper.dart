import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../models/transaction.dart' as mymodel;

class DatabaseHelper {
  DatabaseHelper._internal() : _path = null;
  DatabaseHelper.atPath(this._path);
  final String? _path;

  static final DatabaseHelper _instance = DatabaseHelper._internal();
  factory DatabaseHelper() => _instance;

  Future<Database>? _opening;
  static const _defaultCategory = 'Khác';

  Future<Database> get database => _opening ??= _initDatabase().catchError(
        (Object error, StackTrace stack) {
          _opening = null;
          Error.throwWithStackTrace(error, stack);
        },
      );

  Future<Database> _initDatabase() async {
    final path = _path ?? join(await getDatabasesPath(), 'money_tracker.db');
    return openDatabase(
      path,
      version: 3,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE transactions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        uuid TEXT NOT NULL UNIQUE,
        title TEXT,
        amount REAL,
        date TEXT,
        type TEXT,
        category TEXT NOT NULL DEFAULT '$_defaultCategory'
      )
    ''');
    await db.execute('''
      CREATE TABLE restore_snapshot (
        uuid TEXT PRIMARY KEY,
        payload TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE restore_metadata (
        slot INTEGER PRIMARY KEY CHECK (slot = 1),
        metadata TEXT NOT NULL
      )
    ''');
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      final hasCategory = await _hasColumn(db, 'transactions', 'category');

      if (!hasCategory) {
        await db.execute(
          "ALTER TABLE transactions ADD COLUMN category TEXT DEFAULT '$_defaultCategory'",
        );
      }

      await db.rawUpdate(
        "UPDATE transactions SET category = ? WHERE category IS NULL OR TRIM(category) = ''",
        [_defaultCategory],
      );
    }
    if (oldVersion < 3) {
      // sqflite wraps the entire upgrade in a single transaction.
      await db.execute('ALTER TABLE transactions RENAME TO transactions_v2');
      await _onCreate(db, newVersion);
      final batch = db.batch();
      for (final row in await db.query('transactions_v2')) {
        batch.insert('transactions', {
          ...row,
          'category': row['category'] ?? _defaultCategory,
          'uuid': const Uuid().v4(),
        });
      }
      await batch.commit(noResult: true);
      await db.execute('DROP TABLE transactions_v2');
    }
  }

  Future<bool> _hasColumn(
      Database db, String tableName, String columnName) async {
    final columns = await db.rawQuery('PRAGMA table_info($tableName)');
    return columns.any((column) => column['name'] == columnName);
  }

  Future<int> insertTransaction(mymodel.Transaction transaction) async {
    final db = await database;
    return db.insert('transactions', {
      ...transaction.toMap(),
      'uuid': transaction.uuid ?? const Uuid().v4(),
    });
  }

  Future<int> updateTransaction(mymodel.Transaction transaction) async {
    final db = await database;
    return db.update(
      'transactions',
      transaction.toMap()..remove('uuid'),
      where: 'id = ?',
      whereArgs: [transaction.id],
    );
  }

  Future<List<mymodel.Transaction>> getTransactions() async {
    final db = await database;
    final maps = await db.query('transactions', orderBy: 'date DESC');

    return List.generate(
      maps.length,
      (index) => mymodel.Transaction.fromMap(maps[index]),
    );
  }

  Future<int> deleteTransaction(int id) async {
    final db = await database;
    return db.delete('transactions', where: 'id = ?', whereArgs: [id]);
  }

  Future<int> clearAllTransactions() async {
    final db = await database;
    return db.delete('transactions');
  }

  Future<List<mymodel.Transaction>> getTransactionsBetween(
    DateTime start,
    DateTime end,
  ) async {
    final db = await database;
    final maps = await db.query(
      'transactions',
      where: _range,
      whereArgs: _rangeArgs(start, end),
      orderBy: 'date DESC',
    );

    return List.generate(
      maps.length,
      (index) => mymodel.Transaction.fromMap(maps[index]),
    );
  }

  static const _range = 'date >= ? AND date < ?';
  static List<String> _rangeArgs(DateTime start, DateTime end) => [
        DateTime(start.year, start.month, start.day).toIso8601String(),
        DateTime(end.year, end.month, end.day + 1).toIso8601String(),
      ];

  Future<int> countTransactions(
      ({DateTime start, DateTime end})? bounds) async {
    final db = await database;
    final rows = await db.query(
      'transactions',
      columns: ['COUNT(*)'],
      where: bounds == null ? null : _range,
      whereArgs: bounds == null ? null : _rangeArgs(bounds.start, bounds.end),
    );
    return Sqflite.firstIntValue(rows) ?? 0;
  }

  Future<List<int>> getYearsWithData() async {
    final db = await database;
    final maps = await db
        .rawQuery("SELECT DISTINCT substr(date,1,4) AS year FROM transactions");
    final currentYear = DateTime.now().year;
    if (maps.isEmpty) {
      return [currentYear];
    }

    final years = <int>{currentYear};
    for (final map in maps) {
      final year = int.tryParse(map['year'] as String? ?? '');
      if (year != null) years.add(year);
    }

    final sorted = years.toList()..sort();
    return sorted;
  }
}
