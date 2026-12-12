import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:so_thu_chi/screens/setting_screen/backup_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
  });

  testWidgets('new backup needs matching passwords before continuing',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    String? result;
    await tester.pumpWidget(EasyLocalization(
      supportedLocales: const [Locale('vi'), Locale('en')],
      startLocale: const Locale('vi'),
      path: 'assets/translations',
      child: Builder(
          builder: (context) => MaterialApp(
                localizationsDelegates: [
                  ...GlobalMaterialLocalizations.delegates,
                  ...context.localizationDelegates
                ],
                locale: context.locale,
                supportedLocales: context.supportedLocales,
                home: Scaffold(
                    body: Builder(
                        builder: (context) => TextButton(
                              onPressed: () async {
                                result = await PasswordDialog.ask(context,
                                    creating: true);
                              },
                              child: const Text('Open'),
                            ))),
              )),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    expect(tester.widget<TextField>(fields.first).obscureText, isTrue);
    await tester.enterText(fields.first, 'short');
    await tester.tap(find.text('Tiếp tục'));
    await tester.pumpAndSettle();
    expect(find.text('Mật khẩu cần ít nhất 10 ký tự.'), findsOneWidget);
    await tester.enterText(fields.first, 'secret password');
    await tester.tap(find.text('Tiếp tục'));
    await tester.pumpAndSettle();
    expect(find.text('Hai mật khẩu chưa khớp.'), findsOneWidget);
    expect(result, isNull);
    await tester.enterText(fields.last, 'secret password');
    await tester.tap(find.text('Tiếp tục'));
    await tester.pumpAndSettle();
    expect(result, 'secret password');
  });
}
