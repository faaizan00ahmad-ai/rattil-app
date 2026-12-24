import 'dart:async';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'pdf_fonts.dart';

import '../data/donations_repository.dart';
import '../core/formats.dart';

const _grey = pdfGrey;

/// The tax line on a receipt. Without a registered charity number the
/// receipt must say the gift is not tax deductible.
String receiptTaxLine(DonationSettings s, Donation d) {
  if (!s.isCharity) return 'Not tax deductible. Rattil Quran Academy is not a registered charity.';
  final giftAid = d.giftAid ? ' Gift Aid declared by the donor.' : '';
  return 'Registered charity number ${s.charityNumber.trim()}.$giftAid';
}


/// One A4 receipt for a paid gift.
Future<Uint8List> donationReceiptPdf(Donation d, DonationSettings s, {bool withFonts = true}) async {
  final theme = withFonts ? await pdfTheme() : null;
  final doc = pw.Document(theme: theme, title: 'Donation receipt ${d.receiptNo ?? ''}');
  final date = dayYearFormat.format((d.paidAt ?? d.createdAt).toLocal());
  final rows = <(String, String)>[
    ('Receipt number', d.receiptNo ?? '-'),
    ('Date', date),
    ('From', d.donorName.isEmpty ? 'Donor' : d.donorName),
    ('Cause', d.causeName),
    ('Fund', d.isZakat ? 'Zakat (kept apart from other gifts)' : 'General'),
    if (d.inNameOf != null) ('In the name of', d.inNameOf!),
    ('Amount', giftMoney(d.amountCents, d.currency)),
    ('Type', d.recurring ? 'Monthly gift' : 'One-off gift'),
    ('Paid through', gatewayLabel(d.gateway)),
    if (s.isCharity && d.currency == 'GBP') ('Gift Aid', d.giftAid ? 'Declared' : 'Not declared'),
    if (d.status == 'refunded') ('Status', 'Refunded'),
  ];
  doc.addPage(pw.Page(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(36),
    build: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pdfMasthead('Donation receipt'),
      pw.SizedBox(height: 6),
      pw.Text('Thank you for your gift', style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold)),
      pw.SizedBox(height: 14),
      pw.Table(
        border: pw.TableBorder.all(color: pdfRule),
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
      pw.Divider(color: pdfRule),
      pw.Text('Questions? Message us in the Rattil app.', style: const pw.TextStyle(color: _grey, fontSize: 9)),
    ]),
  ));
  return doc.save();
}
