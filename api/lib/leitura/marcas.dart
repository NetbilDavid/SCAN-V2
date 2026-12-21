/// Medição física de cada bolinha do gabarito via template matching.
///
/// Para cada bolinha:
/// 1. Extrai patch 65×65 centrado na bolinha
/// 2. Normaliza pelo 75° percentil do anel externo (papel)
/// 3. Template matching com 4 níveis de desfoque
/// 4. Subtrai template impresso, obtém resto (tinta do aluno)
/// 5. Calcula 10 métricas sobre o resto
/// 6. Normaliza força em z-score robusto (mediana + MAD) por folha
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:folha_detector/opencv.dart' as cv;

import 'modelo_bolinhas.dart';

// ── Constantes ───────────────────────────────────────────────────────────────

/// Limiar de tinta para detecção de traços externos.
const _tintaTraco = 0.22;

/// Piso do desvio (sigma) para evitar divisão por quase-zero.
const _pisoSigma = 0.012;

/// Limiar de miolo médio acima do qual a folha inteira é "pintada".
const _folhaPintada = 0.06;

/// Limiar para ignorar pixel impresso no cálculo de completude.
const _letraImpressa = 0.15;

/// Janela do box-blur para suavização.
const _suavizacao = 7;

/// Fração do P90 usada como limiar binário do miolo.
const _limiarRelativo = 0.4;

/// Fração mínima de tinta no pedaço para contar como "coberto".
const _tintaDoPedaco = 0.35;

// ── Patch de medição ─────────────────────────────────────────────────────────

const _metade = 32;
const _lado = 2 * _metade + 1; // 65
const _raioMolde = 16.7;

/// Raio do miolo: 72% do raio do molde.
const _rm2 = (0.72 * _raioMolde) * (0.72 * _raioMolde);

/// Desfoques testados para encontrar o melhor encaixe.
const _desfoques = [0.0, 0.8, 1.4, 2.0];

// ── Resultado ────────────────────────────────────────────────────────────────

/// Medições de uma bolinha individual.
class MedidaBolinha {
  /// Média de tinta na região do miolo.
  final double miolo;

  /// Fração de pixels com tinta no miolo (pós-suavização).
  final double preenchimento;

  /// Maior buraco (região sem tinta) relativo ao miolo.
  final double maiorBuraco;

  /// Tinta nos 3 setores abaixo da bolinha (detecta linha horizontal).
  final double foraBaixo;

  /// Tinta nos 3 setores à direita (detecta traço).
  final double foraDireita;

  /// Fração das 24 fatias angulares com tinta (dispersão direcional).
  final double direcoes;

  /// Fração das 36 fatias da borda coberta (circularidade da marca).
  final double bordaCoberta;

  /// Harmônico de 4ª ordem do perfil angular (sinal de cruz/X).
  final double cruz;

  /// Deslocamento do centro de massa relativo ao raio.
  final double deslocamento;

  /// Fração dos pedaços com tinta suficiente (preenchimento espacial).
  final double completude;

  /// Z-score robusto da tinta (calculado por folha, não por bolinha).
  double forca = 0;

  MedidaBolinha(
    this.miolo, {
    this.preenchimento = 0,
    this.maiorBuraco = 1,
    this.foraBaixo = 0,
    this.foraDireita = 0,
    this.direcoes = 0,
    this.bordaCoberta = 0,
    this.cruz = 0,
    this.deslocamento = 0,
    this.completude = 0,
  });
}

// ── Moldes pré-computados ────────────────────────────────────────────────────

/// Moldes normalizados por desfoque × orientação.
final Map<double, List<Float32List>> _moldes = () {
  final png =
      cv.imdecode(base64Decode(moldeBolinhasPng), cv.IMREAD_GRAYSCALE);
  final porDesfoque = <double, List<Float32List>>{};
  for (final s in _desfoques) {
    final img = s == 0 ? png.clone() : cv.gaussianBlur(png, (0, 0), s);
    final d = img.data;
    porDesfoque[s] = [
      for (var l = 0; l < 4; l++)
        Float32List.fromList([
          for (var y = 0; y < _lado; y++)
            for (var x = 0; x < _lado; x++)
              1 - d[y * img.cols + l * _lado + x] / 255.0,
        ]),
    ];
    img.dispose();
  }
  png.dispose();
  return porDesfoque;
}();

