#!/usr/bin/env bash
# tree-key.sh: Fonte unica para gerar a chave de "arvore ja testada".
#
# QUAL-02: esta logica existia em 2 lugares (action.yml e ci/gitlab/run.sh),
# ja divergentes. Agora ambos chamam este script.
#
# Uso:
#   source tree-key.sh && compute_tree_key
#   ou
#   bash tree-key.sh
#
# Variaveis de entrada:
#   HEAD_REF           ref do commit a testar (padrao: HEAD)
#   PROJECT            pasta do projeto (padrao: .)
#   LANG_INPUT         linguagem/config (pode ser vazia)
#   GRAPHIFY_VERSION   versao do graphify (padrao: 0.9.90)
#   TOOL_DIR           raiz do repositorio test-graph (detectado automaticamente)
#   TGS_REPO_DIR       diretorio do repositorio git analisado (padrao: .)
#
#   Variaveis de ambiente do runner (opcionais, incluidas na chave):
#     ImageOS, ImageVersion    (GitHub Actions)
#     CI_JOB_IMAGE             (GitLab CI)

compute_tree_key() {
  local head_ref="${HEAD_REF:-HEAD}"
  local project="${PROJECT:-.}"
  local lang_input="${LANG_INPUT:-}"
  local graphify_version="${GRAPHIFY_VERSION:-0.9.90}"
  local repo="${TGS_REPO_DIR:-.}"
  local script_dir tool_dir key

  script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  tool_dir="${TOOL_DIR:-$(cd "$script_dir/../.." && pwd)}"

  key="$(
    {
      git -C "$repo" rev-parse "${head_ref}^{tree}"
      printf '%s\n' "$project" "$lang_input" "$graphify_version"
      printf '%s\n' "${ImageOS:-}" "${ImageVersion:-}" "${CI_JOB_IMAGE:-}"
      printf '%s\n' "$(node --version 2>/dev/null || true)"
      cat "$tool_dir/selector/dist/cli.js" "$tool_dir"/selector/languages/*.yml
    } | git -C "$repo" hash-object --stdin
  )"
  echo "$key"
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  set -euo pipefail
  compute_tree_key
fi
