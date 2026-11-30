# README de Implantação — QUAL-01 e QUAL-02 (`test-graph-selector`)

Documento com o resumo técnico, pré-requisitos, passos de implantação e validação das melhorias **QUAL-01** e **QUAL-02** aplicadas ao projeto `test-graph-selector`.

---

## 1. Visão Geral das Alterações

### QUAL-01 — Ampliação dos testes automatizados (CLI, comandos e scripts)
- **CLI testável (`selector/src/cli.ts` e `selector/dist/cli.js`):**
  - Exportadas as funções `parseArgs` e `main`, mantendo a execução automática protegida por `if (require.main === module)`.
  - Recompilado o bundle versionado `selector/dist/cli.js` (exigido pela verificação do CI).
- **Novas suítes de testes unitários (`selector/tests/`):**
  - `cli.test.ts`: parsing de argumentos, subcomandos (`select`, `needs-base`, `query`, `full-command`), códigos de saída e execução direta do bundle `dist/cli.js`.
  - `command.test.ts`: geração de comandos (`testCommand`) com quoting para caracteres especiais, marcadores (`{files}`, `{files_comma}`, `{classes}`, `{each_file:...}`, `{each_class:...}`), `cwd` em monorepo e validações de `loadLanguage`.
  - `glob.test.ts`: casos de borda de `globRegex` e `matches`.
  - `report.test.ts`: geração de relatórios (`explain`, `commandFor`, `buildReport`), formatação em texto/JSON/Markdown e escape de `|` em tabelas Markdown.
  - `rules.test.ts`: cobertura das regras de classificação (`classify`), `dataDirFor` e `isFullSuite`.
- **Testes automatizados e lint para scripts shell:**
  - `selector/tests/scripts.test.sh`: testa `resolve-base.sh`, `tree-key.sh`, `select-tests.sh` (validação de argumentos, `--full-suite` e fluxo ponta a ponta com mock do `graphify`), `install-hook.sh` e `pre-push.sh`.
  - `selector/package.json`: adicionado o script `"test:scripts": "bash tests/scripts.test.sh"`.
  - `.github/workflows/selective-tests.yml`: adicionados os passos `npm run test:scripts` e `shellcheck -x -S warning` no job `tool-tests`.

### QUAL-02 — Redução da duplicação (base de comparação e chave de árvore)
- **`selector/bin/resolve-base.sh`:** centraliza a detecção automática de provedor (`github` / `gitlab`), resolução da base por tipo de evento (`pull_request`, `pull_request_target`, `merge_group`, `push`, `CI_MERGE_REQUEST_DIFF_BASE_SHA`, `CI_COMMIT_BEFORE_SHA`), tratamento de SHA nulo (`0000...`), tentativa de `git fetch` no GitLab e retorno padronizado para fallback de suíte completa.
- **`selector/bin/tree-key.sh`:** centraliza o cálculo determinístico da chave de árvore já testada (tree do Git, projeto, linguagem, versão do `graphify`, Node, arquivos de configuração e variáveis de ambiente do runner).
- **Integração nos consumidores:**
  - `action.yml`: utiliza `tree-key.sh` e `resolve-base.sh`.
  - `ci/gitlab/run.sh`: utiliza `tree-key.sh` e `resolve-base.sh`.
  - `.github/workflows/selective-tests.yml`: utiliza `resolve-base.sh`, eliminando também o fallback divergente para `HEAD~1` (passando a usar `--full-suite` quando não há base confiável) e garantindo permissão de execução com `chmod +x selector/bin/*.sh`.

---

## 2. Pré-requisitos de Ambiente

- **Node.js** `>= 18` e **npm**
- **Git** e **Bash** (Linux, macOS ou Git Bash no Windows — necessários para os scripts shell e `scripts.test.sh`)
- **ShellCheck** (opcional localmente; executado automaticamente no CI em `ubuntu-latest`)

---

## 3. Passo a Passo de Implantação e Build

1. **Obter as alterações na branch de destino:**
   Após o merge do Pull Request na branch `main` (ou checkout da branch do PR), acesse a pasta do seletor:
   ```bash
   cd selector
   ```

2. **Instalar dependências:**
   ```bash
   npm ci
   ```

3. **Validar tipos e gerar o bundle de distribuição (`dist/cli.js`):**
   ```bash
   npm run build
   ```
   > **Nota:** Sempre que `selector/src/` for alterado, o arquivo `selector/dist/cli.js` precisa ser recompilado e commitado, pois a GitHub Action e o template de GitLab consomem o bundle pronto sem rodar `npm ci`.

4. **Garantir permissão de execução dos scripts shell (em ambientes Unix):**
   ```bash
   chmod +x ../select-tests.sh bin/*.sh tests/scripts.test.sh ../ci/gitlab/run.sh
   ```

---

## 4. Verificação Pós-Implantação

Execute os comandos abaixo para validar a implantação:

1. **Testes unitários e de integração em TypeScript (Jest):**
   ```bash
   cd selector
   npm test -- --ci
   ```
   *(Resultado esperado: 11 suítes aprovadas, 136 testes passando.)*

2. **Checagem estrita de tipos (código-fonte e testes):**
   ```bash
   npx tsc --noEmit
   ```

3. **Testes dos scripts shell (Linux/macOS/Git Bash):**
   ```bash
   npm run test:scripts
   ```
   *(Resultado esperado: 47 verificações aprovadas.)*

4. **Lint dos scripts shell (na raiz do repositório):**
   ```bash
   shellcheck -x -S warning selector/bin/*.sh selector/tests/scripts.test.sh ci/gitlab/run.sh demo/compare.sh demo/hook-test.sh demo/prove-safety.sh select-tests.sh
   ```

5. **Conferência do bundle versionado:**
   ```bash
   git diff --exit-code -- selector/dist/cli.js
   ```

---

## 5. Validação em CI/CD

No repositório no GitHub, a implantação é validada automaticamente pelos workflows a cada `pull_request` e `push` na `main`:
- **`Selective tests`:**
  - `tool-tests`: executa `npm ci`, `npm test -- --ci`, `npm run build`, verificação de `dist/cli.js`, `npm run test:scripts` e `shellcheck`.
  - `full-suite`, `selective` e `compare`: validam os projetos demo utilizando a resolução de base centralizada.
- **`Action self-test`:** valida a execução real de `action.yml`, `ci/gitlab/run.sh` e `selector/bin/pre-push.sh`.
- **SonarQube Cloud:** valida qualidade, confiabilidade e ausência de duplicação acima do limite configurado.

---

## 6. Inventário de Arquivos da Entrega

- **Criados:**
  - `README_IMPLANTACAO.md`
  - `selector/bin/resolve-base.sh`
  - `selector/bin/tree-key.sh`
  - `selector/tests/cli.test.ts`
  - `selector/tests/command.test.ts`
  - `selector/tests/glob.test.ts`
  - `selector/tests/report.test.ts`
  - `selector/tests/rules.test.ts`
  - `selector/tests/scripts.test.sh`
- **Modificados:**
  - `.github/workflows/selective-tests.yml`
  - `action.yml`
  - `ci/gitlab/run.sh`
  - `selector/dist/cli.js`
  - `selector/package.json`
  - `selector/src/cli.ts`