// ── Índices pré-computados ───────────────────────────────────────────────────

/// Disco de raio 21 px para ajuste de posição.
final List<int> _discoAjuste = [
  for (var y = 0; y < _lado; y++)
    for (var x = 0; x < _lado; x++)
      if ((x - _metade) * (x - _metade) + (y - _metade) * (y - _metade) <=
          21 * 21)
        y * _lado + x,
];

/// Miolo: disco de raio 72% do molde.
final List<int> _miolo = [
  for (var y = 0; y < _lado; y++)
    for (var x = 0; x < _lado; x++)
      if ((x - _metade) * (x - _metade) + (y - _metade) * (y - _metade) <=
          _rm2)
        y * _lado + x,
];

/// Pedaços para cálculo de completude: 1 centro + 8 internos + 16 externos.
final List<List<int>> _pedacos = () {
  final out = [for (var i = 0; i < 25; i++) <int>[]];
  for (var y = -_metade; y <= _metade; y++) {
    for (var x = -_metade; x <= _metade; x++) {
      final raio =
          math.sqrt((x * x + y * y).toDouble()) / (0.82 * _raioMolde);
      if (raio > 1) continue;
      final volta =
          (math.atan2(y.toDouble(), x.toDouble()) + math.pi) / (2 * math.pi);
      final p = raio < 0.2
          ? 0
          : (raio < 0.6
              ? 1 + (volta * 8).floor() % 8
              : 9 + (volta * 16).floor() % 16);
      out[p].add((y + _metade) * _lado + x + _metade);
    }
  }
  return out;
}();

// ── API pública ──────────────────────────────────────────────────────────────

/// Mede todas as bolinhas de uma folha.
///
/// [centros] é lista de (cx, cy, orientação 0-3) em coordenadas da imagem.
/// Retorna medidas na mesma ordem, `null` para bolinhas fora dos limites.
List<MedidaBolinha?> medirBolinhas(
    cv.Mat gray, List<(int, int, int)> centros) {
  final p = _preparar(gray, centros);

  final medidas = <MedidaBolinha?>[];
  for (var b = 0; b < centros.length; b++) {
    final t = p.tintas[b];
    final e = p.encaixes[b];
    if (t == null || e == null) {
      medidas.add(null);
      continue;
    }
    final molde = _moldes[p.desfoque]![centros[b].$3];
    final resto = Float32List(_lado * _lado);
    final impresso = Float32List(_lado * _lado);
    for (var i = 0; i < resto.length; i++) {
      impresso[i] = p.k * _m(molde, i, e.$1, e.$2);
      resto[i] = math.max(0, t[i] - impresso[i]);
    }
    medidas.add(_medir(resto, impresso));
  }

  // Normaliza força por z-score robusto (mediana + MAD).
  final miolos = [for (final m in medidas) if (m != null) m.miolo]..sort();
  if (miolos.isEmpty) return medidas;
  final mu = miolos[miolos.length ~/ 2];
  if (mu > _folhaPintada) {
    for (final m in medidas) {
      if (m == null) continue;
      m.forca = m.miolo > _folhaPintada ? 8 : 0;
    }
    return medidas;
  }
  final desvios = [for (final v in miolos) (v - mu).abs()]..sort();
  final sigma = math.max(1.4826 * desvios[desvios.length ~/ 2], _pisoSigma);
  for (final m in medidas) {
    if (m != null) m.forca = (m.miolo - mu) / sigma;
  }
  return medidas;
}

// ── Extração de tinta ────────────────────────────────────────────────────────

