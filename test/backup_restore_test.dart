import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:so_thu_chi/database/database_helper.dart';
import 'package:so_thu_chi/models/transaction.dart';
import 'package:so_thu_chi/services/backup_service.dart';
import 'package:so_thu_chi/services/backup_cipher.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' hide Transaction;

const prefs = (language: 'vi', themeMode: 'dark');
const uuid = '00000000-0000-4000-8000-000000000001';
final coffee = Transaction(
    title: 'Cà phê',
    amount: 30000,
    date: DateTime(2026, 1, 12),
    type: 'expense',
    category: 'Ăn uống');
final salary = Transaction(
    uuid: uuid,
    title: 'Lương',
    amount: 100000,
    date: DateTime(2026, 1, 12),
    type: 'income',
    category: 'Lương');

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  late DatabaseHelper helper;
  late BackupService service;
  late Directory temp;
  late String path;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('stc_test');
    path = '${temp.path}/test.db';
    helper = DatabaseHelper.atPath(path);
    service = BackupService(dbHelper: helper);
  });
  tearDown(() async {
    await (await helper.database).close();
    await temp.delete(recursive: true);
  });
  BackupPayload payload(List<Transaction> items, {BackupFilter? filter}) =>
      service.parseBackupJson(service
          .createJson(items, filter ?? BackupFilter.all(), settings: prefs));
  Future<RestoreResult> restore(BackupPayload data, {bool replace = false}) =>
      service.restorePayload(data, replaceAll: replace, currentSettings: prefs);
  for (final version in [1, 2]) {
    test('v$version migration preserves ids, values and separate UUIDs',
        () async {
      final old =
          await openDatabase(path, version: version, onCreate: (db, _) async {
        await db.execute(
            'CREATE TABLE transactions (id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT, amount REAL, date TEXT, type TEXT ${version == 2 ? ", category TEXT" : ""})');
      });
      for (final id in [5, 7]) {
        final row = coffee.toMap()..['id'] = id;
        if (version == 1) row.remove('category');
        await old.insert('transactions', row);
      }
      await old.close();
      final rows = await helper.getTransactions();
      expect(rows.map((tx) => tx.id), unorderedEquals([5, 7]));
      expect(rows.map((tx) => tx.uuid).toSet(), hasLength(2));
      expect(rows.first.category, version == 1 ? 'Khác' : 'Ăn uống');
      expect(rows.first.amount, 30000);
      await helper.updateTransaction(rows.first.copyWith(title: 'edit'));
      expect(
          (await helper.getTransactions())
              .singleWhere((t) => t.title == 'edit')
              .uuid,
          rows.first.uuid);
      expect(await helper.insertTransaction(coffee), greaterThan(7));
    });
  }

  test(
      'v2 preserves identical rows, repeated merge skips, conflicts keep local',
      () async {
    await helper.insertTransaction(coffee);
    await helper.insertTransaction(coffee);
    final data = payload(await helper.getTransactions());
    await helper.clearAllTransactions();
    expect((await restore(data)).inserted, 2);
    expect((await restore(data)).skipped, 2);
    final row = (await helper.getTransactions()).first;
    await helper.updateTransaction(row.copyWith(amount: 20000));
    final result = await restore(data);
    expect(result.conflicts, 1);
    expect(result.totals.expense, 50000);
    expect(result.totals.count, 2);
  });

  test('legacy raw list and v1 merge use occurrence counts', () async {
    final list = [coffee.toMap(), coffee.toMap()];
    final raw = service.parseBackupJson(jsonEncode(list));
    expect(raw.canReplace, isFalse);
    await helper.insertTransaction(coffee);
    expect((await restore(raw)).inserted, 1);
    final map = {
      'version': 1,
      'appName': 'so_thu_chi',
      'filter': BackupFilter.all().toMap(),
      'exportedAt': DateTime.now().toIso8601String(),
      'count': 2,
      'transactions': list
    };
    final data = service.parseBackupJson(jsonEncode(map));
    expect((await restore(data)).skipped, 2);
    expect((await restore(data, replace: true)).inserted, 2);
    await expectLater(restore(raw, replace: true), throwsFormatException);
  });

  test('invalid metadata, rows, duplicates and empty files rejected', () {
    final map = jsonDecode(
            service.createJson([salary], BackupFilter.all(), settings: prefs))
        as Map;
    for (final bad in [
      '{}',
      '[]',
      '{',
      'null',
      '{"transactions":[]}',
      for (final patch in [
        {'appName': 'wrong'},
        {'version': 3},
        {'count': 0},
        {'exportedAt': 'bad'},
        {
          'filter': {'scope': 'other'}
        },
        {
          'count': 2,
          'transactions': [salary.toMap(), salary.toMap()]
        },
        for (final row in [
          {'uuid': 'bad'},
          {'date': '2026-02-31'},
          {'amount': 0},
          {'amount': null},
          {'type': 'bad'}
        ])
          {
            'transactions': [
              {...salary.toMap(), ...row}
            ]
          },
      ])
        jsonEncode({...map, ...patch})
    ]) {
      expect(() => service.parseBackupJson(bad), throwsFormatException,
          reason: bad);
    }
  });

  test('partial blocked, full replacement creates reusable restore point',
      () async {
    await helper.insertTransaction(coffee);
    final before = (await helper.getTransactions()).single;
    final partial = payload([salary], filter: BackupFilter.month(2026, 1));
    await expectLater(restore(partial, replace: true), throwsFormatException);
    expect(await service.previousBackup(), isNull);
    final after = await restore(payload([salary]), replace: true);
    expect(after.totals.balance, 100000);
    final previous = (await service.previousBackup())!;
    expect(previous.transactions.single.uuid, before.uuid);
    expect(previous.settings, prefs);
    expect((await restore(previous, replace: true)).totals.balance, -30000);
    expect((await service.previousBackup())!.transactions.single.uuid, uuid);
  });

  test('failed insert rolls back deletion and snapshot', () async {
    await helper.insertTransaction(coffee);
    final db = await helper.database;
    await db.execute(
        "CREATE TRIGGER reject BEFORE INSERT ON transactions BEGIN SELECT RAISE(ABORT, 'fail'); END");
    await expectLater(restore(payload([salary]), replace: true),
        throwsA(isA<DatabaseException>()));
    expect((await helper.getTransactions()).single.title, coffee.title);
    expect(await service.previousBackup(), isNull);
  });

  test('count and export include the last microsecond of the date range',
      () async {
    await helper.insertTransaction(
        coffee.copyWith(date: DateTime(2024, 2, 29, 23, 59, 59, 999, 999)));
    await helper.insertTransaction(coffee.copyWith(date: DateTime(2024, 3, 1)));
    final filter = BackupFilter.month(2024, 2);
    expect(await helper.countTransactions(null), 2);
    expect(await helper.countTransactions(filter.getDateBounds()), 1);
    expect((await service.getFilteredTransactions(filter)).single.date.day, 29);
    expect(await helper.getYearsWithData(), contains(2024));
  });

  test(
      'rollback preserves the prior recovery point if a write is silently dropped',
      () async {
    await helper.insertTransaction(coffee);
    await restore(payload([salary]), replace: true);
    final previous = (await service.previousBackup())!;
    final db = await helper.database;
    await db.execute(
        "CREATE TRIGGER skip BEFORE INSERT ON transactions BEGIN SELECT RAISE(IGNORE); END");
    await expectLater(restore(previous, replace: true), throwsStateError);
    expect((await helper.getTransactions()).single.uuid, uuid);
    expect((await service.previousBackup())!.transactions.single.uuid,
        previous.transactions.single.uuid);
  });

  test('file import refuses plaintext v2 and export refuses short passwords',
      () async {
    final json =
        service.createJson([salary], BackupFilter.all(), settings: prefs);
    await expectLater(service.readFile(Uint8List.fromList(utf8.encode(json))),
        throwsFormatException);
    await expectLater(BackupCipher.seal(json, 'short'), throwsFormatException);
  });

  test('encrypted file round trip, authentication and legacy import', () async {
    await helper.insertTransaction(salary);
    const password = 'Mật khẩu thử nghiệm!';
    final bytes = await service.exportFile(BackupFilter.all(), prefs, password);
    expect(BackupCipher.isEncrypted(bytes), isTrue);
    final data = await service.readFile(bytes, password: password);
    expect(data.settings, prefs);
    expect(data.transactions.single.uuid, uuid);
    expect(data.totals.income, 100000);
    await expectLater(service.readFile(bytes, password: 'wrong password'),
        throwsFormatException);
    bytes[bytes.length - 1] ^= 1;
    await expectLater(
        service.readFile(bytes, password: password), throwsFormatException);
    final legacy =
        Uint8List.fromList(utf8.encode(jsonEncode([coffee.toMap()])));
    expect((await service.readFile(legacy)).version, 1);
  }, timeout: const Timeout(Duration(minutes: 2)));
}
