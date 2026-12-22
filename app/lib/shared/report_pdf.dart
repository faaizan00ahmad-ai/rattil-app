import 'dart:async';
import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart' show BuildContext, ScaffoldMessenger, SnackBar, Text;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../core/domain.dart';
import '../data/qc_repository.dart';
import '../data/reports_repository.dart';
import 'async_view.dart';

/// PDF copies of the daily report, weekly report and assessment, for
/// families to save, print or forward. One A4 page each.

const _ink = PdfColor.fromInt(0xFF1D1D1F); // the app's ink
const _grey = PdfColor.fromInt(0xFF616161);
const _markLabels = {'present': 'Present', 'late': 'Late', 'absent': 'Absent', 'excused': 'Excused'};
const _homeworkLabels = {'done': 'Done', 'partly': 'Partly done', 'not_done': 'Not done', 'none': 'No homework set'};

/// Noto fonts (with Arabic) when the phone is online; the built-in font
/// otherwise.
Future<pw.ThemeData?> _theme() async {
  try {
    final base = await PdfGoogleFonts.notoSansRegular().timeout(const Duration(seconds: 6));
    final bold = await PdfGoogleFonts.notoSansBold().timeout(const Duration(seconds: 6));
    final arabic = await PdfGoogleFonts.notoNaskhArabicRegular().timeout(const Duration(seconds: 6));
    return pw.ThemeData.withFont(base: base, bold: bold, fontFallback: [arabic]);
  } catch (_) {
    return null;
  }
}

pw.Widget _header(String title, String name, String line) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
        pw.Text('Rattil Quran Academy', style: pw.TextStyle(color: _ink, fontSize: 12, fontWeight: pw.FontWeight.bold)),
        pw.Text(title, style: const pw.TextStyle(color: _grey, fontSize: 12)),
      ]),
      pw.Divider(color: _ink, thickness: 2),
      pw.SizedBox(height: 6),
      pw.Text(name, style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold)),
      pw.Text(line, style: const pw.TextStyle(color: _grey)),
      pw.SizedBox(height: 14),
    ]);

pw.Widget _section(String title, String? body) => body == null || body.trim().isEmpty
    ? pw.SizedBox()
    : pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 10),
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Text(title, style: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: _ink)),
          pw.SizedBox(height: 2),
          pw.Text(body),
        ]),
      );

pw.Widget _table(List<(String, String)> rows) => pw.Table(
      border: pw.TableBorder.all(color: PdfColors.grey300),
      columnWidths: const {0: pw.FlexColumnWidth(2), 1: pw.FlexColumnWidth(3)},
      children: [
        for (final (k, v) in rows)
          pw.TableRow(children: [
            pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text(k, style: pw.TextStyle(fontWeight: pw.FontWeight.bold))),
            pw.Padding(padding: const pw.EdgeInsets.all(6), child: pw.Text(v)),
          ]),
      ],
    );

String _rating(int? r) => r == null ? '-' : '$r / 5  (${scoreLabels[r]})';

pw.Widget _footer(String? by) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pw.SizedBox(height: 16),
      pw.Divider(color: PdfColors.grey300),
      pw.Text(
        '${by == null ? '' : 'Prepared by $by (QC). '}Questions? Message us in the Rattil app.',
        style: const pw.TextStyle(color: _grey, fontSize: 9),
      ),
    ]);