/// Extrai e normaliza o patch de tinta centrado em (cx, cy).
Float32List? _tinta(Uint8List img, int w, int h, int cx, int cy) {
  if (cx - _metade < 0 ||
      cy - _metade < 0 ||
      cx + _metade >= w ||
      cy + _metade >= h) {
    return null;
  }
  final cinza = Float32List(_lado * _lado);
  final anel = <double>[];
  for (var y = 0; y < _lado; y++) {
    for (var x = 0; x < _lado; x++) {
      final v = img[(cy - _metade + y) * w + cx - _metade + x].toDouble();
      cinza[y * _lado + x] = v;
      final dx = x - _metade, dy = y - _metade, d2 = dx * dx + dy * dy;
      if (d2 >= 22 * 22 && d2 <= 31 * 31) anel.add(v);
    }
  }
  // Normaliza pelo 75° percentil do anel (nível do papel).
  anel.sort();
  final papel = math.max(anel[(anel.length * 0.75).floor()], 1.0);
  for (var i = 0; i < cinza.length; i++) {
    cinza[i] = (1 - cinza[i] / papel).clamp(0.0, 1.0);
  }
  return cinza;
}

// ── Template matching ────────────────────────────────────────────────────────

/// Acessa pixel do molde com deslocamento.
double _m(Float32List molde, int i, int dx, int dy) {
  final x = i % _lado - dx, y = i ~/ _lado - dy;
  if (x < 0 || y < 0 || x >= _lado || y >= _lado) return 0;
  return molde[y * _lado + x];
}

/// Encontra melhor encaixe (dx, dy, escala k, erro) do template.
(int, int, double, double) _encaixe(
    Float32List t, Float32List molde, List<int> onde, int alcance) {
  var best = (0, 0, 0.0, double.infinity);
  for (var dy = -alcance; dy <= alcance; dy++) {
    for (var dx = -alcance; dx <= alcance; dx++) {
      var it = 0.0, tt = 0.0;
      for (final i in onde) {
        final m = _m(molde, i, dx, dy);
        it += t[i] * m;
        tt += m * m;
      }
      final k = tt == 0 ? 0.0 : it / tt;
      var err = 0.0;
      for (final i in onde) {
        final r = t[i] - k * _m(molde, i, dx, dy);
        err += r * r;
      }
      if (err < best.$4) best = (dx, dy, k, err);
    }
  }
  return best;
}

// ── Preparação ───────────────────────────────────────────────────────────────

class _Preparo {
  final List<Float32List?> tintas;
  final double desfoque, k;
  final List<(int, int, double, double)?> encaixes;
  _Preparo(this.tintas, this.desfoque, this.k, this.encaixes);
}

/// Prepara todas as bolinhas: extrai tinta, escolhe desfoque, calcula encaixes.
_Preparo _preparar(cv.Mat gray, List<(int, int, int)> centros) {
  final w = gray.cols, h = gray.rows;
  final copia = gray.clone();
  final img = Uint8List.fromList(copia.data);
  copia.dispose();
  final tintas = [
    for (final (cx, cy, _) in centros) _tinta(img, w, h, cx, cy)
  ];

  // Escolhe desfoque com menor erro mediano.
  var desfoque = _desfoques.first;
  var menorErro = double.infinity;
  for (final s in _desfoques) {
    final erros = [
      for (var b = 0; b < centros.length; b++)
        if (tintas[b] != null)
          _encaixe(tintas[b]!, _moldes[s]![centros[b].$3], _discoAjuste, 2).$4,
    ]..sort();
    if (erros.isEmpty) break;
    final mediana = erros[erros.length ~/ 2];
    if (mediana < menorErro) {
      menorErro = mediana;
      desfoque = s;
    }
  }

  // Calcula encaixes e mediana da escala k.
  final ks = <double>[];
  final encaixes = <(int, int, double, double)?>[];
  for (var b = 0; b < centros.length; b++) {
    final t = tintas[b];
    final e = t == null
        ? null
        : _encaixe(t, _moldes[desfoque]![centros[b].$3], _discoAjuste, 2);
    encaixes.add(e);
    if (e != null) ks.add(e.$3);
  }
  ks.sort();
  final k = ks.isEmpty ? 1.0 : ks[ks.length ~/ 2];
  return _Preparo(tintas, desfoque, k, encaixes);
}

// ── Medição de métricas ──────────────────────────────────────────────────────

