# Building NemoClaw v1 from source

NemoClaw's Kubernetes mode is on its v1 branch with no published release, so the CLI and the
OpenClaw agent image are built from source. This demo uses commit `291723b4`
(`v0.1.0-rc11-5-g291723b41`). NemoClaw's own `docs/build-deploy/build.md` and
`docs/build-deploy/kubernetes.md` are the reference. The build needs Docker with the
containerd image store, and Rust (`rustup`).

```console
git clone https://github.com/NVIDIA/NemoClaw.git && cd NemoClaw
git checkout 291723b41b77dbd502f5418b9b0a9b7c1a322dc9
cargo ci tools                                   # the pinned protoc, in .tools/
PROTOC=$PWD/.tools/protoc-36.2/bin/protoc cargo run -p nemoclaw-build -- bundle
export NEMOCLAW_BIN=$PWD/dist/<os>_<arch>/bin   # the CLI the demo's scripts use; the bundle names the folder
cargo images build --platform linux/<arch> openclaw   # the kind node's architecture: arm64 or amd64
```

That leaves the image as `nc-fabric:openclaw` in Docker. `../up.sh` pushes it to the
local registry, writes its metadata bundle with `cargo images export-metadata`, and fills
its digest into the NemoClaw config, so it needs one more variable, the NemoClaw checkout:

```console
export NEMOCLAW_SRC=$PWD
```

Behind a TLS-inspecting proxy, the image build's Rust stage needs your CA. NemoClaw's Bake
file takes a `docker-bake.override.hcl`; give its `_fabric` target a Rust builder image with
the CA added.
