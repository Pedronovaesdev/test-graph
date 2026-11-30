/**
 * Testes do modulo de relatorio: explain(), commandFor(), buildReport() e
 * renderizacao em texto, JSON e Markdown (incluindo escape de pipe).
 *
 * QUAL-01: cobre os formatos de saida, os diferentes motivos de selecao
 * (changed-test, data-file, always-run, dependency no head e no base) e o
 * escape de Markdown.
 */
import { selectTests } from "../src/engine";
import { buildReport, commandFor, explain, renderJson, renderMarkdown, renderText } from "../src/report";
import { change, graph, javaGradle, ts } from "./helpers";

describe("explain", () => {
  it("teste alterado", () => {
    const s = selectTests([change("M", "src/a.test.ts")], ts, ["src/a.test.ts"], null);
    const reason = s.tests.get("src/a.test.ts")!;
    expect(explain(s, "src/a.test.ts", reason)).toBe("src/a.test.ts [teste alterado/adicionado]");
  });

  it("arquivo de dados (snapshot/fixture)", () => {
    const s = selectTests(
      [change("M", "tests/__snapshots__/a.test.ts.snap")],
      ts,
      ["tests/a.test.ts"],
      null,
    );
    const reason = s.tests.get("tests/a.test.ts")!;
    expect(explain(s, "tests/a.test.ts", reason)).toBe(
      "tests/a.test.ts [mesmo diretorio do snapshot/fixture tests/__snapshots__/a.test.ts.snap]",
    );
  });

  it("always-run (@SpringBootTest)", () => {
    const g = graph([
      "src/test/java/AppIT.java#AppIT references ext:SpringBootTest",
      "src/test/java/UnitTest.java imports src/main/java/Svc.java",
    ]);
    const s = selectTests(
      [change("M", "src/main/java/Svc.java")],
      javaGradle,
      ["src/test/java/AppIT.java", "src/test/java/UnitTest.java"],
      g,
    );
    const reason = s.tests.get("src/test/java/AppIT.java")!;
    expect(explain(s, "src/test/java/AppIT.java", reason)).toContain("usa SpringBootTest");
  });

  it("cadeia de dependencias no grafo do head e no grafo do base", () => {
    const base = graph(["tests/a.test.ts imports_from src/old.ts"], "base");
    const head = graph([
      "tests/b.test.ts imports_from src/b.ts",
      "src/b.ts imports_from src/c.ts",
    ]);
    const s = selectTests(
      [change("D", "src/old.ts"), change("M", "src/c.ts")],
      ts,
      ["tests/a.test.ts", "tests/b.test.ts"],
      head,
      base,
    );

    expect(explain(s, "tests/a.test.ts", s.tests.get("tests/a.test.ts")!)).toContain("via grafo do base");
    expect(explain(s, "tests/b.test.ts", s.tests.get("tests/b.test.ts")!)).toBe(
      "tests/b.test.ts --importa--> src/b.ts --importa--> src/c.ts [alterado em src/c.ts]",
    );
  });
});

describe("commandFor", () => {
  it("retorna fullCommand para mode=full, null para mode=none e comando seletivo para mode=selective", () => {
    const full = selectTests([change("M", "package.json")], ts, ["tests/a.test.ts"], null);
    expect(full.mode).toBe("full");
    expect(commandFor(full, ts)).toBe(ts.fullCommand);

    const none = selectTests([change("M", "README.md")], ts, ["tests/a.test.ts"], null);
    expect(none.mode).toBe("none");
    expect(commandFor(none, ts)).toBeNull();

    const g = graph(["tests/a.test.ts imports_from src/a.ts"]);
    const selective = selectTests([change("M", "src/a.ts")], ts, ["tests/a.test.ts"], g);
    expect(selective.mode).toBe("selective");
    expect(commandFor(selective, ts)).toBe("npx jest --ci --passWithNoTests --runTestsByPath tests/a.test.ts");
  });
});

