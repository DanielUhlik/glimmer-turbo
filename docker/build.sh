#!/usr/bin/env bash
# Container build of the patched llama.cpp. Same fetch and patch order as install.sh.
# No GPU and no nvidia-smi: CUDA arches are fixed at 86 (RTX 3090).
#   docker/build.sh patch   stop after the patches apply (image target "patched")
#   docker/build.sh build   configure and build llama-server
#   docker/build.sh         both
set -euo pipefail

ROOT=$(dirname "$(readlink -f "$0")")
cd "$ROOT/.."
# shellcheck source-path=SCRIPTDIR
# shellcheck source=../versions.env
. ./versions.env

phase=${1:-all}
case "$phase" in
  patch|build|all) ;;
  *) echo "usage: $0 [patch|build|all]" >&2; exit 2 ;;
esac

die() { echo "error: $*" >&2; exit 1; }

fetch_and_patch() {
  if [[ ! -d llama.cpp/.git ]]; then
    echo "== fetching llama.cpp ${LLAMA_COMMIT:0:9}"
    rm -rf llama.cpp.tmp
    git init -q llama.cpp.tmp
    git -C llama.cpp.tmp fetch -q --depth 1 "$LLAMA_REPO" "$LLAMA_COMMIT"
    git -C llama.cpp.tmp -c advice.detachedHead=false -c core.autocrlf=false checkout -q FETCH_HEAD
    mv llama.cpp.tmp llama.cpp
  fi
  echo "== applying the patches"
  git -C llama.cpp apply --whitespace=nowarn ../patches/glimmer-turbo.patch
  git -C llama.cpp apply --whitespace=nowarn ../patches/glimmer-w8-attn.patch
  git -C llama.cpp apply --whitespace=nowarn ../patches/glimmer-mask-free-attn.patch
  git -C llama.cpp apply --whitespace=nowarn ../patches/glimmer-chat-cache.patch
  git -C llama.cpp apply --whitespace=nowarn ../patches/glimmer-multi-slot.patch
  git -C llama.cpp apply --whitespace=nowarn ../patches/glimmer-prompt-bits.patch
}

build_server() {
  [[ -f llama.cpp/common/spec-tree.cpp ]] || die "patches were not applied (missing common/spec-tree.cpp)"
  NVCC=${NVCC:-$(command -v nvcc || true)}
  [[ -n ${NVCC} && -x ${NVCC} ]] || die "nvcc not found"
  # Driver stub so the link does not need a GPU or nvidia-smi. At runtime the
  # NVIDIA container runtime provides libcuda.so.1.
  if [[ -d /usr/local/cuda/lib64/stubs ]]; then
    export LIBRARY_PATH="/usr/local/cuda/lib64/stubs${LIBRARY_PATH:+:$LIBRARY_PATH}"
  fi
  # This pin defaults BUILD_SHARED_LIBS to ON on Linux. OFF links ggml into
  # llama-server (GGML_BACKEND_DL stays off; it requires shared libs).
  # GGML_NATIVE=OFF keeps AVX2 without -march=native, so a CI image is not
  # tied to the builder CPU. Architectures are explicit, so cmake does not
  # probe for a GPU. NCCL is off: one GPU, and the runtime image has no libnccl.
  JOBS=${JOBS:-$(( $(nproc) > 8 ? 8 : $(nproc) ))}
  echo "== building llama-server with $JOBS jobs"
  cmake -S llama.cpp -B llama.cpp/build \
    -DCMAKE_BUILD_TYPE=Release \
    -DGGML_CUDA=ON \
    -DCMAKE_CUDA_ARCHITECTURES=86 \
    -DCMAKE_CUDA_COMPILER="$NVCC" \
    -DLLAMA_BUILD_TESTS=OFF \
    -DLLAMA_BUILD_EXAMPLES=OFF \
    -DBUILD_SHARED_LIBS=OFF \
    -DGGML_BACKEND_DL=OFF \
    -DGGML_NATIVE=OFF \
    -DGGML_CUDA_NCCL=OFF
  cmake --build llama.cpp/build -j "$JOBS" --target llama-server
  [[ -x llama.cpp/build/bin/llama-server ]] || die "llama-server was not produced"
}

if [[ $phase != build ]]; then
  fetch_and_patch
fi
if [[ $phase != patch ]]; then
  build_server
fi
