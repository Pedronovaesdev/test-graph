# Guia de Implantação — `test-graph-selector`

Este guia descreve os pré-requisitos, formas de implantação (GitHub Actions, GitLab CI, outros CIs e ambiente local), configuração e validação do **test-graph-selector**.

---

## 1. Pré-requisitos

Para implantar e executar o seletor em qualquer ambiente, são necessários:

- **Git** com histórico completo no clone (obrigatório para o `git diff base...head` funcionar):
  - No GitHub Actions: `fetch-depth: 0`
  - No GitLab CI: `GIT_DEPTH: "0"`
- **Bash** (Linux, macOS ou Git Bash no Windows)
- **Node.js `>= 18`**
- **Python `>= 3.10`** com módulo `venv` para o indexador AST (`graphifyy==0.9.90`, listado em `requirements.txt`)
- **Toolchain do projeto testado** (ex.: Node/Jest/Vitest, Java 17+ com Maven/Gradle ou Python com pytest)

---

## 2. Implantação no GitHub Actions

A forma mais direta de implantar no GitHub é usar a Action composta (`action.yml`) deste repositório.

Crie ou atualize o workflow `.github/workflows/tests.yml` no repositório de destino:

```yaml
name: Testes seletivos

on:
  pull_request:
  push:
    branches: [main]

concurrency:
  group: ${{ github.workflow }}-${{ github.event.pull_request.number || github.ref }}
  cancel-in-progress: ${{ github.ref != 'refs/heads/main' }}

jobs:
  testes:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
        with:
          fetch-depth: 0 # obrigatório para comparar base...head

      - uses: actions/setup-node@v4
        with:
          node-version: "20"

      # Para Java, adicione actions/setup-java; para Python, actions/setup-python.
      - run: npm ci # dependências do projeto analisado

      - id: tgs
        uses: Pedronovaesdev/test-graph@v1
        with:
          dry-run: "false" # use "true" inicialmente para validar sem bloquear
```

### Principais parâmetros da Action

| Entrada | Padrão | Descrição |
|---|---|---|
| `base` | automático | Commit de comparação (`pull_request`, `merge_group` ou `before` do push). Sem base confiável, executa a suíte completa |
| `head` | `HEAD` | Commit analisado |
| `project` | `.` | Subdiretório do projeto (para monorepos) |
| `lang` | autodetectado | `typescript`, `angular`, `vitest`, `java`, `java-gradle`, `python` ou caminho de um `.yml` próprio |
| `dry-run` | `false` | `true` apenas seleciona e gera relatório sem executar os testes |
| `graphify-version` | `0.9.90` | Versão do pacote PyPI `graphifyy` |
| `cache` | `true` | Reaproveita a extração AST entre execuções |
| `skip-tested-tree` | `false` | `true` pula a execução se o mesmo conteúdo (`git tree`) e configuração já tiverem passado |

Saídas expostas: `mode` (`selective`, `full`, `none`, `fail-safe`, `skipped`), `selected`, `total` e `report` (caminho do `report.json`). O resumo também é publicado automaticamente no **Job Summary**.

---

## 3. Implantação no GitLab CI

No arquivo `.gitlab-ci.yml` do projeto alvo, inclua o template `ci/gitlab/test-graph-selector.yml` e estenda `.test-graph-selector`:

```yaml
include:
  - remote: "https://raw.githubusercontent.com/Pedronovaesdev/test-graph/v1/ci/gitlab/test-graph-selector.yml"

testes:
  extends: .test-graph-selector
  image: node:20 # requer Node 18+, python3 com venv, git e bash
  before_script:
    - apt-get update -qq && apt-get install -y -qq python3-venv
    - npm ci # dependências do projeto analisado
  variables:
    TGS_PROJECT: "."             # pasta do projeto (monorepo)
    TGS_LANG: ""                 # vazio = autodetecta
    TGS_DRY_RUN: "false"         # "true" = apenas simula e gera relatório
    TGS_SKIP_TESTED_TREE: "false"
  rules:
    - if: $CI_PIPELINE_SOURCE == "merge_request_event"
```

> **Importante:** instale as dependências do projeto em `before_script:` e não sobrescreva `script:`. Os relatórios são publicados como artefatos em `tgs-report/` e as variáveis `TGS_MODE`, `TGS_SELECTED` e `TGS_TOTAL` são exportadas via dotenv (`tgs-report/tgs.env`).

