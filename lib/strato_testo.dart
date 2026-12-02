// Testo nascosto delle scansioni: si vede la foto, ma le parole si possono cercare e copiare.
// Copyright (C) 2026 Pietro De Filippis (TecnikGeek) — AGPL-3.0-or-later, vedi COPYING
import 'dart:math' as math;
import 'dart:ui' show Rect;

import 'package:syncfusion_flutter_pdf/pdf.dart';

/// Riga letta su una foto, con il riquadro in frazione dell'immagine (0..1).
class RigaLetta {
  const RigaLetta(this.testo, this.riquadro);
  final String testo;
  final Rect riquadro;
}

/// Solo lettere che il carattere standard del PDF sa scrivere (Latin-1).
String testoScrivibile(String testo) {
  const cambi = {'’': "'", '‘': "'", '“': '"', '”': '"', '–': '-', '—': '-', '…': '...', '€': 'EUR', '•': '-'};
  final out = StringBuffer();
  for (final codice in testo.runes) {
    final c = String.fromCharCode(codice);
    for (final r in (cambi[c] ?? c).runes) {
      if (r == 9 || r == 10 || r == 13 || r == 0xA0) {
        out.write(' ');
      } else if ((r >= 32 && r < 127) || (r > 0xA0 && r <= 0xFF)) {
        out.writeCharCode(r);
      }
    }
  }
  return out.toString().trim();
}

/// Scrive le righe nel rettangolo [area]. Con [invisibile] si possono scrivere sopra una pagina già fatta;
/// senza, vanno coperte subito dopo dalla foto.
void scriviStrato(PdfGraphics grafica, List<RigaLetta> righe, Rect area, {bool invisibile = false}) {
  final stato = invisibile ? grafica.save() : null;
  if (invisibile) grafica.setTransparency(0);
  final formato = PdfStringFormat(wordWrap: PdfWordWrapType.none);
  final campione = PdfStandardFont(PdfFontFamily.helvetica, 10);
  final pennello = PdfSolidBrush(PdfColor(0, 0, 0));
  for (final riga in righe) {
    final testo = testoScrivibile(riga.testo);
    if (testo.isEmpty) continue;
    final r = Rect.fromLTWH(
        area.left + riga.riquadro.left * area.width,
        area.top + riga.riquadro.top * area.height,
        riga.riquadro.width * area.width,
        riga.riquadro.height * area.height);
    final largo = campione.measureString(testo, format: formato).width;
    if (largo <= 0 || r.width <= 0 || r.height <= 0) continue;
    // largo come la riga nella foto: l'evidenziazione cade sulle parole giuste
    final corpo = math.max(1.0, math.min(10 * r.width / largo, r.height * 1.6));
    grafica.drawString(testo, PdfStandardFont(PdfFontFamily.helvetica, corpo),
        brush: pennello,
        bounds: Rect.fromLTWH(r.left, r.top + (r.height - corpo * 1.15) / 2, r.width * 2 + 20, corpo * 2),
        format: formato);
  }
  if (stato != null) grafica.restore(stato);
}

/// Aggiunge il testo nascosto a pagine già fatte: indice da 0 → righe nella pagina COME SI VEDE a schermo.
void aggiungiStrato(PdfDocument doc, Map<int, List<RigaLetta>> righePerPagina) {
  righePerPagina.forEach((i, righe) {
    if (righe.isEmpty) return;
    final pagina = doc.pages[i];
    final larga = pagina.size.width, alta = pagina.size.height;
    final g = pagina.graphics;
    final stato = g.save();
    // su una pagina ruotata si disegna nel verso originale: si gira il foglio come lo si vede
    var vista = Rect.fromLTWH(0, 0, larga, alta);
    switch (pagina.rotation) {
      case PdfPageRotateAngle.rotateAngle90:
        g.translateTransform(0, alta);
        g.rotateTransform(-90);
        vista = Rect.fromLTWH(0, 0, alta, larga);
      case PdfPageRotateAngle.rotateAngle180:
        g.translateTransform(larga, alta);
        g.rotateTransform(180);
      case PdfPageRotateAngle.rotateAngle270:
        g.translateTransform(larga, 0);
        g.rotateTransform(90);
        vista = Rect.fromLTWH(0, 0, alta, larga);
      case PdfPageRotateAngle.rotateAngle0:
        break;
    }
    scriviStrato(g, righe, vista, invisibile: true);
    g.restore(stato);
  });
}
