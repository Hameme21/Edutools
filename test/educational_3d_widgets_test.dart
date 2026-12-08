import 'package:educal/widgets/educational_3d_experience.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'Educational3DBackground, OilTransitionSwitcher, PageCurlCard, and Blender3DShowcaseBanner render cleanly',
    (tester) async {
      int activeTab = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                const Positioned.fill(child: Educational3DBackground()),
                OilTransitionSwitcher(
                  child: KeyedSubtree(
                    key: ValueKey<int>(activeTab),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          const Blender3DShowcaseBanner(),
                          const SizedBox(height: 12),
                          PageCurlCard(
                            child: Card(
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Text('Tab $activeTab content'),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(Educational3DBackground), findsOneWidget);
      expect(find.byType(Blender3DShowcaseBanner), findsOneWidget);
      expect(find.text('Tab 0 content'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