---

## 4. Implantação em Outros Provedores de CI (Jenkins, Bitbucket, etc.)

Em qualquer pipeline que possua Node 18+, Python 3.10+, Git e Bash:

```bash
python3 -m venv /tmp/tgs-venv
/tmp/tgs-venv/bin/pip install --quiet graphifyy==0.9.90
git clone --depth 1 --branch v1 https://github.com/Pedronovaesdev/test-graph.git /tmp/test-graph

GRAPHIFY=/tmp/tgs-venv/bin/graphify TGS_NO_BUILD=1 \
  /tmp/test-graph/select-tests.sh --base origin/main --head HEAD
```

> O arquivo compilado `selector/dist/cli.js` já vai pronto no repositório; por isso, `TGS_NO_BUILD=1` dispensa rodar `npm install` ou `npm run build` no pipeline consumidor.

---

## 5. Implantação Local e Uso como CLI / Hook de Pre-Push

### Execução local via repositório

```bash
git clone https://github.com/Pedronovaesdev/test-graph.git
cd test-graph
pip install -r requirements.txt

# Simulação sem rodar testes
./select-tests.sh --project /caminho/do/projeto --base origin/main --dry-run

# Execução completa da seleção + testes
./select-tests.sh --project /caminho/do/projeto --base origin/main
```

Os relatórios gerados ficam em `<projeto>/.selector-out/` (`report.txt`, `report.json`, `report.md`, `selected-tests.txt`, `command.txt` e `mode.txt`).

Códigos de saída de `select-tests.sh`:
- `0`: testes executados e aprovados (ou nenhum teste afetado / `--dry-run`)
- `1`: testes executados e falharam
- `2`: erro de uso ou da ferramenta sem execução de testes (ex.: `--dry-run` em fail-safe)

### Instalação como pacote npm (local/global)

```bash
cd selector
npm ci
npm run build
npm pack
npm install -g ./test-graph-selector-1.3.0.tgz
```

### Instalação do hook de `pre-push`

Para antecipar a execução dos testes afetados antes de cada `git push`:

```bash
cd /caminho/do/projeto
bash /caminho/do/test-graph/selector/bin/install-hook.sh \
  --lang typescript \
  --graphify /caminho/do/venv/bin/graphify
```

Opções úteis de ambiente no hook:
- `TGS_SKIP=1`: ignora o hook no push atual (equivalente a `git push --no-verify`)
- `TGS_HOOK_ON_FULL=warn|run|block`: define o comportamento quando a seleção exige suíte completa (padrão: `warn`)
- `TGS_HOOK_MAX_TESTS=<N>`: acima de `N` testes selecionados, trata como suíte completa

Para remover o hook instalado:

```bash
bash /caminho/do/test-graph/selector/bin/install-hook.sh --uninstall
```

---

## 6. Configuração de Linguagens

Linguagens suportadas nativamente (`--lang`):
- `typescript` (Jest)
- `angular` (estende `typescript` para componentes/templates/estilos)
- `vitest` (Vitest)
- `java` (Maven / JUnit)
- `java-gradle` (Gradle / JUnit)
- `python` (pytest)

Para projetos com estrutura customizada (ex.: monorepo com `cwd` específico ou padrões próprios), crie um arquivo YAML no projeto estendendo uma base existente e passe-o em `--lang`:

```yaml
extends: typescript
cwd: packages/frontend
command: "npx jest --ci --runTestsByPath {files}"
```

---

## 7. Build e Validação do Próprio Seletor

Caso faça modificações no código-fonte do seletor (`selector/src/`):

```bash
cd selector
npm ci
npm run build        # checagem de tipos + geração de selector/dist/cli.js
npm test -- --ci     # suíte de testes TypeScript/Jest
npm run test:scripts # testes dos scripts shell (Linux/macOS/Git Bash)
```

Na raiz do repositório, valide também os scripts shell com o `shellcheck`:

```bash
shellcheck -x -S warning selector/bin/*.sh selector/tests/scripts.test.sh ci/gitlab/run.sh demo/compare.sh demo/hook-test.sh demo/prove-safety.sh select-tests.sh
```

> **Atenção:** sempre mantenha `selector/dist/cli.js` atualizado via `npm run build` antes de publicar ou abrir PR, pois o CI verifica `git diff --exit-code -- dist/cli.js`.
