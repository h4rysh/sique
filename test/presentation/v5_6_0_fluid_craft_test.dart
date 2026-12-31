import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sique/presentation/theme/app_theme.dart';
import 'package:sique/presentation/widgets/sique_frosted_chrome.dart';
import 'package:sique/presentation/widgets/sique_page_route.dart';
import 'package:sique/presentation/widgets/sique_sheet_depth_host.dart';
import 'package:sique/presentation/widgets/sique_sheet_helper.dart';
import 'package:sique/presentation/widgets/sique_sliding_segment.dart';
import 'package:sique/presentation/widgets/sique_weight_ruler.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('v5.6.0 Fluid Craft & A11y Parity', () {
    test('AppTypography fixes tracking inversions on bodyLarge/labelLarge', () {
      expect(AppTypography.bodyLarge.letterSpacing, 0.0);
      expect(AppTypography.labelLarge.letterSpacing, 0.0);
    });

    testWidgets('SiqueFrostedChrome drops BackdropFilter under highContrast', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: const MediaQuery(
            data: MediaQueryData(highContrast: true),
            child: Scaffold(body: SiqueFrostedChrome(child: Text('Chrome'))),
          ),
        ),
      );
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.text('Chrome'), findsOneWidget);
    });

    testWidgets(
      'SiquePageRoute.spatialRise isolates its own depth host from parent',
      (tester) async {
        final rootDepth = SiqueSheetDepthController();
        addTearDown(rootDepth.dispose);

        await tester.pumpWidget(
          SiqueSheetDepthScope(
            controller: rootDepth,
            child: MaterialApp(
              theme: AppTheme.darkTheme,
              home: SiqueSheetDepthHost(
                child: Scaffold(
                  body: Builder(
                    builder: (context) => TextButton(
                      onPressed: () => Navigator.of(context).push(
                        SiquePageRoute.spatialRise<void>(
                          builder: (_) => const Scaffold(
                            body: Center(child: Text('Search Page')),
                          ),
                        ),
                      ),
                      child: const Text('Open Search'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Search'));
        await tester.pumpAndSettle();

        expect(find.text('Search Page'), findsOneWidget);
        // The underlying root controller is recessed (progress == 1.0),
        // while the Search Page itself renders inside its own fresh scope.
        expect(rootDepth.progress, closeTo(1.0, 0.001));
        final searchScope = tester.widget<SiqueSheetDepthScope>(
          find
              .ancestor(
                of: find.text('Search Page'),
                matching: find.byType(SiqueSheetDepthScope),
              )
              .first,
        );
        expect(searchScope.notifier, isNot(same(rootDepth)));
        expect(searchScope.notifier!.progress, 0.0);
      },
    );

    testWidgets('showSiqueSheet does not fire haptic by default', (
      tester,
    ) async {
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('com.h4rysh.sique/haptics'),
            (call) async {
              calls.add(call);
              return true;
            },
          );
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel('com.h4rysh.sique/haptics'),
              null,
            );
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showSiqueSheet<void>(
                  context: context,
                  builder: (_) => const SizedBox(
                    height: 120,
                    child: Center(child: Text('Sheet Body')),
                  ),
                ),
                child: const Text('Open Sheet'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Sheet'));
      await tester.pumpAndSettle();

      expect(find.text('Sheet Body'), findsOneWidget);
      expect(calls, isEmpty);
    });

    testWidgets('SiqueWeightRuler exposes a single slider semantics node', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: SiqueWeightRuler(
              value: 70.0,
              minValue: 30.0,
              maxValue: 200.0,
              unitLabel: 'kg',
              onChanged: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final sliderNodes = tester
          .widgetList<Semantics>(find.byType(Semantics))
          .where((s) => s.properties.slider == true);
      expect(sliderNodes, hasLength(1));
      handle.dispose();
    });

    testWidgets('SiqueSlidingSegment updates cleanly on horizontal fling', (
      tester,
    ) async {
      var selected = 'a';
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 240,
                child: StatefulBuilder(
                  builder: (context, setState) => SiqueSlidingSegment<String>(
                    options: const [
                      SiqueSegmentOption(value: 'a', label: 'A'),
                      SiqueSegmentOption(value: 'b', label: 'B'),
                      SiqueSegmentOption(value: 'c', label: 'C'),
                    ],
                    selected: selected,
                    onChanged: (v) => setState(() => selected = v),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.fling(
        find.byType(SiqueSlidingSegment<String>),
        const Offset(180, 0),
        900,
      );
      await tester.pumpAndSettle();
      expect(selected, isNot('a'));
    });
  });
}
