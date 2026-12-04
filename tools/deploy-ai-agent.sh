#!/usr/bin/env bash
# Installs the Rancher AI agent into a test Rancher, with llm-mock as its LLM – as rancher-ai-ui's CI does – so the e2e
# tests control the answers (cy.enqueueLLMResponse). Skipped when both already run.
#
#   deploy-ai-agent.sh <kubeconfig>   the kubeconfig printed by the harness's deploy-rancher.sh (`KUBECONFIG=…`)
set -euo pipefail

export KUBECONFIG="${1:?usage: $0 <kubeconfig of the test Rancher>}"
WORK="${HOME}/.cache/deploy-ai-agent"
export PATH="${HOME}/.local/bin:$PATH"
NS=cattle-ai-agent-system
mkdir -p "$WORK"

log() { echo "[deploy-ai-agent] $*" >&2; }
# kubectl and helm warn about an aggregated API Rancher serves while it starts (ext.cattle.io): noise, not errors.
quiet() { "$@" 2> >(grep -v 'memcache.go' >&2); }

# Skipped when both run and the AI agent already uses the mock this way.
llm_env() { quiet kubectl -n "$NS" get configmap llm-config -o jsonpath="{.data.$1}" 2>/dev/null; }
if quiet kubectl -n "$NS" rollout status deploy/rancher-ai-agent --timeout=5s >/dev/null 2>&1 &&
   quiet kubectl -n "$NS" rollout status deploy/llm-mock --timeout=5s >/dev/null 2>&1 &&
   [ "$(llm_env ACTIVE_LLM)" = ollama ] && [ -n "$(llm_env OLLAMA_MODEL)" ] &&
   [ "$(quiet kubectl -n "$NS" get deploy rancher-ai-agent -o jsonpath="{.spec.template.spec.containers[0].env[?(@.name=='LLM_MOCK_ENABLED')].value}" 2>/dev/null)" = true ]; then
  log "AI agent and llm-mock already running"
  exit 0
fi

for repo in rancher-sandbox/rancher-ai-llm-mock rancher/rancher-ai-agent; do
  rm -rf "${WORK:?}/${repo#*/}"
  git clone -q --depth 1 "https://github.com/$repo.git" "$WORK/${repo#*/}"
done

log "installing llm-mock"
quiet helm upgrade --install llm-mock "$WORK/rancher-ai-llm-mock/chart/llm-mock" -n "$NS" --create-namespace \
  --wait --timeout 5m >/dev/null

# The same values as rancher-ai-ui's CI: the ollama client pointed at llm-mock.
log "installing the AI agent (LLM: llm-mock)"
quiet helm upgrade --install ai-agent "$WORK/rancher-ai-agent/chart/agent" -n "$NS" \
  --set global.cattle.systemDefaultRegistry=stgregistry.suse.com \
  --set googleApiKey=empty \
  --set ollamaUrl="http://localhost:11434" \
  --set ollamaLlmModel=ollama \
  --set activeLlm=ollama \
  --set llmMock.enabled=true \
  --set llmMock.url=http://llm-mock \
  --set insecureSkipTls=true \
  --set log.level=debug \
  --set plan.enabled=false \
  --set planApproval.enabled=false >/dev/null
quiet kubectl -n "$NS" rollout status deploy/rancher-ai-agent --timeout=5m >/dev/null
log "ready"
