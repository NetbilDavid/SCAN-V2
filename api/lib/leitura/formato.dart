/// Classificação do formato de uma marca no gabarito.
///
/// Determina se a marca é um preenchimento válido (bolinha cheia)
/// ou uma marca fora do padrão (risco, X, incompleta etc.).
library;

import 'marcas.dart';

/// Formato possível de uma marca.
enum Formato { preenchimento, foraDoPadrao }

// ── Thresholds de classificação ──────────────────────────────────────────────
// Ajustados experimentalmente com centenas de folhas reais.

/// Miolo mínimo para considerar preenchimento.
const densidadeMinima = 0.19;

/// Completude mínima (fração de pedaços com tinta).
const completudeMinima = 0.65;

/// Maior buraco relativo máximo.
const buracoMaximo = 0.30;

/// Deslocamento máximo do centro de massa.
const deslocamentoMaximo = 0.24;

/// Razão mínima entre borda coberta e direções.
const razaoBordaMinima = 0.80;

/// Cruz máxima (harmônico de 4ª ordem).
const cruzMaxima = 0.25;

/// Calcula a razão borda/direções.
double razaoDaBorda(MedidaBolinha m) =>
    m.direcoes <= 0 ? 0 : m.bordaCoberta / m.direcoes;

/// Classifica o formato da marca baseado nos 6 critérios.
Formato formatoDaMarca(MedidaBolinha m) =>
    m.miolo >= densidadeMinima &&
            m.completude >= completudeMinima &&
            m.maiorBuraco <= buracoMaximo &&
            m.deslocamento <= deslocamentoMaximo &&
            razaoDaBorda(m) >= razaoBordaMinima &&
            m.cruz < cruzMaxima
        ? Formato.preenchimento
        : Formato.foraDoPadrao;
