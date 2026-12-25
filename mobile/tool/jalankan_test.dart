// Menjalankan semua test otomatis SkinSight lalu menulis laporan HTML.
//
//   dart run tool/jalankan_test.dart
//   dart run tool/jalankan_test.dart --device 127.0.0.1:5555
//   dart run tool/jalankan_test.dart --backend-python path/ke/python
//
// Hasil: build/laporan_test/laporan_test.html
// Kode keluar 1 bila ada test yang gagal.
import 'dart:convert';
import 'dart:io';

enum Status { lulus, gagal, bug }

class Hasil {
  Hasil(this.file, this.nama, this.status, this.ms, [this.pesan = '']);
  final String file;
  final String nama;
  final Status status;
  final int ms;
  final String pesan;
}

class Suite {
  Suite(this.judul, this.keterangan, this.hasil, {this.galat});
  final String judul;
  final String keterangan;
  final List<Hasil> hasil;

  /// Terisi bila suite tidak bisa dijalankan sama sekali.
  final String? galat;

  int jumlah(Status s) => hasil.where((h) => h.status == s).length;
}

/// Awalan nama file test -> bagian aplikasi.
const _area = <String, String>{
  'timeline_': 'Timeline & aturan',
  'checkin_': 'Check-in mingguan',
  'quiz_': 'Kuesioner awal',
  'initial_scan': 'Scan & hasil',
  'scan_': 'Scan & hasil',
  'analyzing_': 'Scan & hasil',
  'skin_live_face': 'Scan & hasil',
  'skin_type_': 'Scan & hasil',
  'finding_count': 'Scan & hasil',
  'on_device_decode': 'Deteksi AI',
  'lesion_': 'Deteksi AI',
  'redness_': 'Deteksi AI',
  'face_': 'Kunci wajah',
  'auth_': 'Login & akun',
  'login_': 'Login & akun',
  'profile_': 'Login & akun',
  'history_': 'Riwayat',
  'local_cache': 'Data & sinkronisasi',
  'supabase_': 'Data & sinkronisasi',
  'recommendation_': 'Edukasi',
  'education_': 'Edukasi',
  'halodoc_': 'Edukasi',
  'skin_journeys': 'Perjalanan kulit',
  'home_': 'Home & navigasi',
  'bottom_nav': 'Home & navigasi',
  'start_': 'Home & navigasi',
  'slide_': 'Home & navigasi',
  'responsive_': 'Tampilan semua ukuran layar',
  'ui_responsive': 'Tampilan semua ukuran layar',
  'text_size': 'Tampilan semua ukuran layar',
  'flow_tutorial': 'Tutorial',
  'collection_tutorial': 'Tutorial',
};

String _areaOf(String file) {
  for (final e in _area.entries) {
    if (file.startsWith(e.key)) return e.value;
  }
  return 'Halaman lain';
}

Future<(int, String)> _run(String exe, List<String> args,
    {String? dir, Map<String, String>? env}) async {
  stdout.writeln('> $exe ${args.join(' ')}');
  final p = await Process.start(exe, args,
      workingDirectory: dir, environment: env, runInShell: true);
  final out = StringBuffer();
  await Future.wait([
    p.stdout.transform(const Utf8Decoder(allowMalformed: true)).forEach(out.write),
    p.stderr.transform(const Utf8Decoder(allowMalformed: true)).forEach(out.write),
  ]);
  return (await p.exitCode, out.toString());
}

/// Baca keluaran `flutter test --machine`.
List<Hasil> _parseFlutter(String output) {
  final suites = <int, String>{};
  final tests = <int, Map<String, dynamic>>{};
  final errors = <int, String>{};
  final hasil = <Hasil>[];
  for (final line in const LineSplitter().convert(output)) {
    if (!line.startsWith('{')) continue;
    final Map<String, dynamic> e;
    try {
      e = jsonDecode(line) as Map<String, dynamic>;
    } on FormatException {
      continue;
    }
    switch (e['type']) {
      case 'suite':
        final s = e['suite'] as Map<String, dynamic>;
        suites[s['id'] as int] =
            (s['path'] as String? ?? '').split(RegExp(r'[\\/]')).last;
      case 'testStart':
        final t = e['test'] as Map<String, dynamic>;
        tests[t['id'] as int] = {...t, 'mulai': e['time']};
      case 'error':
        errors.update(e['testID'] as int, (v) => '$v\n${e['error']}',
            ifAbsent: () => '${e['error']}');
      case 'testDone':
        final gagal = e['result'] != 'success';
        if (e['hidden'] == true && !gagal) continue;
        final id = e['testID'] as int;
        final t = tests[id]!;
        final skipped = e['skipped'] == true;
        final meta = t['metadata'] as Map<String, dynamic>? ?? const {};
        hasil.add(Hasil(
          suites[t['suiteID']] ?? '',
          t['name'] as String,
          gagal ? Status.gagal : (skipped ? Status.bug : Status.lulus),
          (e['time'] as int) - (t['mulai'] as int),
          skipped
              ? (meta['skipReason'] as String? ?? 'Dilewati tanpa alasan')
              : (errors[id] ?? ''),
        ));
    }
  }
  return hasil;
}

