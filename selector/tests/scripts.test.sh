#!/usr/bin/env bash
# scripts.test.sh: testes automatizados para os scripts shell do projeto
# (resolve-base.sh, tree-key.sh, select-tests.sh, install-hook.sh, pre-push.sh).
#
# QUAL-01 / QUAL-02: cobre o comportamento de fail-safe, resolucao de base
# GitHub/GitLab, geracao deterministica de tree-key, validacao de argumentos
# e fluxo completo de select-tests.sh com mock do indexador graphify.

set -euo pipefail

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SELECTOR_DIR="$(cd "$TESTS_DIR/.." && pwd)"
ROOT_DIR="$(cd "$SELECTOR_DIR/.." && pwd)"
BIN_DIR="$SELECTOR_DIR/bin"

TMP_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/tgs-scripts-test.XXXXXX")"
trap 'rm -rf "$TMP_ROOT"' EXIT

failures=0
passed=0

ok() {
  passed=$((passed + 1))
  printf '  OK   %s\n' "$1"
}

fail() {
  failures=$((failures + 1))
  printf '  FAIL %s: %s\n' "$1" "$2" >&2
}

assert_eq() {
  local name="$1" expected="$2" actual="$3"
  if [[ "$expected" == "$actual" ]]; then
    ok "$name"
  else
    fail "$name" "esperado '$expected', veio '$actual'"
  fi
}

assert_contains() {
  local name="$1" needle="$2" haystack="$3"
  if [[ "$haystack" == *"$needle"* ]]; then
    ok "$name"
  else
    fail "$name" "esperado conter '$needle', veio '$haystack'"
  fi
}

assert_exit() {
  local name="$1" expected_code="$2"
  shift 2
  local code=0
  "$@" >/dev/null 2>&1 || code=$?
  assert_eq "$name" "$expected_code" "$code"
}

# --- Prepara repositorio git temporario ------------------------------------
REPO="$TMP_ROOT/repo"
mkdir -p "$REPO/src" "$REPO/tests"
git -C "$REPO" init -q -b main
git -C "$REPO" config user.email "test@example.com"
git -C "$REPO" config user.name "Test"
git -C "$REPO" config core.autocrlf false

printf 'graphify-out/\n.selector-out/\n' > "$REPO/.gitignore"
printf '{"name":"demo","private":true}\n' > "$REPO/package.json"
printf 'export function add(a: number, b: number) { return a + b; }\n' > "$REPO/src/a.ts"
printf 'export function sub(a: number, b: number) { return a - b; }\n' > "$REPO/src/b.ts"
printf 'import { add } from "../src/a";\n' > "$REPO/tests/a.test.ts"
printf 'import { sub } from "../src/b";\n' > "$REPO/tests/b.test.ts"
printf '# Demo\n' > "$REPO/README.md"
git -C "$REPO" add -A
git -C "$REPO" commit -qm "c1: inicial"
C1="$(git -C "$REPO" rev-parse HEAD)"

printf '// editado\n' >> "$REPO/src/a.ts"
git -C "$REPO" add -A
git -C "$REPO" commit -qm "c2: altera a.ts"
C2="$(git -C "$REPO" rev-parse HEAD)"

ZERO_SHA="0000000000000000000000000000000000000000"

# ===========================================================================
echo "== 1. resolve-base.sh =="
# ===========================================================================
run_resolve() {
  env -i PATH="$PATH" HOME="${HOME:-/tmp}" TGS_REPO_DIR="$REPO" "$@" bash "$BIN_DIR/resolve-base.sh"
}

parse_out_field() {
  local out="$1" key="$2"
  printf '%s\n' "$out" | sed -n "s/^${key}=//p" | head -n1
}

out="$(run_resolve INPUT_BASE="$C1" CI_PROVIDER="github")"
assert_eq "INPUT_BASE explicito -> sha" "$C1" "$(parse_out_field "$out" sha)"
assert_eq "INPUT_BASE explicito -> full vazio" "" "$(parse_out_field "$out" full)"

out="$(run_resolve INPUT_BASE="$ZERO_SHA" CI_PROVIDER="github")"
assert_eq "INPUT_BASE zero sha -> sha vazio" "" "$(parse_out_field "$out" sha)"
assert_contains "INPUT_BASE zero sha -> motivo" "sem commit de comparacao" "$(parse_out_field "$out" full)"

out="$(run_resolve INPUT_BASE="deadbeefdeadbeefdeadbeefdeadbeefdeadbeef" CI_PROVIDER="github")"
assert_eq "INPUT_BASE inexistente -> sha vazio" "" "$(parse_out_field "$out" sha)"
assert_contains "INPUT_BASE inexistente -> motivo" "fora do clone" "$(parse_out_field "$out" full)"

