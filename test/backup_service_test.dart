import 'package:flutter_test/flutter_test.dart';
import 'package:so_thu_chi/models/transaction.dart';
import 'package:so_thu_chi/services/backup_service.dart';

void main() {
  group('BackupFilter tests', () {
    test('all scope returns null bounds and correct description', () {
      final filter = BackupFilter.all();
      expect(filter.getDateBounds(), isNull);
      expect(filter.getDisplayDescription(), 'Tất cả thời gian');
    });

    test('yearRange scope calculates correct bounds and description', () {
      final filter = BackupFilter.yearRange(2024, 2026);
      final bounds = filter.getDateBounds();
      expect(bounds, isNotNull);
      expect(bounds!.start, DateTime(2024, 1, 1));
      expect(bounds.end.year, 2026);
      expect(bounds.end.month, 12);
      expect(bounds.end.day, 31);
      expect(filter.getDisplayDescription(), 'Từ năm 2024 đến 2026');

      final singleYearFilter = BackupFilter.yearRange(2025, 2025);
      expect(singleYearFilter.getDisplayDescription(), 'Năm 2025');
    });

    test('month scope calculates correct bounds and description', () {
      final filter = BackupFilter.month(2026, 2);
      final bounds = filter.getDateBounds();
      expect(bounds, isNotNull);
      expect(bounds!.start, DateTime(2026, 2, 1));
      expect(bounds.end.year, 2026);
      expect(bounds.end.month, 2);
      expect(bounds.end.day, 28); // 2026 is not leap year
      expect(filter.getDisplayDescription(), 'Tháng 02/2026');
    });

    test('customRange scope calculates correct bounds and description', () {
      final start = DateTime(2026, 5, 10);
      final end = DateTime(2026, 6, 20);
      final filter = BackupFilter.customRange(start, end);
      final bounds = filter.getDateBounds();
      expect(bounds, isNotNull);
      expect(bounds!.start, DateTime(2026, 5, 10, 0, 0, 0));
      expect(bounds.end.year, 2026);
      expect(bounds.end.month, 6);
      expect(bounds.end.day, 20);
      expect(filter.getDisplayDescription(), '10/05/2026 - 20/06/2026');
    });
  });

  group('BackupService serialization & parsing tests', () {
    final service = BackupService();

    test('generates valid JSON and parses it back accurately', () {
      final sampleTransactions = [
        Transaction(
          id: 1,
          uuid: 'abcd0000-0000-4000-8000-000000000001',
          title: 'Tiền lương',
          amount: 15000000,
          date: DateTime(2026, 4, 1, 9, 0),
          type: 'income',
          category: 'Lương',
        ),
        Transaction(
          id: 2,
          uuid: 'abcd0000-0000-4000-8000-000000000002',
          title: 'Cà phê',
          amount: 45000,
          date: DateTime(2026, 4, 2, 8, 30),
          type: 'expense',
          category: 'Ăn uống',
        ),
      ];

      final filter = BackupFilter.month(2026, 4);
      final jsonString = service.createJson(sampleTransactions, filter,
          settings: (language: 'vi', themeMode: 'dark'));

      expect(jsonString, contains('"appName": "so_thu_chi"'));
      expect(jsonString, contains('"count": 2'));
      expect(jsonString, contains('Tiền lương'));
      expect(jsonString, contains('Cà phê'));

      final payload = service.parseBackupJson(jsonString);

      expect(payload.appName, 'so_thu_chi');
      expect(payload.transactions.length, 2);
      expect(payload.transactions[0].title, 'Tiền lương');
      expect(payload.transactions[0].amount, 15000000);
      expect(payload.transactions[0].type, 'income');
      expect(payload.transactions[1].title, 'Cà phê');
      expect(payload.transactions[1].amount, 45000);
      expect(payload.transactions[1].type, 'expense');
    });

    test('parses legacy raw transaction list JSON as fallback', () {
      const rawJson = '''
      [
        {
          "id": 10,
          "title": "Mua sách",
          "amount": 120000.0,
          "date": "2026-03-15T10:00:00.000",
          "type": "expense",
          "category": "Học tập"
        }
      ]
      ''';

      final payload = service.parseBackupJson(rawJson);
      expect(payload.transactions.length, 1);
      expect(payload.transactions.first.title, 'Mua sách');
      expect(payload.transactions.first.amount, 120000);
    });
  });
}
