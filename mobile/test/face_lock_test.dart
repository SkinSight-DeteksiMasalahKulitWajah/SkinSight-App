import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:skinsight/features/scan/data/face_identity.dart';
import 'package:skinsight/features/scan/data/face_lock.dart';

List<double> _vector(int seed) {
  final rnd = math.Random(seed);
  return FaceIdentity.normalize(
      List<double>.generate(128, (_) => rnd.nextDouble() * 2 - 1));
}

/// Wajah "sama" = vektor dasar ditambah sedikit gangguan.
List<double> _nearby(List<double> base, int seed, double noise) {
  final rnd = math.Random(seed);
  return FaceIdentity.normalize(
      [for (final v in base) v + (rnd.nextDouble() * 2 - 1) * noise]);
}

void main() {
  final personA = _vector(1);
  final personB = _vector(2);

  test('scan pertama mendaftarkan wajah, wajah sama lolos, wajah lain ditolak',
      () async {
    final saved = <List<double>>[];
    final lock = FaceLock(
      currentUserId: () => 'akun-1',
      loadProfile: () async => {'face_embedding': null},
      saveReference: (e) async {
        saved.add(e);
        return true;
      },
    );

    await lock.verifyOrRegister(personA);
    expect(saved, isEmpty, reason: 'belum disimpan: belum didaftarkan');
    await lock.commitPending(); // hasil scan disimpan
    expect(saved, hasLength(1));
    expect(lock.hasReference, isTrue);

    await lock.verifyOrRegister(_nearby(personA, 7, 0.05)); // orang A lagi
    await expectLater(
      lock.verifyOrRegister(personB),
      throwsA(isA<FaceMismatchException>()),
    );
    expect(saved, hasLength(1), reason: 'wajah B tidak boleh menggantikan A');
  });

  test('wajah yang sudah tersimpan di akun dipakai sebagai acuan', () async {
    final lock = FaceLock(
      currentUserId: () => 'akun-1',
      loadProfile: () async => {'face_embedding': personA},
      saveReference: (_) async => fail('tidak boleh menyimpan ulang'),
    );
    await expectLater(
      lock.verifyOrRegister(personB),
      throwsA(isA<FaceMismatchException>()),
    );
    await lock.verifyOrRegister(personA);
  });

  test('ganti akun memuat ulang acuan milik akun baru', () async {
    var uid = 'akun-a';
    final profiles = {
      'akun-a': {'face_embedding': personA},
      'akun-b': {'face_embedding': personB},
    };
    final lock = FaceLock(
      currentUserId: () => uid,
      loadProfile: () async => profiles[uid],
      saveReference: (_) async => true,
    );
    await lock.verifyOrRegister(personA);
    uid = 'akun-b';
    await lock.verifyOrRegister(personB);
    await expectLater(
      lock.verifyOrRegister(personA),
      throwsA(isA<FaceMismatchException>()),
    );
  });

  test(
      'tanpa login atau profil gagal dimuat: tidak memblokir dan tidak mendaftar',
      () async {
    var saves = 0;
    final noUser = FaceLock(
      currentUserId: () => null,
      loadProfile: () async => fail('tidak perlu memuat profil'),
      saveReference: (_) async => true,
    );
    await noUser.verifyOrRegister(personB);

    final offline = FaceLock(
      currentUserId: () => 'akun-1',
      loadProfile: () async => null,
      saveReference: (_) async {
        saves++;
        return true;
      },
    );
    await offline.verifyOrRegister(personB);
    expect(saves, 0);
  });

  test('gagal menyimpan wajah: dicoba lagi pada scan berikutnya', () async {
    var attempts = 0;
    final lock = FaceLock(
      currentUserId: () => 'akun-1',
      loadProfile: () async => {'face_embedding': null},
      saveReference: (_) async {
        attempts++;
        return attempts > 1; // gagal sekali, lalu berhasil
      },
    );
    await lock.verifyOrRegister(personA);
    await lock.commitPending();
    expect(lock.hasReference, isFalse);
    await lock.verifyOrRegister(personA);
    await lock.commitPending();
    expect(lock.hasReference, isTrue);
    expect(attempts, 2);
  });

  test('salinan profil akun lain di HP tidak memblokir akun baru', () async {
    final saved = <List<double>>[];
    final lock = FaceLock(
      currentUserId: () => 'akun-baru',
      // Sisa profil akun sebelumnya yang masih ada di memori HP.
      loadProfile: () async => {'id': 'akun-lama', 'face_embedding': personA},
      loadServerProfile: () async =>
          {'id': 'akun-baru', 'face_embedding': null},
      saveReference: (e) async {
        saved.add(e);
        return true;
      },
    );
    await lock.verifyOrRegister(personB);
    await lock.commitPending();
    expect(saved, [personB]);
    await expectLater(
      lock.verifyOrRegister(personA),
      throwsA(isA<FaceMismatchException>()),
    );
  });

  test('acuan lokal yang usang dikonfirmasi ke server sebelum menolak',
      () async {
    final saved = <List<double>>[];
    final lock = FaceLock(
      currentUserId: () => 'akun-1',
      loadProfile: () async => {'id': 'akun-1', 'face_embedding': personA},
      loadServerProfile: () async => {'id': 'akun-1', 'face_embedding': null},
      saveReference: (e) async {
        saved.add(e);
        return true;
      },
    );
    await lock.verifyOrRegister(personB);
    await lock.commitPending();
    expect(saved, [personB], reason: 'server: akun belum punya wajah');
  });

  test('wajah lain tetap ditolak bila server membenarkan acuan', () async {
    var serverLoads = 0;
    final lock = FaceLock(
      currentUserId: () => 'akun-1',
      loadProfile: () async => {'id': 'akun-1', 'face_embedding': personA},
      loadServerProfile: () async {
        serverLoads++;
        return {'id': 'akun-1', 'face_embedding': personA};
      },
      saveReference: (_) async => fail('tidak boleh menyimpan ulang'),
    );
    for (var i = 0; i < 3; i++) {
      await expectLater(
        lock.verifyOrRegister(personB),
        throwsA(isA<FaceMismatchException>()),
      );
    }
    expect(serverLoads, 1, reason: 'konfirmasi server cukup sekali per akun');
    await lock.verifyOrRegister(personA);
  });

  test('scan ulang sebelum disimpan tidak pernah ditolak', () async {
    final saved = <List<double>>[];
    final lock = FaceLock(
      currentUserId: () => 'akun-baru',
      loadProfile: () async => {'id': 'akun-baru', 'face_embedding': null},
      saveReference: (e) async {
        saved.add(e);
        return true;
      },
    );
    await lock.verifyOrRegister(personA); // scan pertama, lalu "Ulangi"
    await lock.verifyOrRegister(personB); // tidak dibandingkan dengan scan tadi
    expect(saved, isEmpty);
    await lock.commitPending();
    expect(saved, [personB], reason: 'yang didaftarkan: scan yang disimpan');
    await lock.commitPending(); // simpan berikutnya tidak mendaftar ulang
    expect(saved, hasLength(1));
  });

  test('wajah yang didaftarkan dengan cara lama tetap dikenali', () async {
    final lock = FaceLock(
      currentUserId: () => 'akun-1',
      loadProfile: () async => {'id': 'akun-1', 'face_embedding': personA},
      saveReference: (_) async => fail('tidak boleh menyimpan ulang'),
    );
    // Sidik selaras berbeda, tetapi sidik kotak lama dari foto yang sama cocok.
    await lock.verifyOrRegister(personB, legacy: _nearby(personA, 9, 0.05));
    await expectLater(
      lock.verifyOrRegister(personB, legacy: personB),
      throwsA(isA<FaceMismatchException>()),
    );
  });

  test('kemiripan kosinus', () {
    expect(FaceIdentity.similarity(personA, personA), closeTo(1.0, 1e-9));
    expect(FaceIdentity.similarity(personA, personB),
        lessThan(FaceLock.matchThreshold));
    expect(FaceIdentity.similarity(personA, _nearby(personA, 3, 0.05)),
        greaterThan(FaceLock.matchThreshold));
  });
}
