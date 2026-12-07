import { compare } from "../src/diff";
import { DependencyGraph, type Edge } from "../src/graph";
import { graph } from "./helpers";

describe("DependencyGraph.reverseReach", () => {
  it("segue cadeias longas sem limite de profundidade", () => {
    // t.test -> a -> b -> c -> d -> e (5 niveis; graphify affected pararia em 2)
    const g = graph([
      "tests/t.test.ts imports_from src/a.ts",
      "src/a.ts imports_from src/b.ts",
      "src/b.ts imports_from src/c.ts",
      "src/c.ts imports_from src/d.ts",
      "src/d.ts imports_from src/e.ts",
    ]);
    const visited = g.reverseReach(new Map([["src/e.ts", "src/e.ts"]]));
    expect(visited.has("tests/t.test.ts")).toBe(true);
    const chain = g.chain(visited, "tests/t.test.ts");
    expect(chain.map((s) => s.dependent)).toEqual(["tests/t.test.ts", "src/a.ts", "src/b.ts", "src/c.ts", "src/d.ts"]);
    expect(chain[chain.length - 1].dependency).toBe("src/e.ts");
  });

  it("aceita multiplas sementes e guarda de qual semente veio cada no", () => {
    const g = graph(["tests/a.test.ts imports_from src/a.ts", "tests/b.test.ts imports_from src/b.ts"]);
    const visited = g.reverseReach(
      new Map([
        ["src/a.ts", "src/a.ts"],
        ["src/b.ts", "src/b.ts"],
      ]),
    );
    expect(visited.get("tests/a.test.ts")!.seedFile).toBe("src/a.ts");
    expect(visited.get("tests/b.test.ts")!.seedFile).toBe("src/b.ts");
  });

  it("termina em ciclos de import", () => {
    const g = graph([
      "src/a.ts imports_from src/b.ts",
      "src/b.ts imports_from src/a.ts",
      "tests/a.test.ts imports_from src/a.ts",
    ]);
    const visited = g.reverseReach(new Map([["src/b.ts", "src/b.ts"]]));
    expect([...visited.keys()].sort()).toEqual(["src/a.ts", "src/b.ts", "tests/a.test.ts"]);
  });

  it("sobe de simbolo para quem o contem (contains/method no sentido reverso)", () => {
    // teste importa a classe; a classe tem o metodo que chama add()
    const g = graph([
      "src/cart.ts contains src/cart.ts#Cart",
      "src/cart.ts#Cart method src/cart.ts#.total()",
      "src/cart.ts#.total() calls src/math.ts#add()",
      "tests/cart.test.ts imports src/cart.ts#Cart",
    ]);
    const visited = g.reverseReach(new Map([["src/math.ts#add()", "src/math.ts"]]));
    const chain = g.chain(visited, "tests/cart.test.ts");
    expect(chain.map((s) => s.relation)).toEqual(["imports", "method", "calls"]);
    expect(g.display("src/cart.ts#.total()")).toBe("Cart.total()");
  });

  it("nao desce de arquivo para simbolos fora das sementes", () => {
    // mudar util.ts nao deve afetar quem so usa outro simbolo de lib.ts... a nao
    // ser via o proprio arquivo: aqui ninguem importa util.ts, entao nada.
    const g = graph(["src/lib.ts contains src/lib.ts#x()", "tests/x.test.ts imports src/lib.ts#x()"], "head", ["src/util.ts"]);
    const visited = g.reverseReach(new Map([["src/util.ts", "src/util.ts"]]));
    expect([...visited.keys()]).toEqual(["src/util.ts"]);
  });

  it("segue relacoes polimorficas no sentido direto quando pedido", () => {
    const g = graph([
      "src/Email.java#EmailNotifier implements src/Notifier.java#Notifier",
      "src/Checkout.java#Checkout references src/Notifier.java#Notifier",
      "tests/CheckoutTest.java calls src/Checkout.java#Checkout",
    ]);
    const seeds = new Map([["src/Email.java#EmailNotifier", "src/Email.java"]]);
    expect(g.reverseReach(seeds).has("tests/CheckoutTest.java")).toBe(false);
    const visited = g.reverseReach(seeds, undefined, new Set(["implements"]));
    expect(visited.has("tests/CheckoutTest.java")).toBe(true);
    const poly = g.chain(visited, "tests/CheckoutTest.java").find((s) => s.polymorphic)!;
    expect(poly).toMatchObject({ dependent: "src/Email.java#EmailNotifier", dependency: "src/Notifier.java#Notifier" });
  });

  it("consulta nos dois sentidos", () => {
    const g = graph(["src/a.ts calls src/b.ts", "src/b.ts calls src/c.ts"]);
    expect(g.dependencies("src/b.ts").map((e) => e.target)).toEqual(["src/c.ts"]);
    expect(g.dependents("src/b.ts").map((e) => e.source)).toEqual(["src/a.ts"]);
  });
});

