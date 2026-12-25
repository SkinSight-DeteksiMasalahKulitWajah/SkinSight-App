import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/skin_theme.dart';
import '../../data/finding_counts.dart';

/// Lembar untuk mengubah jumlah satu temuan. [scanned] adalah jumlah dari AI.
/// Mengembalikan null bila ditutup tanpa menyimpan.
Future<int?> showFindingCountEditor(
  BuildContext context, {
  required String label,
  required int count,
  required int scanned,
}) =>
    showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      builder: (_) =>
          _FindingCountEditor(label: label, count: count, scanned: scanned),
    );

class _FindingCountEditor extends StatefulWidget {
  const _FindingCountEditor({
    required this.label,
    required this.count,
    required this.scanned,
  });

  final String label;
  final int count;
  final int scanned;

  @override
  State<_FindingCountEditor> createState() => _FindingCountEditorState();
}

class _FindingCountEditorState extends State<_FindingCountEditor> {
  late final _field = TextEditingController(text: '${widget.count}');

  int? get _value => int.tryParse(_field.text);

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _set(int value) {
    final text = '${value.clamp(0, maxFindingCount)}';
    setState(() => _field.value = TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        ));
  }

  void _save() {
    final value = _value;
    if (value != null) Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final value = _value;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
            24, 0, 24, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Ubah jumlah ${widget.label}', style: SkinTokens.section),
            const SizedBox(height: 4),
            const Text(
              'Jumlah ini dipakai di riwayat, grafik, dan timeline. Isi 0 bila tidak ada.',
              style: SkinTokens.caption,
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton.filledTonal(
                  key: const Key('finding-count-minus'),
                  tooltip: 'Kurangi',
                  onPressed: (value ?? 0) > 0 ? () => _set(value! - 1) : null,
                  icon: const Icon(Icons.remove_rounded),
                ),
                const SizedBox(width: 14),
                SizedBox(
                  width: 120,
                  child: TextField(
                    key: const Key('finding-count-field'),
                    controller: _field,
                    textAlign: TextAlign.center,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.done,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(3),
                    ],
                    style: SkinTokens.number.copyWith(fontSize: 26),
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _save(),
                  ),
                ),
                const SizedBox(width: 14),
                IconButton.filledTonal(
                  key: const Key('finding-count-plus'),
                  tooltip: 'Tambah',
                  onPressed: (value ?? 0) < maxFindingCount
                      ? () => _set((value ?? 0) + 1)
                      : null,
                  icon: const Icon(Icons.add_rounded),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Center(
              child: TextButton(
                key: const Key('finding-count-reset'),
                onPressed: value == widget.scanned
                    ? null
                    : () => _set(widget.scanned),
                child: Text('Pakai hasil scan: ${widget.scanned} titik'),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton(
              key: const Key('finding-count-save'),
              onPressed: value == null ? null : _save,
              child: const Text('Simpan'),
            ),
          ],
        ),
      ),
    );
  }
}
