import '../../journeys/data/skin_journey_store.dart';

const maxFindingCount = 999;

typedef FindingCounts = ({
  Map<String, int> counts,
  Map<String, int> scanned,
  List<String> findings,
});

/// Mengganti jumlah satu temuan dengan angka dari pengguna. Jumlah asli dari
/// model tetap disimpan di `scanned` agar selalu bisa dikembalikan.
FindingCounts editFindingCount({
  required Map<String, int> counts,
  required Map<String, int>? scanned,
  required List<String> findings,
  required String name,
  required int count,
}) {
  final value = count.clamp(0, maxFindingCount);
  final present = {...findings};
  value > 0 ? present.add(name) : present.remove(name);
  return (
    counts: Map.unmodifiable({...counts, name: value}),
    scanned: Map.unmodifiable(scanned ?? counts),
    findings: List.unmodifiable([
      ...SkinJourneyStore.visualClasses.where(present.contains),
      ...present.where((n) => !SkinJourneyStore.visualClasses.contains(n)),
    ]),
  );
}

Map<String, int>? countsFromJson(Object? json) => json is! Map
    ? null
    : {for (final e in json.entries) '${e.key}': (e.value as num).toInt()};

/// Waktu pembuatan (mikrodetik) di dalam id `scan-…` dan `photo-…`.
/// Satu simpanan membuat satu catatan riwayat dan satu foto journey hampir
/// bersamaan; inilah penghubung keduanya, juga untuk data lama.
int? _createdMicros(String id) {
  final match = RegExp(r'^(?:scan|photo)-(\d{15,17})(?:-|$)').firstMatch(id);
  return match == null ? null : int.parse(match.group(1)!);
}

/// Id di [candidates] yang disimpan bersamaan dengan [id], atau null.
String? savedTogether(String id, Iterable<String> candidates) {
  final at = _createdMicros(id);
  if (at == null) return null;
  String? best;
  var bestGap = const Duration(seconds: 2).inMicroseconds;
  for (final candidate in candidates) {
    final other = _createdMicros(candidate);
    if (other == null) continue;
    final gap = (other - at).abs();
    if (gap <= bestGap) {
      best = candidate;
      bestGap = gap;
    }
  }
  return best;
}
