import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

import '../../../core/ui/widgets/progress_dialog.dart';
import '../data/put_away_repository.dart';

/// Prints put-away stickers: the server draws them exactly like QR Dispatch
/// box labels (100 x 50 mm, one per page; or 10 on an A4 sheet). Opens the
/// system / browser print dialog.
Future<bool> printPutAwayStickers(BuildContext context, WidgetRef ref, List<String> ids, {bool a4 = false}) async {
  if (ids.isEmpty) return false;
  try {
    final bytes = await runWithProgressDialog(
      context,
      () => ref.read(putAwayRepositoryProvider).labelsPdf(ids, a4: a4),
      label: 'Preparing ${ids.length} sticker${ids.length == 1 ? '' : 's'}...',
    );
    await Printing.layoutPdf(
      name: 'put-away-stickers',
      format: a4 ? PdfPageFormat.a4 : const PdfPageFormat(100 * PdfPageFormat.mm, 50 * PdfPageFormat.mm),
      onLayout: (_) async => bytes,
    );
    return true;
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: Colors.redAccent,
        content: Text(e.toString().replaceFirst('Exception: ', '')),
      ));
    }
    return false;
  }
}
