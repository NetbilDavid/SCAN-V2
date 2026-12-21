/// Interface de acesso ao banco de dados SCAN-V2.
///
/// O banco é um **espelho** do `lote.json` em disco.
/// A fonte de verdade permanece nos arquivos JSON — o banco serve
/// para consultas rápidas e listagem.
library;

import 'package:sqlite3/sqlite3.dart';

import 'esquema.dart';

export 'esquema.dart' show versaoEsquema;

class Banco {
  final Database db;

  Banco._(this.db) {
    db.execute('PRAGMA foreign_keys = ON');
    _migrar();
  }

  /// Abre (ou cria) o banco no [caminho] informado.
  factory Banco.abrir(String caminho) {
    final db = sqlite3.open(caminho);
    db.execute('PRAGMA journal_mode = WAL');
    return Banco._(db);
  }

  /// Abre um banco em memória (para testes).
  factory Banco.emMemoria() {
    final db = sqlite3.openInMemory();
    db.execute('PRAGMA journal_mode = WAL');
    return Banco._(db);
  }

  void fechar() => db.close();

  // ── Migrações ───────────────────────────────────────────────────────────

  void _migrar() {
    for (var v = db.userVersion; v < versaoEsquema; v++) {
      _transacao(() {
        db.execute(migracoes[v]);
        db.userVersion = v + 1;
      });
    }
  }

  T _transacao<T>(T Function() f) {
    db.execute('BEGIN');
    try {
      final r = f();
      db.execute('COMMIT');
      return r;
    } catch (_) {
      db.execute('ROLLBACK');
      rethrow;
    }
  }

  // ── Lotes ───────────────────────────────────────────────────────────────

  /// Insere ou atualiza um lote.
  void salvarLote({
    required int id,
    String? nome,
    required String criadoEm,
    required int total,
  }) {
    final nomeFinal = (nome?.trim() ?? '').isEmpty ? 'Lote $id' : nome!.trim();
    db.execute(
      'INSERT INTO lotes (id, nome, criado_em, total, situacao) '
      'VALUES (?, ?, ?, ?, ?) '
      'ON CONFLICT(id) DO UPDATE SET nome = excluded.nome, total = excluded.total',
      [id, nomeFinal, criadoEm, total, 'pendente'],
    );
    _atualizarSituacao(id);
  }

  /// Renomeia um lote.
  void renomearLote(int id, String nome) {
    final novo = nome.trim().isEmpty ? 'Lote $id' : nome.trim();
    db.execute('UPDATE lotes SET nome = ? WHERE id = ?', [novo, id]);
  }

  /// Apaga um lote e todos os seus dados (folhas, respostas, tempo).
  void apagarLote(int id) {
    db.execute('DELETE FROM lotes WHERE id = ?', [id]);
  }

  // ── Folhas ──────────────────────────────────────────────────────────────

  /// Salva uma folha e suas respostas.
  ///
  /// [folha] é o mapa vindo do `lote.json`:
  /// ```json
  /// {
  ///   "numero": 1,
  ///   "ok": true,
  ///   "motivo": null,
  ///   "atualizadoEm": "2026-12-21T09:15:00",
  ///   "questoes": [
  ///     {"numero": 1, "status": "MARCADA", "resposta": "A"},
  ///     ...
  ///   ]
  /// }
  /// ```
  void salvarFolha(int loteId, Map<String, dynamic> folha) {
    final numero = folha['numero'] as int;
    final ok = folha['ok'] == true;
    final motivo = folha['motivo'] as String?;
    final questoes =
        ((folha['questoes'] as List?) ?? const []).cast<Map<String, dynamic>>();
    final lidaEm = folha['atualizadoEm'] as String?;

    _transacao(() {
      db.execute(
        'INSERT INTO folhas (lote_id, numero, ok, motivo, questoes, lida_em) '
        'VALUES (?, ?, ?, ?, ?, ?) '
        'ON CONFLICT(lote_id, numero) DO UPDATE SET '
        'ok = excluded.ok, motivo = excluded.motivo, '
        'questoes = excluded.questoes, lida_em = excluded.lida_em',
        [loteId, numero, ok ? 1 : 0, motivo, questoes.length, lidaEm],
      );

      final folhaId = _folhaId(loteId, numero);
      if (folhaId == null) return;

      db.execute('DELETE FROM respostas WHERE folha_id = ?', [folhaId]);

      if (ok) {
        for (final q in questoes) {
          db.execute(
            'INSERT INTO respostas (folha_id, numero, status, resposta) '
            'VALUES (?, ?, ?, ?)',
            [
              folhaId,
              q['numero'],
              q['status'] ?? 'EM BRANCO',
              q['resposta'],
            ],
          );
        }
      }

      _atualizarSituacao(loteId);
    });
  }

  /// Apaga uma folha específica.
  void apagarFolha(int loteId, int numero) {
    _transacao(() {
      final folhaId = _folhaId(loteId, numero);
      if (folhaId == null) return;
      db.execute('DELETE FROM folhas WHERE id = ?', [folhaId]);
      db.execute(
        'UPDATE lotes SET total = MAX(total - 1, 0) WHERE id = ?',
        [loteId],
      );
      _atualizarSituacao(loteId);
    });
  }

  // ── Tempo ───────────────────────────────────────────────────────────────

  /// Registra o tempo de processamento de um lote.
  void salvarTempo({
    required int loteId,
    required DateTime inicio,
    required DateTime fim,
  }) {
    final duracao = fim.difference(inicio).inMilliseconds;
    db.execute(
      'INSERT INTO tempos (lote_id, inicio, fim, duracao_ms) '
      'VALUES (?, ?, ?, ?) '
      'ON CONFLICT(lote_id) DO UPDATE SET '
      'inicio = excluded.inicio, fim = excluded.fim, duracao_ms = excluded.duracao_ms',
      [loteId, inicio.toIso8601String(), fim.toIso8601String(), duracao],
    );
  }

  // ── Consultas ───────────────────────────────────────────────────────────

  /// Retorna o ID interno da folha, ou null se não existir.
  int? _folhaId(int loteId, int numero) {
    final r = db.select(
      'SELECT id FROM folhas WHERE lote_id = ? AND numero = ?',
      [loteId, numero],
    );
    return r.isEmpty ? null : r.first['id'] as int;
  }

  /// Recalcula a situação do lote com base nas folhas.
  void _atualizarSituacao(int id) {
    final l = db.select('SELECT total FROM lotes WHERE id = ?', [id]);
    if (l.isEmpty) return;
    final total = l.first['total'] as int;

    final f = db.select(
      'SELECT COUNT(*) AS lidas, '
      "COALESCE(SUM(ok = 0), 0) AS erros "
      'FROM folhas WHERE lote_id = ?',
      [id],
    ).first;

    final lidas = f['lidas'] as int;
    final erros = f['erros'] as int;

    final situacao = lidas < total
        ? 'Lendo $lidas de $total'
        : erros > 0
            ? 'Não lidas ($erros)'
            : 'Concluído';

    db.execute('UPDATE lotes SET situacao = ? WHERE id = ?', [situacao, id]);
  }
}
