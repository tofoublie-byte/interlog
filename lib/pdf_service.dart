
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:flutter/services.dart';

import 'main.dart';

class PdfService {
  static Future<void> genererRapportJournalier(
    DateTime date,
    List<Intervention> interventions,
  ) async {
    final pdf = pw.Document();

    final liste = interventions.where((item) {
      return item.date.year == date.year &&
          item.date.month == date.month &&
          item.date.day == date.day;
    }).toList();

    liste.sort((a, b) =>
        a.startTime.compareTo(b.startTime));

    final totalMinutes = liste.fold<int>(
      0,
      (total, item) => total + item.durationMinutes,
    );

    String formaterDuree(int minutes) {
      return '${minutes ~/ 60} h '
          '${(minutes % 60).toString().padLeft(2, '0')} min';
    }

    String formaterDate(DateTime valeur) {
      return '${valeur.day.toString().padLeft(2, '0')}/'
          '${valeur.month.toString().padLeft(2, '0')}/'
          '${valeur.year}';
    }

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        build: (context) => [
          pw.Container(
            width: double.infinity,
            padding: const pw.EdgeInsets.all(14),
            decoration: pw.BoxDecoration(
              color: PdfColors.indigo,
              borderRadius: pw.BorderRadius.circular(8),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  'INTERLOG',
                  style: pw.TextStyle(
                    fontSize: 24,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColors.white,
                  ),
                ),
                pw.SizedBox(height: 4),
                pw.Text(
                  'Rapport journalier de maintenance',
                  style: const pw.TextStyle(
                    fontSize: 15,
                    color: PdfColors.white,
                  ),
                ),
                pw.SizedBox(height: 4),
                pw.Text(
                  'Date : ${formaterDate(date)}',
                  style: const pw.TextStyle(
                    fontSize: 12,
                    color: PdfColors.white,
                  ),
                ),
              ],
            ),
          ),

          pw.SizedBox(height: 12),

          pw.Text(
            'Bilan de la journée',
            style: pw.TextStyle(
              fontSize: 16,
              fontWeight: pw.FontWeight.bold,
            ),
          ),

          pw.SizedBox(height: 8),

          pw.Text('Nombre d’interventions : ${liste.length}'),

          pw.Text(
            'Durée totale : ${formaterDuree(totalMinutes)}',
          ),

          pw.SizedBox(height: 20),

          pw.Text(
            'Détail des interventions',
            style: pw.TextStyle(
              fontSize: 16,
              fontWeight: pw.FontWeight.bold,
            ),
          ),

          pw.SizedBox(height: 10),

          if (liste.isEmpty)
            pw.Text('Aucune intervention pour cette journée.'),

          ...liste.map((item) {
            return pw.Container(
              margin: const pw.EdgeInsets.only(bottom: 14),
              padding: const pw.EdgeInsets.all(10),
              decoration: pw.BoxDecoration(
                color: PdfColors.indigo50,
                border: pw.Border.all(
                  color: PdfColors.indigo200,
                ),
                borderRadius: pw.BorderRadius.circular(6),
              ),
              child: pw.Column(
                crossAxisAlignment:
                    pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    'Machine : ${item.machine}',
                    style: pw.TextStyle(
                      fontSize: 13,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColors.indigo900,
                    ),
                  ),

                  pw.SizedBox(height: 5),

                  pw.Text(
                    'Horaire : ${item.startTime} - ${item.endTime}',
                  ),

                  if (item.location.isNotEmpty)
                    pw.Text('Lieu : ${item.location}'),

                  if (item.description.isNotEmpty)
                    pw.Text('Description : ${item.description}'),

                  pw.Text(
                    'Durée : ${formaterDuree(item.durationMinutes)}',
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );

   final bytes = await pdf.save();

final nomFichier =
    'Rapport_${date.year}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}.pdf';

const channel = MethodChannel('interlog/pdf');

await channel.invokeMethod(
  'saveAndOpenPdf',
  {
    'bytes': bytes,
    'fileName': nomFichier,
  },
);
  }
}
