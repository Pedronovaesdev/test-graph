/**
 * Testes de globRegex e matches em casos de borda.
 *
 * QUAL-01: o diff.test.ts ja testa glob, mas sem cobrir casos como
 * padroes com `?`, `**` no meio, e aninhamento profundo.
 */
import { globRegex, matches } from "../src/languages";

describe("globRegex", () => {
  it("** no final casa com qualquer profundidade", () => {
    const re = globRegex("docs/**");
    expect(re.test("docs/readme.md")).toBe(true);
    expect(re.test("docs/api/v1/index.html")).toBe(true);
    expect(re.test("docs")).toBe(false);
  });

  it("**/ no inicio casa com qualquer prefixo de diretorio", () => {
    const re = globRegex("**/*.test.ts");
    expect(re.test("a.test.ts")).toBe(true);
    expect(re.test("src/a.test.ts")).toBe(true);
    expect(re.test("src/deep/nested/a.test.ts")).toBe(true);
    expect(re.test("a.test.js")).toBe(false);
  });

  it("* nao cruza barra", () => {
    const re = globRegex("src/*.ts");
    expect(re.test("src/a.ts")).toBe(true);
    expect(re.test("src/deep/a.ts")).toBe(false);
  });

  it("? casa com um caractere (exceto barra)", () => {
    const re = globRegex("src/?.ts");
    expect(re.test("src/a.ts")).toBe(true);
    expect(re.test("src/ab.ts")).toBe(false);
    expect(re.test("src/.ts")).toBe(false);  // ? precisa de exatamente 1 char
  });

  it("padrao exato sem wildcards", () => {
    const re = globRegex("package.json");
    expect(re.test("package.json")).toBe(true);
    expect(re.test("sub/package.json")).toBe(false);
    expect(re.test("package.json.bak")).toBe(false);
  });

  it("escapa caracteres especiais de regex no padrao", () => {
    const re = globRegex("src/file.test.ts");
    expect(re.test("src/file.test.ts")).toBe(true);
    // O ponto nao deve ser tratado como regex wildcard
    expect(re.test("src/fileXtest.ts")).toBe(false);
  });

  it("**/ no meio do padrao", () => {
    const re = globRegex("src/**/test.ts");
    expect(re.test("src/test.ts")).toBe(true);
    expect(re.test("src/a/test.ts")).toBe(true);
    expect(re.test("src/a/b/c/test.ts")).toBe(true);
  });

  it("padrao __tests__/**/*.ts", () => {
    const re = globRegex("**/__tests__/**/*.ts");
    expect(re.test("__tests__/a.ts")).toBe(true);
    expect(re.test("src/__tests__/a.ts")).toBe(true);
    expect(re.test("src/__tests__/deep/a.ts")).toBe(true);
    expect(re.test("src/__tests__/a.tsx")).toBe(false);  // .ts != .tsx
  });

  it("retorna resultado consistente do cache", () => {
    const re1 = globRegex("**/*.test.ts");
    const re2 = globRegex("**/*.test.ts");
    expect(re1).toBe(re2); // mesma instancia (cache)
  });
});

describe("matches", () => {
  it("retorna o primeiro padrao que casa", () => {
    expect(matches("src/a.test.ts", ["**/*.ts", "**/*.test.ts"])).toBe("**/*.ts");
  });

  it("retorna null quando nenhum padrao casa", () => {
    expect(matches("src/a.py", ["**/*.ts", "**/*.js"])).toBeNull();
  });

  it("lista vazia retorna null", () => {
    expect(matches("src/a.ts", [])).toBeNull();
  });

  it("casa com padrao de test_patterns do typescript.yml", () => {
    const tsPatterns = [
      "**/*.test.ts",
      "**/*.test.tsx",
      "**/*.spec.ts",
      "**/*.spec.tsx",
      "**/*.test.js",
      "**/*.spec.js",
      "**/__tests__/**/*.ts",
      "**/__tests__/**/*.js",
    ];
    expect(matches("src/Cart.test.ts", tsPatterns)).toBe("**/*.test.ts");
    expect(matches("src/Cart.spec.tsx", tsPatterns)).toBe("**/*.spec.tsx");
    expect(matches("src/__tests__/Cart.ts", tsPatterns)).toBe("**/__tests__/**/*.ts");
    expect(matches("src/Cart.ts", tsPatterns)).toBeNull();
  });
});