/// Persentase baris kode yang dijalankan test, per bagian lib/.
Map<String, (int, int)> _coverage(File lcov) {
  final hasil = <String, (int, int)>{};
  if (!lcov.existsSync()) return hasil;
  var bagian = '';
  var total = 0;
  for (final line in lcov.readAsLinesSync()) {
    if (line.startsWith('SF:')) {
      final p = line.substring(3).replaceAll(r'\', '/').split('/');
      final i = p.indexOf('lib');
      bagian = p.length > i + 2 && p[i + 1] == 'features'
          ? 'features/${p[i + 2]}'
          : (p.length > i + 2 ? p[i + 1] : 'lainnya');
    } else if (line.startsWith('LF:')) {
      total = int.parse(line.substring(3));
    } else if (line.startsWith('LH:')) {
      final (kena, semua) = hasil[bagian] ?? (0, 0);
      hasil[bagian] = (kena + int.parse(line.substring(3)), semua + total);
    }
  }
  return hasil;
}

String _esc(String s) => const HtmlEscape(HtmlEscapeMode.element).convert(s);
String _persen(int a, int b) =>
    b == 0 ? '-' : '${(a * 100 / b).toStringAsFixed(0)}%';

Future<void> main(List<String> args) async {
  String? opsi(String nama) {
    final i = args.indexOf(nama);
    return i < 0 || i + 1 >= args.length ? null : args[i + 1];
  }

  final device = opsi('--device');
  final python = opsi('--backend-python');
  final suites = <Suite>[];

  final (analyzeCode, analyzeOut) =
      await _run('flutter', ['analyze', '--no-fatal-infos']);
  final temuan = const LineSplitter()
      .convert(analyzeOut)
      .where((l) => RegExp(r'^\s*(info|warning|error) ').hasMatch(l))
      .map((l) => l.trim())
      .toList();

  Suite buat(String judul, String ket, List<Hasil> hasil, int kode, String o) =>
      Suite(judul, ket, hasil,
          galat: hasil.isEmpty || (kode != 0 && hasil.every((h) => h.status != Status.gagal))
              ? o.trim().split('\n').reversed.take(8).toList().reversed.join('\n')
              : null);

  final (unitCode, unitOut) =
      await _run('flutter', ['test', '--machine', '--coverage']);
  suites.add(buat('Aplikasi (di PC)', 'Unit test dan widget test',
      _parseFlutter(unitOut), unitCode, unitOut));

  if (device != null) {
    // ID aplikasi terpisah (lihat android/app/build.gradle.kts): aplikasi
    // SkinSight yang sudah terpasang beserta datanya tidak disentuh.
    Future<(int, String)> jalankan() => _run(
        'flutter', ['test', 'integration_test', '--machine', '-d', device],
        env: {'SKINSIGHT_UJI': '1'});
    var (code, out) = await jalankan();
    var catatan = '';
    // Emulator kadang crash saat aplikasi dibuka, sebelum test sempat jalan.
    // Ulangi sekali hanya bila tidak ada satu pun test yang lulus.
    if (!_parseFlutter(out).any((h) => h.status == Status.lulus)) {
      stdout.writeln('Aplikasi uji gagal dibuka, dicoba sekali lagi.');
      catatan = ' (percobaan kedua; yang pertama gagal sebelum ada test lulus)';
      (code, out) = await jalankan();
    }
    suites.add(buat(
        'Aplikasi (di Android)',
        'AI asli dan alur aplikasi di $device$catatan',
        _parseFlutter(out),
        code,
        out));
  }

  if (python != null) {
    // test_api_crud.py sengaja tidak dijalankan: menulis ke database asli.
    final (code, out) = await _run(
      python,
      [
        '-m', 'pytest', '-v', '--color=no', '-p', 'no:cacheprovider',
        for (final t in ['health', 'database_url', 'ml_service', 'recommendation', 'storage_service'])
          'tests/test_$t.py',
      ],
      dir: '../backend',
      env: {
        'DATABASE_URL': 'postgresql+asyncpg://postgres:password@localhost:5432/skinsight',
        'USE_MOCK_ML': 'false',
        'ML_MODEL_PATH': '../mobile/assets/ml_models/all_conditions_detect_float32.tflite',
        'PYTHONDONTWRITEBYTECODE': '1',
        'PYTHONUTF8': '1',
      },
    );
    final hasil = [
      for (final m in RegExp(
              r'^tests/(\S+?)::(\S+) (PASSED|FAILED|ERROR|SKIPPED)',
              multiLine: true)
          .allMatches(out))
        Hasil(
            m[1]!,
            m[2]!.replaceFirst('test_', '').replaceAll('_', ' '),
            switch (m[3]) {
              'PASSED' => Status.lulus,
              'SKIPPED' => Status.bug,
              _ => Status.gagal,
            },
            0,
            m[3] == 'SKIPPED' ? 'Dilewati oleh pytest' : ''),
    ];
    suites.add(buat('Backend', 'Test tanpa database', hasil, code, out));
  }

  final commit = (await _run('git', ['rev-parse', '--short', 'HEAD'])).$2.trim();
  final kotor =
      (await _run('git', ['status', '--porcelain'])).$2.trim().isNotEmpty;
  final versi = RegExp(r'^version: (\S+)', multiLine: true)
      .firstMatch(File('pubspec.yaml').readAsStringSync())![1]!;

  final berhasil = analyzeCode == 0 &&
      suites.every((s) => s.galat == null && s.jumlah(Status.gagal) == 0);
  final html = _laporan(
    suites: suites,
    analyzeOk: analyzeCode == 0,
    temuan: temuan,
    coverage: _coverage(File('coverage/lcov.info')),
    info: 'Versi $versi · commit $commit${kotor ? ' + perubahan lokal' : ''}',
    denganAndroid: device != null,
    denganBackend: python != null,
  );
  final file = File('build/laporan_test/laporan_test.html');
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(html);

  for (final s in suites) {
    stdout.writeln('${s.judul}: ${s.jumlah(Status.lulus)} lulus, '
        '${s.jumlah(Status.gagal)} gagal, ${s.jumlah(Status.bug)} bug diketahui'
        '${s.galat == null ? '' : ' (TIDAK SELESAI)'}');
  }
  stdout.writeln('Laporan: ${file.absolute.path}');
  exit(berhasil ? 0 : 1);
}

String _laporan({
  required List<Suite> suites,
  required bool analyzeOk,
  required List<String> temuan,
  required Map<String, (int, int)> coverage,
  required String info,
  required bool denganAndroid,
  required bool denganBackend,
}) {
  final semua = [for (final s in suites) ...s.hasil];
  int n(Iterable<Hasil> h, Status s) => h.where((x) => x.status == s).length;
  final lulus = n(semua, Status.lulus);
  final gagal = semua.where((h) => h.status == Status.gagal).toList();
  final bug = semua.where((h) => h.status == Status.bug).toList();
  final takSelesai = suites.where((s) => s.galat != null).toList();
  final ok = gagal.isEmpty && takSelesai.isEmpty && analyzeOk;
  final t = DateTime.now();
  String dua(int v) => '$v'.padLeft(2, '0');
  const bulan = [
    'Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni', 'Juli', //
    'Agustus', 'September', 'Oktober', 'November', 'Desember',
  ];
  final tanggal =
      '${t.day} ${bulan[t.month - 1]} ${t.year}, ${dua(t.hour)}.${dua(t.minute)}';

  final area = <String, List<Hasil>>{};
  for (final h in suites.first.hasil) {
    area.putIfAbsent(_areaOf(h.file), () => []).add(h);
  }
  final areaUrut = area.entries.toList()
    ..sort((a, b) => b.value.length.compareTo(a.value.length));
  final cov = coverage.entries.toList()
    ..sort((a, b) => a.key.compareTo(b.key));
  final covKena = cov.fold(0, (s, e) => s + e.value.$1);
  final covSemua = cov.fold(0, (s, e) => s + e.value.$2);

  final b = StringBuffer('''
<!DOCTYPE html>
<html lang="id"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Laporan Test SkinSight</title>
<style>
:root{--ink:#17302a;--muted:#566b65;--line:#d5e2dd;--hijau:#1d5a47;--mint:#e8f2ee;--merah:#a8322a;--kuning:#8a5a00}
*{box-sizing:border-box}
body{margin:0 auto;max-width:920px;padding:40px 24px 64px;font:15px/1.55 "Segoe UI",Roboto,Arial,sans-serif;color:var(--ink);background:#fff}
h1{font-size:28px;line-height:1.2;margin:0 0 4px}
h2{font-size:19px;margin:36px 0 10px;break-after:avoid}
p{margin:0 0 10px;max-width:72ch}
.muted{color:var(--muted)}
.status{margin:20px 0;padding:16px 18px;border-radius:10px;background:var(--mint);font-size:17px}
.status.gagal{background:#fbeceb}
.status b{font-size:20px}
.tabel{overflow-x:auto}
table{border-collapse:collapse;width:100%;font-size:14px}
th,td{text-align:left;padding:7px 10px 7px 0;border-bottom:1px solid var(--line);vertical-align:top}
th{color:var(--muted);font-weight:600}
tr{break-inside:avoid}
.num{text-align:right;font-variant-numeric:tabular-nums;white-space:nowrap}
.lulus{color:var(--hijau)}.gagal-teks{color:var(--merah);font-weight:600}.bug{color:var(--kuning);font-weight:600}
pre{white-space:pre-wrap;overflow-wrap:anywhere;background:#f6f8f7;padding:10px 12px;border-radius:8px;font-size:12.5px}
li{margin:0 0 6px;max-width:72ch}
details{border-bottom:1px solid var(--line);padding:8px 0}
summary{cursor:pointer;font-weight:600}
details table{margin:6px 0 4px}
@media print{body{padding:0;max-width:none;font-size:12px}table{font-size:11px}h2{margin-top:22px}}
</style></head><body>
<h1>Laporan Test SkinSight</h1>
<p class="muted">$tanggal · ${_esc(info)}</p>
<div class="status${ok ? '' : ' gagal'}"><b>${ok ? 'Semua test yang dijalankan lulus' : 'Ada yang perlu diperbaiki'}</b><br>
$lulus lulus, ${gagal.length} gagal, ${bug.length} dilewati karena bug yang belum diperbaiki${takSelesai.isEmpty ? '' : ', ${takSelesai.length} bagian tidak selesai'}.</div>
<h2>Ringkasan</h2>
<div class="tabel"><table><tr><th>Bagian</th><th>Isi</th><th class="num">Lulus</th><th class="num">Gagal</th><th class="num">Bug diketahui</th></tr>
''');
  for (final s in suites) {
    b.writeln('<tr><td>${_esc(s.judul)}</td><td>${_esc(s.keterangan)}'
        '${s.galat == null ? '' : ' <span class="gagal-teks">(tidak selesai)</span>'}</td>'
        '<td class="num">${s.jumlah(Status.lulus)}</td><td class="num">${s.jumlah(Status.gagal)}</td>'
        '<td class="num">${s.jumlah(Status.bug)}</td></tr>');
  }
  b.writeln('</table></div><p class="muted" style="margin-top:10px">'
      'Pemeriksaan kode (flutter analyze): ${analyzeOk ? 'tidak ada error' : '<span class="gagal-teks">ada error</span>'}'
      '${temuan.isEmpty ? '' : ', ${temuan.length} catatan gaya penulisan'}.</p>');

  if (gagal.isNotEmpty || takSelesai.isNotEmpty) {
    b.writeln('<h2>Test yang gagal</h2>');
    for (final h in gagal) {
      final pesan = h.pesan.length > 900 ? '${h.pesan.substring(0, 900)}…' : h.pesan;
      b.writeln('<p><b>${_esc(h.nama)}</b><br><span class="muted">${_esc(h.file)}</span></p>'
          '${pesan.isEmpty ? '' : '<pre>${_esc(pesan)}</pre>'}');
    }
    for (final s in takSelesai) {
      b.writeln('<p><b>${_esc(s.judul)} tidak selesai dijalankan</b></p><pre>${_esc(s.galat!)}</pre>');
    }
  }
  if (bug.isNotEmpty) {
    b.writeln('<h2>Bug yang ditemukan dan belum diperbaiki</h2>'
        '<p>Test untuk bug ini sudah ada, tetapi dilewati sampai bugnya diperbaiki.</p><ol>');
    for (final h in bug) {
      b.writeln('<li>${_esc(h.pesan)} <span class="muted">(${_esc(h.file)})</span></li>');
    }
    b.writeln('</ol>');
  }

  b.writeln('<h2>Hasil per fitur (test di PC)</h2><div class="tabel"><table>'
      '<tr><th>Fitur</th><th class="num">Lulus</th><th class="num">Gagal</th><th class="num">Bug diketahui</th></tr>');
  for (final e in areaUrut) {
    b.writeln('<tr><td>${_esc(e.key)}</td><td class="num">${n(e.value, Status.lulus)}</td>'
        '<td class="num">${n(e.value, Status.gagal)}</td><td class="num">${n(e.value, Status.bug)}</td></tr>');
  }
  b.writeln('</table></div>');

  if (cov.isNotEmpty) {
    b.writeln('<h2>Kode yang dijalankan test</h2>'
        '<p>Test di PC menjalankan <b>${_persen(covKena, covSemua)}</b> baris kode aplikasi '
        '($covKena dari $covSemua). File yang tidak dimuat test mana pun tidak ikut dihitung. '
        'Kode AI di folder scan hanya bisa jalan di Android, jadi angkanya rendah di sini.</p>'
        '<div class="tabel"><table><tr><th>Folder lib/</th><th class="num">Baris dijalankan</th><th class="num">Persen</th></tr>');
    for (final e in cov) {
      b.writeln('<tr><td>${_esc(e.key)}</td><td class="num">${e.value.$1} / ${e.value.$2}</td>'
          '<td class="num">${_persen(e.value.$1, e.value.$2)}</td></tr>');
    }
    b.writeln('</table></div>');
  }

  b.writeln('''
<h2>Yang tidak diuji</h2>
<ul>
<li><b>Ketepatan AI pada kulit asli.</b> Test memastikan model jalan dan hasilnya konsisten, bukan seberapa sering deteksinya benar.</li>
<li><b>Jenis kulit.</b> Nilainya masih tetap "Dry" untuk semua foto di skin_on_device_analyzer.dart karena modelnya belum dipasang.</li>
<li><b>Membuat password baru setelah email reset diklik.</b> Halamannya belum ada di aplikasi.</li>
<li><b>Kamera langsung.</b> Foto diberikan ke aplikasi dari file.</li>
<li><b>Layanan online.</b> Penyimpanan ke Supabase, login Google, dan pengiriman email lupa password tidak dijalankan.</li>
${denganAndroid ? '' : '<li><b>Test di Android.</b> Jalankan dengan <code>--device</code>.</li>'}
${denganBackend ? '<li><b>CRUD backend (test_api_crud.py).</b> Dilewati karena menulis ke database Supabase asli.</li>' : '<li><b>Backend.</b> Jalankan dengan <code>--backend-python</code>.</li>'}
</ul>
<h2>Cara menjalankan ulang</h2>
<p>Dari folder <code>mobile</code>:</p>
<pre>dart run tool/jalankan_test.dart
dart run tool/jalankan_test.dart --device 127.0.0.1:5555
dart run tool/jalankan_test.dart --device 127.0.0.1:5555 --backend-python path/ke/python</pre>
<h2>Daftar semua test</h2>''');
  for (final s in suites) {
    final perFile = <String, List<Hasil>>{};
    for (final h in s.hasil) {
      perFile.putIfAbsent(h.file, () => []).add(h);
    }
    for (final f in perFile.keys.toList()..sort()) {
      final daftar = perFile[f]!;
      b.writeln('<details><summary>${_esc(f)} <span class="muted">· ${_esc(s.judul)} · ${daftar.length} test</span></summary><table>');
      for (final h in daftar) {
        final (kelas, teks) = switch (h.status) {
          Status.lulus => ('lulus', 'Lulus'),
          Status.gagal => ('gagal-teks', 'Gagal'),
          Status.bug => ('bug', 'Bug diketahui'),
        };
        b.writeln('<tr><td>${_esc(h.nama)}</td><td class="num $kelas">$teks</td></tr>');
      }
      b.writeln('</table></details>');
    }
  }
  b.writeln('''
<script>addEventListener('beforeprint',()=>document.querySelectorAll('details').forEach(d=>d.open=true))</script>
</body></html>''');
  return b.toString();
}