describe("ordenacao das arestas", () => {
  // Chave antiga: endpoint + NUL + relation + NUL + location. A ordenacao nova
  // compara os tres campos e tem de produzir exatamente esta ordem.
  function edgeKey(e: Edge, other: string): string {
    return `${other}\0${e.relation}\0${e.location ?? ""}`;
  }

  function expectSameOldOrder(g: DependencyGraph, ids: Iterable<string>): void {
    for (const id of ids) {
      const dependencies = g.dependencies(id);
      const dependents = g.dependents(id);
      expect(dependencies.map(sig)).toEqual(
        [...dependencies].sort((a, b) => compare(edgeKey(a, a.target), edgeKey(b, b.target))).map(sig),
      );
      expect(dependents.map(sig)).toEqual(
        [...dependents].sort((a, b) => compare(edgeKey(a, a.source), edgeKey(b, b.source))).map(sig),
      );
    }
  }


  function sig(e: Edge): string {
    return `${e.source} ${e.relation} ${e.target} @ ${e.location ?? ""}`;
  }

  function shuffle<T>(items: T[], seed: number): T[] {
    const copy = [...items];
    let state = seed >>> 0;
    for (let i = copy.length - 1; i > 0; i--) {
      state = (Math.imul(1664525, state) + 1013904223) >>> 0;
      const j = state % (i + 1);
      [copy[i], copy[j]] = [copy[j], copy[i]];
    }
    return copy;
  }

  const multiEdges: Array<Record<string, unknown>> = [
    { source: "src/a.ts", target: "src/b.ts", relation: "imports", source_file: "src/a.ts", source_location: "L2" },
    { source: "src/a.ts", target: "src/b.ts", relation: "calls", source_file: "src/a.ts", source_location: "L10" },
    { source: "src/a.ts", target: "src/b.ts", relation: "calls", source_file: "src/a.ts", source_location: "L2" },
    { source: "src/a.ts", target: "src/b.ts", relation: "call", source_file: "src/a.ts", source_location: "L9" },
    { source: "src/a.ts", target: "src/c.ts", relation: "imports_from", source_file: "src/a.ts", source_location: "L1" },
    { source: "src/a.ts", target: "src/ab.ts", relation: "imports", source_file: "src/a.ts", source_location: "L1" },
    { source: "src/z.ts", target: "src/b.ts", relation: "imports", source_file: "src/z.ts", source_location: "L1" },
    { source: "src/m.ts", target: "src/b.ts", relation: "calls", source_file: "src/m.ts", source_location: "L3" },
    { source: "src/m.ts", target: "src/b.ts", relation: "call", source_file: "src/m.ts", source_location: "L9" },
    { source: "src/a.ts", target: "src/b.ts", relation: "imports", source_file: "src/a.ts", source_location: "L2" },
    { source: "src/n.ts", target: "src/b.ts", relation: "references", source_file: "src/n.ts", source_location: null },
    { source: "src/p.ts", target: "src/b.ts", relation: "uses", source_file: "./src/p.ts", source_location: "L4" },
    { source: "src/q.ts", target: "src/b.ts", relation: "uses", source_file: "src\\q.ts", source_location: "L1" },
  ];

  it("varias arestas ficam na mesma ordem da chave antiga", () => {
    const g = new DependencyGraph([], multiEdges);
    expect(g.dependencies("src/a.ts").map(sig)).toEqual([
      "src/a.ts imports src/ab.ts @ src/a.ts:L1",
      "src/a.ts call src/b.ts @ src/a.ts:L9",
      "src/a.ts calls src/b.ts @ src/a.ts:L10",
      "src/a.ts calls src/b.ts @ src/a.ts:L2",
      "src/a.ts imports src/b.ts @ src/a.ts:L2",
      "src/a.ts imports_from src/c.ts @ src/a.ts:L1",
    ]);
    expect(g.dependents("src/b.ts").map(sig)).toEqual([
      "src/a.ts call src/b.ts @ src/a.ts:L9",
      "src/a.ts calls src/b.ts @ src/a.ts:L10",
      "src/a.ts calls src/b.ts @ src/a.ts:L2",
      "src/a.ts imports src/b.ts @ src/a.ts:L2",
      "src/m.ts call src/b.ts @ src/m.ts:L9",
      "src/m.ts calls src/b.ts @ src/m.ts:L3",
      "src/n.ts references src/b.ts @ src/n.ts",
      "src/p.ts uses src/b.ts @ src/p.ts:L4",
      "src/q.ts uses src/b.ts @ src/q.ts:L1",
      "src/z.ts imports src/b.ts @ src/z.ts:L1",
    ]);
    expectSameOldOrder(g, new Set(multiEdges.flatMap((edge) => [String(edge.source), String(edge.target)])));
  });

  it("grafos embaralhados produzem a mesma ordem", () => {
    const reversed = [...multiEdges].reverse();
    const ids = new Set(multiEdges.flatMap((edge) => [String(edge.source), String(edge.target)]));
    expectSameOldOrder(new DependencyGraph([], reversed), ids);
    const first = new DependencyGraph([], multiEdges);
    const baseline = first.dependencies("src/a.ts").map(sig).join("\n") + "\n" + first.dependents("src/b.ts").map(sig).join("\n");
    for (let seed = 1; seed <= 24; seed++) {
      const shuffled = shuffle(multiEdges, seed);
      const g = new DependencyGraph([], shuffled);
      const order = g.dependencies("src/a.ts").map(sig).join("\n") + "\n" + g.dependents("src/b.ts").map(sig).join("\n");
      expect(order).toBe(baseline);
      expectSameOldOrder(g, ids);
    }
  });
});
