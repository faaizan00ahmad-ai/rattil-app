import 'dart:async';
import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../data/billing_repository.dart';
import 'async_view.dart' show money;

const _ink = PdfColor.fromInt(0xFF1D1D1F); // the app's ink
const _grey = PdfColor.fromInt(0xFF616161);

Future<pw.ThemeData?> _theme() async {
  try {
    final base = await PdfGoogleFonts.notoSansRegular().timeout(const Duration(seconds: 6));
    final bold = await PdfGoogleFonts.notoSansBold().timeout(const Duration(seconds: 6));
    return pw.ThemeData.withFont(base: base, bold: bold);
  } catch (_) {
    return null;
  }
}

String noticeFileName(BillingNotice n) =>
    'Rattil-notice-${n.kind}-${DateFormat('yyyy-MM-dd').format(n.createdAt.toLocal())}.pdf';

/// One A4 page for a billing notice (B-018), so the family can keep it.
Future<Uint8List> noticePdf(BillingNotice n, {bool withFonts = true}) async {
  final theme = withFonts ? await _theme() : null;
  final doc = pw.Document(theme: theme, title: n.title);
  final rows = <(String, String)>[
    ('Date of notice', DateFormat('d MMMM yyyy, HH:mm').format(n.createdAt.toLocal())),
    if (n.appliesOn case final d?) ('Applies on', DateFormat('d MMMM yyyy').format(d)),
    if (n.amountCents case final a? when n.currency != null) ('Amount', money(a, n.currency!)),
    ('Reference', n.id),
  ];
  doc.addPage(pw.Page(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(36),
    build: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
        pw.Text('Rattil Quran Academy', style: pw.TextStyle(color: _ink, fontSize: 12, fontWeight: pw.FontWeight.bold)),
        pw.Text('Notice', style: const pw.TextStyle(color: _grey, fontSize: 12)),
      ]),
      pw.Divider(color: _ink, thickness: 2),
      pw.SizedBox(height: 6),
      pw.Text(n.title, style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold)),
      pw.SizedBox(height: 12),
      pw.Text(n.body),
      pw.SizedBox(height: 14),
      pw.Table(
        border: pw.TableBorder.all(color: PdfColors.grey300),
        columnWidths: const {0: pw.FlexColumnWidth(2), 1: pw.FlexColumnWidth(3)},
        children: [
          for (final (k, v) in rows)
            pw.TableRow(children: [
              pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text(k, style: pw.TextStyle(fontWeight: pw.FontWeight.bold))),
              pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text(v)),
            ]),
        ],
      ),
      pw.SizedBox(height: 16),
      pw.Divider(color: PdfColors.grey300),
      pw.Text('Cancel any time in the Rattil app: Account, Billing, Cancel subscription.',
          style: const pw.TextStyle(color: _grey, fontSize: 9)),
    ]),
  ));
  return doc.save();
}
