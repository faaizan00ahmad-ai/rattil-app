import 'dart:async';
import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../data/donations_repository.dart';
import 'async_view.dart' show money;

const _ink = PdfColor.fromInt(0xFF1D1D1F); // the app's ink
const _grey = PdfColor.fromInt(0xFF616161);

/// The tax line on a receipt. Without a registered charity number the
/// receipt must say the gift is not tax deductible.
String receiptTaxLine(DonationSettings s, Donation d) {
  if (!s.isCharity) return 'Not tax deductible. Rattil Quran Academy is not a registered charity.';
  final giftAid = d.giftAid ? ' Gift Aid declared by the donor.' : '';
  return 'Registered charity number ${s.charityNumber.trim()}.$giftAid';
}

Future<pw.ThemeData?> _theme() async {
  try {
    final base = await PdfGoogleFonts.notoSansRegular().timeout(const Duration(seconds: 6));
    final bold = await PdfGoogleFonts.notoSansBold().timeout(const Duration(seconds: 6));
    return pw.ThemeData.withFont(base: base, bold: bold);
  } catch (_) {
    return null;
  }
}

/// One A4 receipt for a paid gift.
Future<Uint8List> donationReceiptPdf(Donation d, DonationSettings s, {bool withFonts = true}) async {
  final theme = withFonts ? await _theme() : null;
  final doc = pw.Document(theme: theme, title: 'Donation receipt ${d.receiptNo ?? ''}');
  final date = DateFormat('d MMMM yyyy').format((d.paidAt ?? d.createdAt).toLocal());
  final rows = <(String, String)>[
    ('Receipt number', d.receiptNo ?? '-'),
    ('Date', date),
    ('From', d.donorName.isEmpty ? 'Donor' : d.donorName),
    ('Cause', d.causeName),
    ('Fund', d.isZakat ? 'Zakat (kept apart from other gifts)' : 'General'),
    ('Amount', money(d.amountCents, d.currency)),
    ('Type', d.recurring ? 'Monthly gift' : 'One-off gift'),
    if (s.isCharity && d.currency == 'GBP') ('Gift Aid', d.giftAid ? 'Declared' : 'Not declared'),
    if (d.status == 'refunded') ('Status', 'Refunded'),
  ];
  doc.addPage(pw.Page(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(36),
    build: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
        pw.Text('Rattil Quran Academy', style: pw.TextStyle(color: _ink, fontSize: 12, fontWeight: pw.FontWeight.bold)),
        pw.Text('Donation receipt', style: const pw.TextStyle(color: _grey, fontSize: 12)),
      ]),
      pw.Divider(color: _ink, thickness: 2),
      pw.SizedBox(height: 6),
      pw.Text('Thank you for your gift', style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold)),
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
      pw.SizedBox(height: 14),
      pw.Text(receiptTaxLine(s, d)),
      pw.SizedBox(height: 16),
      pw.Divider(color: PdfColors.grey300),
      pw.Text('Questions? Message us in the Rattil app.', style: const pw.TextStyle(color: _grey, fontSize: 9)),
    ]),
  ));
  return doc.save();
}
