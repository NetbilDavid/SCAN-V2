# Changelog — SCAN-V2

Todas as alterações relevantes do projeto são documentadas aqui.

Formato baseado em [Keep a Changelog](https://keepachangelog.com/pt-BR/1.1.0/).

---

## [Não lançado]

### Adicionado

**Infraestrutura**
- Estrutura inicial do monorepo com Gitflow (main + develop)
- Documentação: ARCHITECTURE.md, CONTRIBUTING.md, CHANGELOG.md, ESTUDO_V1.md, ESTUDO_V2.md
- .gitignore global

**banco/** — Camada de persistência SQLite
- Schema v1: tabelas lotes, folhas, respostas, tempos
- Migrações versionadas com foreign keys e WAL mode
- 20 testes automatizados passando

**packages/folha_detector/** — Detecção e retificação de folhas
- Detecção de âncoras (fiduciais) com template matching
- Retificação por homografia (perspectiva → plano)
- ScannerService para pipeline completo

**api/** — Servidor HTTP (Shelf, porta 3101)
- 15 endpoints REST com CORS middleware
- LoteStore: gestão de lotes em disco + espelho SQLite
- Recepção de ZIP e JPEG, extração com archive
- Miniaturas com dartcv4 (resize INTER_AREA)

**api/leitura/** — Engine OMR completo
- Template matching com modelo 65×65px (4 rotações × 4 blur)
- 10 métricas por bolinha: miolo, preenchimento, maiorBuraco, foraBaixo, foraDireita, direcoes, bordaCoberta, cruz, deslocamento, completude
- Normalização z-score MAD por folha
- 6 thresholds de formato + critérios de presença de tinta
- Decisão: MARCADA (1 válida) / EM BRANCO (0) / INVÁLIDA (restante)
- Detecção de orientação por distribuição vertical de bolinhas
- Pipeline completo: alinhar → orientar → OMR → PDF

**api/grade/** — Análise estrutural do gabarito
- Detecção de âncoras de questões por projeção vertical
- Detecção de bordas de blocos
- Visualização debug com bolinhas coloridas

**api/pdf/** — Geração de PDF
- Layout A4 com fiduciais, grade e bolinhas preenchidas
- PDF individual por folha e consolidado por lote
- Cabeçalhos de matéria por bloco

**netbilscan/** — App mobile Flutter (Android)
- Tema Material Design 3 com paleta laranja (#EA580C)
- Navegação por abas: Início, Histórico, Configurações
- Splash screen com fade transition
- Cliente HTTP com health check polling (15s)
- Configuração de endereço do servidor com persistência
- Câmera com preview, guia de enquadramento A4, batch capture
- Controller da câmera com lifecycle, lanterna, revisão
- Envio via image_picker (galeria) e câmera nativa
- Compactação em ZIP para envio batch
- Tela de detalhe do lote com resumo, lista de folhas, polling
- Tela de detalhe da folha com imagem, alternativas e decisão manual
- Histórico com pull-to-refresh e navegação a detalhes
- Home com atividade recente e ações de captura/importação

**viewer/** — Painel web Next.js (porta 3102)
- Next.js 16 + App Router + CSS puro com variáveis
- Lista de lotes com tabela, busca, situação e PDF
- Detalhe do lote com grade de miniaturas + painel de inspeção
- Detalhe da folha com visualizador (abas Leitura/Original) + fichas de resposta
- Tooltip com barras de percentual por alternativa
- Filtro por marcadas/brancas/inválidas
- Polling automático durante processamento
- Navegação prev/next entre folhas

---

*Início do projeto: 2026-12-21*
