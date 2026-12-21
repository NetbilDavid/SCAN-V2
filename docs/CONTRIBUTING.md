# Contribuição — SCAN-V2

## Modelo de branches (Gitflow)

```
main ─────────────────────────────────────────────────── produção (tags)
  │
  └─ develop ─────────────────────────────────────────── integração
       │
       ├─ feature/banco ─────────── merge → develop
       ├─ feature/folha-detector ── merge → develop
       ├─ feature/api-server ────── merge → develop
       ├─ feature/api-leitura ───── merge → develop
       ├─ feature/api-pdf ───────── merge → develop
       ├─ feature/api-lotes ─────── merge → develop
       ├─ feature/mobile-base ───── merge → develop
       ├─ feature/mobile-camera ─── merge → develop
       ├─ feature/mobile-lotes ──── merge → develop
       └─ feature/viewer ────────── merge → develop
```

### Regras

1. **Nunca commitar diretamente em `main` ou `develop`**
2. Toda funcionalidade nova nasce de uma `feature/*` a partir de `develop`
3. Features são mergeadas em `develop` via merge (sem squash, para preservar histórico)
4. Releases são cortadas de `develop` em `release/*`
5. Hotfixes partem de `main` em `hotfix/*` e são mergeados em `main` E `develop`
6. Tags de versão são criadas em `main` (ex: v0.1.0, v1.0.0)

## Commits

Formato:

```
<tipo>(<módulo>): <descrição curta>

<corpo opcional — o que foi feito e por quê>
```

### Tipos

| Tipo | Uso |
|------|-----|
| `feat` | Nova funcionalidade |
| `fix` | Correção de bug |
| `refactor` | Refatoração sem mudança de comportamento |
| `test` | Adição ou modificação de testes |
| `docs` | Documentação |
| `chore` | Configuração, build, CI |

### Módulos

| Módulo | Escopo |
|--------|--------|
| `banco` | Camada de dados |
| `detector` | Pacote folha_detector |
| `api` | Servidor API |
| `mobile` | App Flutter |
| `viewer` | Painel web |
| `project` | Configuração geral do monorepo |

### Exemplos

```
feat(banco): criar schema inicial com tabelas lotes, folhas e respostas

chore(project): configurar .gitignore e estrutura de pastas

fix(api): corrigir alinhamento invertido em folhas paisagem

test(detector): adicionar testes de detecção com imagens rotacionadas
```

## Estrutura de pastas

```
SCAN-V2/
├── .gitignore
├── README.md
├── banco/
│   ├── pubspec.yaml
│   ├── lib/
│   │   ├── banco.dart          # Interface pública
│   │   └── esquema.dart        # Schema e migrações
│   └── test/
├── packages/
│   └── folha_detector/
│       ├── pubspec.yaml
│       ├── lib/
│       │   └── folha_detector.dart
│       └── test/
├── api/
│   ├── pubspec.yaml
│   ├── bin/
│   │   └── server.dart         # Ponto de entrada
│   ├── lib/
│   └── test/
├── netbilscan/
│   ├── pubspec.yaml
│   ├── lib/
│   │   └── main.dart
│   └── test/
├── viewer/
│   ├── package.json
│   └── src/
└── docs/
    ├── ARCHITECTURE.md
    ├── CONTRIBUTING.md
    └── CHANGELOG.md
```

## Testes

- Cada módulo deve ter testes na pasta `test/`
- Rodar antes de mergear qualquer feature
- Banco e detector: `dart test`
- API: `dart test` (requer DLLs OpenCV no PATH)
- Mobile: `flutter test`
- Viewer: `npm test`

---

*Última atualização: 2026-12-21*
