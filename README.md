# Kiri Forge for GitHub Actions

Build your container image with [Kiri Forge](https://github.com/libracoder/kiri-forge)
in a workflow. One step installs `kfg`, checks the download, and builds the
Dockerfile you already have. There is no builder to start and no daemon.

```yaml
- uses: libracoder/kiri-forge-action@v1
  with:
    tags: ghcr.io/${{ github.repository }}:${{ github.sha }}
    push: true
```

## Build and push, with the cache kept in your registry

A hosted runner starts empty, so keep the build cache next to the image. Steps
found in the cache are not run again.

```yaml
name: image
on:
  push:
    branches: [main]

permissions:
  contents: read
  packages: write

jobs:
  build:
    runs-on: ubuntu-24.04
    env:
      IMAGE: ghcr.io/${{ github.repository }}   # must be lower case
    steps:
      - uses: actions/checkout@v5

      - name: Log in to the registry
        run: echo "${{ secrets.GITHUB_TOKEN }}" | docker login ghcr.io -u "${{ github.actor }}" --password-stdin

      - uses: libracoder/kiri-forge-action@v1
        with:
          tags: |
            ${{ env.IMAGE }}:${{ github.sha }}
            ${{ env.IMAGE }}:latest
          push: true
          cache-registry: ${{ env.IMAGE }}:cache
```

## Build and use the image in the same job

`load: true` puts the image into the Docker engine on the runner.

```yaml
- uses: libracoder/kiri-forge-action@v1
  with:
    tags: app:ci
    load: true
- run: docker run --rm app:ci ./run-tests.sh
```

## Only install `kfg`

Leave `tags` out and the action installs Kiri Forge and stops. Run `kfg`
yourself in later steps.

```yaml
- uses: libracoder/kiri-forge-action@v1
- run: kfg build --standalone -t app:ci .
```

## Inputs

| Input | What it does | Default |
|---|---|---|
| `version` | Kiri Forge version to install, such as `0.1.0`. | `latest` |
| `tags` | Image names, one per line or separated by commas. Empty means install only. | |
| `context` | Build context folder. | `.` |
| `file` | Path to the Dockerfile. | `CONTEXT/Dockerfile` |
| `push` | Push the image to its registry. | `false` |
| `load` | Load the image into Docker on the runner. | `false` |
| `platforms` | Target platforms, such as `linux/amd64,linux/arm64`. | the runner's |
| `target` | Build stage to build. | |
| `build-args` | Build-time variables, one `KEY=VALUE` per line. | |
| `labels` | Image labels, one `KEY=VALUE` per line. | |
| `secrets` | Build secrets, one per line: `id=NAME,env=VAR` or `id=NAME,src=PATH`. | |
| `ssh` | SSH agent sockets to expose, one per line. | |
| `cache-registry` | Image reference that holds the build cache. Read if it is there, written after the build. | |
| `cache-from` | Cache sources, one per line. | |
| `cache-to` | Cache destinations, one per line. | |
| `output` | Output destination, such as `type=oci,dest=image.tar`. | |
| `no-cache` | Do not use the cache for this build. | `false` |
| `pull` | Always look for a newer base image. | `false` |
| `args` | Any other `kfg build` arguments, one per line. | |
| `install-dir` | Folder to install `kfg` into. | `/usr/local/bin` |
| `sandbox-setup` | On Ubuntu, load the AppArmor profile the build sandbox needs. | `true` |

## Outputs

| Output | What it holds |
|---|---|
| `version` | The Kiri Forge version that was installed. |
| `imageid` | The ID of the image that was built. |

## Passing a secret to the build

Give the secret to the step as an environment variable and name that variable
in `secrets`. Its value never appears in the command line.

```yaml
- uses: libracoder/kiri-forge-action@v1
  env:
    NPM_TOKEN: ${{ secrets.NPM_TOKEN }}
  with:
    tags: app:ci
    secrets: id=npm,env=NPM_TOKEN
```

In the Dockerfile: `RUN --mount=type=secret,id=npm npm ci`.

## Where it runs

| Runner | What works |
|---|---|
| Linux, x86_64 and arm64 | Everything. |
| macOS | Installing `kfg`, and Dockerfiles with no `RUN` step. A `RUN` step needs a Linux container engine, which hosted macOS runners do not have. |
| Windows | Not supported. |

Ubuntu 24.04 and later stop ordinary users from creating the namespaces Kiri
Forge's build sandbox needs. The action loads an AppArmor profile that allows
this for Kiri Forge alone. It leaves the system-wide setting as it is. Set
`sandbox-setup: false` to skip it, for example when the job runs as root.

## How the download is checked

Before anything is installed, the action checks two things and stops if either
fails:

1. The release's `SHA256SUMS` file carries a signature made by the Kiri release
   key, fingerprint `900C B63F 7532 8B62 7AF5 5493 5326 3AE7 5814 1A6B`. The
   public key ships inside this action (`keys/`), so it is not fetched from the
   place the download comes from.
2. The downloaded file matches its line in that signed `SHA256SUMS`.

Every input reaches the build as one argument through an environment variable.
Nothing a workflow passes is read as shell.

## Pinning

`@v1` follows the newest 1.x release of this action. To pin exactly, use a
commit: `libracoder/kiri-forge-action@<commit sha>`. Set `version:` to pin the
Kiri Forge release too.

## Licence

Apache-2.0. See [LICENSE](LICENSE).
