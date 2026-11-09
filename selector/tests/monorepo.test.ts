import { execFileSync } from "node:child_process";
import * as fs from "node:fs";
import * as os from "node:os";
import * as path from "node:path";
import { changedFiles, filesAt, projectPrefix } from "../src/diff";

function git(repo: string, ...args: string[]): string {
  return execFileSync("git", ["-C", repo, ...args], { encoding: "utf-8" }).trim();
}

describe("project scoping in monorepos", () => {
  it("limits changed and indexed files to the selected module", () => {
    const repo = fs.mkdtempSync(path.join(os.tmpdir(), "test-graph-monorepo-"));
    try {
      git(repo, "init", "-q");
      git(repo, "config", "user.email", "tests@example.invalid");
      git(repo, "config", "user.name", "Monorepo Tests");
      const files = [
        "services/orders/src/main/java/OrderService.java",
        "services/orders/src/test/java/OrderServiceTest.java",
        "services/catalog/src/main/java/CatalogService.java",
        "services/catalog/src/test/java/CatalogServiceTest.java",
      ];
      for (const file of files) {
        const full = path.join(repo, file);
        fs.mkdirSync(path.dirname(full), { recursive: true });
        fs.writeFileSync(full, "class Fixture {}\n");
      }
      git(repo, "add", ".");
      git(repo, "commit", "-qm", "initial modules");
      const base = git(repo, "rev-parse", "HEAD");

      fs.appendFileSync(path.join(repo, files[0]), "// changed\n");
      fs.appendFileSync(path.join(repo, files[2]), "// changed\n");
      git(repo, "add", ".");
      git(repo, "commit", "-qm", "change both modules");
      const head = git(repo, "rev-parse", "HEAD");

      const project = path.join(repo, "services/orders");
      const prefix = projectPrefix(project);
      expect(prefix).toBe("services/orders");
      expect(filesAt(repo, head, prefix)).toEqual([
        "src/main/java/OrderService.java",
        "src/test/java/OrderServiceTest.java",
      ]);
      const changes = changedFiles(repo, base, head, prefix);
      expect(changes.find((change) => change.repoPath.endsWith("OrderService.java"))?.path).toBe("src/main/java/OrderService.java");
      expect(changes.find((change) => change.repoPath.endsWith("CatalogService.java"))?.path).toBeNull();
    } finally {
      fs.rmSync(repo, { recursive: true, force: true });
    }
  });
});
