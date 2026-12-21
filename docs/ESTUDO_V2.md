# Estudo detalhado — flutter_scan_v2

> Documento de referência para a reescrita. Gerado em 2026-12-21.

## Visão geral

Monorepo com 5 módulos: api/ (Dart/Shelf), banco/ (SQLite), folha_detector/ (OpenCV), netbilscan/ (Flutter Android), netbilscan-viewer/ (Next.js).

---

## 1. API Server (api/)

### Ponto de entrada (bin/server.dart)

- Porta configurável via env `PORT`, padrão **3101**
- Cria diretório `data/`
- Abre banco SQLite em `data/netbilscan.db` (opcional — API funciona sem banco)
- Instancia `LoteStore('data/lotes', banco: banco)` e chama `retomarPendentes()`
- Serve em `0.0.0.0:porta`

### Rotas HTTP (lib/rotas/rotas.dart)

Middleware: `logRequests()` + CORS (`*`).

| Método | Rota | Descrição |
|--------|------|-----------|
| GET | `/saude` | Health check |
| POST | `/lotes` | Cria lote (JPEG cru ou ZIP) |
| GET | `/lotes` | Lista/pagina lotes |
| GET | `/lotes/<id>` | Detalhe completo |
| PATCH | `/lotes/<id>` | Renomear |
| DELETE | `/lotes/<id>` | Apagar lote |
| DELETE | `/lotes/<id>/folhas/<n>` | Apagar folha |
| POST | `/reprocessar-todos` | Relê todos |
| POST | `/lotes/<id>/reprocessar` | Relê um lote |
| POST | `/lotes/<id>/folhas/<n>/questoes/<q>/decisao` | Decisão humana |
| GET | `/lotes/<id>/leituras` | Histórico de leituras |
| GET | `/lotes/<id>/leituras/<n>` | Leitura anterior específica |
| GET | `/lotes/<id>/leituras/<n>/folhas/<f>/<arquivo>` | Arquivo de leitura anterior |
| GET | `/lotes/<id>/pdf` | PDF consolidado |
| GET | `/lotes/<id>/folhas/<n>/<arquivo>` | Arquivo da folha (crua/alinhada/alta/leitura/gabarito) |

### Gestão de lotes (lib/lotes/lotes.dart)

Classe `LoteStore` gerencia tudo em disco na pasta `data/lotes/`.

**Estrutura de diretório:**
```
data/lotes/
  ultimo_id.txt
  <id>/
    lote.json
    folha_01/ (crua.jpg, alinhada.png, alta.png, leitura.png, gabarito.pdf)
    leituras/ (versionamento de leituras anteriores)
```

**Fluxo de criação:**
1. Recebe body (JPEG direto ou ZIP)
2. Detecta formato (magic bytes `PK` = ZIP)
3. Gera próximo ID incremental
4. Salva imagens como `crua.jpg`
5. Chama `_lerFolhas()` em fire-and-forget
6. Retorna resumo imediatamente

**Processamento paralelo:** `Platform.numberOfProcessors - 2`, clamp(1, 12). Preserva decisões humanas entre releituras. Salvamento com debounce 2s.

**Paginação:** pagina, porPagina (max 100), ordem (recentes/antigos/nome/volume), busca. Ordenação natural.

**Decisão humana:** sobrescreve leitura automática com alternativa válida, EM BRANCO ou ANULADA.

### Fluxo de processamento de foto (lib/leitura/folha.dart)

Função `processarFoto(Uint8List foto)` — roda em `Isolate.run()`.

1. **Alinhamento (`_alinhar`):**
   - Verifica se já alinhada (dimensões + quadrados nos cantos)
   - Redimensiona para max 1280px para detecção
   - Tenta `detectAlignedPage` → `detectSheet`
   - Se não encontra: verifica proporção A4 e faz resize simples
   - Aplica homografia para 150dpi (~1240×1754) + versão HD 300dpi se resolução alta

2. **Orientação (`verificarOrientacao`):**
   - Detecta bolinhas, agrupa por altura
   - Mais em cima → invertida (gira 180°)
   - Deitada (cols > rows) → erro
   - Mais embaixo → correta

