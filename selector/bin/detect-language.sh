#!/usr/bin/env bash
# detect-language.sh: decide a linguagem de um projeto pelos arquivos de build.
# Nao indexa, nao roda testes e nao chama ferramentas externas.
#
# Importado por select-tests.sh: so define detect_language (nao executa nada).
# Executado direto:
#   detect-language.sh DIR
#   stdout = linguagem, exit 0
#   stderr = motivo, exit 2 (zero ou varias linguagens)
#
# Ordem deterministica dos candidatos:
#   vitest       package.json + vitest.config.*
#   angular      package.json + angular.json
#   typescript   package.json sem vitest.config.* nem angular.json
#   java         pom.xml
#   java-gradle  build.gradle ou build.gradle.kts
#   python       pyproject.toml, setup.py ou pytest.ini
# Vitest e Angular sao especializacoes do Node: nao concorrem com typescript.
# Os dois juntos (vitest.config.* e angular.json) sao dois candidatos.
# Sem package.json, vitest.config.* e angular.json nao contam.

detect_language() {
  local project="$1"
  local -a candidates=()
  local has_pkg=0 has_vitest=0 has_angular=0
  local has_maven=0 has_gradle=0 has_python=0
  local joined="" c

  if [[ -f "$project/package.json" ]]; then has_pkg=1; fi
  if compgen -G "$project/vitest.config.*" >/dev/null; then has_vitest=1; fi
  if [[ -f "$project/angular.json" ]]; then has_angular=1; fi
  if [[ -f "$project/pom.xml" ]]; then has_maven=1; fi
  if [[ -f "$project/build.gradle" || -f "$project/build.gradle.kts" ]]; then has_gradle=1; fi
  if [[ -f "$project/pyproject.toml" || -f "$project/setup.py" || -f "$project/pytest.ini" ]]; then
    has_python=1
  fi

  # Um unico nome para o ecossistema Node, exceto vitest + angular.
  if [[ "$has_pkg" -eq 1 ]]; then
    if [[ "$has_vitest" -eq 1 && "$has_angular" -eq 1 ]]; then
      candidates+=(vitest angular)
    elif [[ "$has_vitest" -eq 1 ]]; then
      candidates+=(vitest)
    elif [[ "$has_angular" -eq 1 ]]; then
      candidates+=(angular)
    else
      candidates+=(typescript)
    fi
  fi
  if [[ "$has_maven" -eq 1 ]]; then candidates+=(java); fi
  if [[ "$has_gradle" -eq 1 ]]; then candidates+=(java-gradle); fi
  if [[ "$has_python" -eq 1 ]]; then candidates+=(python); fi

  if [[ ${#candidates[@]} -eq 0 ]]; then
    printf '%s\n' "nao consegui detectar a linguagem; use --lang"
    return 2
  fi
  if [[ ${#candidates[@]} -gt 1 ]]; then
    for c in "${candidates[@]}"; do
      if [[ -z "$joined" ]]; then joined="$c"; else joined="$joined, $c"; fi
    done
    printf '%s\n' "multiplas linguagens detectadas ($joined); use --lang para escolher explicitamente"
    return 2
  fi
  printf '%s\n' "${candidates[0]}"
  return 0
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  set -euo pipefail
  if [[ $# -ne 1 ]]; then
    printf '%s\n' "uso: detect-language.sh DIR" >&2
    exit 2
  fi
  if ! lang="$(detect_language "$1")"; then
    printf '%s\n' "$lang" >&2
    exit 2
  fi
  printf '%s\n' "$lang"
fi
