#!/usr/bin/env bash
# resolve-base.sh: Fonte unica para resolver a base da comparacao do diff.
#
# QUAL-02: esta logica existia em 3 lugares (action.yml, ci/gitlab/run.sh,
# selective-tests.yml), ja divergentes. Agora todos chamam este script.
#
# Uso:
#   source resolve-base.sh && resolve_base   (preenche TGS_BASE_SHA e TGS_FULL_REASON)
#   ou
#   bash resolve-base.sh                     (imprime "sha=..." e "full=...")
#
# Variaveis de entrada:
#   INPUT_BASE       base fornecida pelo usuario (pode ser vazia)
#   CI_PROVIDER      "github" ou "gitlab" (detectado automaticamente se omitido)
#   TGS_REPO_DIR     diretorio do repositorio git (padrao: .)
#
#   Para GitHub:
#     GITHUB_EVENT_NAME                       push, pull_request, merge_group...
#     GITHUB_EVENT_PULL_REQUEST_BASE_SHA      SHA do merge-base do PR
#     GITHUB_EVENT_MERGE_GROUP_BASE_SHA       SHA do merge-base do grupo
#     GITHUB_EVENT_BEFORE                     SHA anterior ao push
#
#   Para GitLab:
#     CI_MERGE_REQUEST_DIFF_BASE_SHA          SHA do merge-base do MR
#     CI_COMMIT_BEFORE_SHA                    SHA anterior ao push
#
# Saidas:
#   TGS_BASE_SHA     commit de comparacao (vazio se nao tem base confiavel)
#   TGS_FULL_REASON  motivo para cair na suite completa (vazio se tem base)

_tgs_zero_sha="0000000000000000000000000000000000000000"

# Detecta o provedor de CI se nao fornecido.
_detect_ci_provider() {
  if [[ -n "${CI_PROVIDER:-}" ]]; then
    echo "$CI_PROVIDER"
  elif [[ -n "${GITHUB_ACTIONS:-}" ]]; then
    echo "github"
  elif [[ -n "${GITLAB_CI:-}" ]]; then
    echo "gitlab"
  else
    echo "unknown"
  fi
}

# Resolve a base da comparacao do diff.
resolve_base() {
  local base="${INPUT_BASE:-}"
  local repo="${TGS_REPO_DIR:-.}"
  local provider
  provider="$(_detect_ci_provider)"

  if [[ -z "$base" ]]; then
    case "$provider" in
      github)
        case "${GITHUB_EVENT_NAME:-}" in
          pull_request|pull_request_target) base="${GITHUB_EVENT_PULL_REQUEST_BASE_SHA:-}" ;;
          merge_group) base="${GITHUB_EVENT_MERGE_GROUP_BASE_SHA:-}" ;;
          *) base="${GITHUB_EVENT_BEFORE:-}" ;;
        esac
        ;;
      gitlab)
        if [[ -n "${CI_MERGE_REQUEST_DIFF_BASE_SHA:-}" ]]; then
          base="$CI_MERGE_REQUEST_DIFF_BASE_SHA"
        elif [[ -n "${CI_COMMIT_BEFORE_SHA:-}" && "${CI_COMMIT_BEFORE_SHA:-}" != "$_tgs_zero_sha" ]]; then
          base="$CI_COMMIT_BEFORE_SHA"
        fi
        ;;
      *)
        ;;
    esac
  fi

  # SHA nulo indica push de branch nova sem commit anterior.
  [[ "$base" == "$_tgs_zero_sha" ]] && base=""

  TGS_BASE_SHA=""
  TGS_FULL_REASON=""

  if [[ -z "$base" ]]; then
    TGS_FULL_REASON="sem commit de comparacao (push de branch nova?)"
  elif ! git -C "$repo" cat-file -e "${base}^{commit}" 2>/dev/null; then
    # No GitLab, tenta buscar o commit antes de desistir.
    if [[ "$provider" == "gitlab" ]]; then
      git -C "$repo" fetch --quiet origin "$base" 2>/dev/null || true
    fi
    if ! git -C "$repo" cat-file -e "${base}^{commit}" 2>/dev/null; then
      TGS_FULL_REASON="commit base $base fora do clone (use fetch-depth: 0 / GIT_DEPTH: 0)"
    else
      TGS_BASE_SHA="$base"
    fi
  else
    TGS_BASE_SHA="$base"
  fi
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  set -euo pipefail
  resolve_base
  echo "sha=$TGS_BASE_SHA"
  echo "full=$TGS_FULL_REASON"
fi
