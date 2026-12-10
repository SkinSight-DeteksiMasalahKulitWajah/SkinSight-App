import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skinsight/app/skin_sight_app.dart';
import 'package:skinsight/core/settings/font_settings.dart';
import 'package:skinsight/features/settings/presentation/skin_settings_page.dart';

void main() {
  tearDown(() => SkinFontSettings.instance.selectTextSize(SkinTextSize.normal));

  testWidgets('memilih ukuran tulisan mengubah skala teks seluruh aplikasi',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    late BuildContext probe;
    await tester.pumpWidget(AnimatedBuilder(
      animation: SkinFontSettings.instance,
      builder: (context, _) => MaterialApp(
        builder: skinTextScaleBuilder,
        home: Builder(builder: (context) {
          probe = context;
          return const SkinSettingsPage();
        }),
      ),
    ));
    await tester.pumpAndSettle();

    double scale() => MediaQuery.textScalerOf(probe).scale(10) / 10;
    expect(scale(), closeTo(1.0, 1e-9));

    await tester.scrollUntilVisible(
      find.byKey(const Key('text-size-besar')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('text-size-besar')));
    await tester.pumpAndSettle();
    expect(SkinFontSettings.instance.textSize, SkinTextSize.besar);
    expect(scale(), closeTo(1.15, 1e-9));

    await tester.tap(find.byKey(const Key('text-size-kecil')));
    await tester.pumpAndSettle();
    expect(scale(), closeTo(0.9, 1e-9));

    // Ukuran terbesar tidak boleh membuat halaman Settings rusak (overflow).
    await tester.tap(find.byKey(const Key('text-size-sangatBesar')));
    await tester.pumpAndSettle();
    expect(scale(), closeTo(1.3, 1e-9));
    expect(tester.takeException(), isNull);
  });
}
