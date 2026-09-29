// Replays historical prose search_code queries against one g-mesh binary.
// usage: tsx probe.ts <binary> <projectDir> <queries.json> <taskPrefix> <out.jsonl>
import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { StdioClientTransport } from "@modelcontextprotocol/sdk/client/stdio.js";
import { readFileSync, appendFileSync } from "node:fs";
const [bin, dir, qf, prefix, out] = process.argv.slice(2);
const all = JSON.parse(readFileSync(qf, "utf8")) as Record<string, string[]>;
const env: Record<string, string> = {};
for (const [k, v] of Object.entries(process.env)) if (v !== undefined) env[k] = v;
const t = new StdioClientTransport({ command: bin, args: ["mcp-shim"], cwd: dir, env: { ...env, CLAUDE_PROJECT_DIR: dir } });
const c = new Client({ name: "probe", version: "0" });
await c.connect(t, { timeout: 600_000 });
const init = (c as any).getServerVersion?.();
console.log("serverInfo", JSON.stringify(init));
for (const [task, qs] of Object.entries(all)) {
  if (!task.startsWith(prefix)) continue;
  for (const q of qs) {
    const r: any = await c.callTool({ name: "search_code", arguments: { query: q } }, undefined, { timeout: 600_000 });
    const texts = (r.content ?? []).filter((x: any) => x.type === "text").map((x: any) => x.text);
    const jsonText = texts.find((s: string) => s.trim().startsWith("{")) ?? "{}";
    let body: any = {};
    try { body = JSON.parse(jsonText); } catch {}
    const rec = {
      task, q,
      noMatch: body.noMatch?.reason ?? null,
      lowSimilarity: body.lowSimilarity ? true : false,
      partial: body.partial ?? null,
      rows: body.results?.length ?? 0,
      top: body.results?.[0]?.score ?? null,
      topName: body.results?.[0]?.qualifiedName ?? null,
    };
    appendFileSync(out, JSON.stringify(rec) + "\n");
  }
}
await c.close();
