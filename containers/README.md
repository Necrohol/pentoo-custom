# containers/ - rootless builder for pentoo-custom

Builds `pentoo/pentoo-core` (or any atoms) for amd64, arm64 and riscv64 against the
`pentoo/hardened/linux/<arch>/23.0/llvm/<systemd|openrc>` profiles in this repo.
Works with rootless podman, podman-docker, or docker. **Not yet run end to end** - expect to
fix things on the first real build.

```
containers/build.sh                          # all arches x systemd+openrc
containers/build.sh -a amd64 -i systemd      # one combination
containers/build.sh -a arm64 -i systemd -p shell     # poke around in the builder
containers/build.sh -a arm64 -i systemd -p "sync profile"   # just check the profile resolves
```

## One-time host setup (foreign arches)
Rootless podman cannot register binfmt handlers itself. Once, as root:

    podman run --rm --privileged docker.io/multiarch/qemu-user-static --reset -p yes

## Why llvm builds are slow, and what the harness does about it
`features/llvm` sets `CC=clang`, `LD=ld.lld`, libc++ etc., so a gcc stage3 has to build clang/LLVM
before anything else (`bootstrap` phase, done with gcc via env overrides) and then rebuild what
the profile changes (`world` phase). Under qemu this is very slow.

* Every build uses `FEATURES=buildpkg` with a per-(arch, toolchain, init) **binpkg volume**,
  so LLVM is compiled once per profile and reused on every later run (`--usepkg --binpkg-respect-use=y`).
* `-c` adds ccache (volume per arch); `BINHOST=<url>` adds your own binhost for binpkgs you published.
* Distfiles are shared across all builds in one volume.
* Native arch builds (host == target) skip qemu entirely; use an arm64 box (or an amd64 box for amd64)
  for the long LLVM bootstrap and publish the binpkg volume as a binhost for the emulated runs.

## Cross-compiling (crossdev) is intentionally not used
`features/llvm` forces clang as the system compiler; a crossdev gcc toolchain (the Gentoo
equivalent of Debian's `crossbuild-essential-*`) would not match these profiles. Emulated or native
builds keep the toolchain identical to what the profile expects. A gcc-toolchain profile
(`--toolchain gcc` in `pentoo_profile_gen.py`, `-T gcc` here) is the one a crossdev flow could serve.

## Rootless notes
Portage's network/pid/ipc sandboxes need privileges a rootless container lacks, so they are disabled
(`FEATURES=-network-sandbox -pid-sandbox -ipc-sandbox`). If builds still fail in the sandbox phase,
retry with `SANDBOX=off` or `RUN_EXTRA="--security-opt seccomp=unconfined"`.

## Outputs
* `build-logs/<arch>-<toolchain>-<init>.{sync,bootstrap,world,targets}.log`
* `build-logs/<arch>-<toolchain>-<init>.failures.txt` (failed packages, grepped from the targets log)
* binpkgs in the `pentoo-binpkgs-*` volumes (`podman volume inspect` for the path)