out="$(run_resolve CI_PROVIDER="github" GITHUB_EVENT_NAME="pull_request" GITHUB_EVENT_PULL_REQUEST_BASE_SHA="$C1")"
assert_eq "GitHub pull_request" "$C1" "$(parse_out_field "$out" sha)"

out="$(run_resolve CI_PROVIDER="github" GITHUB_EVENT_NAME="pull_request_target" GITHUB_EVENT_PULL_REQUEST_BASE_SHA="$C1")"
assert_eq "GitHub pull_request_target" "$C1" "$(parse_out_field "$out" sha)"

out="$(run_resolve CI_PROVIDER="github" GITHUB_EVENT_NAME="merge_group" GITHUB_EVENT_MERGE_GROUP_BASE_SHA="$C1")"
assert_eq "GitHub merge_group" "$C1" "$(parse_out_field "$out" sha)"

out="$(run_resolve CI_PROVIDER="github" GITHUB_EVENT_NAME="push" GITHUB_EVENT_BEFORE="$C1")"
assert_eq "GitHub push" "$C1" "$(parse_out_field "$out" sha)"

out="$(run_resolve CI_PROVIDER="github" GITHUB_EVENT_NAME="push" GITHUB_EVENT_BEFORE="$ZERO_SHA")"
assert_eq "GitHub push branch nova -> sha vazio" "" "$(parse_out_field "$out" sha)"
assert_contains "GitHub push branch nova -> motivo" "sem commit de comparacao" "$(parse_out_field "$out" full)"

out="$(run_resolve CI_PROVIDER="gitlab" CI_MERGE_REQUEST_DIFF_BASE_SHA="$C1")"
assert_eq "GitLab MR" "$C1" "$(parse_out_field "$out" sha)"

out="$(run_resolve CI_PROVIDER="gitlab" CI_COMMIT_BEFORE_SHA="$C1")"
assert_eq "GitLab push" "$C1" "$(parse_out_field "$out" sha)"

out="$(run_resolve CI_PROVIDER="gitlab" CI_COMMIT_BEFORE_SHA="$ZERO_SHA")"
assert_eq "GitLab push branch nova -> sha vazio" "" "$(parse_out_field "$out" sha)"
assert_contains "GitLab push branch nova -> motivo" "sem commit de comparacao" "$(parse_out_field "$out" full)"

out="$(run_resolve GITHUB_ACTIONS="true" GITHUB_EVENT_NAME="push" GITHUB_EVENT_BEFORE="$C1")"
assert_eq "auto-deteccao GITHUB_ACTIONS" "$C1" "$(parse_out_field "$out" sha)"

out="$(run_resolve GITLAB_CI="true" CI_MERGE_REQUEST_DIFF_BASE_SHA="$C1")"
assert_eq "auto-deteccao GITLAB_CI" "$C1" "$(parse_out_field "$out" sha)"

# ===========================================================================
echo "== 2. tree-key.sh =="
# ===========================================================================
run_tree_key() {
  env -i PATH="$PATH" HOME="${HOME:-/tmp}" TGS_REPO_DIR="$REPO" TOOL_DIR="$ROOT_DIR" "$@" bash "$BIN_DIR/tree-key.sh"
}

k1="$(run_tree_key HEAD_REF="$C2" PROJECT="." LANG_INPUT="typescript" GRAPHIFY_VERSION="0.9.90")"
k2="$(run_tree_key HEAD_REF="$C2" PROJECT="." LANG_INPUT="typescript" GRAPHIFY_VERSION="0.9.90")"
assert_eq "tree-key deterministica" "$k1" "$k2"

k_tree="$(run_tree_key HEAD_REF="$C1" PROJECT="." LANG_INPUT="typescript" GRAPHIFY_VERSION="0.9.90")"
if [[ "$k1" != "$k_tree" ]]; then ok "tree-key muda com o commit"; else fail "tree-key muda com o commit" "chaves iguais"; fi

k_proj="$(run_tree_key HEAD_REF="$C2" PROJECT="apps/web" LANG_INPUT="typescript" GRAPHIFY_VERSION="0.9.90")"
if [[ "$k1" != "$k_proj" ]]; then ok "tree-key muda com PROJECT"; else fail "tree-key muda com PROJECT" "chaves iguais"; fi

k_img="$(run_tree_key HEAD_REF="$C2" PROJECT="." LANG_INPUT="typescript" GRAPHIFY_VERSION="0.9.90" CI_JOB_IMAGE="node:20")"
if [[ "$k1" != "$k_img" ]]; then ok "tree-key muda com CI_JOB_IMAGE"; else fail "tree-key muda com CI_JOB_IMAGE" "chaves iguais"; fi

