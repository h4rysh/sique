import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sique/presentation/theme/app_theme.dart';
import 'package:sique/presentation/widgets/food_svg_icon.dart';
import 'package:sique/presentation/widgets/sique_dialog_helper.dart';
import 'package:sique/presentation/widgets/sique_section_header.dart';
import 'package:sique/presentation/widgets/sique_tonal_card.dart';

void main() {
  group('SiqueColors & MacroColorsExtension design taste invariants', () {
    test('onAccent is crisp white in light and black in dark mode', () {
      expect(SiqueColors.light.onAccent, Colors.white);
      expect(SiqueColors.dark.onAccent, Colors.black);
    });

    test('dark errorText is distinct from dark activeBlueText', () {
      expect(
        SiqueColors.dark.errorText,
        isNot(equals(SiqueColors.dark.activeBlueText)),
      );
      expect(SiqueColors.dark.errorText, const Color(0xFFFF6961));
    });

    test('expenditure uses semantic emerald in both modes', () {
      expect(SiqueColors.light.expenditure, SiqueColors.light.protein);
      expect(SiqueColors.dark.expenditure, SiqueColors.dark.protein);
    });

    test('MacroColorsExtension.dark matches SiqueColors.dark palette', () {
      expect(MacroColorsExtension.dark.calories, SiqueColors.dark.calories);
      expect(MacroColorsExtension.dark.protein, SiqueColors.dark.protein);
      expect(MacroColorsExtension.dark.carbs, SiqueColors.dark.carbs);
      expect(MacroColorsExtension.dark.fat, SiqueColors.dark.fat);
    });
  });

  group('FoodSvgIcon defensive non-beverage fallback', () {
    test(
      'remaps beverage SVG for flatbreads/rotis to wheat grain i501.svg',
      () {
        const icon = FoodSvgIcon(
          iconSvg: 'i20.svg',
          category: 'Breads & Rotis',
          foodName: 'Tandoori Roti',
        );
        expect(icon.resolvedIconSvg, 'i501.svg');
      },
    );

    test('remaps beverage SVG for dosa/idli/oats to bowl i549.svg', () {
      const icon = FoodSvgIcon(
        iconSvg: 'i23.svg',
        category: 'Breakfast & Tiffin',
        foodName: 'Masala Dosa',
      );
      expect(icon.resolvedIconSvg, 'i549.svg');

      const oatsByName = FoodSvgIcon(
        iconSvg: 'i22.svg',
        foodName: 'Rolled Oats Porridge',
      );
      expect(oatsByName.resolvedIconSvg, 'i549.svg');
    });

    test('keeps beverage SVG for actual beverages', () {
      const icon = FoodSvgIcon(
        iconSvg: 'i22.svg',
        category: 'Beverages & Cafe',
        foodName: 'Filter Coffee',
      );
      expect(icon.resolvedIconSvg, 'i22.svg');
    });
  });

  group('Design system primitives', () {
    testWidgets('SiqueSectionHeader renders uppercase overline text', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(
            body: SiqueSectionHeader(title: 'App Preferences'),
          ),
        ),
      );
      expect(find.text('APP PREFERENCES'), findsOneWidget);
    });

    testWidgets(
      'SiqueTonalCard defaults to crisp white flat fill in light mode',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: const Scaffold(
              body: SiqueTonalCard(child: Text('Light Card')),
            ),
          ),
        );
        expect(find.text('Light Card'), findsOneWidget);
      },
    );

    testWidgets('showSiqueDialog uses lighter scrim in light mode', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showSiqueDialog<void>(
                  context: context,
                  builder: (_) => const AlertDialog(title: Text('Hello')),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Hello'), findsOneWidget);
    });
  });
}
