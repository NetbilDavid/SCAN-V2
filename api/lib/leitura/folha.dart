/// Processamento completo de uma foto de gabarito.
///
/// Ponto de entrada público do pipeline OMR:
/// 1. Alinha a foto (detecta folha + homografia)
/// 2. Verifica orientação (correta, invertida, deitada)
/// 3. Lê o gabarito (OMR engine)
/// 4. Gera PDF com resultados
///
/// Produz [FolhaResultado] com imagens (alinhada, alta, leitura),
/// PDF, lista de questões e matérias.
library;

import 'dart:typed_data';

import 'package:folha_detector/folha_detector.dart'
    show
        pageHeight,
        pageWidth,
        paginaJaAlinhada,
        detectAlignedPage,
        detectSheet,
        rectifySheet,
        rectifySheetHd,
        scaleDetection;
import 'package:folha_detector/opencv.dart' as cv;

import 'cnn_classificador.dart';
import 'omr_engine.dart';
import 'orientacao.dart';
import '../arquivos/pdf_generator.dart';

// ── Resultado ────────────────────────────────────────────────────────────────

/// Resultado completo do processamento de uma foto.
class FolhaResultado {
  final bool ok;
  final String? motivo;
  final Uint8List? alinhada;
  final Uint8List? alta;
  final double fatorEscala;
  final Uint8List? leitura;
  final Uint8List? pdf;
  final List<QuestionInfo> questoes;
  final List<Map<String, dynamic>> materias;

  const FolhaResultado({
    required this.ok,
    this.motivo,
    this.alinhada,
    this.alta,
    this.fatorEscala = 1.0,
    this.leitura,
    this.pdf,
    this.questoes = const [],
    this.materias = const [],
  });
}

// ── Constantes ───────────────────────────────────────────────────────────────

const _larguraDeteccao = 1280;
final _altaW = pageWidth * 2;
final _altaH = pageHeight * 2;

// ── API pública ──────────────────────────────────────────────────────────────

/// Processa uma foto JPEG/PNG e retorna o resultado da leitura.
///
/// Quando [cnn] é fornecido, a classificação das bolinhas usa a CNN.
Future<FolhaResultado> processarFoto(Uint8List foto, {CnnClassificador? cnn}) async {
  final alinhado = _alinhar(foto);
  if (alinhado == null) {
    return const FolhaResultado(
      ok: false,
      motivo:
          'Não encontrei a folha na foto. Fotografe de novo com a folha inteira visível.',
    );
  }

  var alinhamento = alinhado;
  final orientacao = verificarOrientacao(alinhamento.alinhada);
  if (orientacao == Orientacao.deitada) {
    return FolhaResultado(
      ok: false,
      motivo:
          'A folha está deitada: o bloco de bolinhas deveria ficar embaixo. '
          'Fotografe de novo com a folha em pé.',
      alta: alinhamento.alta,
      fatorEscala: alinhamento.fator,
    );
  }
  if (orientacao == Orientacao.invertida) alinhamento = _girar180(alinhamento);

  final SheetAnalysis analise;
  try {
    analise = analyzeSheet(alinhamento.alinhada, cnn: cnn);
  } catch (e) {
    return FolhaResultado(
      ok: false,
      motivo:
          'Gabarito não reconhecido: ${e.toString().replaceFirst('Exception: ', '')} '
          'Fotografe de novo com a folha inteira visível.',
      alta: alinhamento.alta,
      fatorEscala: alinhamento.fator,
    );
  }
  if (!analise.valid) {
    return FolhaResultado(
      ok: false,
      motivo: 'Gabarito não reconhecido: ${analise.issues.join(' ')}',
      alta: alinhamento.alta,
      fatorEscala: alinhamento.fator,
    );
  }

  return FolhaResultado(
    ok: true,
    alinhada: alinhamento.alinhada,
    alta: alinhamento.alta,
    fatorEscala: alinhamento.fator,
    leitura: analise.preview,
    pdf: await gerarPdfResultado(analise.questions, materias: analise.materias),
    questoes: analise.questions,
    materias: analise.materias,
  );
}

