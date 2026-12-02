import { execFileSync } from "node:child_process";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { changedFiles, filesAt, parseNameStatus } from "../src/diff";
import { matches } from "../src/languages";

describe("parseNameStatus", () => {
  it("le adicao, modificacao, remocao e renomeacao", () => {
    const out = ["M", "app/src/a.ts", "A", "app/tests/b.test.ts", "D", "app/src/c.ts", "R087", "app/src/old.ts", "app/src/new.ts", "M", "README.md", ""].join("\0");
    const changes = parseNameStatus(out, "app");
    expect(changes).toEqual([
      { status: "M", repoPath: "README.md", path: null, oldRepoPath: null, oldPath: null },
      { status: "M", repoPath: "app/src/a.ts", path: "src/a.ts", oldRepoPath: null, oldPath: null },
      { status: "D", repoPath: "app/src/c.ts", path: "src/c.ts", oldRepoPath: null, oldPath: null },
      { status: "R", repoPath: "app/src/new.ts", path: "src/new.ts", oldRepoPath: "app/src/old.ts", oldPath: "src/old.ts" },
      { status: "A", repoPath: "app/tests/b.test.ts", path: "tests/b.test.ts", oldRepoPath: null, oldPath: null },
    ]);
  });

  it("aceita caminhos com espaco", () => {
    expect(parseNameStatus("M\0src/my file.ts\0")[0].path).toBe("src/my file.ts");
  });
});

describe("glob", () => {
  it.each([
    ["src/a.test.ts", "**/*.test.ts", true],
    ["a.test.ts", "**/*.test.ts", true],
    ["src/a.ts", "**/*.test.ts", false],
    ["package.json", "package.json", true],
    ["sub/package.json", "package.json", false],
    ["jest.config.ts", "jest.config.*", true],
    ["src/test/java/a/b/CartTest.java", "src/test/java/**/*Test.java", true],
    ["docs/x/y.png", "docs/**", true],
  ])("%s ~ %s = %s", (file, pattern, expected) => {
    expect(matches(file, [pattern]) !== null).toBe(expected);
  });
});

describe("revisoes do git", () => {
  const repo = fs.mkdtempSync(path.join(os.tmpdir(), "test-graph-diff-"));
  const run = (...args: string[]) => execFileSync("git", ["-C", repo, ...args], { encoding: "utf8" }).trim();
  let base: string;

  beforeAll(() => {
    run("init", "-q");
    run("config", "user.name", "Test Graph");
    run("config", "user.email", "test-graph@example.invalid");
    fs.mkdirSync(path.join(repo, "src"));
    fs.writeFileSync(path.join(repo, "src", "one.ts"), "export const one = 1;\n");
    run("add", ".");
    run("commit", "-qm", "base");
    base = run("rev-parse", "HEAD");
    fs.writeFileSync(path.join(repo, "src", "one.ts"), "export const one = 2;\n");
    run("add", ".");
    run("commit", "-qm", "head");
  });

  afterAll(() => fs.rmSync(repo, { recursive: true, force: true }));

  it("mantem o diff e a listagem para revisoes validas", () => {
    expect(changedFiles(repo, base, "HEAD", "src").map((c) => c.path)).toEqual(["one.ts"]);
    expect(filesAt(repo, "HEAD", "src")).toEqual(["one.ts"]);
  });

  it("rejeita revisoes que poderiam virar opcoes do git", () => {
    expect(() => changedFiles(repo, "--output=evil", "HEAD")).toThrow("revisao invalida");
    expect(() => changedFiles(repo, base, "--output=evil")).toThrow("revisao invalida");
    expect(() => filesAt(repo, "--output=evil")).toThrow("revisao invalida");
  });
});
