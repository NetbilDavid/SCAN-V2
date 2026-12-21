# Arquitetura — SCAN-V2

> Documento vivo. Atualizado a cada decisão arquitetural relevante.

## Visão geral

SCAN-V2 é um sistema de leitura óptica de gabaritos (OMR) composto por 4 módulos
independentes que se comunicam via HTTP em um monorepo.

```
┌─────────────┐     HTTP/ZIP     ┌─────────────┐     SQLite     ┌─────────────┐
│   MOBILE    │ ───────────────→ │     API     │ ─────────────→ │   BANCO     │
│ (Flutter)   │                  │ (Dart/Shelf) │                │  (SQLite)   │
└─────────────┘                  └──────┬──────┘                └─────────────┘
                                        │ HTTP
                                        ▼
                                 ┌─────────────┐
                                 │   VIEWER    │
                                 │  (Next.js)  │
                                 └─────────────┘
```

## Módulos

### banco/

Camada de persistência. Encapsula todo o acesso ao SQLite.

- **Responsabilidade:** schema, migrações, CRUD de lotes/folhas/respostas
- **Tecnologia:** Dart + sqlite3
- **Dependências externas:** sqlite3
- **Consumido por:** api/

### packages/folha_detector/

Pacote Dart compartilhado entre o app mobile e a API.

- **Responsabilidade:** detectar a folha A4 na imagem, localizar âncoras (fiduciais),
  retificar (homografia) para uma imagem plana e alinhada
- **Tecnologia:** Dart + OpenCV (opencv_dart no mobile, dartcv4 na API)
- **Dependências externas:** OpenCV (nativo)
- **Consumido por:** api/, netbilscan/

### api/

Servidor HTTP que recebe fotos, processa a leitura OMR e gera resultados.

- **Responsabilidade:** receber lotes, alinhar folhas, executar engine OMR,
  classificar marcas, gerar PDF, persistir resultados
- **Tecnologia:** Dart + Shelf + OpenCV
- **Dependências internas:** banco/, packages/folha_detector/
- **Porta padrão:** 3101

### netbilscan/

Aplicativo mobile para captura de gabaritos com câmera.

- **Responsabilidade:** preview com câmera, detecção em tempo real da folha,
  captura alinhada, montagem de lotes, envio para API
- **Tecnologia:** Flutter (Android)
- **Dependências internas:** packages/folha_detector/
- **Plataformas:** Android (arm64)

### viewer/

Painel web para visualização de resultados.

- **Responsabilidade:** listar lotes, exibir folhas lidas, mostrar respostas,
  permitir ações (reler, renomear, apagar)
- **Tecnologia:** Next.js + React + TypeScript
- **Porta padrão:** 3102

## Fluxo de leitura (pipeline OMR)

```
1. Mobile captura foto da folha
2. Mobile detecta e retifica a folha (folha_detector)
3. Mobile envia imagem alinhada para API (HTTP POST, ZIP com lote)
4. API recebe o lote e enfileira para processamento
5. Para cada folha:
   a. Verifica orientação (retrato/paisagem)
   b. Localiza o quadro de respostas
   c. Detecta linhas e colunas de alternativas
   d. Mede intensidade de cada bolinha (tinta)
   e. Classifica cada questão: marcada / branco / inválida (dupla/cruz)
   f. Gera resultado JSON
6. API gera PDF com resultados visuais
7. API persiste no banco (SQLite)
8. Viewer consulta resultados via HTTP
```

## Decisões arquiteturais

| # | Decisão | Justificativa |
|---|---------|---------------|
| 1 | Monorepo | Facilita compartilhamento do folha_detector e versionamento conjunto |
| 2 | Separação API/Mobile | Processamento pesado (OpenCV) roda no servidor, não no celular |
| 3 | SQLite | Leve, sem dependência de servidor de banco, suficiente para o volume |
| 4 | Shelf | Framework HTTP mínimo para Dart, sem overhead |
| 5 | Next.js | SSR, rotas automáticas, ecossistema React |

## Convenções

- Código Dart: nomes em inglês, comentários em português quando necessário
- Variáveis e funções: camelCase
- Classes: PascalCase
- Arquivos: snake_case
- Branches: Gitflow (feature/, release/, hotfix/)

---

*Última atualização: 2026-12-21*
