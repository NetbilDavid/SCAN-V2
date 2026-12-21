# Estudo detalhado — flutter_scan (V1)

> Documento de referência para a reescrita. Gerado em 2026-12-21.

## Diferenças principais em relação ao V2

- Porta padrão: **8080** (V2 usa 3101)
- IP hardcoded: `192.168.10.25` (V2 usa `192.168.15.42`)
- Possui **engine legada** como fallback (`legado/omr_engine.dart`)
- Possui **detecção de lápis** (`deteccao_lapis.dart`) — diferencia lápis de caneta
- Possui rota `/lotes/<id>/respostas` e `/lotes/<id>/folhas/<n>/respostas` (formato simples)
- Contrato JSON v4 com 3 classes: MARCADA, EM BRANCO, INVÁLIDA
- Organização interna por `funcionalidades/` (V2 usa `logica/` e `telas/`)
- Docs inclui campanha de testes OMR (`docs/campanha-omr/`)
- Docs inclui planejamento de leitura por regiões (não implementado)
- Docs inclui relatório de lacunas do sistema

## Pontos únicos do V1 (ausentes no V2)

1. Engine legada como fallback
2. Detecção de lápis (contraste, granulação, saturação, núcleo)
3. Rotas de respostas simples
4. Parâmetro `exemplo` para lotes artificiais de teste visual
5. Campanha de testes OMR documentada
6. Relatório de lacunas identificadas

## Pontos a considerar na reescrita

1. Fonte verdade = JSON em disco (igual V2)
2. Pipeline acoplado — processarFoto retorna tudo junto
3. Sem autenticação
4. IP hardcoded como padrão
5. Isolates sem pool permanente
6. Detecção de cabeçalho por largura de texto (frágil)
7. Cache de miniaturas em memória sem persistência
