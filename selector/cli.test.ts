/**
 * Testes do CLI: parseArgs, subcomandos (full-command, query, needs-base,
 * select), tratamento de erros e execucao do bundle compilado (`dist/cli.js`).
 *
 * QUAL-01: o CLI e a interface publica do pacote npm e dos scripts shell;
 * estes testes garantem parsing de flags, codigos de saida e gravacao de arquivos.
 */
import { execFileSync } from "node:child_process";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { main, parseArgs } from "../src/cli";
import * as diff from "../src/diff";

function captureIo(fn: () => number): { code: number; stdout: string; stderr: string } {
  let stdout = "";
  let stderr = "";
  const outSpy = jest.spyOn(process.stdout, "write").mockImplementation((chunk: string | Uint8Array) => {
    stdout += typeof chunk === "string" ? chunk : Buffer.from(chunk).toString("utf8");
    return true;
  });
  const errSpy = jest.spyOn(process.stderr, "write").mockImplementation((chunk: string | Uint8Array) => {
    stderr += typeof chunk === "string" ? chunk : Buffer.from(chunk).toString("utf8");
    return true;
  });
  try {
    const code = fn();
    return { code, stdout, stderr };
  } finally {
    outSpy.mockRestore();
    errSpy.mockRestore();
  }
}

function makeTempDir(prefix: string): string {
  return fs.mkdtempSync(path.join(os.tmpdir(), prefix));
}

function writeSampleGraph(file: string): void {
  fs.writeFileSync(
    file,
    JSON.stringify({
      nodes: [
        { id: "src/math.ts", label: "math.ts", source_file: "src/math.ts" },
        { id: "src/cart.ts", label: "cart.ts", source_file: "src/cart.ts" },
        { id: "tests/cart.test.ts", label: "cart.test.ts", source_file: "tests/cart.test.ts" },
      ],
      edges: [
        { source: "src/cart.ts", target: "src/math.ts", relation: "imports_from", source_file: "src/cart.ts", source_location: "L1" },
        { source: "tests/cart.test.ts", target: "src/cart.ts", relation: "imports_from", source_file: "tests/cart.test.ts", source_location: "L1" },
      ],
    }),
  );
}

describe("parseArgs", () => {
  it("extrai flags com valor separado por espaco", () => {
    const { flags } = parseArgs(["--project", ".", "--lang", "typescript"]);
    expect(flags.get("project")).toBe(".");
    expect(flags.get("lang")).toBe("typescript");
  });

  it("extrai flags com valor inline (--key=value)", () => {
    const { flags } = parseArgs(["--project=demo/ts-project", "--lang=java"]);
    expect(flags.get("project")).toBe("demo/ts-project");
    expect(flags.get("lang")).toBe("java");
  });

  it("trata flags booleanas sem valor", () => {
    const { flags } = parseArgs(["--transitive", "--dry-run"]);
    expect(flags.get("transitive")).toBe(true);
    expect(flags.get("dry-run")).toBe(true);
  });

  it("captura posicionais antes e depois de flags", () => {
    const { positional, flags } = parseArgs(["query", "--graph", "g.json", "src/math.ts"]);
    expect(positional).toEqual(["query", "src/math.ts"]);
    expect(flags.get("graph")).toBe("g.json");
  });

  it("flag antes de outra flag vira booleana", () => {
    const { flags } = parseArgs(["--transitive", "--direction", "dependents"]);
    expect(flags.get("transitive")).toBe(true);
    expect(flags.get("direction")).toBe("dependents");
  });

  it("preserva valor vazio e sinais de igual no conteudo", () => {
    const { flags } = parseArgs(["--base=", "--filter=a=b=c"]);
    expect(flags.get("base")).toBe("");
    expect(flags.get("filter")).toBe("a=b=c");
  });

  it("retorna vazio sem argumentos", () => {
    const { positional, flags } = parseArgs([]);
    expect(positional).toEqual([]);
    expect(flags.size).toBe(0);
  });
});

