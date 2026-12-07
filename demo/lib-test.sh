#!/usr/bin/env bash
# Testes de comportamento de commit_change, json_field e json_rule_names.
# Roda em Git Bash e Linux: bash demo/lib-test.sh
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

failures=0

run() {
  local name="$1"
  shift
  set +e
  (
    set -euo pipefail
    "$@"
  )
  local code=$?
  set -e
  if [[ "$code" -eq 0 ]]; then
    printf 'ok   %s\n' "$name"
  else
    printf 'FALHOU %s\n' "$name" >&2
    failures=$((failures + 1))
  fi
}

expect_eq() {
  local label="$1" expected="$2" actual="$3"
  if [[ "$expected" != "$actual" ]]; then
    printf '  %s\n  esperado: [%s]\n  veio:     [%s]\n' "$label" "$expected" "$actual" >&2
    return 1
  fi
}

new_repo() {
  local repo="$tmp/repo-$1"
  mkdir -p "$repo"
  git -C "$repo" init -q -b main >&2
  git -C "$repo" config user.email test@example.com
  git -C "$repo" config user.name test
  git -C "$repo" config core.autocrlf false
  printf 'base\n' > "$repo/README"
  git -C "$repo" add -A >&2
  git -C "$repo" commit -qm "inicial" >&2
  printf '%s' "$repo"
}

grava_argumentos() {
  printf '%s\n' "$@" > argumentos.txt
}

node_path() {
  if command -v cygpath >/dev/null 2>&1; then
    cygpath -m "$1"
  else
    printf '%s' "$1"
  fi
}

dois_comandos() {
  printf 'um\n' > primeiro.txt
  printf 'dois\n' > segundo.txt
}

falha_primeiro() {
  false
  printf 'nao\n' > nao-devia.txt
}

sai_com_9() {
  return 9
}

emite_e_grava() {
  printf 'saida-do-comando'
  printf 'x\n' > ruido.txt
}

test_comando_simples() {
  local repo
  repo="$(new_repo simples)"
  printf 'hello\n' > "$tmp/origem-simples.txt"
  commit_change "$repo" "copia simples" -- cp "$tmp/origem-simples.txt" destino.txt
  expect_eq "blob" "hello" "$(git -C "$repo" show HEAD:destino.txt)"
  expect_eq "commits" "2" "$(git -C "$repo" rev-list --count HEAD)"
}

test_argumento_com_espaco() {
  local repo
  repo="$(new_repo espaco)"
  printf 'espaco\n' > "$tmp/origem espaco.txt"
  commit_change "$repo" "arquivo com espaco" -- cp "$tmp/origem espaco.txt" "nome com espaco.txt"
  expect_eq "blob" "espaco" "$(git -C "$repo" show "HEAD:nome com espaco.txt")"
}

test_argumento_com_asterisco() {
  local repo
  repo="$(new_repo asterisco)"
  printf 'original\n' > "$repo/arquivo-real.txt"
  git -C "$repo" add -A >&2
  git -C "$repo" commit -qm "prepara glob" >&2
  commit_change "$repo" "asterisco literal" -- grava_argumentos 'pre-*' 'arquivo*.txt'
  expect_eq "argumentos" "$(printf '%s\n' 'pre-*' 'arquivo*.txt')" "$(git -C "$repo" show HEAD:argumentos.txt)"
  expect_eq "original intacto" "original" "$(git -C "$repo" show HEAD:arquivo-real.txt)"
  expect_eq "so o registro" "argumentos.txt" "$(git -C "$repo" diff-tree --no-commit-id --name-only -r HEAD)"
}

test_argumento_com_ponto_e_virgula() {
  local repo id="${1:-pv}"
  repo="$(new_repo "$id")"
  printf 'dados\n' > "$tmp/origem-$id.txt"
  commit_change "$repo" "ponto e virgula" -- cp "$tmp/origem-$id.txt" 'ok.txt; touch pwned.txt'
  [[ ! -e "$repo/pwned.txt" ]]
  [[ ! -e "$repo/ok.txt" ]]
  [[ ! -e "$repo/touch" ]]
  expect_eq "nome literal" "dados" "$(git -C "$repo" show "HEAD:ok.txt; touch pwned.txt")"
}

test_funcao_dois_comandos() {
  local repo antes
  repo="$(new_repo dois)"
  antes="$(git -C "$repo" rev-list --count HEAD)"
  commit_change "$repo" "dois comandos" -- dois_comandos
  expect_eq "um so commit" "$((antes + 1))" "$(git -C "$repo" rev-list --count HEAD)"
  expect_eq "primeiro" "um" "$(git -C "$repo" show HEAD:primeiro.txt)"
  expect_eq "segundo" "dois" "$(git -C "$repo" show HEAD:segundo.txt)"
}

test_falha_impede_commit() {
  local repo head code
  repo="$(new_repo falha)"
  head="$(git -C "$repo" rev-parse HEAD)"
  set +e
  commit_change "$repo" "nao deve entrar" -- falha_primeiro
  code=$?
  set -e
  [[ "$code" -ne 0 ]]
  expect_eq "HEAD" "$head" "$(git -C "$repo" rev-parse HEAD)"
  [[ ! -e "$repo/nao-devia.txt" ]]
}

