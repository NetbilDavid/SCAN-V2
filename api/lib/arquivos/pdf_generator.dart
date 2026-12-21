/// Geração de PDF com resultados da leitura OMR.
///
/// Produz PDFs A4 idênticos ao gabarito original com as respostas
/// marcadas preenchidas em preto. Inclui fiduciais nos cantos,
/// grid de blocos com números, bolinhas e cabeçalho de matérias.
///
/// Layout fixo: 4 blocos × 13 questões × 4 alternativas (A-D).
library;

import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../leitura/omr_engine.dart';

// ── Constantes do layout ─────────────────────────────────────────────────────

const List<String> _alternativas = ['A', 'B', 'C', 'D'];
const int _numBlocos = 4;
const int _questoesPorBloco = 13;

/// Dimensões A4 em pontos PDF (1 pt = 1/72 pol).
const double _pageW = 595.27;
const double _pageH = 841.89;
const double _margin = 36.85; // 1.3 cm

const double _contentW = _pageW - 2 * _margin;
const double _headerBorder = 1.5;

/// Fiduciais nos cantos.
const double _ancoraTamanho = 22.68; // 0.8 cm
const double _ancoraInset = 19.84; // 0.7 cm

/// Grid de questões.
const double _rowH = 26;
const double _letrasH = 14;
final double _blocosH = _questoesPorBloco * _rowH;
final double _gabaritoTotalH = _letrasH + _blocosH;
final double _yBlocosTop = _margin + _gabaritoTotalH - 15;
final double _blocoW = _contentW / _numBlocos;
const double _numColW = 22;
final double _altW = (_blocoW - _numColW) / _alternativas.length;
const double _raio = 8;

const PdfColor _corPreto = PdfColors.black;
const PdfColor _corBranco = PdfColors.white;

// ── Posições pré-calculadas ──────────────────────────────────────────────────

class _CirclePos {
  final double x, y;
  _CirclePos(this.x, this.y);
}

final Map<String, _CirclePos> _posicoes = () {
  final posicoes = <String, _CirclePos>{};
  for (int blocoIdx = 0; blocoIdx < _numBlocos; blocoIdx++) {
    final bx = _margin + blocoIdx * _blocoW;
    for (int j = 0; j < _questoesPorBloco; j++) {
      final questao = blocoIdx * _questoesPorBloco + j + 1;
      final ry = _yBlocosTop - j * _rowH;
      final cy = ry - _rowH / 2;
      for (int k = 0; k < _alternativas.length; k++) {
        final alt = _alternativas[k];
        final cx = bx + _numColW + k * _altW + _altW / 2;
        posicoes['$questao-$alt'] = _CirclePos(cx, cy);
      }
    }
  }
  return posicoes;
}();

// ── Distribuição de questões ─────────────────────────────────────────────────

List<Map<String, int>> _calcularDistribuicao(int quantidade) {
  final blocos = <Map<String, int>>[];
  var restante = quantidade;
  for (int i = 0; i < _numBlocos; i++) {
    final inicio = i * _questoesPorBloco + 1;
    final preenchidas =
        restante < _questoesPorBloco ? restante : _questoesPorBloco;
    restante -= preenchidas;
    if (restante < 0) restante = 0;
    blocos.add({
      'numero_bloco': i + 1,
      'inicio': inicio,
      'preenchidas': preenchidas,
      'capacidade': _questoesPorBloco,
    });
  }
  return blocos;
}

// ── API pública ──────────────────────────────────────────────────────────────

/// Gera PDF com as respostas de uma folha.
Future<Uint8List> gerarPdfResultado(
  List<QuestionInfo> questoes, {
  List<Map<String, dynamic>> materias = const [],
}) =>
    gerarPdfLote([questoes], materias: [materias]);

/// Gera PDF consolidado com múltiplas folhas (uma página por folha).
Future<Uint8List> gerarPdfLote(
  List<List<QuestionInfo>> gabaritos, {
  List<List<Map<String, dynamic>>>? materias,
}) async {
  final pdf = pw.Document();
  for (var i = 0; i < gabaritos.length; i++) {
    final cab = (materias != null && i < materias.length)
        ? materias[i]
        : const <Map<String, dynamic>>[];
    pdf.addPage(_paginaResultado(gabaritos[i], cab));
  }
  final bytes = await pdf.save();
  return Uint8List.fromList(bytes);
}