Future<Uint8List> dailyReportPdf(ClassReport r, {bool withFonts = true}) async {
  final theme = withFonts ? await _theme() : null;
  final doc = pw.Document(theme: theme, title: 'Daily report ${r.studentName}');
  final when = r.startsAt.toLocal();
  final time = DateFormat.jm();
  doc.addPage(pw.Page(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(36),
    build: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      _header('Daily class report', r.studentName,
          '${DateFormat('EEEE d MMMM yyyy').format(when)} · ${courseLabel(r.course)}'),
      _table([
        ('Attendance', _markLabels[r.studentMark] ?? 'Not marked'),
        if (r.joinedAt != null)
          ('Joined / left', '${time.format(r.joinedAt!.toLocal())} / ${r.leftAt == null ? '-' : time.format(r.leftAt!.toLocal())}'),
        if (r.minutesTaught != null) ('Minutes taught', '${r.minutesTaught}'),
        if (r.teacherName != null) ('Teacher', r.teacherName!),
        ('Recitation', _rating(r.recitation)),
        ('Tajweed', _rating(r.tajweed)),
        ('Focus', _rating(r.focus)),
        if (r.homeworkStatus != null) ('Last homework', _homeworkLabels[r.homeworkStatus] ?? r.homeworkStatus!),
      ]),
      pw.SizedBox(height: 14),
      _section('What was covered', r.covered),
      _section('To revise', r.mistakes),
      _section('Homework', r.homework),
      _section('From the Teacher', r.teacherNotes),
      _section('Notes from the QC', r.qcNotes),
      _footer(r.qcName),
    ]),
  ));
  return doc.save();
}

Future<Uint8List> weeklyReportPdf(WeeklyReport w, {bool withFonts = true}) async {
  final theme = withFonts ? await _theme() : null;
  final doc = pw.Document(theme: theme, title: 'Weekly report ${w.studentName}');
  final d = DateFormat('d MMM');
  doc.addPage(pw.Page(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(36),
    build: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      _header('Weekly report', w.studentName,
          'Week of ${d.format(w.weekStart)} to ${d.format(w.weekStart.add(const Duration(days: 6)))}${w.course.isEmpty ? '' : ' · ${courseLabel(w.course)}'}'),
      _table([
        ('Classes attended', '${w.attended} of ${w.classesHeld} (${w.attendancePct}%)'),
        ('Late', '${w.late}'),
        ('Absent', '${w.absent}'),
        if (w.avgRecitation != null) ('Recitation (average)', '${w.avgRecitation} / 5'),
        if (w.avgFocus != null) ('Focus (average)', '${w.avgFocus} / 5'),
      ]),
      pw.SizedBox(height: 14),
      if (w.covered.isNotEmpty) ...[
        pw.Text('Lessons this week', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: _ink)),
        for (final c in w.covered) pw.Bullet(text: c),
        pw.SizedBox(height: 8),
      ],
      _section('Summary', w.summary),
      _section('Target for next week', w.nextTarget),
      _footer(w.sentBy),
    ]),
  ));
  return doc.save();
}

Future<Uint8List> assessmentPdf(Assessment a, {bool withFonts = true}) async {
  final theme = withFonts ? await _theme() : null;
  final doc = pw.Document(theme: theme, title: 'Assessment ${a.studentName}');
  doc.addPage(pw.Page(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(36),
    build: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      _header('Placement assessment', a.studentName,
          a.when == null ? '' : DateFormat('EEEE d MMMM yyyy').format(a.when!.toLocal())),
      _table([
        for (final e in assessmentSkills.entries)
          if (a.scores[e.key] != null) (e.value.$1, _rating(a.scores[e.key])),
      ]),
      pw.SizedBox(height: 14),
      _table([
        ('Level', a.level ?? '-'),
        if (a.course != null) ('Recommended course', courseLabel(a.course!)),
        if (a.startPoint != null) ('Starting point', a.startPoint!),
      ]),
      pw.SizedBox(height: 14),
      _section('Strengths', a.strengths),
      _section('What we will work on', a.focusAreas),
      _section('Notes for the family', a.notes),
      _footer(a.assessedBy),
    ]),
  ));
  return doc.save();
}

/// Opens the phone's share sheet (WhatsApp, email, save to Files, print).
Future<void> sharePdf(BuildContext context, Future<Uint8List> Function() build, String filename) async {
  final messenger = ScaffoldMessenger.of(context);
  messenger.showSnackBar(const SnackBar(content: Text('Preparing the PDF...')));
  try {
    final bytes = await build();
    await Printing.sharePdf(bytes: bytes, filename: filename);
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Could not make the PDF. ${friendlyError(e)}')));
  }
}

String pdfName(String kind, String name, DateTime when) =>
    'Rattil-$kind-${name.replaceAll(RegExp(r'[^A-Za-z0-9]'), '')}-${DateFormat('yyyy-MM-dd').format(when.toLocal())}.pdf';
