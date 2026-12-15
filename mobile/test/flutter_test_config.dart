import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// Dijalankan otomatis sebelum setiap file test. Memuat font asli aplikasi,
/// sebab font bawaan flutter_test berbentuk kotak lebar sehingga layout test
/// tidak sama dengan layout di HP (overflow palsu).
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  const families = {
    'PlusJakartaSans': ['Light', 'Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold'],
    'CormorantGaramond': ['Light', 'LightItalic', 'Regular', 'Medium'],
    'Kalam': ['Regular', 'Bold'],
  };
  for (final family in families.entries) {
    final loader = FontLoader(family.key);
    for (final style in family.value) {
      final bytes =
          File('assets/fonts/${family.key}-$style.ttf').readAsBytesSync();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  }
  await testMain();
}