describe("buildReport", () => {
  it("gera relatorio completo com rules_triggered ordenadas e saved_percent", () => {
    const g = graph(["tests/a.test.ts imports_from src/a.ts"]);
    const s = selectTests(
      [change("M", "src/a.ts"), change("M", "README.md")],
      ts,
      ["tests/a.test.ts", "tests/b.test.ts", "tests/c.test.ts"],
      g,
    );
    const report = buildReport(s, { base: "abc123", head: "def456", lang: ts });
    expect(report.schema_version).toBe(1);
    expect(report.tool).toBe("test-graph-selector");
    expect(report.base).toBe("abc123");
    expect(report.head).toBe("def456");
    expect(report.language).toBe("typescript");
    expect(report.mode).toBe("selective");
    expect(report.summary).toEqual({ selected: 1, total: 3, saved_percent: 66.7 });
    expect(Object.keys(report.rules_triggered)).toEqual(["docs-only", "graph-seed"]);
  });

  it("gera relatorio sem testes individuais para mode=full e total=0 sem NaN", () => {
    const full = selectTests([change("M", "package.json")], ts, ["a.test.ts", "b.test.ts"], null);
    const fullReport = buildReport(full, { base: "a", head: "b", lang: ts });
    expect(fullReport.mode).toBe("full");
    expect(fullReport.tests).toEqual([]);
    expect(fullReport.summary.total).toBe(2);

    const empty = selectTests([change("M", "README.md")], ts, [], null);
    const emptyReport = buildReport(empty, { base: "a", head: "b", lang: ts });
    expect(emptyReport.summary.saved_percent).toBe(0);
  });
});

describe("renderText, renderJson e renderMarkdown", () => {
  it("renderiza mode=selective, full e none em texto", () => {
    const g = graph(["tests/a.test.ts imports_from src/a.ts"]);
    const sel = buildReport(selectTests([change("M", "src/a.ts")], ts, ["tests/a.test.ts"], g), { base: "a", head: "b", lang: ts });
    const selText = renderText(sel);
    expect(selText).toContain("== test-graph-selector (typescript) ==");
    expect(selText).toContain("SELETIVO: 1 de 1 testes");
    expect(selText).toContain("Testes selecionados e por que:");

    const full = buildReport(selectTests([change("M", "package.json")], ts, ["tests/a.test.ts"], null), { base: "a", head: "b", lang: ts });
    expect(renderText(full)).toContain("SUITE COMPLETA: 1 de 1 testes");

    const none = buildReport(selectTests([change("M", "README.md")], ts, ["tests/a.test.ts"], null), { base: "a", head: "b", lang: ts });
    const noneText = renderText(none);
    expect(noneText).toContain("NENHUM TESTE AFETADO");
    expect(noneText).toContain("Nada a executar: sucesso.");
    expect(noneText).toContain("Comando: (nenhum)");
  });

  it("renderJson gera JSON valido", () => {
    const g = graph(["tests/a.test.ts imports_from src/a.ts"]);
    const report = buildReport(selectTests([change("M", "src/a.ts")], ts, ["tests/a.test.ts"], g), { base: "a", head: "b", lang: ts });
    const parsed = JSON.parse(renderJson(report));
    expect(parsed.tool).toBe("test-graph-selector");
    expect(parsed.tests).toHaveLength(1);
  });

  it("renderMarkdown gera tabela e escapa pipe (|) em todos os campos", () => {
    const g = graph(["tests/a.test.ts imports_from src/a.ts"]);
    const report = buildReport(selectTests([change("M", "src/a.ts")], ts, ["tests/a.test.ts"], g), { base: "a", head: "b", lang: ts });
    report.tests = [
      {
        test: "tests/a|b.test.ts",
        reason: "dependency",
        seed_file: "src/a|b.ts",
        graph: "head",
        scope: null,
        chain: [],
        explanation: "tests/a|b.test.ts --importa--> src/a|b.ts",
      },
    ];
    report.rules = [{ rule: "graph-seed", path: "src/a|b.ts", detail: "no grafo | head", full_suite: false }];
    report.command = "npx jest --runTestsByPath 'tests/a|b.test.ts'";

    const md = renderMarkdown(report);
    expect(md).toContain("## Selecao de testes (typescript)");
    expect(md).toContain("`tests/a\\|b.test.ts`");
    expect(md).toContain("tests/a\\|b.test.ts --importa--> src/a\\|b.ts");
    expect(md).toContain("`src/a\\|b.ts`");
    expect(md).toContain("no grafo \\| head");
    expect(md).toContain("Comando: `npx jest --runTestsByPath 'tests/a\\|b.test.ts'`");

    const noneReport = buildReport(selectTests([change("M", "README.md")], ts, ["tests/a.test.ts"], null), { base: "a", head: "b", lang: ts });
    expect(renderMarkdown(noneReport)).toContain("Nada a executar.");
  });
});
