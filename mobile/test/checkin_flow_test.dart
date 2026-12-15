import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skinsight/core/theme/skin_theme.dart';
import 'package:skinsight/features/checkin/presentation/skin_checkin_page.dart';
import 'package:skinsight/features/journeys/data/skin_journey_store.dart';

final _store = SkinJourneyStore.instance;

Future<void> _openCheckin(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  // Check-in dibuka dari halaman lain, supaya bisa kembali setelah simpan.
  await tester.pumpWidget(MaterialApp(
    theme: SkinTokens.theme(),
    home: Builder(
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => const SkinCheckinPage())),
          child: const Text('buka'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('buka'));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// Pilih chip [answer] pada pertanyaan berjudul [question].
Future<void> _choose(
    WidgetTester tester, String question, String answer) async {
  final list = find.byType(Scrollable).last;
  await tester.scrollUntilVisible(find.text(question), 150, scrollable: list);
  await tester.pumpAndSettle();
  final top = tester.getBottomLeft(find.text(question)).dy;
  final chips = find.widgetWithText(ChoiceChip, answer);
  // Chip pertama di bawah judul pertanyaan adalah jawabannya.
  Finder? chip;
  for (var i = 0; i < chips.evaluate().length; i++) {
    if (tester.getTopLeft(chips.at(i)).dy >= top) {
      chip = chips.at(i);
      break;
    }
  }
  await _tap(tester, chip!);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    _store.resetForTesting();
    _store.beginNewJourney(name: 'Uji Check-in');
    _store.saveQuestionnaire(const {
      'M01': 'Ya',
      'M02': 'Rutin',
      'M03': 'Tidak',
      'M04': 'Tidak',
      'M05': 'Rutin',
      'M06': 'Tidak',
      'M07': 'Acne',
      'regimen_class': 'Acne',
      'regimen_start': '2026-09-01T00:00:00.000',
    }, photoConsent: true);
    _store.setTestingDate(DateTime(2026, 10, 1));
    _store.addPhoto(
      Uint8List(0),
      visualFindings: const ['Acne'],
      detectionCounts: const {'Acne': 12},
      modelConnected: true,
      quality: 'pass',
      modelVersion: 'uji',
    );
    _store.setTestingDate(DateTime(2026, 10, 8, 9));
  });
  tearDown(_store.resetForTesting);

  FilledButton confirm(WidgetTester tester) => tester
      .widget<FilledButton>(find.byKey(const Key('checkin-confirm')));

  testWidgets('tidak bisa dikonfirmasi sebelum kuis diisi', (tester) async {
    await _openCheckin(tester);
    expect(confirm(tester).onPressed, isNull);

    await _tap(tester, find.text('Kuis check-in'));
    await _tap(tester, find.text('Simpan jawaban kuis'));

    expect(find.text('Isi perubahan Acne terlebih dahulu.'), findsOneWidget);
    expect(_store.checkinQuizDone, isFalse);
  });

  testWidgets('check-in lengkap: kuis, peringatan iritasi, lalu tersimpan',
      (tester) async {
    await _openCheckin(tester);
    await _tap(tester, find.text('Kuis check-in'));

    await _choose(tester, 'Acne', 'Memburuk');
    await _choose(tester, 'Ada jerawat baru sejak check-in sebelumnya?', 'Ya');
    await _choose(
        tester,
        'Ada jerawat dalam/nyeri atau bekas parut yang mengkhawatirkan?',
        'Tidak');
    await _choose(tester, 'Apakah masih mengikuti perawatan sebelumnya?',
        'Berubah');
    final note =
        find.widgetWithText(TextField, 'Catatan perawatan (opsional)');
    await tester.ensureVisible(note);
    await tester.enterText(note, 'Adapalene');
    await tester.pumpAndSettle();
    await _choose(tester, 'Ada keluhan baru atau iritasi?', 'Sedang-berat');
    await _tap(tester, find.text('Simpan jawaban kuis'));

    expect(find.textContaining('perlu diperiksa tenaga kesehatan'),
        findsOneWidget);
    expect(confirm(tester).onPressed, isNotNull);
    // Peringatan menutupi tombol konfirmasi sampai hilang sendiri (4 detik).
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await _tap(tester, find.byKey(const Key('checkin-confirm')));

    expect(find.text('buka'), findsOneWidget, reason: 'kembali setelah simpan');
    final saved = _store.checkins.single;
    expect(saved.perClass, {'Acne': 'Memburuk'});
    expect(saved.followup['Acne'], {'new_lesions': 'ya', 'pain_scars': 'tidak'});
    expect(saved.treatment, 'Berubah');
    expect(saved.careNote, 'Adapalene');
    expect(saved.irritation, 'Sedang-berat');
    expect(_store.hasCheckinDue, isFalse);
    expect(_store.timeline.content('Acne', 1).notes,
        contains(contains('Perawatan baru: Adapalene, mulai 8 Oktober 2026')));
    expect(tester.takeException(), isNull);
  });
}