k_os="$(run_tree_key HEAD_REF="$C2" PROJECT="." LANG_INPUT="typescript" GRAPHIFY_VERSION="0.9.90" ImageOS="ubuntu24")"
if [[ "$k1" != "$k_os" ]]; then ok "tree-key muda com ImageOS"; else fail "tree-key muda com ImageOS" "chaves iguais"; fi

# ===========================================================================
echo "== 3. select-tests.sh (validacao e fail-safe) =="
# ===========================================================================
assert_exit "select-tests.sh --help sai 0" 0 bash "$BIN_DIR/select-tests.sh" --help
assert_exit "select-tests.sh sem --base sai 2" 2 bash "$BIN_DIR/select-tests.sh" --project "$REPO"
assert_exit "select-tests.sh --format invalido sai 2" 2 bash "$BIN_DIR/select-tests.sh" --project "$REPO" --base "$C1" --format xml
assert_exit "select-tests.sh arg desconhecido sai 2" 2 bash "$BIN_DIR/select-tests.sh" --desconhecido
assert_exit "select-tests.sh projeto inexistente sai 2" 2 bash "$BIN_DIR/select-tests.sh" --project "$TMP_ROOT/nao-existe" --base "$C1"
assert_exit "select-tests.sh fora de repo git sai 2" 2 bash "$BIN_DIR/select-tests.sh" --project "$TMP_ROOT" --base "$C1"
assert_exit "select-tests.sh --lang desconhecido sai 2" 2 bash "$BIN_DIR/select-tests.sh" --project "$REPO" --base "$C1" --lang klingon
assert_exit "select-tests.sh --full-suite --dry-run sai 2" 2 bash "$BIN_DIR/select-tests.sh" --project "$REPO" --full-suite "sem base" --dry-run

assert_exit "select-tests.sh --full-suite sucesso sai 0" 0 env FULL_SUITE_COMMAND="true" bash "$BIN_DIR/select-tests.sh" --project "$REPO" --full-suite "teste ok"
assert_exit "select-tests.sh --full-suite falha sai 1" 1 env FULL_SUITE_COMMAND="false" bash "$BIN_DIR/select-tests.sh" --project "$REPO" --full-suite "teste falha"

# ===========================================================================
echo "== 4. select-tests.sh (fluxo completo com mock do graphify) =="
# ===========================================================================
MOCK_BIN="$TMP_ROOT/mock-bin"
mkdir -p "$MOCK_BIN"

cat > "$MOCK_BIN/graphify" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
# Mock do `graphify extract <dir> --no-cluster --code-only [--out <out>]`
dir="$2"
out="$dir"
shift 2
while [[ $# -gt 0 ]]; do
  case "$1" in
    --out) out="$2"; shift 2 ;;
    *) shift ;;
  esac
done
mkdir -p "$out/graphify-out"
cat > "$out/graphify-out/graph.json" <<'JSON'
{
  "nodes": [
    { "id": "src/a.ts", "label": "a.ts", "source_file": "src/a.ts" },
    { "id": "src/b.ts", "label": "b.ts", "source_file": "src/b.ts" },
    { "id": "tests/a.test.ts", "label": "a.test.ts", "source_file": "tests/a.test.ts" },
    { "id": "tests/b.test.ts", "label": "b.test.ts", "source_file": "tests/b.test.ts" }
  ],
  "edges": [
    { "source": "tests/a.test.ts", "target": "src/a.ts", "relation": "imports_from", "source_file": "tests/a.test.ts", "source_location": "L1" },
    { "source": "tests/b.test.ts", "target": "src/b.ts", "relation": "imports_from", "source_file": "tests/b.test.ts", "source_location": "L1" }
  ]
}
JSON
EOF
chmod +x "$MOCK_BIN/graphify"

# Mock do npx para gravar os argumentos recebidos sem precisar baixar jest
NPX_LOG="$TMP_ROOT/npx.log"
cat > "$MOCK_BIN/npx" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" > "$NPX_LOG"
EOF
chmod +x "$MOCK_BIN/npx"

# Caso A: mudanca em src/a.ts seleciona so tests/a.test.ts
PATH="$MOCK_BIN:$PATH" TGS_NO_BUILD=1 GRAPHIFY="$MOCK_BIN/graphify" GRAPHIFY_FAST=0 \
  bash "$BIN_DIR/select-tests.sh" --project "$REPO" --base "$C1" --head "$C2" >/dev/null 2>&1

assert_eq "e2e selective: mode.txt" "selective" "$(cat "$REPO/.selector-out/mode.txt")"
assert_eq "e2e selective: selected-tests.txt" "tests/a.test.ts" "$(cat "$REPO/.selector-out/selected-tests.txt")"
assert_contains "e2e selective: npx chamado com teste selecionado" "tests/a.test.ts" "$(cat "$NPX_LOG")"

