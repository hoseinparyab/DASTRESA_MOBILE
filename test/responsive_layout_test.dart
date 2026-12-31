import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:dastresa_mobile/app/providers.dart';
import 'package:dastresa_mobile/app/theme/app_theme.dart';
import 'package:dastresa_mobile/core/models/app_settings.dart';
import 'package:dastresa_mobile/core/widgets/adaptive_content.dart';
import 'package:dastresa_mobile/features/home/app_shell.dart';
import 'package:dastresa_mobile/features/home/home_screen.dart';
import 'package:dastresa_mobile/features/pdf_reader/reflow_view.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _localizedApp(Widget home, {double textScale = 1}) {
  return MaterialApp(
    locale: const Locale('fa'),
    supportedLocales: const [Locale('fa'), Locale('en')],
    localizationsDelegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    theme: buildAppTheme(ReaderThemeId.light),
    builder: (context, child) {
      final media = MediaQuery.of(context);
      return MediaQuery(
        data: media.copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      );
    },
    home: home,
  );
}

Future<void> _pumpShell(
  WidgetTester tester, {
  required Size size,
  double textScale = 1,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);

  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();

  await tester.pumpWidget(
    ProviderScope(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      child: _localizedApp(const AppShell(), textScale: textScale),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('Adaptive AppShell', () {
    testWidgets('uses bottom NavigationBar on compact phones', (tester) async {
      await _pumpShell(tester, size: const Size(360, 800));

      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
      expect(find.byType(NavigationDrawer), findsNothing);
      expect(find.byType(HomeScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'stacks header actions cleanly on narrow phones and large text',
      (tester) async {
        await _pumpShell(tester, size: const Size(320, 720), textScale: 1.5);

        expect(find.byType(NavigationBar), findsOneWidget);
        expect(find.byKey(const ValueKey('home_header_title')), findsOneWidget);
        expect(find.text('باز کردن PDF'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(find.byIcon(Icons.menu_rounded).first);
        await tester.pumpAndSettle();

        expect(find.byType(NavigationDrawer), findsOneWidget);
        expect(find.text('ذره‌بین متن'), findsOneWidget);
        final drawerScrollable = find
            .descendant(
              of: find.byType(NavigationDrawer),
              matching: find.byType(Scrollable),
            )
            .first;
        await tester.scrollUntilVisible(
          find.text('بدون حساب، بدون تبلیغ، بدون ردیابی'),
          120,
          scrollable: drawerScrollable,
        );
        expect(find.text('بدون حساب، بدون تبلیغ، بدون ردیابی'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'shows persistent sidebar and AdaptiveContent on medium windows',
      (tester) async {
        await _pumpShell(tester, size: const Size(700, 900));

        expect(find.byType(NavigationBar), findsNothing);
        expect(find.byType(AdaptiveContent), findsOneWidget);
        expect(find.text('خانه'), findsNWidgets(2));
        expect(find.byKey(const ValueKey('home_header_title')), findsOneWidget);
        expect(find.text('کتابخانه'), findsOneWidget);
        expect(find.text('گزیده‌ها'), findsOneWidget);
        expect(find.text('تنظیمات'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'opens modal NavigationDrawer from sidebar on expanded windows',
      (tester) async {
        await _pumpShell(tester, size: const Size(1000, 900));

        expect(find.byType(NavigationBar), findsNothing);
        expect(find.byType(AdaptiveContent), findsOneWidget);
        expect(find.byType(NavigationDrawer), findsNothing);

        await tester.tap(find.byIcon(Icons.menu_rounded).first);
        await tester.pumpAndSettle();

        expect(find.byType(NavigationDrawer), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('centers and caps content width on ultra-wide windows', (
      tester,
    ) async {
      await _pumpShell(tester, size: const Size(1900, 1000));

      expect(find.byType(AdaptiveContent), findsOneWidget);
      final homeSize = tester.getSize(find.byType(HomeScreen));
      expect(homeSize.width, kContentMaxWidth);
      expect(tester.takeException(), isNull);
    });
  });

  group('ReflowView', () {
    testWidgets('caps and centers reading width on wide windows', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1400, 900);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _localizedApp(
          Scaffold(
            body: ReflowView(
              text:
                  'متن آزمایشی برای بررسی عرض خطوط در حالت مطالعه متمرکز. '
                  'این پاراگراف باید در پنجره‌های عریض بیش از حد کشیده نشود.',
              settings: const AppSettings(),
              palette: ReaderPalette.of(ReaderThemeId.dark),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final listSize = tester.getSize(find.byType(ListView));
      expect(listSize.width, lessThanOrEqualTo(kReadingMaxWidth));
      expect(tester.getCenter(find.byType(ListView)).dx, closeTo(700, 1));
      expect(tester.takeException(), isNull);
    });
  });
}
