import 'package:flutter/services.dart' show ByteData, rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// B-113: the fonts for every PDF the app makes come with the app (Noto
/// Sans, and Noto Naskh Arabic for Arabic in notes), so a PDF made offline
/// looks the same and shows Arabic letters.
const pdfFontAssets = (
  regular: 'assets/fonts/NotoSans-Regular.ttf',
  bold: 'assets/fonts/NotoSans-Bold.ttf',
  arabic: 'assets/fonts/NotoNaskhArabic-Regular.ttf',
);

pw.ThemeData? _cached;

/// The PDF theme with the bundled fonts; null (the built-in font) only if
/// the fonts cannot be read.
Future<pw.ThemeData?> pdfTheme() async {
  if (_cached != null) return _cached;
  try {
    pw.Font load(ByteData d) => pw.Font.ttf(d);
    final base = load(await rootBundle.load(pdfFontAssets.regular));
    final bold = load(await rootBundle.load(pdfFontAssets.bold));
    final arabic = load(await rootBundle.load(pdfFontAssets.arabic));
    return _cached = pw.ThemeData.withFont(base: base, bold: bold, fontFallback: [arabic]);
  } catch (_) {
    return null;
  }
}

/// Style A in print: ink #1D1D1F headings over a thin grey rule; no green.
const pdfInk = PdfColor.fromInt(0xFF1D1D1F);
const pdfGrey = PdfColor.fromInt(0xFF5C5C61);
const pdfRule = PdfColor.fromInt(0xFFD1D1D6);

/// "Rattil Quran Academy · Daily report" over a thin grey rule.
pw.Widget pdfMasthead(String what) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
      pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
        pw.Text('Rattil Quran Academy', style: pw.TextStyle(color: pdfInk, fontSize: 12, fontWeight: pw.FontWeight.bold)),
        pw.Text(what, style: const pw.TextStyle(color: pdfGrey, fontSize: 12)),
      ]),
      pw.Divider(color: pdfRule, thickness: 0.6),
    ]);

/// A section heading in ink with a thin grey rule under it.
pw.Widget pdfHeading(String title) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
      pw.Text(title, style: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: pdfInk)),
      pw.Container(height: 0.6, color: pdfRule, margin: const pw.EdgeInsets.only(top: 2, bottom: 3)),
    ]);