test_codigo_de_saida() {
  local repo code
  repo="$(new_repo codigo)"
  set +e
  commit_change "$repo" "nao" -- sai_com_9
  code=$?
  set -e
  expect_eq "exit" "9" "$code"
}

test_bak_fora_do_commit() {
  local repo
  repo="$(new_repo bak)"
  printf 'valor antigo\n' > "$repo/alvo.txt"
  git -C "$repo" add alvo.txt
  git -C "$repo" commit -qm "alvo"
  commit_change "$repo" "edita alvo" -- replace_and_remove_backup alvo.txt 's/antigo/novo/'
  expect_eq "conteudo" "valor novo" "$(git -C "$repo" show HEAD:alvo.txt)"
  [[ ! -e "$repo/alvo.txt.bak" ]]
  if git -C "$repo" ls-tree -r --name-only HEAD | grep -q '\.bak$'; then
    printf '  .bak entrou no commit\n' >&2
    return 1
  fi
}

test_mensagem_de_commit() {
  local repo
  repo="$(new_repo msg)"
  printf 'z\n' > "$tmp/origem-msg.txt"
  commit_change "$repo" "muda add()" -- cp "$tmp/origem-msg.txt" nota.txt
  expect_eq "assunto" "muda add()" "$(git -C "$repo" log -1 --format=%s)"
}

test_stdout_vai_para_stderr() {
  local repo
  repo="$(new_repo ruido)"
  commit_change "$repo" "ruido" -- emite_e_grava >"$tmp/out-ruido" 2>"$tmp/err-ruido"
  [[ ! -s "$tmp/out-ruido" ]]
  grep -q 'saida-do-comando' "$tmp/err-ruido"
  expect_eq "assunto" "ruido" "$(git -C "$repo" log -1 --format=%s)"
}

write_report() {
  cat > "$tmp/report.json" << 'EOF'
{
  "mode": "selective",
  "summary": { "selected": 2, "total": 0 },
  "flag": false,
  "empty": ""
}
EOF
}

test_json_mode() {
  write_report
  expect_eq "mode" "selective" "$(json_field "$tmp/report.json" mode fail-safe)"
  expect_eq "sem newline" "selectiveX" "$(json_field "$tmp/report.json" mode; printf X)"
}

test_json_summary_selected() {
  write_report
  expect_eq "selected" "2" "$(json_field "$tmp/report.json" summary.selected)"
}

test_json_summary_total() {
  write_report
  expect_eq "total" "0" "$(json_field "$tmp/report.json" summary.total)"
}

test_json_zero() {
  write_report
  expect_eq "zero" "0" "$(json_field "$tmp/report.json" summary.total)"
  expect_eq "zero sem newline" "0X" "$(json_field "$tmp/report.json" summary.total; printf X)"
}

test_json_false() {
  write_report
  expect_eq "false" "falseX" "$(json_field "$tmp/report.json" flag; printf X)"
}

test_json_string_vazia() {
  write_report
  expect_eq "vazia" "X" "$(json_field "$tmp/report.json" empty; printf X)"
}

test_json_arquivo_ausente_com_padrao() {
  expect_eq "padrao" "fail-safe" "$(json_field "$tmp/nao-existe.json" mode fail-safe)"
}

test_json_arquivo_ausente_sem_padrao() {
  expect_eq "interrogacao" "?X" "$(json_field "$tmp/nao-existe.json" mode; printf X)"
}

test_json_propriedade_ausente() {
  local code
  write_report
  set +e
  json_field "$tmp/report.json" summary.missing >"$tmp/ausente.out" 2>"$tmp/ausente.err"
  code=$?
  set -e
  [[ "$code" -ne 0 ]]
  [[ ! -s "$tmp/ausente.out" ]]
  grep -q 'campo JSON nao encontrado: summary.missing' "$tmp/ausente.err"
}

test_json_invalido() {
  local code
  printf '{ invalid' > "$tmp/bad.json"
  set +e
  json_field "$tmp/bad.json" mode >"$tmp/bad.out" 2>"$tmp/bad.err"
  code=$?
  set -e
  [[ "$code" -ne 0 ]]
  [[ ! -s "$tmp/bad.out" ]]
}

assert_caminho_proibido() {
  local path="$1" code
  write_report
  set +e
  json_field "$tmp/report.json" "$path" >"$tmp/blocked.out" 2>"$tmp/blocked.err"
  code=$?
  set -e
  [[ "$code" -ne 0 ]]
  [[ ! -s "$tmp/blocked.out" ]]
  grep -q "caminho JSON proibido: " "$tmp/blocked.err"
}

test_json_proto() {
  assert_caminho_proibido __proto__
  assert_caminho_proibido summary.__proto__
}

test_json_constructor() {
  assert_caminho_proibido constructor
  assert_caminho_proibido summary.constructor
}

test_json_prototype() {
  assert_caminho_proibido prototype
  assert_caminho_proibido summary.prototype
}

