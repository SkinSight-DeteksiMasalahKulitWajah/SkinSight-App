import 'package:flutter/material.dart';

import '../../../../core/theme/skin_theme.dart';
import '../../../education/data/skin_scan_education.dart';
import '../../../profile/models/profile_data.dart';
import '../../data/skin_type_choice.dart';

const _followScan = 'scan';

const _descriptions = <String, String>{
  'Dry': 'Terasa kencang atau mudah mengelupas',
  'Oily': 'Cepat mengilap di hampir seluruh wajah',
  'Combination': 'Dahi dan hidung berminyak, pipi lebih kering',
  'Normal': 'Tidak terlalu kering atau berminyak',
};

/// Lembar untuk mengganti jenis kulit. [scanned] adalah hasil scan aslinya.
Future<void> showSkinTypePicker(BuildContext context, {String? scanned}) async {
  final selected = SkinTypeChoice.instance.value;
  final scannedLabel = skinTypeLabels[scanned];
  final result = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(8, 0, 8, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Pilih jenis kulitmu', style: SkinTokens.section),
                  SizedBox(height: 4),
                  Text(
                    'Pilihanmu dipakai di semua hasil dan timeline, termasuk scan berikutnya.',
                    style: SkinTokens.caption,
                  ),
                ],
              ),
            ),
            for (final type in SkinTypeChoice.options)
              _OptionTile(
                key: Key('skin-type-option-$type'),
                title: skinTypeLabels[type]!,
                subtitle: _descriptions[type]!,
                selected: selected == type,
                onTap: () => Navigator.of(sheetContext).pop(type),
              ),
            const Divider(height: 16),
            _OptionTile(
              key: const Key('skin-type-option-scan'),
              title: 'Ikuti hasil scan',
              subtitle: scannedLabel == null
                  ? 'Berubah mengikuti tiap scan'
                  : 'Hasil scan ini: $scannedLabel',
              selected: selected == null,
              onTap: () => Navigator.of(sheetContext).pop(_followScan),
            ),
          ],
        ),
      ),
    ),
  );
  if (result == null) return;
  ProfileData.chooseSkinType(result == _followScan ? null : result);
}

class _OptionTile extends StatelessWidget {
  const _OptionTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        selected: selected,
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Text(
            title,
            style: const TextStyle(
              color: SkinTokens.ink,
              fontSize: 15.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          subtitle: Text(subtitle, style: SkinTokens.caption),
          trailing: Icon(
            selected
                ? Icons.check_circle_rounded
                : Icons.radio_button_unchecked_rounded,
            color: selected ? SkinTokens.primary : SkinTokens.muted,
          ),
          onTap: onTap,
        ),
      );
}

/// Tombol kecil "Ubah" di sebelah jenis kulit.
class SkinTypeChangeButton extends StatelessWidget {
  const SkinTypeChangeButton({super.key, required this.scanned});

  final String? scanned;

  @override
  Widget build(BuildContext context) => TextButton(
        onPressed: () => showSkinTypePicker(context, scanned: scanned),
        child: const Text('Ubah'),
      );
}