MedidaBolinha _medir(Float32List r, Float32List impresso) {
  const raio = _raioMolde;
  final n = _miolo.length;

  // Miolo: média de tinta.
  var soma = 0.0;
  for (final i in _miolo) {
    soma += r[i];
  }
  final miolo = soma / n;

  // P95 do miolo para limiar de "forte".
  final brutos = [for (final i in _miolo) r[i]]..sort();
  final p95 =
      brutos[(brutos.length * 0.95).floor().clamp(0, brutos.length - 1)];

  var fortes = 0;
  for (final i in _miolo) {
    if (p95 > 0 && r[i] >= 0.5 * p95) fortes++;
  }

  // Raio do miolo para fatias.
  var raioMiolo = 0.0;
  for (final i in _miolo) {
    final dx = i % _lado - _metade, dy = i ~/ _lado - _metade;
    raioMiolo = math.max(
        raioMiolo, math.sqrt((dx * dx + dy * dy).toDouble()));
  }

  // Dispersão direcional: 24 fatias angulares.
  final comFatia = List.filled(24, 0), naFatia = List.filled(24, 0);
  for (final i in _miolo) {
    final dx = i % _lado - _metade, dy = i ~/ _lado - _metade;
    if (math.sqrt((dx * dx + dy * dy).toDouble()) < 0.35 * raioMiolo) {
      continue;
    }
    final f = (((math.atan2(dy.toDouble(), dx.toDouble()) + math.pi) /
                    (2 * math.pi)) *
                24)
            .floor() %
        24;
    naFatia[f]++;
    if (p95 > 0 && r[i] >= 0.5 * p95) comFatia[f]++;
  }
  var fatias = 0;
  for (var f = 0; f < 24; f++) {
    if (naFatia[f] > 0 && comFatia[f] / naFatia[f] >= 0.25) fatias++;
  }
  final direcoes = fatias / 24;

  // Borda coberta + harmônico de cruz: 36 fatias da borda.
  final comBorda = List.filled(36, 0), naBorda = List.filled(36, 0);
  for (final i in _miolo) {
    final dx = i % _lado - _metade, dy = i ~/ _lado - _metade;
    if (math.sqrt((dx * dx + dy * dy).toDouble()) < 0.70 * _raioMolde) {
      continue;
    }
    final f = (((math.atan2(dy.toDouble(), dx.toDouble()) + math.pi) /
                    (2 * math.pi)) *
                36)
            .floor() %
        36;
    naBorda[f]++;
    if (p95 > 0 && r[i] >= 0.5 * p95) comBorda[f]++;
  }
  var fatiasBorda = 0;
  var somaPerfil = 0.0, quatroRe = 0.0, quatroIm = 0.0;
  for (var f = 0; f < 36; f++) {
    final v = naBorda[f] == 0 ? 0.0 : comBorda[f] / naBorda[f];
    if (naBorda[f] > 0 && v >= 0.25) fatiasBorda++;
    final angulo = (f + 0.5) * 2 * math.pi / 36;
    somaPerfil += v;
    quatroRe += v * math.cos(4 * angulo);
    quatroIm += v * math.sin(4 * angulo);
  }
  final bordaCoberta = fatiasBorda / 36;
  final cruz = somaPerfil <= 0
      ? 0.0
      : math.sqrt(quatroRe * quatroRe + quatroIm * quatroIm) / somaPerfil;

  // Deslocamento do centro de massa.
  var deslocamento = 0.0;
  if (fortes >= 5) {
    var wx = 0.0, wy = 0.0, w = 0.0;
    for (final i in _miolo) {
      if (r[i] <= 0) continue;
      wx += r[i] * (i % _lado - _metade);
      wy += r[i] * (i ~/ _lado - _metade);
      w += r[i];
    }
    deslocamento = w <= 0
        ? 0.0
        : math.sqrt((wx / w) * (wx / w) + (wy / w) * (wy / w)) / _raioMolde;
  }

  // Preenchimento: binariza o miolo suavizado.
  const meio = _suavizacao ~/ 2;
  final suave = Float32List(_lado * _lado);
  for (final i in _miolo) {
    final x0 = i % _lado, y0 = i ~/ _lado;
    var t = 0.0, c = 0;
    for (var j = -meio; j <= meio; j++) {
      for (var k = -meio; k <= meio; k++) {
        final x = x0 + k, y = y0 + j;
        if (x < 0 || y < 0 || x >= _lado || y >= _lado) continue;
        t += r[y * _lado + x];
        c++;
      }
    }
    suave[i] = t / c;
  }
  final valores = [for (final i in _miolo) suave[i]]..sort();
  final p90 =
      valores[(valores.length * 0.9).floor().clamp(0, valores.length - 1)];
  final limiar = math.max(_limiarRelativo * p90, 0.02);
  final tinta = Uint8List(_lado * _lado);
  var nTinta = 0;
  for (final i in _miolo) {
    if (suave[i] >= limiar) {
      tinta[i] = 1;
      nTinta++;
    } else {
      tinta[i] = 2;
    }
  }
  final buracos = [
    for (final (v, tam) in _regioes(tinta))
      if (v == 2) tam
  ];
  final maiorBuraco =
      buracos.isEmpty ? 0.0 : buracos.reduce(math.max) / n;

  // Tinta fora: 16 setores no anel externo.
  final comTintaSetor = List.filled(16, 0), noSetor = List.filled(16, 0);
  for (var y = 0; y < _lado; y++) {
    for (var x = 0; x < _lado; x++) {
      final dx = x - _metade, dy = y - _metade, d2 = dx * dx + dy * dy;
      if (d2 < (1.2 * raio) * (1.2 * raio) ||
          d2 > (1.85 * raio) * (1.85 * raio)) {
        continue;
      }
      final setor =
          (((math.atan2(dy, dx) + math.pi) / (2 * math.pi)) * 16).floor() %
              16;
      noSetor[setor]++;
      if (r[y * _lado + x] > _tintaTraco) comTintaSetor[setor]++;
    }
  }
  double lado(int centro) {
    var com = 0, tot = 0;
    for (var s = centro - 1; s <= centro + 1; s++) {
      com += comTintaSetor[s % 16];
      tot += noSetor[s % 16];
    }
    return tot == 0 ? 0.0 : com / tot;
  }

  return MedidaBolinha(
    miolo,
    preenchimento: nTinta / n,
    maiorBuraco: maiorBuraco,
    foraBaixo: lado(12),
    foraDireita: lado(8),
    direcoes: direcoes,
    bordaCoberta: bordaCoberta,
    cruz: cruz,
    deslocamento: deslocamento,
    completude: _completude(r, impresso),
  );
}

