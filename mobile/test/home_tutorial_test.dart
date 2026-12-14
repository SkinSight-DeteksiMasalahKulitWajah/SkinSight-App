import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skinsight/features/tutorial/data/skin_tutorial_store.dart';
import 'package:skinsight/features/tutorial/presentation/home_tutorial.dart';
import 'package:skinsight/main.dart';

import 'test_helpers.dart';

const _tooltip = Key('tutorial-tooltip');
const _spotlight = Key('tutorial-spotlight');
const _next = Key('tutorial-next');
const _skip = Key('tutorial-skip');
final _bodies = [for (final s in HomeTutorialTargets().steps()) s.body];

/// Elemen nyata yang harus berada di dalam sorotan, sesuai urutan langkah.
const _stepTargets = <Key>[
  Key('open-skin-journey'), // tombol Mulai Scan
  Key('home-open-skin-journey'), // kartu laporan & check-in
  Key('open-education'),
  Key('bottom-scan'),
  Key('bottom-journey'),
  Key('bottom-profile'),
  Key('open-settings'),
];

class _ThrowingStorage implements SkinTutorialStorage {
  @override
  Future<bool?> readSeen(SkinTutorialStage stage) =>
      Future.error(StateError('no preferences'));

  @override
  Future<void> writeSeen(SkinTutorialStage stage, bool seen) =>
      Future.error(StateError('no prefs'));
}

Future<void> _openHome(WidgetTester tester,
    {Size size = const Size(390, 844)}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(const SkinSightApp());
  await tester.pumpAndSettle();
  await enterHome(tester);
  await tester.pumpAndSettle();
}

void _expectStep(WidgetTester tester, int index, Size screen) {
  expect(find.text('Langkah ${index + 1} dari ${_stepTargets.length}'),
      findsOneWidget);

  final spot = tester.getRect(find.byKey(_spotlight));
  final target = tester.getRect(find.byKey(_stepTargets[index]));
  final covers = spot.inflate(1).contains(target.topLeft) &&
      spot.inflate(1).contains(target.bottomRight);
  expect(covers, isTrue,
      reason: 'Sorotan $spot harus menutupi ${_stepTargets[index]} $target');
  // Langkah 2 menyorot seluruh kartu; tombol lain disorot dengan padding
  // kecil saja.
  if (index != 1) expect(spot.width, lessThan(target.width + 40));

  final tooltip = tester.getRect(find.byKey(_tooltip));
  final screenRect = (Offset.zero & screen).inflate(.5);
  expect(screenRect.contains(tooltip.topLeft), isTrue, reason: '$tooltip');
  expect(screenRect.contains(tooltip.bottomRight), isTrue, reason: '$tooltip');
  expect(tooltip.overlaps(target), isFalse,
      reason: 'Tooltip $tooltip menutupi elemen yang dijelaskan $target');
}

