# glimmer-turbo container

Docker image and Helm chart for the patched llama.cpp server. The image is published to `ghcr.io/danieluhlik/glimmer-turbo`. Upstream files (`install.sh`, `run.sh`, `patches/`, `README.md`) are unchanged. `versions.env` keeps the upstream model pins and adds the optional uncensored LoRA pin.

The image contains `llama-server` and the two helper scripts. It does not contain the model files (about 17.6 GB). Mount them, or let `fetch-models.sh` download the two pinned files and the uncensored LoRA.

The base images are `nvidia/cuda:13.2.1-devel-ubuntu24.04` and `nvidia/cuda:13.2.1-runtime-ubuntu24.04`. CUDA 13.2 is the newest toolkit the host driver 595 supports. Do not move the image to CUDA 13.5.

`llama.cpp` is fetched at the commit in `versions.env`, then the six patches are applied in the same order as `install.sh`. ggml is linked statically (`BUILD_SHARED_LIBS=OFF`). The CUDA kernels are built for compute capability 8.6, so the image build does not need a GPU. `GGML_NATIVE` is off so the binary is not tied to the CPU of the build machine.

## Build

From the repository root:

```bash
docker build -f docker/Dockerfile -t glimmer-turbo .
```

To check only the fetch and the patch apply:

```bash
docker build --target patched -f docker/Dockerfile .
```

## Run

Put `Muse-Glimmer-1.5-30B-INT4-Q4_K.gguf` and `dflash-Muse-Glimmer-1.5-30B-INT4-Q4_K.gguf` in one directory, then:

```bash
docker run --gpus all --rm -p 8080:8080 \
  -v /path/to/models:/data/models \
  glimmer-turbo
```

The API and the web UI listen on port 8080. To download the two files into that directory first (no GPU):

```bash
docker run --rm -v /path/to/models:/data/models \
  --entrypoint /opt/glimmer-turbo/fetch-models.sh \
  glimmer-turbo
```

`fetch-models.sh` resumes a partial file, checks sha256, and skips a file that is already there. `VERIFY_EXISTING=1` also checks the sha256 of files that are already present. Besides the two model files it also downloads the pinned uncensored LoRA as `uncensored-lora.gguf` (about 8.6 MB) from Hugging Face revision `e7a89419e5ef0e888720dd2eca9c7e76fdbfb9a2`. Pass that file to the server with `--lora /data/models/uncensored-lora.gguf`.

## Environment

| Variable | Default | Meaning |
|---|---|---|
| `CTX` | `262144` | Context size |
| `PORT` | `8080` | Listen port |
| `HOST` | `0.0.0.0` | Listen address (`run.sh` uses `127.0.0.1` on the host) |
| `TREE` | `1` | `0` uses a plain chain of drafts |
| `MODELS` | `/data/models` | Directory of the two model files |
| `DMAX` | `15` | `--spec-draft-n-max` |
| `LLAMA_ARG_BATCH` | `1536` | Batch size |
| `LLAMA_BIN` | `/opt/glimmer-turbo/llama-server` | Server binary |
| `LLAMA_EXTRA_ARGS` | empty | Extra server flags, split on whitespace, before the command-line arguments |
| `VERIFY_EXISTING` | `0` | `fetch-models.sh` only. `1` checks sha256 of files already on disk |

Anything else on the command line is passed to `llama-server`, same as `./run.sh --api-key ...`.

## Helm

The chart is `deploy/helm/glimmer-turbo`. It reads `image.repository` and `image.tag`. `replicaCount` defaults to 0 so a render does not ask for a GPU until the GitOps values raise it.

```bash
helm lint deploy/helm/glimmer-turbo
helm template glimmer-turbo deploy/helm/glimmer-turbo
```

On the cluster, `downloadModels.enabled` runs an init container from this same image (`/opt/glimmer-turbo/fetch-models.sh`) after a `busybox` init container creates the model directory. `downloadModels.extraFiles` can list more files (`dest`, `url`, `sha256`) for a second init container that uses `curl` from the current image, so a pin can land before the next image rebuild. The data volume is a hostPath, `/srv/glimmer-turbo` mounted at `/data`. The service is a NodePort on 30107. The main container requests one `nvidia.com/gpu` and tolerates that taint. Live overrides live in home-gitops at `apps/Infra/glimmer-turbo/values.yaml`.
