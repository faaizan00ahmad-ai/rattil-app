import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/formats.dart';
import '../core/theme.dart' show GutterList;
import '../data/admin_repository.dart';
import 'async_view.dart';
import 'pdf_fonts.dart';
import 'report_pdf.dart' show sharePdf;

/// What a payslip says, row by row (B-168): the base, each missed class
/// with its date, each bonus or deduction, and the total.
class PayslipRows {
  const PayslipRows(this.rows, this.total);
  final List<(String, String)> rows;
  final String total;
}

PayslipRows payslipRows(PayLine l, List<PayAbsence> absences, List<PayAdjustment> adjustments) {
  String m(int c) => money(c, payCurrency);
  final rows = <(String, String)>[
    if (l.payType == 'per_class')
      ('${plural(l.classesTaken, 'class', 'classes')} × ${m(l.rateCents)}', m(l.baseCents))
    else
      ('Salary', m(l.baseCents)),
    if (l.deductionCents > 0) ...[
      ('${l.missedNotMadeUp} missed, not made up × ${m(l.perMissedCents)}', '−${m(l.deductionCents)}'),
      for (final a in absences) ('  Missed ${dayDate(a.startsAt.toLocal())}${a.learner.isEmpty ? '' : ' · ${a.learner}'}', ''),
    ],
    for (final a in adjustments) (a.amountCents > 0 ? 'Bonus: ${a.note}' : 'Deduction: ${a.note}',
        a.amountCents > 0 ? '+${m(a.amountCents)}' : '−${m(-a.amountCents)}'),
  ];
  return PayslipRows(rows, m(l.amountCents));
}

String payslipFileName(PayLine l) => 'Rattil-payslip-${fileDate(l.month).substring(0, 7)}.pdf';

/// One A4 page with the same rows as the screen.
Future<Uint8List> payslipPdf(PayLine l, PayslipRows p, {bool withFonts = true}) async {
  final theme = withFonts ? await pdfTheme() : null;
  final doc = pw.Document(theme: theme, title: 'Payslip ${monthYear(l.month)}');
  doc.addPage(pw.Page(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(36),
    build: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pdfMasthead('Payslip'),
      pw.SizedBox(height: 6),
      pw.Text('${l.name} · ${monthYear(l.month)}', style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
      if (l.approvedAt != null) pw.Text('Approved ${longDate(l.approvedAt!, year: true)}', style: const pw.TextStyle(color: pdfGrey)),
      pw.SizedBox(height: 12),
      pw.Table(
        border: pw.TableBorder.all(color: pdfRule),
        columnWidths: const {0: pw.FlexColumnWidth(4), 1: pw.FlexColumnWidth(1.4)},
        children: [
          for (final (k, v) in [...p.rows, ('Total', p.total)])
            pw.TableRow(children: [
              pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text(k)),
              pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text(v, textAlign: pw.TextAlign.right)),
            ]),
        ],
      ),
    ]),
  ));
  return doc.save();
}

/// A Teacher's or QC's payslip for one month (B-168).
class PayslipScreen extends ConsumerStatefulWidget {
  const PayslipScreen({super.key, required this.line});
  final PayLine line;

  static Future<void> open(BuildContext context, PayLine l) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PayslipScreen(line: l)));

  @override
  ConsumerState<PayslipScreen> createState() => _PayslipScreenState();
}

class _PayslipScreenState extends ConsumerState<PayslipScreen> {
  late Future<(List<PayAbsence>, List<PayAdjustment>)> _details = _load();

  Future<(List<PayAbsence>, List<PayAdjustment>)> _load() async {
    final repo = ref.read(adminRepositoryProvider);
    final l = widget.line;
    final absences = await repo.payAbsences(l.month, staffId: l.staffId.isEmpty ? null : l.staffId);
    final adjustments = await repo.adjustments(l.month);
    return (absences, [for (final a in adjustments) if (l.staffId.isEmpty || a.staffId == l.staffId) a]);
  }

  @override
  Widget build(BuildContext context) {
    final line = widget.line;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text(monthYear(line.month))),
      body: FutureBuilder<(List<PayAbsence>, List<PayAdjustment>)>(
        future: _details,
        builder: (context, snap) {
          if (snap.hasError) return LoadError(what: 'this payslip', error: snap.error!, onRetry: () => setState(() => _details = _load()));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final p = payslipRows(line, snap.data!.$1, snap.data!.$2);
          return GutterList(children: [
            Text(line.status == 'approved'
                ? line.approvedAt == null ? 'Approved' : 'Approved ${longDate(line.approvedAt!, year: true)}'
                : 'Draft: the Admin has not approved this month yet', key: const Key('payslip-status'), style: text.bodyMedium),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Column(children: [
                  for (final (k, v) in p.rows)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Expanded(child: Text(k.trimLeft(), style: k.startsWith('  ') ? text.bodySmall : text.bodyMedium)),
                        Text(v, style: text.bodyMedium),
                      ]),
                    ),
                  const Divider(),
                  Row(children: [
                    Expanded(child: Text('Total', style: text.titleSmall)),
                    Text(p.total, style: text.titleSmall),
                  ]),
                ]),
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: () => sharePdf(context, () => payslipPdf(line, p), payslipFileName(line)),
                icon: const Icon(Icons.picture_as_pdf_outlined),
                label: const Text('PDF'),
              ),
            ),
          ]);
        },
      ),
    );
  }
}
