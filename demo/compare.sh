#!/usr/bin/env bash
# compare.sh: suite completa vs execucao seletiva, commit a commit.
#
#   demo/compare.sh [typescript|java|java-gradle|python|spring]
#
# Cria um historico de commits no projeto demo (cada um com um tipo de
# mudanca diferente) e, para cada commit, roda a suite completa e o
# select-tests.sh contra o commit anterior, medindo tempo e testes. Imprime
# uma tabela Markdown (tambem salva em demo/.work/<lang>/compare.md).
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

LANG_NAME="${1:-typescript}"
REPO="$(setup_repo "$LANG_NAME")"
FULL_CMD="$(full_suite_command "$LANG_NAME")"

write_demo_readme() {
  printf '# Demo\n' > README.md
}

rename_notifier_and_update_mock() {
  git mv src/services/notifier.ts src/services/notify.ts
  sed -i.bak 's#services/notifier#services/notify#' tests/mock.test.ts
  rm -- tests/mock.test.ts.bak
}

append_user_repr() {
  printf '
    def __repr__(self) -> str:
        return self.name
' >> app/services/user.py
}

append_server_port() {
  printf 'server.port=8081
' >> src/main/resources/application.properties
}

scenarios_typescript() {
  commit_change "$REPO" "muda add()" -- replace_and_remove_backup src/utils/math.ts 's/return a + b;/return b + a;/'
  commit_change "$REPO" "muda money()" -- replace_and_remove_backup src/utils/money.ts 's#(cents / 100)#(cents / 100.0)#'
  commit_change "$REPO" "muda User" -- replace_and_remove_backup src/services/user.ts 's/^}$/  toString(): string {\n    return this.name;\n  }\n}/'
  commit_change "$REPO" "so documentacao" -- write_demo_readme
  commit_change "$REPO" "renomeia notifier.ts" -- rename_notifier_and_update_mock
  commit_change "$REPO" "muda package.json" -- replace_and_remove_backup package.json 's/"private": true,/"private": true,\n  "description": "demo",/'
}

scenarios_java() {
  local pkg=src/main/java/com/example/shop
  commit_change "$REPO" "muda MathUtils.add()" -- replace_and_remove_backup "$pkg/util/MathUtils.java" 's/return a + b;/return b + a;/'
  commit_change "$REPO" "muda Money.format()" -- replace_and_remove_backup "$pkg/util/Money.java" 's#cents % 100)#Math.abs(cents % 100))#'
  commit_change "$REPO" "muda EmailNotifier (DI)" -- replace_and_remove_backup "$pkg/EmailNotifier.java" 's/+ to +/+ to.trim() +/'
  commit_change "$REPO" "so documentacao" -- write_demo_readme
  commit_change "$REPO" "muda pom.xml" -- replace_and_remove_backup pom.xml 's#<version>0.1.0-SNAPSHOT</version>#<version>0.1.1-SNAPSHOT</version>#'
}

# Mesmas mudancas de codigo do Maven; so o arquivo de build muda.
scenarios_java-gradle() {
  local pkg=src/main/java/com/example/shop
  commit_change "$REPO" "muda MathUtils.add()" -- replace_and_remove_backup "$pkg/util/MathUtils.java" 's/return a + b;/return b + a;/'
  commit_change "$REPO" "muda Money.format()" -- replace_and_remove_backup "$pkg/util/Money.java" 's#cents % 100)#Math.abs(cents % 100))#'
  commit_change "$REPO" "muda EmailNotifier (DI)" -- replace_and_remove_backup "$pkg/EmailNotifier.java" 's/+ to +/+ to.trim() +/'
  commit_change "$REPO" "so documentacao" -- write_demo_readme
  commit_change "$REPO" "muda build.gradle" -- replace_and_remove_backup build.gradle "s/version = '0.1.0-SNAPSHOT'/version = '0.1.1-SNAPSHOT'/"
}

