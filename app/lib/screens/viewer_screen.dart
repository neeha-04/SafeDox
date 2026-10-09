import 'dart:convert';
import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:pdfx/pdfx.dart';
import 'package:xml/xml.dart';
import '../services/api.dart';
import '../services/screen_guard.dart';
import '../services/session.dart';

/// Pulls the readable text out of a .docx (a zip containing word/document.xml). Runs in an isolate.
List<String> docxParagraphs(Uint8List bytes) {
  final arc = ZipDecoder().decodeBytes(bytes);
  final f = arc.findFile('word/document.xml');
  if (f == null) throw Exception('This is not a valid Word (.docx) file.');
  final doc = XmlDocument.parse(utf8.decode(f.content as List<int>, allowMalformed: true));
  final out = <String>[];
  for (final p in doc.descendants.whereType<XmlElement>().where((e) => e.name.local == 'p')) {
    final b = StringBuffer();
    for (final e in p.descendants.whereType<XmlElement>()) {
      switch (e.name.local) {
        case 't':
          b.write(e.innerText);
          break;
        case 'tab':
          b.write('    ');
          break;
        case 'br':
          b.write('\n');
          break;
      }
    }
    out.add(b.toString());
  }
  return out;
}

class ViewerScreen extends StatefulWidget {
  const ViewerScreen({super.key, required this.bytes, required this.name});
  final Uint8List bytes;
  final String name;
  @override
  State<ViewerScreen> createState() => _ViewerScreenState();
}

class _ViewerScreenState extends State<ViewerScreen> with WidgetsBindingObserver {
  PdfControllerPinch? pdf;
  Future<List<String>>? docx;
  bool covered = false;

  String get _ext => widget.name.toLowerCase().split('.').last;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ScreenGuard.enable();
    if (_ext == 'pdf') {
      pdf = PdfControllerPinch(document: PdfDocument.openData(widget.bytes));
    } else if (_ext == 'docx') {
      docx = compute(docxParagraphs, widget.bytes);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    // hide the document whenever the app is not in the foreground (app switcher, notification shade…)
    setState(() => covered = s != AppLifecycleState.resumed);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    pdf?.dispose();
    super.dispose();
  }

  Widget _body() {
    if (pdf != null) return PdfViewPinch(controller: pdf!);
    if (docx != null) {
      return FutureBuilder<List<String>>(
        future: docx,
        builder: (c, s) {
          if (s.hasError) return _note('This Word file could not be displayed: ${cleanError(s.error!)}');
          if (!s.hasData) return const Center(child: CircularProgressIndicator());
          return ListView(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 40),
            children: [
              for (final p in s.data!) Padding(padding: const EdgeInsets.only(bottom: 10), child: SelectionContainer.disabled(child: Text(p, style: const TextStyle(fontSize: 15.5, height: 1.45)))),
            ],
          );
        },
      );
    }
    return _note('Old-style Word files (.doc) can\'t be previewed in the app.\nAsk the sender to share it as a PDF or .docx.');
  }

  Widget _note(String t) => Center(child: Padding(padding: const EdgeInsets.all(28), child: Text(t, textAlign: TextAlign.center)));

  @override
  Widget build(BuildContext c) {
    final mark = Text('@${Session.username}',
        style: TextStyle(fontSize: 40, fontWeight: FontWeight.w700, color: Colors.white.withOpacity(0.07)));
    return Scaffold(
      appBar: AppBar(title: Text(widget.name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16))),
      body: covered
          ? const ColoredBox(color: Colors.black, child: Center(child: Icon(Icons.lock_outline, size: 48, color: Colors.white24)))
          : Stack(children: [
              Positioned.fill(child: _body()),
              // watermark with the reader's name, repeated so it can't be cropped out
              IgnorePointer(
                child: Stack(children: [
                  for (final a in const [Alignment(-0.5, -0.75), Alignment(0.5, -0.25), Alignment(-0.5, 0.25), Alignment(0.5, 0.75)])
                    Align(alignment: a, child: Transform.rotate(angle: -0.5, child: mark)),
                ]),
              ),
            ]),
    );
  }
}
