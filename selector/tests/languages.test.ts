import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { loadLanguage, testCommand } from "../src/languages";

describe("java-gradle herda java", () => {
  const lang = loadLanguage("java-gradle");
  const java = loadLanguage("java");

  it("mantem nome, comandos e suite do Gradle", () => {
    expect(lang.name).toBe("java-gradle");
    expect(lang.command).toBe("./gradlew test --rerun --console=plain -q {each_class:--tests %s}");
    expect(lang.fullCommand).toBe("./gradlew test --rerun --console=plain -q");
    expect(lang.fullSuitePatterns).toEqual([
      "build.gradle",
      "build.gradle.kts",
      "**/build.gradle",
      "**/build.gradle.kts",
      "settings.gradle*",
      "gradle.properties",
      "gradle/**",
      "gradlew",
      "gradlew.bat",
      "**/src/main/resources/**",
      "**/src/test/resources/**",
    ]);
    expect(
      testCommand(lang, [
        "src/test/java/com/example/shop/CartTest.java",
        "src/test/java/com/example/shop/MoneyTest.java",
      ]),
    ).toBe("./gradlew test --rerun --console=plain -q --tests CartTest --tests MoneyTest");
  });

  it("herda os campos identicos e nao mistura a suite do Maven", () => {
    expect(lang.sourcePatterns).toEqual(java.sourcePatterns);
    expect(lang.sourcePatterns).toEqual(["**/*.java"]);
    expect(lang.testPatterns).toEqual(java.testPatterns);
    expect(lang.testPatterns).toEqual([
      "src/test/java/**/*Test.java",
      "src/test/java/**/*Tests.java",
      "src/test/java/**/*IT.java",
      "**/src/test/java/**/*Test.java",
      "**/src/test/java/**/*Tests.java",
    ]);
    expect(lang.dataPatterns).toEqual(java.dataPatterns);
    expect(lang.dataPatterns).toEqual(["**/fixtures/**"]);
    expect([...lang.polymorphicRelations]).toEqual([...java.polymorphicRelations]);
    expect([...lang.polymorphicRelations]).toEqual(["implements", "inherits", "extends"]);
    expect(lang.alwaysRunMarkers).toEqual(java.alwaysRunMarkers);
    expect(lang.alwaysRunMarkers).toEqual(["SpringBootTest"]);
    expect(lang.ignorePatterns).toEqual(java.ignorePatterns);
    expect(lang.globalFullSuitePatterns).toEqual(java.globalFullSuitePatterns);
    expect(lang.scopeFiles).toEqual([]);
    expect(lang.companionTests).toEqual([]);
    expect(lang.ownerFiles).toEqual([]);
    expect(lang.cwd).toBeNull();
    expect(java.fullCommand).toBe("mvn -q test");
    expect(java.command).toBe("mvn -q test -Dtest={classes} -Dsurefire.failIfNoSpecifiedTests=false");
    expect(java.fullSuitePatterns).toEqual([
      "pom.xml",
      "**/pom.xml",
      "build.gradle",
      "build.gradle.kts",
      "settings.gradle*",
      "gradle.properties",
      "gradle/**",
      ".mvn/**",
      "**/src/main/resources/**",
      "**/src/test/resources/**",
    ]);
    expect(lang.fullSuitePatterns).not.toContain("pom.xml");
    expect(lang.fullSuitePatterns).not.toContain(".mvn/**");
  });
});

