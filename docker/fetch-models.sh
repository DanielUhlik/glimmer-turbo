#!/bin/sh
# Download the two pinned GGUF files. Nothing else.
# POSIX sh, curl, and sha256sum (a Kubernetes init container or a busybox image).
#
# Usage: fetch-models.sh [path/to/versions.env]
#   The file, when present, overrides the pinned values below.
#   VERSIONS is the path when no argument is given. Default: next to this script.
#
# Env:
#   MODELS           directory for the two files (default /data/models)
#   VERIFY_EXISTING  1 = sha256 files that are already present (default: skip them)
set -eu

script_dir=$(CDPATH='' cd -- "$(dirname "$0")" && pwd)
versions=${1:-${VERSIONS:-$script_dir/versions.env}}

# Pinned fallback, same values as versions.env. A sourced file overrides these.
HF_BASE=https://huggingface.co/meta-models/Muse-Glimmer-1.5-30B-GGUF/resolve/916bf4e6737f6e99751310a7d4c569f21da516aa
TARGET=Muse-Glimmer-1.5-30B-INT4-Q4_K.gguf
TARGET_SHA=ded20b3bb3e98b9872a53e6e4c59b4b2e4c77d793c9559ac5c534d415addeb91
DRAFT=dflash-Muse-Glimmer-1.5-30B-INT4-Q4_K.gguf
DRAFT_SHA=f60ab6dee1087d830cea161e8b9aa0190fe4e1dd857a78caa892aa2664f461d2

if [ -f "$versions" ]; then
  # shellcheck disable=SC1090
  . "$versions"
fi

: "${HF_BASE:?HF_BASE is not set}"
: "${TARGET:?TARGET is not set}"
: "${TARGET_SHA:?TARGET_SHA is not set}"
: "${DRAFT:?DRAFT is not set}"
: "${DRAFT_SHA:?DRAFT_SHA is not set}"

MODELS=${MODELS:-/data/models}
mkdir -p "$MODELS"

verify() {
  _file=$2
  _expect=$3
  _got=$(sha256sum "$_file") || {
    echo "error: sha256sum failed: $_file" >&2
    exit 1
  }
  _got=${_got%% *}
  if [ "$_got" != "$_expect" ]; then
    echo "error: $1 checksum mismatch: $_file" >&2
    echo "expected $_expect" >&2
    echo "got      $_got" >&2
    exit 1
  fi
}

fetch_one() {
  _name=$1
  _expect=$2
  _dest=$MODELS/$_name
  _part=$_dest.part
  _url=$HF_BASE/$_name

  if [ -f "$_dest" ]; then
    if [ "${VERIFY_EXISTING:-0}" = 1 ]; then
      echo "== checking $_name"
      verify "$_name" "$_dest" "$_expect"
    else
      echo "== $_name already present"
    fi
    return 0
  fi

  echo "== downloading $_name"
  _attempt=1
  while [ "$_attempt" -le 5 ]; do
    if curl -fL -C - -o "$_part" "$_url"; then
      break
    fi
    if [ "$_attempt" -eq 5 ]; then
      echo "error: download failed: $_name" >&2
      exit 1
    fi
    _attempt=$((_attempt + 1))
    sleep 2
  done

  echo "== checking $_name"
  verify "$_name" "$_part" "$_expect"
  mv "$_part" "$_dest"
}

fetch_one "$TARGET" "$TARGET_SHA"
fetch_one "$DRAFT" "$DRAFT_SHA"
echo "done. Models in $MODELS"