describe("CLI main()", () => {
  afterEach(() => {
    jest.restoreAllMocks();
  });

  it("imprime uso e sai com 0 em --help e -h", () => {
    for (const flag of ["--help", "-h"]) {
      const res = captureIo(() => main([flag]));
      expect(res.code).toBe(0);
      expect(res.stdout).toContain("uso:");
      expect(res.stderr).toBe("");
    }
  });

  it("sai com 2 quando chamado sem comando ou com comando desconhecido", () => {
    const empty = captureIo(() => main([]));
    expect(empty.code).toBe(2);
    expect(empty.stdout).toContain("uso:");

    const unknown = captureIo(() => main(["inexistente"]));
    expect(unknown.code).toBe(2);
    expect(unknown.stderr).toContain("comando desconhecido: inexistente");
    expect(unknown.stderr).toContain("uso:");
  });

  it("full-command imprime o comando da suite completa", () => {
    const tsRes = captureIo(() => main(["full-command", "--lang", "typescript"]));
    expect(tsRes.code).toBe(0);
    expect(tsRes.stdout.trim()).toBe("npx jest --ci --passWithNoTests");

    const gradleRes = captureIo(() => main(["full-command", "--lang=java-gradle"]));
    expect(gradleRes.code).toBe(0);
    expect(gradleRes.stdout.trim()).toBe("./gradlew test --rerun --console=plain -q");
  });

  it("full-command falha com exit 2 se faltar --lang ou se a linguagem nao existir", () => {
    const missing = captureIo(() => main(["full-command"]));
    expect(missing.code).toBe(2);
    expect(missing.stderr).toContain("faltou --lang");

    const invalid = captureIo(() => main(["full-command", "--lang", "klingon"]));
    expect(invalid.code).toBe(2);
    expect(invalid.stderr).toContain("linguagem desconhecida");
  });

  it("query consulta dependentes diretos, dependencias e modo transitivo", () => {
    const dir = makeTempDir("tgs-cli-query-");
    try {
      const graphFile = path.join(dir, "graph.json");
      writeSampleGraph(graphFile);

      const direct = captureIo(() => main(["query", "--graph", graphFile, "src/math.ts"]));
      expect(direct.code).toBe(0);
      expect(direct.stdout).toContain("quem depende de:");
      expect(direct.stdout).toContain("src/cart.ts");
      expect(direct.stdout).not.toContain("tests/cart.test.ts");

      const trans = captureIo(() => main(["query", "--graph", graphFile, "src/math.ts", "--transitive"]));
      expect(trans.code).toBe(0);
      expect(trans.stdout).toContain("tests/cart.test.ts");

      const deps = captureIo(() => main(["query", "--graph", graphFile, "tests/cart.test.ts", "--direction", "dependencies"]));
      expect(deps.code).toBe(0);
      expect(deps.stdout).toContain("de quem depende:");
      expect(deps.stdout).toContain("src/cart.ts");

      const none = captureIo(() => main(["query", "--graph", graphFile, "src/math.ts", "--direction=dependencies"]));
      expect(none.code).toBe(0);
      expect(none.stdout).toContain("(ninguem)");
    } finally {
      fs.rmSync(dir, { recursive: true, force: true });
    }
  });

  it("query valida argumentos e no existente", () => {
    const dir = makeTempDir("tgs-cli-qerr-");
    try {
      const graphFile = path.join(dir, "graph.json");
      writeSampleGraph(graphFile);

      expect(captureIo(() => main(["query", "--graph", graphFile])).code).toBe(2);
      expect(captureIo(() => main(["query", "--graph", graphFile, "src/math.ts", "--direction", "lado"])).code).toBe(2);
      const notFound = captureIo(() => main(["query", "--graph", graphFile, "nao-existe.ts"]));
      expect(notFound.code).toBe(2);
      expect(notFound.stderr).toContain("nenhum no encontrado");
    } finally {
      fs.rmSync(dir, { recursive: true, force: true });
    }
  });

  it("needs-base responde yes em remocao/renomeacao dentro do projeto e no caso contrario", () => {
    jest.spyOn(diff, "repoRoot").mockReturnValue("/repo");
    jest.spyOn(diff, "projectPrefix").mockReturnValue("");

    jest.spyOn(diff, "changedFiles").mockReturnValueOnce([
      { status: "D", repoPath: "src/old.ts", path: "src/old.ts", oldRepoPath: null, oldPath: null },
    ]);
    const yesRes = captureIo(() => main(["needs-base", "--project", ".", "--base", "abc", "--head", "def"]));
    expect(yesRes.code).toBe(0);
    expect(yesRes.stdout).toBe("yes\n");

    jest.spyOn(diff, "changedFiles").mockReturnValueOnce([
      { status: "M", repoPath: "src/math.ts", path: "src/math.ts", oldRepoPath: null, oldPath: null },
      { status: "D", repoPath: "other/outside.ts", path: null, oldRepoPath: null, oldPath: null },
    ]);
    const noRes = captureIo(() => main(["needs-base", "--project", ".", "--base", "abc", "--head", "def"]));
    expect(noRes.code).toBe(0);
    expect(noRes.stdout).toBe("no\n");
  });

  it("select grava todos os artefatos em --out-dir e respeita --format", () => {
    const dir = makeTempDir("tgs-cli-sel-");
    try {
      const graphFile = path.join(dir, "graph.json");
      const outDir = path.join(dir, "out");
      writeSampleGraph(graphFile);

      jest.spyOn(diff, "repoRoot").mockReturnValue(dir);
      jest.spyOn(diff, "projectPrefix").mockReturnValue("");
      jest.spyOn(diff, "changedFiles").mockReturnValue([
        { status: "M", repoPath: "src/math.ts", path: "src/math.ts", oldRepoPath: null, oldPath: null },
      ]);
      jest.spyOn(diff, "filesAt").mockReturnValue(["tests/cart.test.ts", "tests/other.test.ts"]);

      const res = captureIo(() =>
        main([
          "select",
          "--project", dir,
          "--base", "base1",
          "--head", "head1",
          "--lang", "typescript",
          "--head-graph", graphFile,
          "--format", "json",
          "--out-dir", outDir,
        ]),
      );

      expect(res.code).toBe(0);
      const parsed = JSON.parse(res.stdout);
      expect(parsed.mode).toBe("selective");
      expect(parsed.summary).toEqual({ selected: 1, total: 2, saved_percent: 50 });

      expect(fs.readFileSync(path.join(outDir, "mode.txt"), "utf8")).toBe("selective\n");
      expect(fs.readFileSync(path.join(outDir, "selected-tests.txt"), "utf8")).toBe("tests/cart.test.ts\n");
      expect(fs.readFileSync(path.join(outDir, "command.txt"), "utf8")).toContain("tests/cart.test.ts");
      expect(fs.existsSync(path.join(outDir, "report.txt"))).toBe(true);
      expect(fs.existsSync(path.join(outDir, "report.json"))).toBe(true);
      expect(fs.existsSync(path.join(outDir, "report.md"))).toBe(true);
    } finally {
      fs.rmSync(dir, { recursive: true, force: true });
    }
  });

  it("select rejeita --format invalido com exit 2", () => {
    const dir = makeTempDir("tgs-cli-fmt-");
    try {
      const graphFile = path.join(dir, "graph.json");
      writeSampleGraph(graphFile);
      const res = captureIo(() =>
        main(["select", "--project", dir, "--base", "a", "--head", "b", "--lang", "typescript", "--head-graph", graphFile, "--format", "xml"]),
      );
      expect(res.code).toBe(2);
      expect(res.stderr).toContain("--format invalido: xml");
    } finally {
      fs.rmSync(dir, { recursive: true, force: true });
    }
  });
});

describe("bundle dist/cli.js", () => {
  const cliBundle = path.resolve(__dirname, "..", "dist", "cli.js");

  it("executa full-command e query via subprocesso Node", () => {
    const dir = makeTempDir("tgs-cli-bin-");
    try {
      const graphFile = path.join(dir, "graph.json");
      writeSampleGraph(graphFile);

      const fullOut = execFileSync(process.execPath, [cliBundle, "full-command", "--lang", "python"], { encoding: "utf8" });
      expect(fullOut.trim()).toBe("python -m pytest -q");

      const queryOut = execFileSync(process.execPath, [cliBundle, "query", "--graph", graphFile, "src/math.ts", "--transitive"], {
        encoding: "utf8",
      });
      expect(queryOut).toContain("tests/cart.test.ts");
    } finally {
      fs.rmSync(dir, { recursive: true, force: true });
    }
  });

  it("retorna codigo de saida 2 em erro de uso", () => {
    let status = 0;
    try {
      execFileSync(process.execPath, [cliBundle, "comando-invalido"], { stdio: "pipe" });
    } catch (err) {
      status = (err as { status: number }).status;
    }
    expect(status).toBe(2);
  });
});