// ── Construção da página ─────────────────────────────────────────────────────

pw.Page _paginaResultado(
    List<QuestionInfo> questions, List<Map<String, dynamic>> materias) {
  final blocos = _calcularDistribuicao(questions.length);
  final respostas = <int, QuestionInfo>{};
  for (final q in questions) {
    respostas[q.number] = q;
  }

  return pw.Page(
    pageFormat: PdfPageFormat.a4,
    margin: pw.EdgeInsets.zero,
    build: (context) {
      return pw.CustomPaint(
        size: const PdfPoint(_pageW, _pageH),
        painter: (canvas, size) {
          final fontBold = PdfFont.helveticaBold(context.document);
          _desenharAncoras(canvas);
          _desenharBlocos(canvas, blocos, respostas, fontBold,
              numeroNaColuna: materias.isNotEmpty);
          if (materias.isNotEmpty) {
            _desenharTitulos(canvas, materias, fontBold);
          }
        },
      );
    },
  );
}

// ── Desenho ──────────────────────────────────────────────────────────────────

void _desenharAncoras(PdfGraphics canvas) {
  final metade = _ancoraTamanho / 2;
  final posicoes = [
    [_ancoraInset, _pageH - _ancoraInset],
    [_pageW - _ancoraInset, _pageH - _ancoraInset],
    [_pageW - _ancoraInset, _ancoraInset],
    [_ancoraInset, _ancoraInset],
  ];
  canvas.setFillColor(_corPreto);
  for (final pos in posicoes) {
    canvas.drawRect(
        pos[0] - metade, pos[1] - metade, _ancoraTamanho, _ancoraTamanho);
    canvas.fillPath();
  }
}

void _desenharBlocos(
  PdfGraphics canvas,
  List<Map<String, int>> blocos,
  Map<int, QuestionInfo> respostas,
  PdfFont fontBold, {
  bool numeroNaColuna = false,
}) {
  final x = _margin;

  // Fundo branco das células.
  for (int i = 0; i < blocos.length; i++) {
    final bloco = blocos[i];
    final bx = x + i * _blocoW;
    for (int j = 0; j < bloco['capacidade']!; j++) {
      final ry = _yBlocosTop - j * _rowH;
      canvas.setFillColor(_corBranco);
      canvas.drawRect(bx, ry - _rowH, _blocoW, _rowH);
      canvas.fillPath();
    }
  }

  // Linhas verticais entre blocos.
  canvas.setStrokeColor(_corPreto);
  canvas.setLineWidth(1);
  for (int i = 1; i < _numBlocos; i++) {
    final lx = x + i * _blocoW;
    canvas.drawLine(lx, _yBlocosTop, lx, _yBlocosTop - _blocosH);
    canvas.strokePath();
  }

  // Borda externa.
  canvas.setStrokeColor(_corPreto);
  canvas.setLineWidth(_headerBorder);
  canvas.drawRect(x, _yBlocosTop - _blocosH, _contentW, _blocosH);
  canvas.strokePath();

  // Números e bolinhas.
  for (int i = 0; i < blocos.length; i++) {
    final bloco = blocos[i];
    final bx = x + i * _blocoW;

    for (int j = 0; j < bloco['capacidade']!; j++) {
      final questao = bloco['inicio']! + j;
      final ativa = respostas.containsKey(questao);
      final corTexto = ativa ? _corPreto : _corBranco;
      final numY = _yBlocosTop - j * _rowH - _rowH / 2 - 4;

      final numero = numeroNaColuna ? j + 1 : questao;
      _drawRight(
          canvas, fontBold, 11, '$numero', bx + _numColW - 4, numY, corTexto);

      final q = respostas[questao];
      for (int k = 0; k < _alternativas.length; k++) {
        final alt = _alternativas[k];
        final pos = _posicoes['$questao-$alt']!;

        var marcada = false;
        if (q != null && q.status == 'MARCADA') {
          for (final a in q.alternatives) {
            if (a.label == alt && a.state == 1) {
              marcada = true;
              break;
            }
          }
        }

        canvas.setStrokeColor(corTexto);
        canvas.setLineWidth(1.2);

        if (marcada) {
          canvas.setFillColor(_corPreto);
          _drawCircle(canvas, pos.x, pos.y, _raio);
          canvas.fillAndStrokePath();
          _drawCentered(
              canvas, fontBold, 7, alt, pos.x, pos.y - 2.5, _corBranco);
        } else {
          canvas.setFillColor(_corBranco);
          _drawCircle(canvas, pos.x, pos.y, _raio);
          canvas.fillAndStrokePath();
          _drawCentered(
              canvas, fontBold, 7, alt, pos.x, pos.y - 2.5, corTexto);
        }
      }
    }
  }
}