scenarios_spring() {
  local pkg=src/main/java/com/example/shop
  commit_change "$REPO" "muda DefaultPriceService (impl. da interface)" -- replace_and_remove_backup "$pkg/DefaultPriceService.java" 's/return sku.length() \* 100;/return 100 * sku.length();/'
  commit_change "$REPO" "muda Clock (@Autowired em campo)" -- replace_and_remove_backup "$pkg/Clock.java" 's/return "today";/return String.valueOf("today");/'
  commit_change "$REPO" "muda CartController" -- replace_and_remove_backup "$pkg/CartController.java" 's/return cart.total(sku, quantity);/return cart.total(sku, Math.max(quantity, 0));/'
  commit_change "$REPO" "muda so um teste" -- replace_and_remove_backup src/test/java/com/example/shop/CartServiceTest.java 's/PriceService fixed = sku -> 250;/PriceService fixed = s -> 250;/'
  commit_change "$REPO" "so documentacao" -- write_demo_readme
  commit_change "$REPO" "muda application.properties" -- append_server_port
}

scenarios_python() {
  commit_change "$REPO" "muda add()" -- replace_and_remove_backup app/utils/math.py 's/return a + b/return b + a/'
  commit_change "$REPO" "muda money()" -- replace_and_remove_backup app/utils/money.py 's#cents / 100#cents / 100.0#'
  commit_change "$REPO" "muda Cart (fixture do conftest)" -- replace_and_remove_backup app/services/cart.py 's/result = 0/result: int = 0/'
  commit_change "$REPO" "muda User" -- append_user_repr
  commit_change "$REPO" "so documentacao" -- write_demo_readme
  commit_change "$REPO" "muda pyproject.toml" -- replace_and_remove_backup pyproject.toml 's/version = "1.0.0"/version = "1.0.1"/'
}

"scenarios_$LANG_NAME"

COMMITS=()
while IFS= read -r line; do COMMITS+=("$line"); done < <(git -C "$REPO" rev-list --reverse HEAD | tail -n +2)

# Aquece caches (ts-jest / maven) para nao penalizar a primeira linha.
(cd "$REPO" && eval "$FULL_CMD" >/dev/null 2>&1) || true

TABLE="$REPO/compare.md"
{
  echo "## Suite completa vs seletiva ($LANG_NAME)"
  echo
  echo "| Commit | Modo | Testes (seletivo / total) | Tempo completo | Tempo seletivo | Regras |"
  echo "|---|---|---|---|---|---|"
} > "$TABLE"

TOTAL_FULL=0
TOTAL_SEL=0
for sha in "${COMMITS[@]}"; do
  git -C "$REPO" checkout -q "$sha"
  msg="$(git -C "$REPO" log -1 --format=%s)"
  echo ">>> $msg" >&2

  rm -rf "$REPO/.selector-out"
  t0="$(now_ms)"
  (cd "$REPO" && eval "$FULL_CMD" >/dev/null 2>&1) || echo "    (suite completa falhou)" >&2
  t1="$(now_ms)"
  "$SELECT_TESTS" --project "$REPO" --lang "$(demo_lang "$LANG_NAME")" --base "$sha~1" --head "$sha" >"$REPO/.selector-out.log" 2>&1 \
    || echo "    (selecao/testes falharam; ver $REPO/.selector-out.log)" >&2
  t2="$(now_ms)"

  report="$REPO/.selector-out/report.json"
  mode="$(json_field "$report" "mode" "fail-safe")"
  sel="$(json_field "$report" "summary.selected")"
  total="$(json_field "$report" "summary.total")"
  rules="$(json_rule_names "$report")"
  full_s="$(( (t1 - t0) / 1000 )).$(( (t1 - t0) % 1000 / 100 ))s"
  sel_s="$(( (t2 - t1) / 1000 )).$(( (t2 - t1) % 1000 / 100 ))s"
  TOTAL_FULL=$((TOTAL_FULL + t1 - t0))
  TOTAL_SEL=$((TOTAL_SEL + t2 - t1))
  echo "| $msg | $mode | $sel / $total | $full_s | $sel_s | $rules |" >> "$TABLE"
done

{
  echo
  echo "Total: completo $((TOTAL_FULL / 1000))s, seletivo $((TOTAL_SEL / 1000))s (o seletivo inclui indexacao AST + selecao)."
} >> "$TABLE"

git -C "$REPO" checkout -q main
cat "$TABLE"
