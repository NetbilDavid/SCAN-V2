# SCAN-V2

Scanner de gabaritos OMR (Optical Mark Recognition) para leitura automatizada de folhas de respostas.

## Arquitetura

Monorepo com 4 módulos independentes que se comunicam via HTTP:

```
SCAN-V2/
├── banco/                  # Camada de dados (Dart + SQLite)
├── packages/
│   └── folha_detector/     # Detecção e retificação de folhas (OpenCV)
├── api/                    # Servidor de leitura OMR (Dart/Shelf)
├── netbilscan/             # App mobile (Flutter/Android)
├── viewer/                 # Painel web (Next.js/React)
└── docs/                   # Documentação do projeto
```

### Fluxo de dados

```
Mobile (captura) → API (processa OMR + gera PDF) → Banco (persiste)
                                                  ↓
                                            Viewer (consulta)
```

1. **Mobile** captura fotos do gabarito e envia para a API
2. **API** recebe, alinha a folha, lê as marcas (OMR), gera PDF e persiste no banco
3. **Viewer** consulta a API para exibir resultados

## Módulos

| Módulo | Tecnologia | Descrição |
|--------|-----------|-----------|
| `banco/` | Dart + SQLite | Schema, migrações e interface de acesso ao banco |
| `packages/folha_detector/` | Dart + OpenCV | Detecção de folha A4, localização de âncoras, retificação |
| `api/` | Dart + Shelf | Servidor HTTP, engine OMR, geração de PDF, gestão de lotes |
| `netbilscan/` | Flutter (Android) | Captura com câmera, processamento de imagem, envio de lotes |
| `viewer/` | Next.js + React | Painel web para visualização de lotes e resultados |

## Requisitos

- **Dart SDK** >= 3.6.0
- **Flutter SDK** >= 3.27.0
- **Node.js** >= 20.0.0
- **OpenCV** — DLLs nativas para a API (não versionadas)

## Branches

Este projeto segue o modelo **Gitflow**:

- `main` — código em produção (tags de versão)
- `develop` — integração de features
- `feature/*` — desenvolvimento de funcionalidades
- `release/*` — preparação de releases
- `hotfix/*` — correções urgentes em produção

## Documentação

Consulte a pasta `docs/` para documentação completa:

- [Arquitetura](docs/ARCHITECTURE.md)
- [Contribuição](docs/CONTRIBUTING.md)
- [Changelog](docs/CHANGELOG.md)

## Licença

Projeto privado — Netbil.
