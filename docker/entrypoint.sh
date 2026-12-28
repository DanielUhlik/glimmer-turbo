#!/usr/bin/env bash
# Container entrypoint. Same server flags as run.sh. Binds 0.0.0.0 unless HOST is set.
# env: CTX PORT HOST MODELS TREE DMAX LLAMA_ARG_BATCH LLAMA_BIN LLAMA_EXTRA_ARGS
# Extra llama-server flags: LLAMA_EXTRA_ARGS (split on whitespace), then "$@".
set -euo pipefail

ROOT=/opt/glimmer-turbo
# shellcheck source-path=SCRIPTDIR
# shellcheck source=../versions.env
. "$ROOT/versions.env"

MODELS=${MODELS:-/data/models}
BIN=${LLAMA_BIN:-$ROOT/llama-server}

missing=0
if [[ ! -x $BIN ]]; then
  echo "error: llama-server not found or not executable: $BIN" >&2
  missing=1
fi
if [[ ! -f $MODELS/$TARGET ]]; then
  echo "error: target model not found: $MODELS/$TARGET" >&2
  missing=1
fi
if [[ ! -f $MODELS/$DRAFT ]]; then
  echo "error: draft model not found: $MODELS/$DRAFT" >&2
  missing=1
fi
if [[ $missing -ne 0 ]]; then
  echo "error: mount the two model files at $MODELS (or run /opt/glimmer-turbo/fetch-models.sh)" >&2
  exit 1
fi

# Same tree env as run.sh. TREE=0 keeps a plain chain of drafts.
[[ ${TREE:-1} == 0 ]] || export SPEC_TREE_N=32 SPEC_TREE_GROW=0.01,0.5,0.8,0.1
export LLAMA_ARG_BATCH=${LLAMA_ARG_BATCH:-1536}
# The system prompt holds the date. Set it once so a chat is not reread after midnight.
DATE_KW="{\"current_date\":\"$(date +%F)\"}"

# Shared ggml libs, if this pin did not link them statically, sit next to the binary.
# Prepend without dropping the CUDA runtime path the base image already set.
shopt -s nullglob
sos=( "$ROOT"/*.so "$ROOT"/*.so.* )
shopt -u nullglob
if (( ${#sos[@]} > 0 )); then
  export LD_LIBRARY_PATH="$ROOT${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
fi

extra=()
if [[ -n ${LLAMA_EXTRA_ARGS:-} ]]; then
  read -r -a extra <<< "$LLAMA_EXTRA_ARGS"
fi

exec "$BIN" -m "$MODELS/$TARGET" -ngl 999 -fa on -np 1 -c "${CTX:-262144}" -ctk q8_0 -ctv q8_0 \
  --model-draft "$MODELS/$DRAFT" -ngld 999 --spec-type draft-dflash --spec-draft-n-max "${DMAX:-15}" \
  --jinja --temp 1.0 --top-p 0.95 --top-k 64 --host "${HOST:-0.0.0.0}" --port "${PORT:-8080}" --alias muse-glimmer-1.5-30b \
  --chat-template-kwargs "$DATE_KW" "${extra[@]}" "$@"
