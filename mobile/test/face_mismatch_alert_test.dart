import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skinsight/features/scan/data/face_lock.dart';
import 'package:skinsight/features/scan/presentation/skin_scan_page.dart';

class _Host extends StatefulWidget {
  const _Host();
  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  String? message;
  int id = 0;
  int dismissed = 0;

  void show() => setState(() {
        message = FaceMismatchException.message;
        id++;
      });

  void hide() => setState(() => message = null);

  @override
  Widget build(BuildContext context) => MaterialApp(
        home: Scaffold(
          body: Stack(children: [
            Positioned(
              top: 12,
              left: 12,
              right: 12,
              child: FaceMismatchAlert(
                message: message,
                alertId: id,
                onDismissed: () => setState(() {
                  dismissed++;
                  message = null;
                }),
              ),
            ),
          ]),
        ),
      );
}

void main() {
  testWidgets('kartu merah meluncur masuk lalu bisa di-swipe ke atas',
      (tester) async {
    await tester.pumpWidget(const _Host());
    final host = tester.state<_HostState>(find.byType(_Host));

    // Tersembunyi: di luar layar dan tidak bisa disentuh.
    final hidden = tester.widget<AnimatedSlide>(find.byType(AnimatedSlide));
    expect(hidden.offset, const Offset(0, -1.6));

    host.show();
    await tester.pumpAndSettle();
    final shown = tester.widget<AnimatedSlide>(find.byType(AnimatedSlide));
    expect(shown.offset, Offset.zero);
    expect(find.text('Wajah tidak sama'), findsOneWidget);
    expect(find.textContaining('lepaskan dulu'), findsOneWidget);

    final card = tester.widget<Container>(
        find.byKey(const Key('face-mismatch-alert')));
    expect((card.decoration as BoxDecoration).color, const Color(0xFFC62E2E));

    await tester.fling(
        find.byKey(const Key('face-mismatch-alert')), const Offset(0, -300), 1500);
    await tester.pumpAndSettle();
    expect(host.dismissed, 1);
    expect(find.text('Wajah tidak sama'), findsNothing);
    expect(tester.takeException(), isNull);

    // Muncul lagi untuk scan berikutnya, lalu hilang sendiri dengan animasi keluar.
    host.show();
    await tester.pumpAndSettle();
    expect(find.text('Wajah tidak sama'), findsOneWidget);
    host.hide();
    await tester.pumpAndSettle();
    expect(tester.widget<AnimatedSlide>(find.byType(AnimatedSlide)).offset,
        const Offset(0, -1.6));
    expect(tester.takeException(), isNull);
  });
}