3. **Análise OMR (`analyzeSheet`):**
   - Grayscale + normaliza iluminação (Gaussian blur + CLAHE)
   - `detectStructure`: localiza grade e mapeia questões
   - `readAnswers`: mede preenchimento e decide respostas

4. **PDF individual**

### OMR Engine (lib/leitura/omr_engine.dart)

**Configuração:**
- minimumCircularity: 0.62
- minimumBubbles: 4
- rowsPerBlock: 13
- alternativesPerQuestion: 4
- maxBlocks: 4

**detectStructure — Grade:**

1. Normalização: Gaussian blur grande + CLAHE (2.0, 8×8)
2. Detecção de bolinhas: Otsu + Adaptive Threshold, findContours RETR_CCOMP, filtra raio e circularidade
3. Retângulo da grade: trabalha na metade inferior, morfologia open h/v, findContours, filtra área/aspect
4. Âncoras de questões: projeção vertical de pixels escuros, agrupa em bandas, calcula fase, interpola faltantes
5. Bordas dos blocos: projeção vertical, colunas com ≥60% pixels escuros
6. Montagem: template com proporções exatas do PDF, associa bolinhas com centros esperados

**Cabecalho de matérias:** lê faixa acima do quadro, detecta divisórias, identifica matéria por largura do texto.

### Medição de bolinhas (lib/leitura/marcas.dart)

Template matching com molde PNG embutido (base64, 260×65, 4 variantes).

1. Extrai patch 65×65 ao redor da bolinha
2. Normaliza pelo papel circundante
3. Testa 4 níveis de blur, escolhe melhor
4. Least-squares fit do molde, calcula k (intensidade) e posição
5. Subtrai impresso, fica só resíduo (tinta do aluno)
6. Métricas: miolo, preenchimento, maiorBuraco, foraBaixo, foraDireita, direcoes, bordaCoberta, cruz, deslocamento, completude
7. Z-score via MAD (median absolute deviation), piso sigma 0.012

### Presença (lib/leitura/presenca.dart)

- `temTinta`: força ≥ 2.5 E miolo ≥ 0.075
- `letrasComMarcaFora`: foraBaixo ≥ 0.25, foraDireita ≥ 0.15

### Formato (lib/leitura/formato.dart)

- `preenchimento`: miolo ≥ 0.19, completude ≥ 0.65, maiorBuraco ≤ 0.30, deslocamento ≤ 0.24, razãoBorda ≥ 0.80, cruz < 0.25
- Caso contrário: `foraDoPadrao`

### Decisão (lib/leitura/decisao.dart)

- Nenhuma marca → EM BRANCO
- Exatamente 1 marca preenchimento → MARCADA
- Qualquer outro caso → INVÁLIDA

### PDF (lib/arquivos/pdf_generator.dart)

- Layout A4, margens 36.85pt
- 4 âncoras nos cantos (22.68pt, inset 19.84pt)
- 4 blocos × 13 questões = 52 max
- Suporta cabeçalho com matérias

### Miniaturas (lib/arquivos/miniatura.dart)

- Cache LRU (max 600), resize INTER_AREA, unsharp mask, JPEG q92

---

## 2. Banco (banco/)

### Schema (versão 1)

**lotes:** id (PK), nome, data, hora, folhas, situacao
**folhas:** rowid = loteId×100000+numero, lote, folha, situacao (Lida/Erro), questoes, lida_em
**respostas:** rowid = folha rowid, lote, folha, respostas (formato "1A, 2B, 3A+C!, 4--, 5C!")
**tempo_lotes:** rowid = lote id, nome_lote, folhas, tempo_total, tempo_medio_folha

Triggers CASCADE para delete.

### Interface

- `Banco.abrir(caminho)`: WAL mode, migrações
- `salvarLote`, `renomearLote`, `apagarLote`, `apagarFolha`, `salvarFolha`, `salvarTempoLote`

**Nota:** banco é espelho do JSON em disco. Fonte verdade = `lote.json`.

---

## 3. Pacote folha_detector

### Detecção de página alinhada (anchor_detector.dart)

