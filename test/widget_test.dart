import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';

import 'package:so_thu_chi/screens/input_screen/input_controller.dart';
import 'package:so_thu_chi/screens/input_screen/input_screen.dart';

void main() {
  testWidgets(
    'input flow renders with provider wiring',
    (WidgetTester tester) async {
      await initializeDateFormatting('vi_VN');

      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => InputController(),
          child: const MaterialApp(
            home: InputScreen(),
          ),
        ),
      );

      await tester.pump();

      expect(find.byType(InputScreen), findsOneWidget);
      expect(find.byType(TextField), findsNWidgets(2));
      expect(find.text('Danh mục'), findsOneWidget);

      final expenseTab = find
          .ancestor(
            of: find.byIcon(Icons.arrow_downward_rounded),
            matching: find.byWidgetPredicate((widget) =>
                widget is Semantics && widget.properties.selected != null),
          )
          .first;
      final incomeTab = find
          .ancestor(
            of: find.byIcon(Icons.arrow_upward_rounded),
            matching: find.byWidgetPredicate((widget) =>
                widget is Semantics && widget.properties.selected != null),
          )
          .first;
      expect(tester.widget<Semantics>(expenseTab).properties.selected, isTrue);
      expect(tester.widget<Semantics>(incomeTab).properties.selected, isFalse);

      await tester.tap(find.text('Tiền thu'));
      await tester.pump();

      expect(find.text('Khác'), findsOneWidget);
      expect(tester.widget<Semantics>(expenseTab).properties.selected, isFalse);
      expect(tester.widget<Semantics>(incomeTab).properties.selected, isTrue);
    },
  );
}
