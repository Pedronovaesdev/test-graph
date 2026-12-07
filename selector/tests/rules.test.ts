/**
 * Testes do modulo rules: classificacao de arquivos alterados e dataDirFor.
 *
 * QUAL-01: cobre todas as regras de classificacao de seguranca.
 */
import {
  ALWAYS_RUN,
  BUILD_CONFIG,
  CHANGED_TEST,
  DATA_FILE,
  DATA_FILE_NO_TESTS,
  DELETED_TEST,
  DOCS_ONLY,
  GLOBAL_CONFIG,
  GRAPH_SEED,
  NO_BASE_GRAPH,
  NO_DEPENDENTS,
  OUTSIDE_PROJECT,
  OWNED_FILE,
  SOURCE_NOT_IN_GRAPH,
  UNCLASSIFIED,
  classify,
  dataDirFor,
  isFullSuite,
} from "../src/rules";
import { loadLanguage } from "../src/languages";
import { change, graph, ts } from "./helpers";

const angular = loadLanguage("angular");

describe("dataDirFor", () => {
  it("extrai o diretorio acima de pastas de dados conhecidas", () => {
    expect(dataDirFor("tests/__snapshots__/Cart.test.ts.snap")).toBe("tests");
    expect(dataDirFor("tests/__fixtures__/data.json")).toBe("tests");
    expect(dataDirFor("src/__mocks__/api.ts")).toBe("src");
    expect(dataDirFor("fixtures/sample.json")).toBe("");
  });

  it("retorna o diretorio pai ou vazio na raiz quando nao ha pasta especial", () => {
    expect(dataDirFor("tests/data/sample.json")).toBe("tests/data");
    expect(dataDirFor("file.txt")).toBe("");
  });
});

describe("classify — regras de arquivo", () => {
  it("arquivo fora do projeto -> OUTSIDE_PROJECT", () => {
    const c = { status: "M" as const, repoPath: "other/file.ts", path: null, oldRepoPath: null, oldPath: null };
    const d = classify(c, ts, null, null);
    expect(d.hits[0].rule).toBe(OUTSIDE_PROJECT);
  });

  it("workflow do GitHub -> GLOBAL_CONFIG (suite completa)", () => {
    const c = { status: "M" as const, repoPath: ".github/workflows/ci.yml", path: null, oldRepoPath: null, oldPath: null };
    const d = classify(c, ts, null, null);
    expect(d.hits[0].rule).toBe(GLOBAL_CONFIG);
    expect(isFullSuite(d.hits[0])).toBe(true);
  });

  it("arquivo de documentacao -> DOCS_ONLY", () => {
    const d = classify(change("M", "README.md"), ts, null, null);
    expect(d.hits[0].rule).toBe(DOCS_ONLY);
  });

  it("package.json -> BUILD_CONFIG (suite completa)", () => {
    const d = classify(change("M", "package.json"), ts, null, null);
    expect(d.hits[0].rule).toBe(BUILD_CONFIG);
    expect(isFullSuite(d.hits[0])).toBe(true);
  });

  it("snapshot/fixture -> DATA_FILE", () => {
    const d = classify(change("M", "tests/__snapshots__/Cart.test.ts.snap"), ts, null, null);
    expect(d.hits[0].rule).toBe(DATA_FILE);
    expect(d.dataDir).toBe("tests");
  });

  it("owner_files (Angular template) -> OWNED_FILE e NO_DEPENDENTS", () => {
    const g1 = graph(["src/btn.spec.ts imports src/btn.component.ts"]);
    const owned = classify(change("M", "src/btn.component.html"), angular, g1, null);
    expect(owned.hits[0].rule).toBe(OWNED_FILE);
    expect(owned.headSeed).toBe("src/btn.component.ts");

    const gOrphan = graph([], "head", ["src/orphan.component.ts"]);
    const noDeps = classify(change("M", "src/orphan.component.html"), angular, gOrphan, null);
    expect(noDeps.hits[0].rule).toBe(NO_DEPENDENTS);
  });

  it("teste alterado e teste removido", () => {
    const g1 = graph(["src/a.test.ts imports_from src/a.ts"]);
    const changed = classify(change("M", "src/a.test.ts"), ts, g1, null);
    expect(changed.forcedTest).toBe("src/a.test.ts");
    expect(changed.hits.some((h) => h.rule === CHANGED_TEST)).toBe(true);

    const deleted = classify(change("D", "src/a.test.ts"), ts, null, null);
    expect(deleted.hits[0].rule).toBe(DELETED_TEST);
  });

  it("codigo no grafo com dependentes -> GRAPH_SEED; sem dependentes -> NO_DEPENDENTS", () => {
    const g1 = graph(["tests/a.test.ts imports_from src/a.ts"], "head", ["src/orphan.ts"]);
    const withDeps = classify(change("M", "src/a.ts"), ts, g1, null);
    expect(withDeps.headSeed).toBe("src/a.ts");
    expect(withDeps.hits[0].rule).toBe(GRAPH_SEED);

    const noDeps = classify(change("M", "src/orphan.ts"), ts, g1, null);
    expect(noDeps.hits[0].rule).toBe(NO_DEPENDENTS);
  });

  it("codigo ausente do grafo -> SOURCE_NOT_IN_GRAPH; arquivo desconhecido -> UNCLASSIFIED", () => {
    const g1 = graph(["tests/a.test.ts imports_from src/a.ts"]);
    expect(classify(change("M", "src/unknown.ts"), ts, g1, null).hits[0].rule).toBe(SOURCE_NOT_IN_GRAPH);
    expect(classify(change("M", "assets/logo.png"), ts, g1, null).hits[0].rule).toBe(UNCLASSIFIED);
  });

  it("arquivo removido sem grafo do base -> NO_BASE_GRAPH", () => {
    const d = classify(change("D", "src/legacy.ts"), ts, null, null);
    expect(d.hits[0].rule).toBe(NO_BASE_GRAPH);
  });
});

describe("isFullSuite", () => {
  it("identifica corretamente regras de suite completa vs seletivas", () => {
    for (const rule of [GLOBAL_CONFIG, BUILD_CONFIG, DATA_FILE_NO_TESTS, SOURCE_NOT_IN_GRAPH, NO_DEPENDENTS, UNCLASSIFIED, NO_BASE_GRAPH]) {
      expect(isFullSuite({ rule, path: "x", detail: "" })).toBe(true);
    }
    for (const rule of [DOCS_ONLY, DATA_FILE, CHANGED_TEST, DELETED_TEST, GRAPH_SEED, OUTSIDE_PROJECT, OWNED_FILE, ALWAYS_RUN]) {
      expect(isFullSuite({ rule, path: "x", detail: "" })).toBe(false);
    }
  });
});
