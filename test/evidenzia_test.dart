// La parola trovata si deve evidenziare anche in fondo a un documento lungo: visualizzatore vero con pdfium vero.
// Gira solo dove c'è la libreria pdfium (variabile PDFIUM_DLL); altrove si salta.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart' as rx;
import 'package:syncfusion_flutter_pdf/pdf.dart';
import 'package:tkpdf/strato_testo.dart';
import 'package:tkpdf/tema.dart';
import 'package:tkpdf/visualizza.dart';

void main() {
  final pdfium = Platform.environment['PDFIUM_DLL'];

  testWidgets('parola a pagina 10: trovata ed evidenziata', skip: pdfium == null, (t) async {
    configTk = configPdf;
    t.view.physicalSize = const Size(412, 915) * 2;
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    late String percorso;
    await t.runAsync(() async {
      rx.Pdfrx.pdfiumModulePath = pdfium;
      await rx.pdfrxInitialize(tmpPath: Directory.systemTemp.path);
      final d = PdfDocument();
      for (var i = 1; i <= 10; i++) {
        scriviStrato(d.pages.add().graphics, [RigaLetta('parola$i', const Rect.fromLTWH(.1, .1, .3, .03))],
            const Rect.fromLTWH(0, 0, 500, 700));
      }
      final f = File('build/dieci.pdf')..createSync(recursive: true);
      f.writeAsBytesSync(await d.save());
      percorso = f.absolute.path;
    });
    await t.pumpWidget(MaterialApp(
        theme: temaKit(), home: SchermataVisualizza(percorso: percorso, cerca: 'parola10', pagina: 10)));
    for (var i = 0; i < 40; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('1 di 1'), findsOneWidget);
    expect(find.text('10 / 10'), findsOneWidget);
    if (autoUpdateGoldenFiles) {
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/evidenzia.png'));
    }
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
  });
}