// ── Completude ───────────────────────────────────────────────────────────────

double _completude(Float32List r, Float32List impresso) {
  final medias = <double>[];
  for (final pedaco in _pedacos) {
    final tinta = [
      for (final i in pedaco)
        if (impresso[i] <= _letraImpressa) r[i]
    ];
    if (tinta.length < 5) continue;
    medias.add(tinta.reduce((a, b) => a + b) / tinta.length);
  }
  if (medias.isEmpty) return 0;
  final forte =
      ([...medias]..sort())[(medias.length * 0.85).floor()];
  if (forte <= 0) return 0;
  return medias.where((m) => m >= _tintaDoPedaco * forte).length /
      medias.length;
}

// ── Regiões conexas ──────────────────────────────────────────────────────────

List<(int, int)> _regioes(Uint8List m) {
  final visto = Uint8List(m.length);
  final out = <(int, int)>[];
  final pilha = <int>[];
  for (var s = 0; s < m.length; s++) {
    if (m[s] == 0 || visto[s] == 1) continue;
    final v = m[s];
    var tam = 0;
    pilha.add(s);
    visto[s] = 1;
    while (pilha.isNotEmpty) {
      final i = pilha.removeLast();
      tam++;
      final x = i % _lado, y = i ~/ _lado;
      for (final (nx, ny) in [
        (x + 1, y),
        (x - 1, y),
        (x, y + 1),
        (x, y - 1)
      ]) {
        if (nx < 0 || ny < 0 || nx >= _lado || ny >= _lado) continue;
        final j = ny * _lado + nx;
        if (visto[j] == 1 || m[j] != v) continue;
        visto[j] = 1;
        pilha.add(j);
      }
    }
    out.add((v, tam));
  }
  return out;
}