describe("vitest herda typescript", () => {
  const lang = loadLanguage("vitest");
  const typescript = loadLanguage("typescript");

  it("mantem padroes e comandos proprios do Vitest", () => {
    expect(lang.name).toBe("vitest");
    expect(lang.testPatterns).toEqual([
      "**/*.test.ts",
      "**/*.test.tsx",
      "**/*.test.js",
      "**/*.test.jsx",
      "**/*.test.mjs",
      "**/__tests__/**/*.ts",
      "**/__tests__/**/*.tsx",
      "**/__tests__/**/*.js",
      "**/__tests__/**/*.jsx",
    ]);
    expect(lang.testPatterns.some((pattern) => pattern.includes("spec"))).toBe(false);
    expect(lang.fullSuitePatterns).toEqual([
      "package.json",
      "package-lock.json",
      "yarn.lock",
      "pnpm-lock.yaml",
      "pnpm-workspace.yaml",
      "vitest.config.*",
      "vitest.workspace.*",
      "vite.config.*",
      "tsconfig*.json",
      "next.config.*",
      ".env*",
      "vitest.setup.*",
      "setupTests.*",
      "tests/setup.*",
      "test/setup.*",
    ]);
    expect(lang.command).toBe("npx vitest run --passWithNoTests {files}");
    expect(lang.fullCommand).toBe("npx vitest run --passWithNoTests");
    expect(testCommand(lang, ["src/a.test.ts", "src/b.test.tsx"])).toBe(
      "npx vitest run --passWithNoTests src/a.test.ts src/b.test.tsx",
    );
  });

  it("herda codigo, dados e polimorfismo do TypeScript", () => {
    expect(lang.sourcePatterns).toEqual(typescript.sourcePatterns);
    expect(lang.sourcePatterns).toEqual(["**/*.ts", "**/*.tsx", "**/*.js", "**/*.jsx", "**/*.mjs", "**/*.cjs"]);
    expect(lang.dataPatterns).toEqual(typescript.dataPatterns);
    expect(lang.dataPatterns).toEqual([
      "**/__snapshots__/**",
      "**/*.snap",
      "**/__fixtures__/**",
      "**/fixtures/**",
      "**/__mocks__/**",
    ]);
    expect([...lang.polymorphicRelations]).toEqual([...typescript.polymorphicRelations]);
    expect([...lang.polymorphicRelations]).toEqual(["implements"]);
    expect(lang.ignorePatterns).toEqual(typescript.ignorePatterns);
    expect(lang.globalFullSuitePatterns).toEqual(typescript.globalFullSuitePatterns);
    expect(lang.alwaysRunMarkers).toEqual([]);
    expect(lang.scopeFiles).toEqual([]);
    expect(lang.companionTests).toEqual([]);
    expect(lang.ownerFiles).toEqual([]);
    expect(lang.cwd).toBeNull();
    expect(typescript.testPatterns).toContain("**/*.spec.ts");
    expect(typescript.command).toBe("npx jest --ci --passWithNoTests --runTestsByPath {files}");
  });
});

describe("extends", () => {
  it("substitui a lista inteira do filho e herda o restante", () => {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), "tgs-extends-"));
    fs.writeFileSync(
      path.join(dir, "base.yml"),
      `name: base
source_patterns: ["**/*.a", "**/*.b"]
test_patterns: ["**/*.test.a"]
full_suite_patterns: ["base.json", "extra.json"]
command: "base {files}"
full_command: "base-full"
`,
    );
    fs.writeFileSync(
      path.join(dir, "child.yml"),
      `extends: base.yml
full_suite_patterns: ["only-child.json"]
`,
    );
    const lang = loadLanguage(path.join(dir, "child.yml"));
    expect(lang.fullSuitePatterns).toEqual(["only-child.json"]);
    expect(lang.sourcePatterns).toEqual(["**/*.a", "**/*.b"]);
    expect(lang.testPatterns).toEqual(["**/*.test.a"]);
    expect(lang.name).toBe("base");
    expect(lang.command).toBe("base {files}");
    expect(lang.fullCommand).toBe("base-full");
  });

  it("recusa um ciclo de extends", () => {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), "tgs-cycle-"));
    const fields = `source_patterns: ["**/*.a"]
test_patterns: ["**/*.test.a"]
command: "cmd {files}"
full_command: "cmd"
`;
    fs.writeFileSync(path.join(dir, "a.yml"), `extends: b.yml\nname: a\n${fields}`);
    fs.writeFileSync(path.join(dir, "b.yml"), `extends: a.yml\nname: b\n${fields}`);
    expect(() => loadLanguage(path.join(dir, "a.yml"))).toThrow(/extends circular/);
  });
});
