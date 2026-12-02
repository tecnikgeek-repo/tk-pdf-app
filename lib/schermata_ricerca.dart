// Schermata «Cerca»: trova i documenti per nome e per parole scritte dentro, anche nelle scansioni.
// Copyright (C) 2026 Pietro De Filippis (TecnikGeek) — AGPL-3.0-or-later, vedi COPYING
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import 'recenti.dart';
import 'ricerca.dart';
import 'tema.dart';
import 'testo.dart';
import 'visualizza.dart';

class SchermataRicerca extends StatefulWidget {
  const SchermataRicerca({super.key, this.indice, this.elenco = documentiDaCercare, this.apri});

  /// Le prove passano un indice, un elenco e un'apertura finti.
  final IndiceRicerca? indice;
  final Future<List<String>> Function() elenco;
  final Future<void> Function(BuildContext context, Trovato trovato)? apri;

  @override
  State<SchermataRicerca> createState() => _SchermataRicercaState();
}

class _SchermataRicercaState extends State<SchermataRicerca> {
  late final IndiceRicerca _indice = widget.indice ?? IndiceRicerca(leggi: testoDellePagine);
  final _campo = TextEditingController();
  final Map<String, List<String>> _testi = {};
  List<String> _file = const [];
  Timer? _attesa;
  String _cercato = '';
  List<Trovato> _trovati = const [];
  int _letti = 0;
  bool _lettura = true;

  @override
  void initState() {
    super.initState();
    _leggiTutto();
  }

  @override
  void dispose() {
    _attesa?.cancel();
    _campo.dispose();
    super.dispose();
  }

  /// Legge i documenti non ancora letti; intanto si può già cercare in quelli pronti.
  Future<void> _leggiTutto() async {
    if (mounted) setState(() => _lettura = true);
    var nuovi = false;
    try {
      _file = await widget.elenco();
      final daLeggere = <String>[];
      for (final f in _file) {
        final noto = await _indice.noto(f);
        if (noto == null) {
          daLeggere.add(f);
        } else {
          _testi[f] = noto;
        }
      }
      _letti = _file.length - daLeggere.length;
      _cerca();
      for (final f in daLeggere) {
        if (!mounted) break;
        final pagine = await _indice.aggiorna(f, () => mounted);
        if (pagine == null) break; // schermata chiusa a metà lettura
        _testi[f] = pagine;
        nuovi = true;
        _letti++;
        _cerca();
      }
    } catch (_) {
      // un file sparito a metà: restano i documenti già letti
    } finally {
      if (nuovi) await _indice.salva();
      if (mounted) setState(() => _lettura = false);
    }
  }

  void _cerca() {
    if (!mounted) return;
    setState(() {
      _cercato = _campo.text.trim();
      // prima i documenti col nome giusto, poi quelli che hanno la parola dentro
      final trovati = [for (final f in _file) ?cercaNelDocumento(f, _testi[f] ?? const [], _cercato)];
      _trovati = [...trovati.where((t) => t.nelNome), ...trovati.where((t) => !t.nelNome)];
    });
  }

  Future<void> _apri(Trovato t) async {
    if (!File(t.percorso).existsSync()) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Il file non esiste più.')));
      return;
    }
    if (widget.apri != null) {
      await widget.apri!(context, t);
    } else {
      await apriPdf(context, t.percorso, cerca: t.daCercare, pagina: t.pagina);
    }
    if (mounted && !_lettura) await _leggiTutto();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: grigio100,
      body: Column(children: [
        TestataSemplice(titolo: 'Cerca', indietro: () => Navigator.of(context).pop()),
        Container(
          color: bianco,
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: TextField(
            controller: _campo,
            autofocus: true,
            textInputAction: TextInputAction.search,
            onChanged: (_) {
              _attesa?.cancel();
              _attesa = Timer(const Duration(milliseconds: 250), _cerca);
            },
            onSubmitted: (_) => _cerca(),
            decoration: InputDecoration(
              hintText: 'Nome del file o parole scritte dentro',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: ValueListenableBuilder<TextEditingValue>(
                valueListenable: _campo,
                builder: (_, v, _) => v.text.isEmpty
                    ? const SizedBox.shrink()
                    : IconButton(
                        tooltip: 'Cancella',
                        icon: const Icon(Icons.close, size: 20),
                        onPressed: () {
                          _campo.clear();
                          _cerca();
                        },
                      ),
              ),
            ),
          ),
        ),
        if (_lettura) _statoLettura(),
        Expanded(child: _risultati()),
      ]),
    );
  }

  Widget _statoLettura() => Container(
        color: bianco,
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          LinearProgressIndicator(
            value: _file.isEmpty ? null : _letti / _file.length,
            minHeight: 6,
            color: accento,
            backgroundColor: grigio200,
            borderRadius: BorderRadius.circular(3),
          ),
          const SizedBox(height: 6),
          Text('Leggo i documenti: $_letti di ${_file.length}',
              style: const TextStyle(color: grigio500, fontSize: 12.5)),
        ]),
      );

  Widget _risultati() {
    if (_cercato.isEmpty) {
      return _messaggio(
          Icons.manage_search,
          'Scrivi una parola: la cerco nei nomi dei file e dentro i documenti, '
          'anche in quelli scansionati.');
    }
    if (_trovati.isEmpty) {
      return _messaggio(Icons.search_off,
          _lettura ? 'Ancora niente: sto leggendo i documenti.' : 'Nessun documento con «$_cercato».');
    }
    return ListView.separated(
      padding: EdgeInsets.fromLTRB(14, 14, 14, MediaQuery.of(context).padding.bottom + 20),
      itemCount: _trovati.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (_, i) => _scheda(_trovati[i]),
    );
  }

  Widget _messaggio(IconData icona, String testo) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icona, size: 54, color: grigio300),
            const SizedBox(height: 12),
            Text(testo, textAlign: TextAlign.center, style: const TextStyle(color: grigio500, fontSize: 14)),
          ]),
        ),
      );

  Widget _scheda(Trovato t) {
    return CardTk(
      onTap: () => _apri(t),
      padding: const EdgeInsets.all(14),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Icon(Icons.picture_as_pdf, color: accento),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text.rich(_risalto(nomeFile(t.percorso), schemaRicerca(_cercato)),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600, color: navy, fontSize: 14.5)),
            const SizedBox(height: 3),
            Text(t.pagina == null ? 'Trovato nel nome del file' : 'Pagina ${t.pagina}',
                style: const TextStyle(color: grigio500, fontSize: 12)),
            if (t.frase.isNotEmpty) ...[
              const SizedBox(height: 5),
              Text.rich(_risalto(t.frase, schemaRicerca(t.evidenza)),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: navy2, fontSize: 13, height: 1.35)),
            ],
          ]),
        ),
      ]),
    );
  }

  TextSpan _risalto(String testo, RegExp? schema) {
    final m = schema?.firstMatch(testo);
    if (m == null) return TextSpan(text: testo);
    return TextSpan(children: [
      TextSpan(text: testo.substring(0, m.start)),
      TextSpan(
          text: testo.substring(m.start, m.end),
          style: const TextStyle(backgroundColor: Color(0xFFFDE68A), fontWeight: FontWeight.w700)),
      TextSpan(text: testo.substring(m.end)),
    ]);
  }
}