// ── Alinhamento ──────────────────────────────────────────────────────────────

class _Alinhamento {
  final Uint8List alinhada;
  final Uint8List? alta;
  final double fator;
  const _Alinhamento(this.alinhada, {this.alta, this.fator = 1.0});
}

_Alinhamento _girar180(_Alinhamento a) => _Alinhamento(
      _girarImagem180(a.alinhada),
      alta: a.alta == null ? null : _girarImagem180(a.alta!),
      fator: a.fator,
    );

Uint8List _girarImagem180(Uint8List bytes) {
  final imagem = cv.imdecode(bytes, cv.IMREAD_UNCHANGED);
  final girada = cv.rotate(imagem, cv.ROTATE_180);
  imagem.dispose();
  try {
    return Uint8List.fromList(cv.imencode('.png', girada).$2);
  } finally {
    girada.dispose();
  }
}

_Alinhamento? _alinhar(Uint8List bytes) {
  // Se já é uma página alinhada (dimensões corretas + fiduciais), retorna direto.
  {
    final cinza = cv.imdecode(bytes, cv.IMREAD_GRAYSCALE);
    final pronta = !cinza.isEmpty && paginaJaAlinhada(cinza);
    cinza.dispose();
    if (pronta) return _Alinhamento(bytes);
  }

  final foto = cv.imdecode(bytes, cv.IMREAD_COLOR);
  if (foto.isEmpty) {
    foto.dispose();
    return null;
  }
  final ehAlta = foto.cols > pageWidth * 1.3;

  // Reduz para detecção.
  final escala =
      foto.cols > _larguraDeteccao ? _larguraDeteccao / foto.cols : 1.0;
  final pequena = escala < 1
      ? cv.resize(foto, (0, 0),
          fx: escala, fy: escala, interpolation: cv.INTER_AREA)
      : foto.clone();
  final cinza = cv.cvtColor(pequena, cv.COLOR_BGR2GRAY);
  try {
    final folha = detectAlignedPage(cinza) ?? detectSheet(cinza);
    if (folha == null) {
      // Sem detecção: se proporção A4, redimensiona direto.
      final proporcao = foto.rows / foto.cols;
      if ((proporcao - 297 / 210).abs() > 0.03) return null;
      final pagina = cv.resize(foto, (pageWidth, pageHeight),
          interpolation: cv.INTER_AREA);
      final paginaBytes = Uint8List.fromList(cv.imencode('.png', pagina).$2);
      pagina.dispose();
      Uint8List? altaBytes;
      if (ehAlta) {
        final paginaAlta = cv.resize(foto, (_altaW, _altaH),
            interpolation: cv.INTER_AREA);
        altaBytes = Uint8List.fromList(cv.imencode('.png', paginaAlta).$2);
        paginaAlta.dispose();
      }
      return _Alinhamento(paginaBytes,
          alta: altaBytes, fator: altaBytes != null ? 2.0 : 1.0);
    }

    // Retifica com homografia.
    final deteccao = scaleDetection(folha, 1 / escala);
    final pagina = rectifySheet(foto, deteccao);
    final paginaBytes = Uint8List.fromList(cv.imencode('.png', pagina).$2);
    pagina.dispose();
    Uint8List? altaBytes;
    if (ehAlta) {
      final paginaAlta = rectifySheetHd(foto, deteccao);
      altaBytes = Uint8List.fromList(cv.imencode('.png', paginaAlta).$2);
      paginaAlta.dispose();
    }
    return _Alinhamento(paginaBytes,
        alta: altaBytes, fator: altaBytes != null ? 2.0 : 1.0);
  } finally {
    foto.dispose();
    pequena.dispose();
    cinza.dispose();
  }
}
