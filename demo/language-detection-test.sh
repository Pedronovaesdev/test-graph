#!/usr/bin/env bash
# language-detection-test.sh: autodeteccao de linguagem (QUAL-07).
#
#   demo/language-detection-test.sh
#
# Cada caso cria um repositorio git temporario so com os arquivos marcadores.
# A decisao em si e o exit de selector/bin/detect-language.sh:
#   0 = uma linguagem, impressa no stdout
#   2 = nenhuma ou varias, motivo no stderr
#
# O select-tests.sh e chamado em seguida para provar o encadeamento, sem
# chegar no graphify nem em runner de teste. O probe e:
#   --full-suite language-detection-probe --dry-run
# Isso passa pela deteccao (ou por --lang) e para no fail-safe de --dry-run,
# antes de node, graphify, selecao e execucao. Esse exit 2 e o do probe,
# nao uma falha de deteccao: o teste confere a linha "linguagem: ..." e
# exige que graphify/node/mvn/gradle/pytest nao tenham sido chamados.
# Ambiguidade e diretorio vazio morrem antes, em die (exit 2), sem essa linha
# e sem criar .selector-out.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DETECT="$ROOT/selector/bin/detect-language.sh"
SELECT="$ROOT/selector/bin/select-tests.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/lang-detect.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
SENTINEL_DIR="$WORK/bin"
MARKER="$WORK/sentinel.txt"
mkdir -p "$SENTINEL_DIR"
: > "$MARKER"
export SENTINEL_MARKER="$MARKER"

for cmd in graphify node npm npx pnpm yarn mvn gradle pytest jest vitest java python python3; do
  cat > "$SENTINEL_DIR/$cmd" << 'EOF'
#!/usr/bin/env bash
printf '%s\n' "$0 $*" >> "${SENTINEL_MARKER:?}"
exit 99
EOF
  chmod +x "$SENTINEL_DIR/$cmd"
done

N=0
failures=0
CASE_FAIL=0
DETECT_CODE=0
SELECT_CODE=0

new_project() {
  local dir="$WORK/proj-$N"
  rm -rf "$dir"
  mkdir -p "$dir"
  git -C "$dir" init -q >/dev/null 2>&1
  local f
  for f in "$@"; do
    : > "$dir/$f"
  done
  printf '%s\n' "$dir"
}

run_detect() {
  set +e
  bash "$DETECT" "$1" >"$WORK/detect.out" 2>"$WORK/detect.err"
  DETECT_CODE=$?
  set -e
}

run_select() {
  local dir="$1"
  shift
  : > "$MARKER"
  set +e
  GITHUB_STEP_SUMMARY= PATH="$SENTINEL_DIR:$PATH" SENTINEL_MARKER="$MARKER" \
    bash "$SELECT" --project "$dir" --full-suite language-detection-probe --dry-run "$@" \
    >"$WORK/select.out" 2>"$WORK/select.err"
  SELECT_CODE=$?
  set -e
}

miss() {
  echo "       $1" >&2
  CASE_FAIL=1
}

has_line() {
  grep -qxF -- "$1" "$2" || miss "faltou a linha: $1"
}

has_text() {
  grep -qF -- "$1" "$2" || miss "faltou o texto: $1"
}

lacks_text() {
  if grep -qF -- "$1" "$2"; then
    miss "texto inesperado: $1"
  fi
}

no_side_effects() {
  local dir="$1"
  if [[ -s "$MARKER" ]]; then
    miss "ferramenta externa chamada: $(tr '\n' ' ' < "$MARKER")"
  fi
  if [[ -d "$dir/graphify-out" ]]; then
    miss "graphify-out foi criado"
  fi
  if [[ -e "$dir/.selector-out/mode.txt" || -e "$dir/.selector-out/command.txt" ]]; then
    miss "a selecao gravou relatorio"
  fi
  lacks_text "indexando o head" "$WORK/select.err"
  lacks_text "executando em" "$WORK/select.err"
  if [[ -s "$WORK/select.out" ]]; then
    miss "stdout do select-tests nao estava vazio"
  fi
}