Future<void> _walkAllSteps(WidgetTester tester, Size screen) async {
  final semantics = tester.ensureSemantics();
  await tester.pump();
  for (var i = 0; i < _stepTargets.length; i++) {
    _expectStep(tester, i, screen);
    final last = i == _stepTargets.length - 1;
    expect(find.bySemanticsLabel(last ? 'Selesai' : 'Lanjut'), findsOneWidget);
    // Tombol lanjut ringkas dan berada di bawah area teks yang terlihat
    // (teks panjang menggulir di dalam area itu, tidak tertimpa tombol).
    final next = tester.getRect(find.byKey(_next));
    expect(next.width, lessThanOrEqualTo(44));
    final textArea = tester.getRect(find.descendant(
      of: find.byKey(_tooltip),
      matching: find.byType(SingleChildScrollView),
    ));
    expect(next.top, greaterThanOrEqualTo(textArea.bottom - .5));
    expect(find.text(_bodies[i]), findsOneWidget);
    expect(find.byKey(_skip), last ? findsNothing : findsOneWidget);
    await tester.tap(find.byKey(_next));
    await tester.pumpAndSettle();
  }
  expect(find.byKey(_tooltip), findsNothing);
  semantics.dispose();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MemorySkinTutorialStorage storage;

  setUp(() {
    storage = MemorySkinTutorialStorage();
    SkinTutorialStore.instance.storage = storage;
  });

  tearDown(SkinTutorialStore.instance.reset);

  testWidgets('muncul otomatis sekali dan menyorot fitur nyata sampai selesai',
      (tester) async {
    await _openHome(tester);

    expect(find.byKey(_tooltip), findsOneWidget);
    expect(find.text('Mulai scan wajah'), findsOneWidget);

    await _walkAllSteps(tester, const Size(390, 844));

    expect(storage.seen, isTrue);
    expect(find.text('Cek kondisi kulitmu hari ini'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sentuhan di belakang overlay diabaikan, Lewati menutup tutorial',
      (tester) async {
    await _openHome(tester);

    // Mengetuk tepat di tombol Mulai Scan yang sedang disorot tidak membuka
    // halaman scan/kuis.
    await tester.tapAt(
      tester.getCenter(find.byKey(const Key('open-skin-journey'))),
    );
    await tester.pumpAndSettle();
    expect(find.text('Langkah 1 dari 7'), findsOneWidget);
    expect(find.text('Cek kondisi kulitmu hari ini'), findsOneWidget);

    // Kembali dari langkah 2 ke langkah 1.
    await tester.tap(find.byKey(_next));
    await tester.pumpAndSettle();
    expect(find.text('Langkah 2 dari 7'), findsOneWidget);
    await tester.tap(find.byKey(const Key('tutorial-back')));
    await tester.pumpAndSettle();
    expect(find.text('Langkah 1 dari 7'), findsOneWidget);

    // Langkah Edukasi: mengetuk menu Edukasi tidak berpindah tab.
    await tester.tap(find.byKey(_next));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_next));
    await tester.pumpAndSettle();
    expect(find.text('Langkah 3 dari 7'), findsOneWidget);
    await tester.tapAt(
      tester.getCenter(find.byKey(const Key('open-education'))),
    );
    await tester.pumpAndSettle();
    expect(find.text('Langkah 3 dari 7'), findsOneWidget);
    expect(find.text('Cek kondisi kulitmu hari ini'), findsOneWidget);

    await tester.tap(find.byKey(_skip));
    await tester.pumpAndSettle();
    expect(find.byKey(_tooltip), findsNothing);
    expect(storage.seen, isTrue);

    // Setelah ditutup, navigasi kembali berfungsi normal.
    await tester.tap(find.byKey(const Key('bottom-profile')));
    await tester.pumpAndSettle();
    expect(find.text('Profil Saya'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tombol kembali HP menutup tutorial seperti Lewati',
      (tester) async {
    await _openHome(tester);
    expect(find.byKey(_tooltip), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.byKey(_tooltip), findsNothing);
    expect(storage.seen, isTrue);
    expect(find.text('Cek kondisi kulitmu hari ini'), findsOneWidget);
  });

  testWidgets('tidak muncul lagi bila sudah dilihat', (tester) async {
    storage.seen = true;
    await _openHome(tester);
    expect(find.byKey(_tooltip), findsNothing);
  });

  testWidgets('tidak muncul otomatis bila status tidak bisa dibaca',
      (tester) async {
    SkinTutorialStore.instance.storage = _ThrowingStorage();
    await _openHome(tester);
    expect(find.byKey(_tooltip), findsNothing);
  });

  testWidgets('bisa diulang dari tab Profil dan halaman Profil',
      (tester) async {
    storage.seen = true;
    await _openHome(tester);
    expect(find.byKey(_tooltip), findsNothing);

    // Dari tab Profil di dalam Home: kembali ke tab Home lalu tutorial mulai.
    await tester.tap(find.byKey(const Key('bottom-profile')));
    await tester.pumpAndSettle();
    final tile = find.byKey(const Key('profile-open-tutorial'));
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pumpAndSettle();
    _expectStep(tester, 0, const Size(390, 844));
    await tester.tap(find.byKey(_skip));
    await tester.pumpAndSettle();
    expect(find.byKey(_tooltip), findsNothing);

    // Dari halaman Profil terpisah (avatar di header): kembali ke Home.
    await tester.tap(find.byKey(const Key('open-profile')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('home-skin-girl')), findsNothing);
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('home-skin-girl')), findsOneWidget);
    _expectStep(tester, 0, const Size(390, 844));
    await tester.tap(find.byKey(_skip));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  for (final size in const [Size(320, 568), Size(1024, 1366)]) {
    testWidgets(
        'sorotan akurat di layar ${size.width.toInt()}x'
        '${size.height.toInt()}', (tester) async {
      await _openHome(tester, size: size);
      await _walkAllSteps(tester, size);
      expect(storage.seen, isTrue);
      expect(tester.takeException(), isNull);
    });
  }
}
