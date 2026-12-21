/// Schema do banco de dados SCAN-V2.
///
/// Convenções:
/// - Datas em formato ISO 8601 (TEXT): "2026-12-21T09:15:00"
/// - Foreign keys reais com ON DELETE CASCADE
/// - Índices explícitos para consultas frequentes
/// - Respostas normalizadas: uma linha por questão
library;

const versaoEsquema = 1;

const migracoes = [
  // ── Versão 1 ──────────────────────────────────────────────────────────────

  '''
  -- Um lote = um envio do app (um ZIP com N folhas).
  CREATE TABLE lotes (
    id         INTEGER PRIMARY KEY,
    nome       TEXT    NOT NULL,
    criado_em  TEXT    NOT NULL,  -- ISO 8601
    total      INTEGER NOT NULL DEFAULT 0,
    situacao   TEXT    NOT NULL DEFAULT 'pendente'
  );

  -- Cada folha de um lote.
  CREATE TABLE folhas (
    id       INTEGER PRIMARY KEY AUTOINCREMENT,
    lote_id  INTEGER NOT NULL REFERENCES lotes(id) ON DELETE CASCADE,
    numero   INTEGER NOT NULL,
    ok       INTEGER NOT NULL DEFAULT 0,  -- 1 = lida com sucesso, 0 = erro
    motivo   TEXT,                         -- motivo do erro (null se ok)
    questoes INTEGER NOT NULL DEFAULT 0,
    lida_em  TEXT,                         -- ISO 8601, null se ainda não lida
    UNIQUE(lote_id, numero)
  );

  CREATE INDEX idx_folhas_lote ON folhas(lote_id);

  -- Uma linha por questão por folha — permite consultas por questão.
  CREATE TABLE respostas (
    id        INTEGER PRIMARY KEY AUTOINCREMENT,
    folha_id  INTEGER NOT NULL REFERENCES folhas(id) ON DELETE CASCADE,
    numero    INTEGER NOT NULL,  -- número da questão (1..52)
    status    TEXT    NOT NULL,   -- MARCADA, EM BRANCO, INVALIDA
    resposta  TEXT,               -- letra(s): "A", "A, C" (inválida), null (branco)
    UNIQUE(folha_id, numero)
  );

  CREATE INDEX idx_respostas_folha ON respostas(folha_id);

  -- Tempo de processamento de cada lote.
  CREATE TABLE tempos (
    lote_id      INTEGER PRIMARY KEY REFERENCES lotes(id) ON DELETE CASCADE,
    inicio       TEXT    NOT NULL,  -- ISO 8601
    fim          TEXT    NOT NULL,  -- ISO 8601
    duracao_ms   INTEGER NOT NULL   -- milissegundos
  );
  ''',
];