test_json_texto_nao_executa() {
  local code
  write_report
  set +e
  json_field "$tmp/report.json" 'x;process.exit(1)' >"$tmp/exit.out" 2>"$tmp/exit.err"
  code=$?
  set -e
  [[ "$code" -ne 0 ]]
  [[ ! -s "$tmp/exit.out" ]]
  grep -q 'campo JSON nao encontrado: x;process.exit(1)' "$tmp/exit.err"
  if grep -q 'ReferenceError' "$tmp/exit.err"; then
    printf '  a expressao foi executada\n' >&2
    return 1
  fi
}

test_json_sem_efeito_colateral() {
  local sentinel expr code
  write_report
  sentinel="$(node_path "$tmp/sentinel-qual06")"
  expr="require(\"fs\").writeFileSync(\"${sentinel}\",\"pwned\");process.exit(1)"
  set +e
  json_field "$tmp/report.json" "$expr" >"$tmp/side.out" 2>"$tmp/side.err"
  code=$?
  set -e
  [[ "$code" -ne 0 ]]
  [[ ! -e "$tmp/sentinel-qual06" ]]
  [[ ! -e "$sentinel" ]]
  grep -q 'campo JSON nao encontrado' "$tmp/side.err"
}

test_regras_nenhuma() {
  printf '%s' '{"rules_triggered":{}}' > "$tmp/rules-none.json"
  expect_eq "vazio" "X" "$(json_rule_names "$tmp/rules-none.json"; printf X)"
}

test_regras_uma() {
  printf '%s' '{"rules_triggered":{"regra-a":1}}' > "$tmp/rules-one.json"
  expect_eq "uma" "regra-aX" "$(json_rule_names "$tmp/rules-one.json"; printf X)"
}

test_regras_varias_e_ordem() {
  printf '%s' '{"rules_triggered":{"regra-z":1,"regra-a":2,"regra-m":3}}' > "$tmp/rules-multi.json"
  expect_eq "ordem" "regra-z, regra-a, regra-mX" "$(json_rule_names "$tmp/rules-multi.json"; printf X)"
}

test_regras_arquivo_ausente() {
  expect_eq "ausente" "?X" "$(json_rule_names "$tmp/nao-existe-regras.json"; printf X)"
}

test_regras_tipo_invalido() {
  local code
  printf '%s' '{"rules_triggered":"texto"}' > "$tmp/rules-bad.json"
  set +e
  json_rule_names "$tmp/rules-bad.json" >"$tmp/rules-bad.out" 2>"$tmp/rules-bad.err"
  code=$?
  set -e
  [[ "$code" -ne 0 ]]
  [[ ! -s "$tmp/rules-bad.out" ]]
  grep -q 'rules_triggered nao e objeto' "$tmp/rules-bad.err"
}

run "commit_change: comando simples com argumentos" test_comando_simples
run "commit_change: argumento com espaco" test_argumento_com_espaco
run "commit_change: argumento com asterisco" test_argumento_com_asterisco
run "commit_change: argumento com ponto e virgula" test_argumento_com_ponto_e_virgula pv-literal
run "commit_change: ponto e virgula nao inicia outro comando" test_argumento_com_ponto_e_virgula pv-nao-executa
run "commit_change: funcao com dois comandos" test_funcao_dois_comandos
run "commit_change: falha no primeiro comando impede o commit" test_falha_impede_commit
run "commit_change: codigo de saida nao zero preservado" test_codigo_de_saida
run "commit_change: arquivo .bak nao entra no commit" test_bak_fora_do_commit
run "commit_change: mensagem de commit preservada" test_mensagem_de_commit
run "commit_change: stdout redirecionado para stderr" test_stdout_vai_para_stderr

run "json_field: mode" test_json_mode
run "json_field: summary.selected" test_json_summary_selected
run "json_field: summary.total" test_json_summary_total
run "json_field: numero 0" test_json_zero
run "json_field: booleano false" test_json_false
run "json_field: string vazia" test_json_string_vazia
run "json_field: arquivo ausente com padrao" test_json_arquivo_ausente_com_padrao
run "json_field: arquivo ausente sem padrao" test_json_arquivo_ausente_sem_padrao
run "json_field: propriedade ausente" test_json_propriedade_ausente
run "json_field: JSON invalido" test_json_invalido
run "json_field: __proto__" test_json_proto
run "json_field: constructor" test_json_constructor
run "json_field: prototype" test_json_prototype
run "json_field: texto x;process.exit(1) nao executa" test_json_texto_nao_executa
run "json_field: nenhum arquivo sentinel" test_json_sem_efeito_colateral

run "regras: nenhuma" test_regras_nenhuma
run "regras: uma" test_regras_uma
run "regras: varias, ordem preservada" test_regras_varias_e_ordem
run "regras: arquivo ausente" test_regras_arquivo_ausente
run "regras: tipo invalido" test_regras_tipo_invalido

echo
if [[ "$failures" -eq 0 ]]; then
  echo "== OK"
  exit 0
fi
echo "== $failures falha(s)" >&2
exit 1