show_logs() {
  {
    echo "----- detect stdout (exit $DETECT_CODE) -----"
    cat "$WORK/detect.out" 2>/dev/null || true
    echo "----- detect stderr -----"
    cat "$WORK/detect.err" 2>/dev/null || true
    echo "----- select stdout (exit $SELECT_CODE) -----"
    cat "$WORK/select.out" 2>/dev/null || true
    echo "----- select stderr -----"
    cat "$WORK/select.err" 2>/dev/null || true
    echo "----- sentinel -----"
    cat "$MARKER" 2>/dev/null || true
  } | sed 's/^/       | /' >&2
}

finish() {
  local n="$1" title="$2" detail="$3"
  if [[ "$CASE_FAIL" -eq 0 ]]; then
    echo "ok   $n. $title: $detail" >&2
  else
    echo "FALHOU $n. $title: $detail" >&2
    show_logs
    failures=$((failures + 1))
  fi
}

begin() {
  N=$((N + 1))
  if [[ "$N" -ne "$1" ]]; then
    echo "numeracao divergiu: caso $1 entrou como $N" >&2
    exit 1
  fi
  CASE_FAIL=0
}

# Unico ecossistema: detect exit 0. select-tests confirma a linguagem e para.
caso_unico() {
  local n="$1" title="$2" expect="$3"
  shift 3
  begin "$n"
  local dir
  dir="$(new_project "$@")"
  run_detect "$dir"
  [[ "$DETECT_CODE" -eq 0 ]] || miss "detect exit $DETECT_CODE, esperado 0"
  [[ "$(cat "$WORK/detect.out")" == "$expect" ]] || miss "detect stdout='$(cat "$WORK/detect.out")' esperado '$expect'"
  [[ ! -s "$WORK/detect.err" ]] || miss "detect stderr nao estava vazio"
  run_select "$dir"
  [[ "$SELECT_CODE" -eq 2 ]] || miss "select-tests exit $SELECT_CODE, esperado 2 (probe --dry-run)"
  has_line "[select-tests] linguagem: $expect" "$WORK/select.err"
  has_text "--dry-run: nada executado" "$WORK/select.err"
  lacks_text "multiplas linguagens detectadas" "$WORK/select.err"
  no_side_effects "$dir"
  finish "$n" "$title" "detect exit $DETECT_CODE -> $expect; select-tests exit $SELECT_CODE (probe, graphify nao chamado)"
}

# Varios ecossistemas ou nenhum: os dois entry points saem 2, sem indexar.
caso_erro() {
  local n="$1" title="$2" needle="$3"
  shift 3
  begin "$n"
  local dir
  dir="$(new_project "$@")"
  run_detect "$dir"
  [[ "$DETECT_CODE" -eq 2 ]] || miss "detect exit $DETECT_CODE, esperado 2"
  has_text "$needle" "$WORK/detect.err"
  has_text "use --lang" "$WORK/detect.err"
  if [[ "$needle" == multiplas* ]]; then
    has_text "para escolher explicitamente" "$WORK/detect.err"
  fi
  [[ ! -s "$WORK/detect.out" ]] || miss "detect stdout nao estava vazio"
  run_select "$dir"
  [[ "$SELECT_CODE" -eq 2 ]] || miss "select-tests exit $SELECT_CODE, esperado 2"
  has_text "$needle" "$WORK/select.err"
  has_text "[select-tests] erro:" "$WORK/select.err"
  has_text "use --lang" "$WORK/select.err"
  if [[ "$needle" == multiplas* ]]; then
    has_text "para escolher explicitamente" "$WORK/select.err"
  fi
  lacks_text "[select-tests] linguagem:" "$WORK/select.err"
  lacks_text "--dry-run: nada executado" "$WORK/select.err"
  if [[ -d "$dir/.selector-out" ]]; then
    miss ".selector-out criado antes do die"
  fi
  no_side_effects "$dir"
  finish "$n" "$title" "detect exit $DETECT_CODE; select-tests exit $SELECT_CODE; graphify nao chamado"
}

