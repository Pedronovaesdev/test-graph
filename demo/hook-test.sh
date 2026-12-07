#!/usr/bin/env bash
# hook-test.sh: testa o hook de pre-push (selector/bin/pre-push.sh) com pushes
# de verdade para um remoto local, no demo TypeScript.
#
#   demo/hook-test.sh
#
# Cada caso cria uma branch a partir da main, faz uma mudanca, da push e
# confere se o push passou ou foi bloqueado, e a mensagem do hook.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

REPO="$(setup_repo typescript)"
REMOTE="$DEMO_DIR/.work/typescript-remote.git"
LOG="$DEMO_DIR/.work/hook.log"
rm -rf "$REMOTE"
git init -q --bare -b main "$REMOTE"
git -C "$REPO" remote add origin "$REMOTE"
git -C "$REPO" push -q origin main 2>/dev/null

install_args=()
[[ -n "${GRAPHIFY:-}" ]] && install_args+=(--graphify "$GRAPHIFY")
(cd "$REPO" && bash "$ROOT_DIR/selector/bin/install-hook.sh" "${install_args[@]+"${install_args[@]}"}")

failures=0
n=0

# caso <nome> <esperado: ok|bloqueado> <trecho da saida> <comando> [env do push...]
caso() {
  local name="$1" expected="$2" needle="$3" change="$4" branch got
  shift 4
  n=$((n + 1))
  branch="caso-$n"
  git -C "$REPO" checkout -q -b "$branch" main
  commit_change "$REPO" "$name" -- "$change"
  if (cd "$REPO" && env "$@" git push -q origin "$branch") >"$LOG" 2>&1; then got=ok; else got=bloqueado; fi
  git -C "$REPO" checkout -q main
  if [[ "$got" == "$expected" ]] && grep -qF -- "$needle" "$LOG"; then
    echo "ok   $n. $name: $got" >&2
  else
    echo "FALHOU $n. $name: esperado $expected com '$needle', veio $got" >&2
    sed 's/^/       | /' "$LOG" >&2
    failures=$((failures + 1))
  fi
}

append_math_comment() {
  echo '// comentario' >> src/utils/math.ts
}

inject_math_bug() {
  replace_and_remove_backup src/utils/math.ts 's/return a + b/return a - b/'
}

write_notes() {
  echo '# notas' > NOTAS.md
}

append_blank_package_json() {
  echo >> package.json
}

caso "mudanca com testes passando" ok "testes OK: push liberado" append_math_comment
caso "bug pego por um teste selecionado" bloqueado "testes FALHARAM: push bloqueado" inject_math_bug
caso "so documentacao" ok "nenhum teste afetado" write_notes
caso "package.json pede a suite completa" ok "pede a suite completa" append_blank_package_json
caso "suite completa com TGS_HOOK_ON_FULL=block" bloqueado "push bloqueado" \
  append_blank_package_json TGS_HOOK_ON_FULL=block
caso "selecao acima de TGS_HOOK_MAX_TESTS" ok "passam do limite" \
  append_math_comment TGS_HOOK_MAX_TESTS=1
caso "indexador ausente nao trava o push" ok "nao encontrado" inject_math_bug GRAPHIFY=/nao/existe/graphify
caso "TGS_SKIP=1 pula o hook" ok "hook ignorado" inject_math_bug TGS_SKIP=1

# Arvore suja depois do commit: o aviso nao bloqueia o push.
# coverage/ vem do .gitignore copiado de demo/ts-project.
AVISO="aviso: ha mudancas nao commitadas; os testes rodam com elas, nao exatamente com o commit enviado"
if git -C "$REPO" check-ignore -q -- coverage/local.txt; then
  echo "ok   coverage/ ignorado no repositorio temporario" >&2
else
  echo "FALHOU: coverage/ nao esta ignorado no repositorio temporario" >&2
  failures=$((failures + 1))
fi

# caso_arvore <nome> <aviso: sim|nao> <comando que suja a arvore depois do commit>
caso_arvore() {
  local name="$1" want_warn="$2" dirty="$3" branch got has_warn
  n=$((n + 1))
  branch="caso-$n"
  git -C "$REPO" checkout -q -b "$branch" main
  commit_change "$REPO" "$name" "echo '# notas' > NOTAS.md"
  if [[ -n "$dirty" ]]; then
    (cd "$REPO" && eval "$dirty")
  fi
  if (cd "$REPO" && git push -q origin "$branch") >"$LOG" 2>&1; then got=ok; else got=bloqueado; fi
  rm -f "$REPO/local-notes.txt"
  rm -rf "$REPO/coverage"
  git -C "$REPO" checkout -q main
  if grep -qF -- "$AVISO" "$LOG"; then has_warn=sim; else has_warn=nao; fi
  if [[ "$got" == "ok" && "$has_warn" == "$want_warn" ]]; then
    echo "ok   $n. $name: $got, aviso=$has_warn" >&2
  else
    echo "FALHOU $n. $name: esperado ok com aviso=$want_warn, veio $got aviso=$has_warn" >&2
    sed 's/^/       | /' "$LOG" >&2
    failures=$((failures + 1))
  fi
}

caso_arvore "arquivo nao rastreado avisa e o push segue" sim "echo notas > local-notes.txt"
caso_arvore "somente arquivo ignorado nao avisa" nao "mkdir -p coverage && echo x > coverage/local.txt"
caso_arvore "working tree limpa nao avisa" nao ""

# O bloqueio vale de verdade: a branch com bug nao chegou ao remoto.
if git -C "$REMOTE" rev-parse --verify --quiet refs/heads/caso-2 >/dev/null; then
  echo "FALHOU: caso-2 (bug) chegou ao remoto" >&2
  failures=$((failures + 1))
fi

(cd "$REPO" && bash "$ROOT_DIR/selector/bin/install-hook.sh" --uninstall)
[[ ! -f "$REPO/.git/hooks/pre-push" ]] || { echo "FALHOU: --uninstall nao removeu o hook" >&2; failures=$((failures + 1)); }

echo >&2
if [[ "$failures" -eq 0 ]]; then
  echo "== OK: $n casos do hook de pre-push" >&2
  exit 0
fi
echo "== $failures falha(s)" >&2
exit 1