# Caso B: mudanca so em README.md -> mode=none (nao chama npx)
rm -f "$NPX_LOG"
printf 'Mais docs\n' >> "$REPO/README.md"
git -C "$REPO" add README.md
git -C "$REPO" commit -qm "c3: docs"
C3="$(git -C "$REPO" rev-parse HEAD)"

PATH="$MOCK_BIN:$PATH" TGS_NO_BUILD=1 GRAPHIFY="$MOCK_BIN/graphify" GRAPHIFY_FAST=0 \
  bash "$BIN_DIR/select-tests.sh" --project "$REPO" --base "$C2" --head "$C3" >/dev/null 2>&1

assert_eq "e2e docs: mode.txt = none" "none" "$(cat "$REPO/.selector-out/mode.txt")"
if [[ ! -f "$NPX_LOG" ]]; then ok "e2e docs: npx nao executado"; else fail "e2e docs" "npx foi chamado"; fi

# Caso C: remocao de src/b.ts aciona needs-base=yes e usa grafo do base
git -C "$REPO" rm -q src/b.ts
git -C "$REPO" commit -qm "c4: remove b.ts"
C4="$(git -C "$REPO" rev-parse HEAD)"

PATH="$MOCK_BIN:$PATH" TGS_NO_BUILD=1 GRAPHIFY="$MOCK_BIN/graphify" GRAPHIFY_FAST=0 \
  bash "$BIN_DIR/select-tests.sh" --project "$REPO" --base "$C3" --head "$C4" --dry-run >/dev/null 2>&1

assert_eq "e2e delete: mode.txt = selective" "selective" "$(cat "$REPO/.selector-out/mode.txt")"
assert_eq "e2e delete: seleciona tests/b.test.ts via base" "tests/b.test.ts" "$(cat "$REPO/.selector-out/selected-tests.txt")"

# ===========================================================================
echo "== 5. install-hook.sh e pre-push.sh =="
# ===========================================================================
assert_exit "install-hook.sh --help sai 0" 0 bash "$BIN_DIR/install-hook.sh" --help

(cd "$REPO" && bash "$BIN_DIR/install-hook.sh" --lang typescript) >/dev/null 2>&1
if [[ -f "$REPO/.git/hooks/pre-push" ]] && grep -qF "# test-graph-selector: pre-push" "$REPO/.git/hooks/pre-push"; then
  ok "install-hook.sh grava hook com marcador"
else
  fail "install-hook.sh" "hook nao criado com marcador"
fi

(cd "$REPO" && bash "$BIN_DIR/install-hook.sh" --uninstall) >/dev/null 2>&1
if [[ ! -f "$REPO/.git/hooks/pre-push" ]]; then
  ok "install-hook.sh --uninstall remove hook"
else
  fail "install-hook.sh --uninstall" "hook ainda existe"
fi

# Hook de terceiros nao e sobrescrito sem --force
printf '#!/usr/bin/env bash\necho custom\n' > "$REPO/.git/hooks/pre-push"
assert_exit "install-hook.sh recusa sobrescrever hook alheio sem --force" 2 bash -c 'cd "$1" && bash "$2/install-hook.sh"' _ "$REPO" "$BIN_DIR"
(cd "$REPO" && bash "$BIN_DIR/install-hook.sh" --force) >/dev/null 2>&1
if [[ -f "$REPO/.git/hooks/pre-push.bak" ]]; then
  ok "install-hook.sh --force faz backup do hook anterior"
else
  fail "install-hook.sh --force" "backup nao criado"
fi

assert_exit "pre-push.sh com TGS_SKIP=1 sai 0" 0 bash -c 'cd "$1" && printf "refs/heads/main %s refs/heads/main %s\n" "$2" "$2" | TGS_SKIP=1 bash "$3/pre-push.sh" origin' _ "$REPO" "$C4" "$BIN_DIR"
assert_exit "pre-push.sh com TGS_HOOK_ON_FULL invalido faz fail-open (sai 0)" 0 bash -c 'cd "$1" && printf "refs/heads/main %s refs/heads/main %s\n" "$2" "$2" | TGS_HOOK_ON_FULL=bogus bash "$3/pre-push.sh" origin' _ "$REPO" "$C4" "$BIN_DIR"

echo
if [[ "$failures" -eq 0 ]]; then
  echo "== OK: $passed verificacoes de scripts passaram =="
  exit 0
fi
echo "== FALHA: $failures de $((passed + failures)) verificacoes falharam ==" >&2
exit 1
