import 'package:banco/banco.dart';
import 'package:test/test.dart';

void main() {
  late Banco banco;

  setUp(() {
    banco = Banco.emMemoria();
  });

  tearDown(() {
    banco.fechar();
  });

  group('Migrações', () {
    test('banco abre com schema na versão correta', () {
      expect(banco.db.userVersion, versaoEsquema);
    });

    test('tabelas existem', () {
      final tabelas = banco.db
          .select("SELECT name FROM sqlite_master WHERE type='table' ORDER BY name")
          .map((r) => r['name'] as String)
          .toList();
      expect(tabelas, containsAll(['lotes', 'folhas', 'respostas', 'tempos']));
    });
  });

  group('Lotes', () {
    test('salvar e consultar lote', () {
      banco.salvarLote(id: 1, nome: 'Turma A', criadoEm: '2026-12-21T09:00:00', total: 5);

      final r = banco.db.select('SELECT * FROM lotes WHERE id = 1');
      expect(r, hasLength(1));
      expect(r.first['nome'], 'Turma A');
      expect(r.first['total'], 5);
    });

    test('nome padrão quando vazio', () {
      banco.salvarLote(id: 3, criadoEm: '2026-12-21T09:00:00', total: 1);

      final r = banco.db.select('SELECT nome FROM lotes WHERE id = 3');
      expect(r.first['nome'], 'Lote 3');
    });

    test('upsert atualiza nome e total', () {
      banco.salvarLote(id: 1, nome: 'Antes', criadoEm: '2026-12-21T09:00:00', total: 3);
      banco.salvarLote(id: 1, nome: 'Depois', criadoEm: '2026-12-21T09:00:00', total: 5);

      final r = banco.db.select('SELECT nome, total FROM lotes WHERE id = 1');
      expect(r.first['nome'], 'Depois');
      expect(r.first['total'], 5);
    });

    test('renomear lote', () {
      banco.salvarLote(id: 1, nome: 'Antes', criadoEm: '2026-12-21T09:00:00', total: 1);
      banco.renomearLote(1, 'Depois');

      final r = banco.db.select('SELECT nome FROM lotes WHERE id = 1');
      expect(r.first['nome'], 'Depois');
    });

    test('renomear com string vazia usa padrão', () {
      banco.salvarLote(id: 2, nome: 'Algo', criadoEm: '2026-12-21T09:00:00', total: 1);
      banco.renomearLote(2, '  ');

      final r = banco.db.select('SELECT nome FROM lotes WHERE id = 2');
      expect(r.first['nome'], 'Lote 2');
    });

    test('apagar lote remove tudo em cascata', () {
      banco.salvarLote(id: 1, criadoEm: '2026-12-21T09:00:00', total: 1);
      banco.salvarFolha(1, _folhaOk(1));
      banco.salvarTempo(
        loteId: 1,
        inicio: DateTime(2026, 12, 21, 9, 0),
        fim: DateTime(2026, 12, 21, 9, 1),
      );

      banco.apagarLote(1);

      expect(banco.db.select('SELECT * FROM lotes'), isEmpty);
      expect(banco.db.select('SELECT * FROM folhas'), isEmpty);
      expect(banco.db.select('SELECT * FROM respostas'), isEmpty);
      expect(banco.db.select('SELECT * FROM tempos'), isEmpty);
    });
  });

  group('Folhas', () {
    setUp(() {
      banco.salvarLote(id: 1, criadoEm: '2026-12-21T09:00:00', total: 3);
    });

    test('salvar folha com sucesso', () {
      banco.salvarFolha(1, _folhaOk(1));

      final f = banco.db.select('SELECT * FROM folhas WHERE lote_id = 1');
      expect(f, hasLength(1));
      expect(f.first['ok'], 1);
      expect(f.first['questoes'], 3);
    });

    test('salvar folha com erro', () {
      banco.salvarFolha(1, {
        'numero': 2,
        'ok': false,
        'motivo': 'Folha não detectada',
        'atualizadoEm': '2026-12-21T09:01:00',
        'questoes': [],
      });

      final f = banco.db.select('SELECT * FROM folhas WHERE lote_id = 1 AND numero = 2');
      expect(f.first['ok'], 0);
      expect(f.first['motivo'], 'Folha não detectada');
    });

    test('respostas são salvas por questão', () {
      banco.salvarFolha(1, _folhaOk(1));

      final r = banco.db.select(
        'SELECT * FROM respostas r '
        'JOIN folhas f ON r.folha_id = f.id '
        'WHERE f.lote_id = 1 AND f.numero = 1 '
        'ORDER BY r.numero',
      );
      expect(r, hasLength(3));
      expect(r[0]['status'], 'MARCADA');
      expect(r[0]['resposta'], 'A');
      expect(r[1]['status'], 'EM BRANCO');
      expect(r[1]['resposta'], isNull);
      expect(r[2]['status'], 'INVALIDA');
      expect(r[2]['resposta'], 'A, C');
    });

    test('upsert de folha atualiza respostas', () {
      banco.salvarFolha(1, _folhaOk(1));
      banco.salvarFolha(1, {
        'numero': 1,
        'ok': true,
        'atualizadoEm': '2026-12-21T09:05:00',
        'questoes': [
          {'numero': 1, 'status': 'MARCADA', 'resposta': 'B'},
        ],
      });

      final r = banco.db.select(
        'SELECT * FROM respostas r '
        'JOIN folhas f ON r.folha_id = f.id '
        'WHERE f.lote_id = 1 AND f.numero = 1',
      );
      expect(r, hasLength(1));
      expect(r.first['resposta'], 'B');
    });

    test('apagar folha atualiza total', () {
      banco.salvarFolha(1, _folhaOk(1));
      banco.apagarFolha(1, 1);

      final l = banco.db.select('SELECT total FROM lotes WHERE id = 1');
      expect(l.first['total'], 2);
    });

    test('apagar folha remove respostas em cascata', () {
      banco.salvarFolha(1, _folhaOk(1));
      banco.apagarFolha(1, 1);

      expect(banco.db.select('SELECT * FROM respostas'), isEmpty);
    });
  });

  group('Situação', () {
    setUp(() {
      banco.salvarLote(id: 1, criadoEm: '2026-12-21T09:00:00', total: 3);
    });

    test('pendente quando nenhuma folha lida', () {
      final r = banco.db.select('SELECT situacao FROM lotes WHERE id = 1');
      expect(r.first['situacao'], 'Lendo 0 de 3');
    });

    test('lendo quando parcialmente processado', () {
      banco.salvarFolha(1, _folhaOk(1));

      final r = banco.db.select('SELECT situacao FROM lotes WHERE id = 1');
      expect(r.first['situacao'], 'Lendo 1 de 3');
    });

    test('concluído quando todas lidas com sucesso', () {
      banco.salvarFolha(1, _folhaOk(1));
      banco.salvarFolha(1, _folhaOk(2));
      banco.salvarFolha(1, _folhaOk(3));

      final r = banco.db.select('SELECT situacao FROM lotes WHERE id = 1');
      expect(r.first['situacao'], 'Concluído');
    });

    test('não lidas quando há erros', () {
      banco.salvarFolha(1, _folhaOk(1));
      banco.salvarFolha(1, _folhaOk(2));
      banco.salvarFolha(1, {
        'numero': 3,
        'ok': false,
        'motivo': 'Sem âncoras',
        'atualizadoEm': '2026-12-21T09:01:00',
        'questoes': [],
      });

      final r = banco.db.select('SELECT situacao FROM lotes WHERE id = 1');
      expect(r.first['situacao'], 'Não lidas (1)');
    });
  });

  group('Tempo', () {
    test('salvar e consultar tempo', () {
      banco.salvarLote(id: 1, criadoEm: '2026-12-21T09:00:00', total: 1);
      banco.salvarTempo(
        loteId: 1,
        inicio: DateTime(2026, 12, 21, 9, 0, 0),
        fim: DateTime(2026, 12, 21, 9, 1, 30),
      );

      final r = banco.db.select('SELECT * FROM tempos WHERE lote_id = 1');
      expect(r, hasLength(1));
      expect(r.first['duracao_ms'], 90000);
    });

    test('upsert atualiza tempo', () {
      banco.salvarLote(id: 1, criadoEm: '2026-12-21T09:00:00', total: 1);
      banco.salvarTempo(
        loteId: 1,
        inicio: DateTime(2026, 12, 21, 9, 0),
        fim: DateTime(2026, 12, 21, 9, 1),
      );
      banco.salvarTempo(
        loteId: 1,
        inicio: DateTime(2026, 12, 21, 9, 0),
        fim: DateTime(2026, 12, 21, 9, 2),
      );

      final r = banco.db.select('SELECT duracao_ms FROM tempos WHERE lote_id = 1');
      expect(r.first['duracao_ms'], 120000);
    });
  });
}

/// Helper: cria uma folha lida com sucesso com 3 questões de exemplo.
Map<String, dynamic> _folhaOk(int numero) => {
      'numero': numero,
      'ok': true,
      'atualizadoEm': '2026-12-21T09:00:30',
      'questoes': [
        {'numero': 1, 'status': 'MARCADA', 'resposta': 'A'},
        {'numero': 2, 'status': 'EM BRANCO', 'resposta': null},
        {'numero': 3, 'status': 'INVALIDA', 'resposta': 'A, C'},
      ],
    };
