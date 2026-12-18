#!/usr/bin/env node
// The Rancher Storybook's MCP server (rancher/dashboard storybook/, @storybook/addon-mcp), run where the agent runs:
// the published Storybook is a static build with no MCP endpoint.
//
//   node storybook-mcp.ts up                       clone/install rancher/dashboard once, start `yarn storybook` (or
//                                                  reuse it when it already answers) and wait for its MCP server
//   node storybook-mcp.ts tools                    the MCP server's tools, with their input schemas
//   node storybook-mcp.ts call <tool> ['<json>']   call one tool with its arguments; prints the result's text
//   node storybook-mcp.ts status                   `MCP=<url>` when it answers, exit 1 otherwise
//   node storybook-mcp.ts down                     stop the server
//
// The server runs in its own session, so it outlives the step that started it and later runs reuse it (its first start
// takes several minutes). Environment: STORYBOOK_DIR (the checkout, default ~/.cache/rancher-storybook/dashboard),
// STORYBOOK_REF (default master), STORYBOOK_PORT (default 6006). Node >= 22.18 (native TypeScript), git and yarn.
import { spawn, spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

const DIR = process.env.STORYBOOK_DIR || path.join(os.homedir(), '.cache', 'rancher-storybook', 'dashboard');
const REF = process.env.STORYBOOK_REF || 'master';
const PORT = Number(process.env.STORYBOOK_PORT || 6006);
const MCP = `http://127.0.0.1:${ PORT }/mcp`;
const STATE = path.dirname(DIR);
const PID = path.join(STATE, 'storybook.pid');
const LOG = path.join(STATE, 'storybook.log');
const START_TIMEOUT_MS = 20 * 60_000;

const log = (msg: string) => process.stderr.write(`[storybook-mcp] ${ msg }\n`);

function run(cmd: string, args: string[], cwd?: string): void {
  log(`$ ${ cmd } ${ args.join(' ') }${ cwd ? ` (in ${ cwd })` : '' }`);
  const r = spawnSync(cmd, args, {
    cwd,
    stdio: ['ignore', 'inherit', 'inherit']
  });

  if (r.status !== 0) {
    throw new Error(`${ cmd } ${ args.join(' ') } failed (${ r.error?.message || `exit ${ r.status }` })`);
  }
}

// ---- MCP over Streamable HTTP ----

interface RpcResponse { id?: number; result?: Record<string, unknown>; error?: { code: number; message: string } }

let session: string | null = null;
let nextId = 1;

/** One JSON-RPC message; the answer comes as JSON or as a Server-Sent Events stream, depending on the server. */
async function rpc(method: string, params: Record<string, unknown> = {}, timeoutMs = 120_000): Promise<RpcResponse | null> {
  const notification = method.startsWith('notifications/');
  const id = notification ? undefined : nextId++;
  const res = await fetch(MCP, {
    method:  'POST',
    headers: {
      'content-type': 'application/json',
      accept:         'application/json, text/event-stream',
      ...(session ? { 'mcp-session-id': session } : {})
    },
    body: JSON.stringify({
      jsonrpc: '2.0', ...(id === undefined ? {} : { id }), method, params
    }),
    signal: AbortSignal.timeout(timeoutMs)
  });

  session = res.headers.get('mcp-session-id') || session;
  if (!res.ok) {
    throw new Error(`${ method }: HTTP ${ res.status } ${ (await res.text()).slice(0, 300) }`);
  }
  if (notification) {
    return null;
  }
  const text = await res.text();
  const messages: RpcResponse[] = (res.headers.get('content-type') || '').includes('text/event-stream') ? text.split('\n').filter((l) => l.startsWith('data:')).map((l) => JSON.parse(l.slice(5))) : [JSON.parse(text)];
  const answer = messages.find((m) => m.id === id);

  if (!answer) {
    throw new Error(`${ method }: no answer in ${ text.slice(0, 300) }`);
  }
  if (answer.error) {
    throw new Error(`${ method }: ${ answer.error.message }`);
  }

  return answer;
}

async function connect(timeoutMs?: number): Promise<void> {
  await rpc('initialize', {
    protocolVersion: '2025-06-18',
    capabilities:    {},
    clientInfo:      {
      name:    'storybook-mcp.ts',
      version: '1.0.0'
    }
  }, timeoutMs);
  await rpc('notifications/initialized');
}

async function answers(): Promise<boolean> {
  try {
    await connect(5_000);

    return true;
  } catch {
    return false;
  }
}

// ---- The server ----

function alive(pid: number): boolean {
  try {
    process.kill(pid, 0);

    return true;
  } catch {
    return false;
  }
}

function serverPid(): number | null {
  const pid = Number(fs.existsSync(PID) ? fs.readFileSync(PID, 'utf8') : NaN);

  return pid && alive(pid) ? pid : null;
}

/** The checkout and its dependencies: cloned once, then only updated when the server is (re)started. */
function prepare(): void {
  fs.mkdirSync(STATE, { recursive: true });
  if (!fs.existsSync(path.join(DIR, '.git'))) {
    run('git', ['clone', '--depth', '1', '--branch', REF, 'https://github.com/rancher/dashboard.git', DIR]);
  } else {
    run('git', ['fetch', '--depth', '1', 'origin', REF], DIR);
    run('git', ['checkout', '--force', '--detach', 'FETCH_HEAD'], DIR);
  }
  // The stories import the dashboard's own code (shell/, pkg/) and its dependencies, so both folders need theirs.
  run('yarn', ['install', '--frozen-lockfile', '--ignore-engines', '--network-timeout', '600000'], DIR);
  run('yarn', ['install', '--frozen-lockfile', '--ignore-engines', '--network-timeout', '600000'], path.join(DIR, 'storybook'));
}

function start(): void {
  const out = fs.openSync(LOG, 'w');
  // detached: its own session and process group, so it outlives the command (and the step) that started it.
  const child = spawn('yarn', ['storybook', '--ci', '--host', '127.0.0.1', '--port', String(PORT)], {
    cwd:      path.join(DIR, 'storybook'),
    detached: true,
    stdio:    ['ignore', out, out]
  });

  child.unref();
  fs.writeFileSync(PID, String(child.pid));
  log(`started yarn storybook (pid ${ child.pid }), log: ${ LOG }`);
}

function stop(): void {
  const pid = serverPid();

  if (pid) {
    try {
      process.kill(-pid, 'SIGTERM');
    } catch {
      process.kill(pid, 'SIGTERM');
    }
    log(`stopped pid ${ pid }`);
  }
  fs.rmSync(PID, { force: true });
}

async function up(): Promise<void> {
  if (await answers()) {
    log(`reusing the running Storybook (${ MCP })`);
  } else {
    stop();
    prepare();
    start();
    const until = Date.now() + START_TIMEOUT_MS;

    while (!(await answers())) {
      if (!serverPid()) {
        throw new Error(`yarn storybook exited – last lines of ${ LOG }:\n${ fs.readFileSync(LOG, 'utf8').split('\n').slice(-30).join('\n') }`);
      }
      if (Date.now() > until) {
        throw new Error(`no MCP server at ${ MCP } after ${ START_TIMEOUT_MS / 60_000 } minutes – see ${ LOG }`);
      }
      await new Promise((r) => setTimeout(r, 10_000));
    }
  }
  console.log(`MCP=${ MCP }`);
  console.log(`STORYBOOK=http://127.0.0.1:${ PORT }`);
}

/** A tool result's content as plain text (JSON for structured parts). */
function resultText(result: Record<string, unknown> | undefined): string {
  const content = (result?.content || []) as { type: string; text?: string }[];

  return content.map((c) => (c.type === 'text' ? c.text : JSON.stringify(c))).join('\n');
}

async function main(argv: string[]): Promise<void> {
  const [command = 'up', ...rest] = argv;

  switch (command) {
  case 'up':
    return up();
  case 'status':
    if (!(await answers())) {
      process.exitCode = 1;

      return;
    }
    console.log(`MCP=${ MCP }`);

    return;
  case 'down':
    return stop();
  case 'tools': {
    await connect();
    const tools = (await rpc('tools/list'))?.result?.tools as { name: string; description?: string; inputSchema?: unknown }[];

    console.log(JSON.stringify(tools.map((t) => ({
      name:        t.name,
      description: t.description,
      inputSchema: t.inputSchema
    })), null, 2));

    return;
  }
  case 'call': {
    const [tool, json = '{}'] = rest;

    if (!tool) {
      throw new Error('usage: call <tool> [\'<json arguments>\']');
    }
    await connect();
    const result = (await rpc('tools/call', {
      name:      tool,
      arguments: JSON.parse(json)
    }, 300_000))?.result;

    console.log(resultText(result));
    if (result?.isError) {
      process.exitCode = 1;
    }

    return;
  }
  default:
    throw new Error(`unknown command ${ command }: up | tools | call <tool> [json] | status | down`);
  }
}

main(process.argv.slice(2)).catch((err: Error) => {
  log(err.message);
  process.exitCode = 1;
});