# --lang ignora a ambiguidade. O detector sozinho ainda reporta o conflito.
caso_explicito() {
  local n="$1" title="$2" lang="$3"
  shift 3
  begin "$n"
  local dir
  dir="$(new_project "$@")"
  run_detect "$dir"
  [[ "$DETECT_CODE" -eq 2 ]] || miss "sem --lang, detect exit $DETECT_CODE, esperado 2"
  has_text "multiplas linguagens detectadas" "$WORK/detect.err"
  run_select "$dir" --lang "$lang"
  [[ "$SELECT_CODE" -eq 2 ]] || miss "select-tests exit $SELECT_CODE, esperado 2 (probe --dry-run)"
  has_line "[select-tests] linguagem: $lang" "$WORK/select.err"
  has_text "--dry-run: nada executado" "$WORK/select.err"
  lacks_text "multiplas linguagens detectadas" "$WORK/select.err"
  lacks_text "arquivo de configuracao nao encontrado" "$WORK/select.err"
  lacks_text "linguagem sem configuracao" "$WORK/select.err"
  no_side_effects "$dir"
  finish "$n" "$title" "detect sem --lang exit $DETECT_CODE; select-tests --lang exit $SELECT_CODE sem aviso de ambiguidade"
}

caso_unico 1 "package.json -> typescript" typescript package.json
caso_unico 2 "package.json + vitest.config.ts -> vitest" vitest package.json vitest.config.ts
caso_unico 3 "package.json + angular.json -> angular" angular package.json angular.json
caso_unico 4 "pom.xml -> java" java pom.xml
caso_unico 5 "build.gradle -> java-gradle" java-gradle build.gradle
caso_unico 6 "build.gradle.kts -> java-gradle" java-gradle build.gradle.kts
caso_unico 7 "pyproject.toml -> python" python pyproject.toml
caso_unico 8 "setup.py -> python" python setup.py
caso_unico 9 "pytest.ini -> python" python pytest.ini

caso_erro 10 "package.json + pom.xml" "multiplas linguagens detectadas (typescript, java)" package.json pom.xml
caso_erro 11 "package.json + build.gradle" "multiplas linguagens detectadas (typescript, java-gradle)" package.json build.gradle
caso_erro 12 "package.json + pyproject.toml" "multiplas linguagens detectadas (typescript, python)" package.json pyproject.toml
caso_erro 13 "pom.xml + build.gradle" "multiplas linguagens detectadas (java, java-gradle)" pom.xml build.gradle
caso_erro 14 "pom.xml + pyproject.toml" "multiplas linguagens detectadas (java, python)" pom.xml pyproject.toml
caso_erro 15 "build.gradle + pyproject.toml" "multiplas linguagens detectadas (java-gradle, python)" build.gradle pyproject.toml
caso_erro 16 "package.json + vitest.config.ts + pom.xml" "multiplas linguagens detectadas (vitest, java)" package.json vitest.config.ts pom.xml
caso_erro 17 "package.json + angular.json + pyproject.toml" "multiplas linguagens detectadas (angular, python)" package.json angular.json pyproject.toml
caso_erro 18 "package.json + vitest.config.ts + angular.json" "multiplas linguagens detectadas (vitest, angular)" package.json vitest.config.ts angular.json

caso_explicito 19 "package.json + pom.xml --lang java" java package.json pom.xml
caso_explicito 20 "package.json + pom.xml --lang typescript" typescript package.json pom.xml

begin 21
dir21="$(new_project package.json pom.xml)"
printf 'name: custom\nextends: java\n' > "$dir21/custom.yml"
run_detect "$dir21"
[[ "$DETECT_CODE" -eq 2 ]] || miss "sem --lang, detect exit $DETECT_CODE, esperado 2"
has_text "multiplas linguagens detectadas (typescript, java)" "$WORK/detect.err"
run_select "$dir21" --lang "$dir21/custom.yml"
[[ "$SELECT_CODE" -eq 2 ]] || miss "select-tests exit $SELECT_CODE, esperado 2 (probe --dry-run)"
has_line "[select-tests] linguagem: $dir21/custom.yml" "$WORK/select.err"
has_text "--dry-run: nada executado" "$WORK/select.err"
lacks_text "multiplas linguagens detectadas" "$WORK/select.err"
lacks_text "arquivo de configuracao nao encontrado" "$WORK/select.err"
no_side_effects "$dir21"
finish 21 "package.json + pom.xml --lang caminho.yml" "detect sem --lang exit $DETECT_CODE; select-tests aceitou o .yml (exit $SELECT_CODE) sem ambiguidade"

caso_erro 22 "diretorio vazio" "nao consegui detectar a linguagem; use --lang"

echo >&2
if [[ "$failures" -eq 0 ]]; then
  echo "== OK: $N casos de autodeteccao" >&2
  exit 0
fi
echo "== $failures falha(s) em $N casos" >&2
exit 1
