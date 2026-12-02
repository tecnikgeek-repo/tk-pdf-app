// Ricerca dei documenti: per nome del file e per parole scritte dentro, anche nelle foto e nelle scansioni.
// Il testo già letto resta in un elenco sul telefono: un file si rilegge solo se cambia.
// Copyright (C) 2026 Pietro De Filippis (TecnikGeek) — AGPL-3.0-or-later, vedi COPYING
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'documenti.dart';
import 'recenti.dart';

const _gruppi = ['aàáâä', 'eèéêë', 'iìíîï', 'oòóôö', 'uùúûü', 'cç', 'nñ', "'’‘`´"];

String _lettera(String c) {
  for (final g in _gruppi) {
    if (g.contains(c)) return '[$g]';
  }
  return RegExp.escape(c);
}

List<String> paroleCercate(String testo) =>
    testo.toLowerCase().trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();

/// Schema di ricerca: non guarda maiuscole, accenti e a capo («perche» trova «perché»).
/// Null se non c'è niente da cercare.
RegExp? schemaRicerca(String testo) {
  final parole = paroleCercate(testo);
  if (parole.isEmpty) return null;
  return RegExp(parole.map((p) => p.split('').map(_lettera).join()).join(r'\s+'), caseSensitive: false);
}

/// Un documento trovato: nel nome, nel testo (con pagina e pezzo di frase) o in tutti e due.
class Trovato {
  const Trovato(this.percorso,
      {this.nelNome = false, this.pagina, this.frase = '', this.evidenza = '', this.daCercare = ''});
  final String percorso;
  final bool nelNome;

  /// Pagina (da 1) della prima parola trovata; null se solo nel nome.
  final int? pagina;
  final String frase;

  /// Pezzo di [frase] da mettere in risalto.
  final String evidenza;

  /// Cosa cercare quando si apre il documento.
  final String daCercare;
}

/// Cerca in un documento di cui si conosce già il testo, pagina per pagina.
///
/// Se la frase c'è tutta di seguito vince quella; altrimenti tutte le parole devono esserci,
/// in qualsiasi ordine, anche in pagine diverse o nel nome.
Trovato? cercaNelDocumento(String percorso, List<String> pagine, String testo) {
  final parole = paroleCercate(testo);
  final frase = schemaRicerca(testo);
  if (frase == null) return null;
  final nome = nomeSenzaEstensione(percorso);
  final nelNome = frase.hasMatch(nome);

  String piano(String s) => s.replaceAll(RegExp(r'\s+'), ' ');
  Trovato da(int pagina, RegExpMatch m, String daCercare) {
    final t = pagine[pagina];
    final inizio = (m.start - 40).clamp(0, t.length);
    final fine = (m.end + 60).clamp(0, t.length);
    final pezzo = '${inizio > 0 ? '…' : ''}${piano(t.substring(inizio, fine)).trim()}${fine < t.length ? '…' : ''}';
    return Trovato(percorso,
        nelNome: nelNome, pagina: pagina + 1, frase: pezzo, evidenza: piano(m.group(0)!), daCercare: daCercare);
  }

  for (var i = 0; i < pagine.length; i++) {
    final m = frase.firstMatch(pagine[i]);
    if (m != null) return da(i, m, testo.trim());
  }
  if (nelNome) return Trovato(percorso, nelNome: true);
  if (parole.length < 2) return null;
  Trovato? prima;
  for (final p in parole) {
    final schema = schemaRicerca(p)!;
    final i = pagine.indexWhere(schema.hasMatch);
    if (i < 0) {
      if (!schema.hasMatch(nome)) return null;
      continue;
    }
    prima ??= da(i, schema.firstMatch(pagine[i])!, p);
  }
  return prima ?? Trovato(percorso, nelNome: true);
}

/// Testo già letto dei documenti, tenuto sul telefono.
class IndiceRicerca {
  IndiceRicerca({required this.leggi, this.file});

  /// Legge il testo di ogni pagina (con il riconoscimento, se la pagina è una foto).
  /// Null = lettura interrotta: non si conserva.
  final Future<List<String>?> Function(String percorso, bool Function() continua) leggi;

  /// Dove si conserva (le prove ne passano uno loro).
  File? file;
  Map<String, dynamic>? _voci;

  Future<File> _dove() async => file ??= File('${(await getApplicationSupportDirectory()).path}/ricerca.json');

  Future<Map<String, dynamic>> _carica() async {
    if (_voci != null) return _voci!;
    try {
      _voci = jsonDecode(await (await _dove()).readAsString()) as Map<String, dynamic>;
    } catch (_) {
      _voci = {}; // prima volta, o elenco rovinato: si rilegge tutto
    }
    return _voci!;
  }

  Future<String> _firma(String percorso) async {
    final s = await File(percorso).stat();
    return '${s.size}-${s.modified.millisecondsSinceEpoch}';
  }

  /// Testo delle pagine se è già stato letto e il file non è cambiato.
  Future<List<String>?> noto(String percorso) async {
    final voce = (await _carica())[percorso];
    if (voce is! Map || voce['firma'] != await _firma(percorso)) return null;
    return (voce['pagine'] as List).cast<String>();
  }

  Future<List<String>?> aggiorna(String percorso, bool Function() continua) async {
    final firma = await _firma(percorso);
    List<String>? pagine;
    try {
      pagine = await leggi(percorso, continua);
    } catch (_) {
      return const []; // con password o rovinato: si cerca solo nel nome, e la prossima volta si riprova
    }
    if (pagine == null) return null;
    (await _carica())[percorso] = {'firma': firma, 'pagine': pagine};
    return pagine;
  }

  Future<void> salva() async {
    final voci = await _carica();
    voci.removeWhere((percorso, _) => !File(percorso).existsSync());
    try {
      final f = await _dove();
      await f.parent.create(recursive: true);
      await scriviSopra(f.path, utf8.encode(jsonEncode(voci)));
    } catch (_) {} // senza spazio: la prossima volta si rilegge
  }
}

/// Tutti i documenti in cui cercare: i recenti e quelli creati con tk-pdf.
Future<List<String>> documentiDaCercare() async {
  final tutti = <String>{...await recenti()};
  final creati = (await cartellaDocumenti())
      .listSync()
      .whereType<File>()
      .where((f) => f.path.toLowerCase().endsWith('.pdf'))
      .toList()
    ..sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
  // stesso percorso scritto in due modi = un documento solo
  final visti = tutti.map((p) => p.replaceAll('\\', '/')).toSet();
  for (final f in creati) {
    if (visti.add(f.path.replaceAll('\\', '/'))) tutti.add(f.path);
  }
  return tutti.toList();
}
