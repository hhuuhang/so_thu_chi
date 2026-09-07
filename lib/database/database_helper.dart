import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

import '../models/transaction.dart' as mymodel;

class DatabaseHelper {
  DatabaseHelper._internal();

  static final DatabaseHelper _instance = DatabaseHelper._internal();
  factory DatabaseHelper() => _instance;

  static Database? _database;
  static const _defaultCategory = 'Khác';

  Future<Database> get database async {
    if (_database != null) {
      return _database!;
    }

    _database = await _initDatabase();
    return _database!;
  }

  Future<Database> _initDatabase() async {
    final path = join(await getDatabasesPath(), 'money_tracker.db');

    return openDatabase(
      path,
      version: 2,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE transactions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title TEXT,
        amount REAL,
        date TEXT,
        type TEXT,
        category TEXT NOT NULL DEFAULT '$_defaultCategory'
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
  }

  Future<bool> _hasColumn(
      Database db, String tableName, String columnName) async {
    final columns = await db.rawQuery('PRAGMA table_info($tableName)');
    return columns.any((column) => column['name'] == columnName);
  }

  Future<int> insertTransaction(mymodel.Transaction transaction) async {
    final db = await database;
    return db.insert('transactions', transaction.toMap());
  }

  Future<int> updateTransaction(mymodel.Transaction transaction) async {
    final db = await database;
    return db.update(
      'transactions',
      transaction.toMap(),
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
    final startIso = DateTime(start.year, start.month, start.day, 0, 0, 0)
        .toIso8601String();
    final endIso = DateTime(end.year, end.month, end.day, 23, 59, 59, 999)
        .toIso8601String();

    final maps = await db.query(
      'transactions',
      where: 'date >= ? AND date <= ?',
      whereArgs: [startIso, endIso],
      orderBy: 'date DESC',
    );

    return List.generate(
      maps.length,
      (index) => mymodel.Transaction.fromMap(maps[index]),
    );
  }

  Future<List<int>> getYearsWithData() async {
    final db = await database;
    final maps = await db.query('transactions', columns: ['date']);
    final currentYear = DateTime.now().year;
    if (maps.isEmpty) {
      return [currentYear];
    }

    final years = <int>{currentYear};
    for (final map in maps) {
      final dateStr = map['date'] as String?;
      if (dateStr != null) {
        final parsed = DateTime.tryParse(dateStr);
        if (parsed != null) {
          years.add(parsed.year);
        }
      }
    }

    final sorted = years.toList()..sort();
    return sorted;
  }

  Future<({int inserted, int skipped, int total})> insertTransactionsBatch(
    List<mymodel.Transaction> transactions, {
    bool replaceAll = false,
  }) async {
    final db = await database;

    return await db.transaction((txn) async {
      if (replaceAll) {
        await txn.delete('transactions');
      }

      final existingSignatures = <String>{};
      if (!replaceAll) {
        final existing = await txn.query('transactions');
        for (final map in existing) {
          final tx = mymodel.Transaction.fromMap(map);
          existingSignatures.add(_signature(tx));
        }
      }

      int inserted = 0;
      int skipped = 0;
      final batch = txn.batch();

      for (final tx in transactions) {
        final sig = _signature(tx);
        if (!replaceAll && existingSignatures.contains(sig)) {
          skipped++;
          continue;
        }

        existingSignatures.add(sig);
        batch.insert('transactions', {
          'title': tx.title,
          'amount': tx.amount,
          'date': tx.date.toIso8601String(),
          'type': tx.type,
          'category': tx.category,
        });
        inserted++;
      }

      await batch.commit(noResult: true);
      return (
        inserted: inserted,
        skipped: skipped,
        total: transactions.length,
      );
    });
  }

  static String _signature(mymodel.Transaction tx) {
    return '${tx.title.trim()}|${tx.amount}|${tx.date.toIso8601String()}|${tx.type}|${tx.category}';
  }
}