void _desenharTitulos(PdfGraphics canvas,
    List<Map<String, dynamic>> materias, PdfFont fontBold) {
  const rotuloH = 16.0, materiaH = 18.0;
  final rotuloY = _yBlocosTop;
  final materiaY = rotuloY + rotuloH;
  final porColuna = {
    for (final m in materias) (m['coluna'] as int) - 1: m
  };

  // Rótulos "BLOCO 01", "BLOCO 02" etc.
  for (final e in porColuna.entries) {
    final bx = _margin + e.key * _blocoW;
    final bloco = (e.value['bloco'] as int).toString().padLeft(2, '0');
    _caixaTexto(
        canvas, fontBold, bx, bx + _blocoW, rotuloY, rotuloH, 'BLOCO $bloco', 9);
  }

  // Nomes das matérias (podem abranger múltiplas colunas).
  var i = 0;
  while (i < _numBlocos) {
    final m = porColuna[i];
    if (m == null) {
      i++;
      continue;
    }
    var fim = i;
    while (porColuna[fim + 1] != null &&
        porColuna[fim + 1]!['materia'] == m['materia'] &&
        (porColuna[fim + 1]!['bloco'] as int) >
            (porColuna[fim]!['bloco'] as int)) {
      fim++;
    }
    final x0 = _margin + i * _blocoW, x1 = _margin + (fim + 1) * _blocoW;
    _caixaTexto(canvas, fontBold, x0, x1, materiaY, materiaH,
        (m['materia'] as String?) ?? '', 10);
    i = fim + 1;
  }
}

void _caixaTexto(PdfGraphics canvas, PdfFont font, double x0, double x1,
    double y, double h, String texto, double fonteMax) {
  canvas.setStrokeColor(_corPreto);
  canvas.setFillColor(_corBranco);
  canvas.setLineWidth(1);
  canvas.drawRect(x0, y, x1 - x0, h);
  canvas.fillAndStrokePath();
  if (texto.isEmpty) return;
  var fonte = fonteMax;
  while (fonte > 5 &&
      font.stringMetrics(texto).advanceWidth * fonte > (x1 - x0) - 6) {
    fonte -= 0.5;
  }
  _drawCentered(canvas, font, fonte, texto, (x0 + x1) / 2,
      y + (h - fonte * 0.7) / 2, _corPreto);
}

// ── Primitivas de desenho ────────────────────────────────────────────────────

void _drawCircle(PdfGraphics canvas, double cx, double cy, double r) {
  const double k = 0.5522847498; // (4/3)(√2 - 1) para Bézier
  final kr = k * r;
  canvas.moveTo(cx + r, cy);
  canvas.curveTo(cx + r, cy + kr, cx + kr, cy + r, cx, cy + r);
  canvas.curveTo(cx - kr, cy + r, cx - r, cy + kr, cx - r, cy);
  canvas.curveTo(cx - r, cy - kr, cx - kr, cy - r, cx, cy - r);
  canvas.curveTo(cx + kr, cy - r, cx + r, cy - kr, cx + r, cy);
}

void _drawCentered(PdfGraphics canvas, PdfFont font, double size, String text,
    double x, double y, PdfColor color) {
  final w = font.stringMetrics(text).advanceWidth * size;
  canvas.setFillColor(color);
  canvas.drawString(font, size, text, x - w / 2, y);
}

void _drawRight(PdfGraphics canvas, PdfFont font, double size, String text,
    double x, double y, PdfColor color) {
  final w = font.stringMetrics(text).advanceWidth * size;
  canvas.setFillColor(color);
  canvas.drawString(font, size, text, x - w, y);
}
