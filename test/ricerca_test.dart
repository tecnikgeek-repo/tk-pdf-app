// Ricerca: per nome, per parole dentro i documenti, testo nascosto delle scansioni e schermata Cerca.
import 'dart:io';
import 'dart:ui' show Rect;

import 'package:flutter/material.dart' hide Rect;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';
import 'package:tkpdf/documenti.dart' as doc;
import 'package:tkpdf/ricerca.dart';
import 'package:tkpdf/schermata_ricerca.dart';
import 'package:tkpdf/strato_testo.dart';
import 'package:tkpdf/tema.dart';

import 'caratteri.dart';

class _CartellaFinta extends Fake with MockPlatformInterfaceMixin implements PathProviderPlatform {
  _CartellaFinta(this.percorso);
  final String percorso;
  @override
  Future<String?> getApplicationDocumentsPath() async => percorso;
}

String _testo(List<int> byte) {
  final d = PdfDocument(inputBytes: byte);
  final t = PdfTextExtractor(d).extractText();
  d.dispose();
  return t;
}

void main() {
  setUpAll(caricaCaratteri);

  test('maiuscole, accenti, apostrofi e a capo non contano', () {
    expect(schemaRicerca('perche')!.hasMatch('Ecco PERCHÉ'), isTrue);
    expect(schemaRicerca('l\'auto')!.hasMatch('dell’auto'), isTrue);
    expect(schemaRicerca('mario rossi')!.hasMatch('Mario\n Rossi'), isTrue);
    expect(schemaRicerca('1.250')!.hasMatch('1x250'), isFalse);
    expect(schemaRicerca('   '), isNull);
  });

  test('si trova per nome, per frase e per parole sparse', () {
    const pagine = ['Fattura numero 12', 'Importo totale da pagare a Mario Rossi'];
    final nome = cercaNelDocumento('/a/Bolletta luce.pdf', pagine, 'bolletta')!;
    expect(nome.nelNome, isTrue);
    expect(nome.pagina, isNull);
    final frase = cercaNelDocumento('/a/x.pdf', pagine, 'mario rossi')!;
    expect(frase.pagina, 2);
    expect(frase.frase, contains('Mario Rossi'));
    expect(cercaNelDocumento('/a/x.pdf', pagine, 'rossi fattura')!.pagina, 2);
    expect(cercaNelDocumento('/a/Bolletta.pdf', pagine, 'bolletta rossi')!.pagina, 2);
    expect(cercaNelDocumento('/a/x.pdf', pagine, 'rossi bianchi'), isNull);
    expect(cercaNelDocumento('/a/x.pdf', pagine, 'pdf'), isNull, reason: "l'estensione non conta");
  });

  test("l'indice rilegge solo i file cambiati e non conserva le letture interrotte", () async {
    final dir = await Directory.systemTemp.createTemp('tkpdf-indice');
    addTearDown(() => dir.delete(recursive: true));
    final f = File('${dir.path}/a.pdf')..writeAsStringSync('uno');
    var letture = 0;
    IndiceRicerca nuovo() => IndiceRicerca(
        file: File('${dir.path}/ricerca.json'),
        leggi: (p, continua) async {
          if (!continua()) return null;
          letture++;
          return ['testo $letture'];
        });
    final i = nuovo();
    expect(await i.aggiorna(f.path, () => false), isNull);
    expect(await i.noto(f.path), isNull);
    await i.aggiorna(f.path, () => true);
    await i.salva();
    expect(await nuovo().noto(f.path), ['testo 1'], reason: 'resta dopo aver chiuso');
    f.writeAsStringSync('uno due');
    expect(await nuovo().noto(f.path), isNull, reason: 'file cambiato');
  });

  test('la scansione contiene le parole lette sulla foto', () async {
    final dir = Directory('build/prove')..createSync(recursive: true);
    PathProviderPlatform.instance = _CartellaFinta(dir.absolute.path);
    final foto = File('${dir.path}/foto.jpg')..writeAsBytesSync(img.encodeJpg(img.Image(width: 600, height: 800)));
    final percorso = await doc.pdfDaImmagini([foto.path], nome: 'Cercabile', testi: const [
      [
        RigaLetta('Fattura perché “no” – 12 € Жя', Rect.fromLTWH(.1, .1, .5, .03)),
        RigaLetta('Mario Rossi', Rect.fromLTWH(.2, .5, .3, .04)),
      ],
    ]);
    final testo = _testo(await File(percorso).readAsBytes());
    expect(testo, contains('perché'));
    expect(testo, contains('Mario Rossi'));
    File(percorso).copySync('${dir.path}/cercabile.pdf');
    File(percorso).deleteSync();
  });

  test('testo nascosto aggiunto a pagine già fatte, anche ruotate', () async {
    Directory('build/prove').createSync(recursive: true);
    for (final verso in PdfPageRotateAngle.values) {
      final d = PdfDocument();
      d.pageSettings.margins.all = 0;
      final p = d.pages.add();
      p.graphics.drawRectangle(brush: PdfSolidBrush(PdfColor(200, 220, 255)), bounds: const Rect.fromLTWH(0, 0, 300, 100));
      final dritta = await d.save();
      d.dispose();
      // la rotazione si scrive solo su un documento riaperto
      final girato = PdfDocument(inputBytes: dritta);
      girato.pages[0].rotation = verso;
      final prima = await girato.save();
      girato.dispose();
      final aperto = PdfDocument(inputBytes: prima);
      aggiungiStrato(aperto, {0: const [RigaLetta('PAROLA NASCOSTA', Rect.fromLTWH(.1, .2, .4, .03))]});
      final dopo = await aperto.save();
      aperto.dispose();
      expect(_testo(dopo), contains('PAROLA NASCOSTA'));
      File('build/prove/strato-${verso.name}.pdf').writeAsBytesSync(dopo);
    }
  });

  testWidgets('schermata Cerca: trova per nome e per contenuto, e apre alla pagina giusta', (t) async {
    configTk = configPdf;
    t.view.physicalSize = const Size(412, 915) * 2;
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final dir = Directory.systemTemp.createTempSync('tkpdf-cerca');
    addTearDown(() => dir.deleteSync(recursive: true));
    final bolletta = File('${dir.path}/Bolletta luce.pdf')..writeAsStringSync('a');
    final scansione = File('${dir.path}/Scansione (3).pdf')..writeAsStringSync('b');
    Trovato? aperto;
    await t.runAsync(() async {
      await t.pumpWidget(MaterialApp(
        theme: temaKit(),
        home: SchermataRicerca(
          indice: IndiceRicerca(
              file: File('${dir.path}/ricerca.json'),
              leggi: (p, _) async => p.contains('Scansione')
                  ? ['Prima pagina', 'Contratto di affitto: la bolletta della luce è a carico di Mario Rossi']
                  : ['Totale 48,20']),
          elenco: () async => [scansione.path, bolletta.path],
          apri: (_, x) async => aperto = x,
        ),
      ));
      await Future<void>.delayed(const Duration(milliseconds: 600));
    });
    await t.pump();
    expect(find.textContaining('Leggo i documenti'), findsNothing);
    await t.enterText(find.byType(TextField), 'bolletta');
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Trovato nel nome del file'), findsOneWidget);
    expect(find.text('Pagina 2'), findsOneWidget);
    if (autoUpdateGoldenFiles) {
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/cerca.png'));
    }
    await t.runAsync(() async {
      await t.tap(find.text('Pagina 2'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    expect(aperto!.pagina, 2);
    expect(aperto!.daCercare, 'bolletta');
    await t.enterText(find.byType(TextField), 'zzz');
    await t.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Nessun documento'), findsOneWidget);
  });
}