- DPI padrão 150, HD 300
- pageWidth ~1240px, pageHeight ~1754px
- anchorSize ~47.2px, anchorInset ~41.3px
- `findA4Quad`: detecta 4 marcadores quadrados, scoring de qualidade, valida homografia
- `quadradosNosCantos`: verifica fiduciais em página já alinhada
- `focusScore`: variância do Laplaciano na região do quadro
- `minimumFocus`: ajustado pela escala dos anchors

### Detecção de folha (sheet_detector.dart)

- `detectSheet`: tenta `_detectByPaper` → fallback `findA4Quad`
- `_detectByPaper`: detecta borda do papel, busca âncoras perto dos cantos (≥3 necessárias, interpola 4ª)
- `refinarPapel`: ajuste fino por gradiente perpendicular, RANSAC-like
- `rectifySheet` / `rectifySheetHd`: homografia com warpPerspective INTER_CUBIC

### Scanner service (scanner_service.dart)

- `detectDocumentCandidates`: 3 máscaras (Canny, Otsu normal, Otsu invertido), findContours, 4 vértices convexos

### Helpers nativos (nativo.dart)

- `caixaDe`, `recorte`, `media`, `maiorTom`, `areaGirada`, `coordenadas`, `pincel`

---

## 4. Mobile App (netbilscan/)

### Navegação

```
SplashScreen → AppShell
  Mobile: NavigationBar inferior (Início, Câmera, Histórico, Configurações)
  Desktop: Barra topo + tabs
  HomeScreen → capturar() → CaptureFlow → LoteScreen → enviar
  HomeScreen → importar() → file_picker → LoteScreen → enviar
```

### Captura com câmera

**CapturaController:**
- Resolução max com 15fps, fallback progressivo
- Stream de quadros → Isolate persistente → detectSheet + focusScore
- Payload grayscale ou BGRA, downscale se > 1280px

**CaptureTracker (auto-captura):**
- StabilityDetector: 10 quadros, tolerância 18px, 300ms estável
- Delay 1500ms desde aparecimento da folha
- 3 frames estáveis (holdFrames), escolhe melhor foco
- Foco ≥ 80% do pico recente (janela 1500ms)

**Fluxo de captura:**
1. Para stream, tira foto full-res
2. Alinha em Isolate
3. Verifica curvatura (tolerância 1%)
4. Se ok → revisão; se não → recusa com mensagem

**Curvatura:** amostra bordas do quadro em intervalos 8px, ajusta reta, desvio/largura.

### Gestão de lotes

- LoteController: lista de fotos, conferência em paralelo (max 2), envio ZIP
- Rascunho: troca atômica de pastas, recuperação de crash

### Comunicação com API

- Endereço padrão `192.168.15.42:3101`, salvo em `servidor.txt`
- Auto-discovery: varre interfaces IPv4, testa porta 3101, valida com `/saude`
- Envio: ZIP sem compressão, POST `/lotes`, timeout 5min

---

## 5. Viewer Web (netbilscan-viewer/)

### Rotas

| Rota | Descrição |
|------|-----------|
| `/` | Lista paginada de lotes com busca, ordenação |
| `/lotes/[id]` | Mosaico de folhas + painel de inspeção |
| `/lotes/[id]/folhas/[n]` | Visualizador + respostas + navegação |

### Funcionalidades

- Polling automático durante leitura (2s)
- Busca, ordenação, paginação (8/página)
- Reprocessar todos/individual
- Renomear, apagar lote/folha
- Zoom de imagem, navegação por teclado
- Pré-carregamento de vizinhas
- Agrupamento por matéria

---

## Pontos críticos para reescrita

1. Fonte verdade = JSON em disco, banco é espelho opcional
2. Processamento em Isolate com pool limitado
3. Detecção de folha: 2 caminhos (borda do papel → marcadores)
4. Medição de bolinhas usa template matching customizado com molde PNG embutido
5. Gabarito fixo: 4 blocos × 13 linhas × 4 alternativas = 52 questões max
6. Orientação por contagem de bolinhas acima/abaixo do centro
7. Curvatura por retilinearidade das bordas do quadro
8. Auto-captura: estabilidade 300ms + foco mínimo + delay 1500ms
9. Rascunho com troca atômica de pastas + recuperação de crash
10. Viewer usa Server Components + Server Actions com revalidação automática
