import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skinsight/features/journeys/data/skin_journey_store.dart';
import 'package:skinsight/features/scan/presentation/skin_quiz_page.dart';
import 'package:skinsight/main.dart';

import 'test_helpers.dart';

void _useScreen(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
}

/// Ketuk jawaban di dalam kartu pertanyaan ke-[number].
Future<void> _answer(WidgetTester tester, int number, String answer) async {
  final card = find
      .ancestor(
        of: find.text('PERTANYAAN $number'),
        matching: find.byType(AnimatedContainer),
      )
      .first;
  final option = find.descendant(of: card, matching: find.text(answer));
  await tester.ensureVisible(option);
  await tester.pumpAndSettle();
  await tester.tap(option);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final store = SkinJourneyStore.instance;
  setUp(store.resetForTesting);
  tearDown(store.resetForTesting);

  testWidgets('Mulai Scan di Home membuka kuesioner awal', (tester) async {
    _useScreen(tester, const Size(390, 844));
    await tester.pumpWidget(const SkinSightApp());
    await tester.pumpAndSettle();
    await enterHome(tester);
    await tester.tap(find.text('Mulai Scan'));
    await tester.pumpAndSettle();

    expect(find.text('Kuesioner Awal'), findsOneWidget);
    expect(find.text('PERTANYAAN 1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tombol scan bawah membuka kuesioner di HP sempit',
      (tester) async {
    _useScreen(tester, const Size(320, 568));
    await tester.pumpWidget(const SkinSightApp());
    await tester.pumpAndSettle();
    await enterHome(tester);
    await tester.tap(find.byKey(const Key('bottom-scan')));
    await tester.pumpAndSettle();

    expect(find.text('Kuesioner Awal'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pertanyaan yang terlewat dicegah sebelum lanjut scan',
      (tester) async {
    _useScreen(tester, const Size(390, 844));
    store.consent = true;
    await tester.pumpWidget(
        const MaterialApp(home: SkinQuizPage(enableCamera: false)));
    await tester.pumpAndSettle();

    await _answer(tester, 1, 'Tidak');
    final submit = find.text('Lanjut ke Scan');
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await tester.pumpAndSettle();

    expect(find.text('Jawab pertanyaan 2 terlebih dahulu.'), findsOneWidget);
    expect(find.text('Kuesioner Awal'), findsOneWidget);
    expect(store.questionnaireDone, isFalse);
  });

  testWidgets('kuesioner lengkap tersimpan lalu membuka halaman scan',
      (tester) async {
    _useScreen(tester, const Size(390, 844));
    store.consent = true;
    await tester.pumpWidget(
        const MaterialApp(home: SkinQuizPage(enableCamera: false)));
    await tester.pumpAndSettle();

    const answers = {
      1: 'Tidak',
      2: 'Tidak memakai',
      3: 'Sedang-berat',
      4: 'Ya',
      5: 'Kadang',
      6: 'Tidak',
    };
    for (final entry in answers.entries) {
      await _answer(tester, entry.key, entry.value);
    }
    await _answer(tester, 7, 'Acne');
    await _answer(tester, 7, 'Redness');

    final submit = find.text('Lanjut ke Scan');
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await tester.pumpAndSettle();

    expect(find.text('Pindai Wajah'), findsOneWidget);
    expect(find.byKey(const Key('capture-selfie')), findsOneWidget);
    expect(store.answers['M03'], 'Sedang-berat');
    expect(store.answers['M07'], 'Acne|Redness');
    expect(store.questionnaireDone, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Belum yakin menghapus pilihan masalah lain', (tester) async {
    _useScreen(tester, const Size(390, 844));
    store.saveQuestionnaire(const {
      'M01': 'Tidak',
      'M02': 'Tidak memakai',
      'M03': 'Tidak',
      'M04': 'Tidak',
      'M05': 'Rutin',
      'M06': 'Tidak',
      'M07': 'Acne|PIH',
    }, photoConsent: true);
    await tester.pumpWidget(
        const MaterialApp(home: SkinQuizPage(enableCamera: false)));
    await tester.pumpAndSettle();

    await _answer(tester, 7, 'Belum yakin');
    final submit = find.text('Lanjut ke Scan');
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();
    await tester.tap(submit);
    await tester.pumpAndSettle();

    expect(store.answers['M07'], 'Belum yakin');
  });
}
