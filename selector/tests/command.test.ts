/**
 * Testes de testCommand e loadLanguage: shell quoting, marcadores
 * ({files}, {files_comma}, {classes}, {each_file:...}, {each_class:...}),
 * cwd em monorepo e validacao de YAMLs de linguagem.
 *
 * QUAL-01: exercita geracao de comandos com caracteres especiais e
 * carregamento de configuracoes validas e invalidas.
 */
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { loadLanguage, testCommand } from "../src/languages";
import { java, javaGradle, python, ts, vitest } from "./helpers";

const angular = loadLanguage("angular");

function withTempYaml(yaml: string, fn: (file: string, dir: string) => void): void {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "tgs-cmd-"));
  const file = path.join(dir, "test-selector.yml");
  fs.writeFileSync(file, yaml);
  try {
    fn(file, dir);
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
}

describe("testCommand — TypeScript/Vitest/Angular ({files})", () => {
  it("gera comando simples e com multiplos testes", () => {
    expect(testCommand(ts, ["src/a.test.ts"])).toBe("npx jest --ci --passWithNoTests --runTestsByPath src/a.test.ts");
    expect(testCommand(ts, ["src/a.test.ts", "src/b.test.ts"])).toBe(
      "npx jest --ci --passWithNoTests --runTestsByPath src/a.test.ts src/b.test.ts",
    );
  });

  it("gera comando para vitest e angular", () => {
    expect(testCommand(vitest, ["src/a.test.ts"])).toBe("npx vitest run --passWithNoTests src/a.test.ts");
    expect(testCommand(angular, ["src/app.component.spec.ts"])).toBe(
      "npx jest --ci --passWithNoTests --runTestsByPath src/app.component.spec.ts",
    );
  });

  it("cita caminhos com espacos", () => {
    expect(testCommand(ts, ["tests/a b.test.ts"])).toBe(
      "npx jest --ci --passWithNoTests --runTestsByPath 'tests/a b.test.ts'",
    );
  });

  it("cita caminhos com aspas simples", () => {
    expect(testCommand(ts, ["tests/it's.test.ts"])).toBe(
      "npx jest --ci --passWithNoTests --runTestsByPath 'tests/it'\\''s.test.ts'",
    );
  });

  it("cita caminhos com metacaracteres do shell ($, crase, ponto e virgula)", () => {
    expect(testCommand(ts, ["tests/$HOME.test.ts"])).toBe(
      "npx jest --ci --passWithNoTests --runTestsByPath 'tests/$HOME.test.ts'",
    );
    expect(testCommand(ts, ["tests/a`id`.test.ts"])).toBe(
      "npx jest --ci --passWithNoTests --runTestsByPath 'tests/a`id`.test.ts'",
    );
    expect(testCommand(ts, ["tests/a;rm.test.ts"])).toBe(
      "npx jest --ci --passWithNoTests --runTestsByPath 'tests/a;rm.test.ts'",
    );
  });
});

describe("testCommand — Java Maven ({classes}) e Gradle ({each_class})", () => {
  it("gera -Dtest={classes} no Maven com uma ou mais classes", () => {
    expect(testCommand(java, ["src/test/java/app/CartTest.java"])).toBe(
      "mvn -q test -Dtest=CartTest -Dsurefire.failIfNoSpecifiedTests=false",
    );
    expect(testCommand(java, ["src/test/java/app/CartTest.java", "src/test/java/app/UserTest.java"])).toBe(
      "mvn -q test -Dtest=CartTest,UserTest -Dsurefire.failIfNoSpecifiedTests=false",
    );
  });

  it("repete --tests por classe no Gradle", () => {
    expect(testCommand(javaGradle, ["src/test/java/app/CartTest.java"])).toBe(
      "./gradlew test --rerun --console=plain -q --tests CartTest",
    );
    expect(testCommand(javaGradle, ["src/test/java/app/CartTest.java", "src/test/java/app/UserTest.java"])).toBe(
      "./gradlew test --rerun --console=plain -q --tests CartTest --tests UserTest",
    );
  });
});

describe("testCommand — Python ({files}), {files_comma}, {each_file} e cwd", () => {
  it("gera comando pytest", () => {
    expect(testCommand(python, ["tests/test_cart.py"])).toBe("python -m pytest -q tests/test_cart.py");
  });

  it("suporta {each_file:...} e {files_comma} com cwd", () => {
    withTempYaml(
      `extends: typescript
cwd: packages/frontend
test_patterns: ["**/*.feature"]
command: "npx runner {each_file:--spec=%s} --list {files_comma}"
`,
      (file) => {
        const lang = loadLanguage(file);
        const cmd = testCommand(lang, ["packages/frontend/a.feature", "packages/frontend/my b.feature"]);
        expect(cmd).toBe(
          "cd packages/frontend && npx runner --spec=a.feature --spec='my b.feature' --list 'a.feature,my b.feature'",
        );
      },
    );
  });

  it("cita cwd com espacos quando necessario", () => {
    withTempYaml(
      `extends: typescript
cwd: apps/my app
command: "npx jest --runTestsByPath {files}"
`,
      (file) => {
        const lang = loadLanguage(file);
        expect(testCommand(lang, ["apps/my app/a.test.ts"])).toBe("cd 'apps/my app' && npx jest --runTestsByPath a.test.ts");
      },
    );
  });
});

describe("loadLanguage — validacao e heranca", () => {
  it("carrega todas as linguagens builtin sem erro", () => {
    for (const name of ["typescript", "angular", "vitest", "java", "java-gradle", "python"]) {
      const lang = loadLanguage(name);
      expect(lang.name).toBeTruthy();
      expect(lang.command).toBeTruthy();
      expect(lang.fullCommand).toBeTruthy();
    }
  });

  it("rejeita linguagem desconhecida", () => {
    expect(() => loadLanguage("klingon")).toThrow(/linguagem desconhecida/);
  });

  it("detecta extends circular e extends ausente", () => {
    withTempYaml("extends: ./b.yml\n", (aFile, dir) => {
      fs.writeFileSync(path.join(dir, "b.yml"), "extends: ./test-selector.yml\n");
      expect(() => loadLanguage(aFile)).toThrow(/extends circular/);
    });

    withTempYaml("extends: ./nao-existe.yml\n", (file) => {
      expect(() => loadLanguage(file)).toThrow(/nao encontrado/);
    });
  });

  it("exige campos obrigatorios e listas validas", () => {
    withTempYaml("name: incomplete\n", (file) => {
      expect(() => loadLanguage(file)).toThrow(/campo obrigatorio ausente/);
    });

    withTempYaml("extends: typescript\nsource_patterns: nao-eh-lista\n", (file) => {
      expect(() => loadLanguage(file)).toThrow(/deve ser uma lista/);
    });

    withTempYaml("extends: typescript\ncompanion_tests:\n  - { source: '.steps.ts' }\n", (file) => {
      expect(() => loadLanguage(file)).toThrow(/companion_tests/);
    });

    withTempYaml("extends: typescript\nowner_files:\n  - { file: '.html' }\n", (file) => {
      expect(() => loadLanguage(file)).toThrow(/owner_files/);
    });

    withTempYaml("extends: typescript\nscope_files:\n  - { dir: 'tests' }\n", (file) => {
      expect(() => loadLanguage(file)).toThrow(/scope_files/);
    });
  });
});
