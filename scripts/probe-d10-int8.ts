// GM-422 S12 control: the same search_code queries against one arm's binary,
// printing the top scores, so the two arms' score vectors can be compared.
// The arm's env (G_MESH_HOME, G_MESH_MODEL_DIR) is inherited from the caller.
// usage: tsx scripts/probe-d10-int8.ts <binary> <projectDir> <out.jsonl> <query>...
import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { StdioClientTransport } from "@modelcontextprotocol/sdk/client/stdio.js";
import { appendFileSync } from "node:fs";
const [bin, dir, out, ...queries] = process.argv.slice(2);
const env: Record<string, string> = {};
for (const [k, v] of Object.entries(process.env)) if (v !== undefined) env[k] = v;
const t = new StdioClientTransport({ command: bin, args: ["mcp-shim"], cwd: dir, env: { ...env, CLAUDE_PROJECT_DIR: dir } });
const c = new Client({ name: "probe-d10", version: "0" });
await c.connect(t, { timeout: 900_000 });
for (const q of queries) {
  const r: any = await c.callTool({ name: "search_code", arguments: { query: q, limit: 3 } }, undefined, { timeout: 900_000 });
  const texts = (r.content ?? []).filter((x: any) => x.type === "text").map((x: any) => x.text);
  const jsonText = texts.find((s: string) => s.trim().startsWith("{")) ?? "{}";
  let body: any = {};
  try { body = JSON.parse(jsonText); } catch {}
  const rec = {
    q, modelDir: process.env.G_MESH_MODEL_DIR ?? null,
    noMatch: body.noMatch?.reason ?? null, lowSimilarity: !!body.lowSimilarity,
    top: (body.results ?? []).map((x: any) => [x.qualifiedName, x.score]),
    raw: body.results ? undefined : jsonText.slice(0, 300),
  };
  console.log(JSON.stringify(rec));
  appendFileSync(out, JSON.stringify(rec) + "\n");
}
await c.close();
