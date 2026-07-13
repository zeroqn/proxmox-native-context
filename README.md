# proxmox-native-context

Drop-in `.deb` packages for Proxmox VE 9 (trixie) that enable
`drm_native_context` for AMD/amdgpu in guests, giving VA-API hardware
video decode/encode and direct GPU command submission from the VM.

Two pieces are needed and both are built here:

1. `virglrenderer` rebuilt from the latest upstream release with
   `amdgpu-experimental` enabled, plus `venus`, `video`, and `sysprof`
   tracing.
2. `pve-qemu-kvm` rebuilt to link that `virglrenderer`. This is the part
   that is easy to miss: stock `pve-qemu-kvm` is built against Debian
   trixie's `virglrenderer`, so native-context support can be missing or
   stubbed even if a newer `virglrenderer` is installed later.

This project intentionally does not fetch or apply the Intel Xe patch.
It targets AMD/amdgpu.

## Releases

The GitHub Actions workflow builds and publishes these packages:

- `libvirglrenderer1`
- `libvirglrenderer-dev`
- `virgl-server`
- `pve-qemu-kvm`

Download the `.deb` files from the latest [release][rel] and install them
on the Proxmox host with `dpkg -i`.

[rel]: https://github.com/cmspam/proxmox-native-context/releases/latest

After installing, stop and start your VMs from Proxmox. A guest reboot is
not enough because the VM must launch under the rebuilt QEMU process.

## Enabling native context in a VM

Installing the packages is not enough on its own; each guest also has to
be told to use the native-context GPU. Do this in the VM's own config, not
by editing anything under `/usr/share/perl5/PVE`.

Set the display to VirGL and add QEMU `-set` overrides that turn on native
context for the device Proxmox already builds:

```sh
qm set <vmid> --vga virtio-gl
qm set <vmid> --args "-set device.vga.blob=on -set device.vga.hostmem=4G -set device.vga.max_hostmem=4G -set device.vga.drm_native_context=on"
```

which leaves the config (`/etc/pve/qemu-server/<vmid>.conf`) as:

```text
vga: virtio-gl
args: -set device.vga.blob=on -set device.vga.hostmem=4G -set device.vga.max_hostmem=4G -set device.vga.drm_native_context=on
```

`vga: virtio-gl` makes Proxmox build a `virtio-vga-gl` device with an
`egl-headless` display and its normal managed SPICE, so the web
`Console -> SPICE` button keeps working. The `-set device.vga.<prop>`
lines modify that same device by id (`vga`), so nothing is duplicated and
no Proxmox file is patched, and it survives package upgrades. Adjust
`hostmem`/`max_hostmem` to taste; `max_hostmem` must be at least
`hostmem`.

The host needs `libgl1` and `libegl1` installed; Proxmox's VirGL display
refuses to start without both.

Stop and start the VM, then confirm inside the guest that the real driver
is in use rather than the virgl translation layer:

```sh
glxinfo -B | grep -i renderer
```

A working AMD guest reports something like `AMD Radeon Graphics
(radeonsi, ...)`. If it says `virgl`, native context did not engage.

## Uninstall

Release the holds and reinstall the stock Proxmox versions:

```sh
sudo apt-mark unhold libvirglrenderer1 libvirglrenderer-dev virgl-server pve-qemu-kvm
sudo apt-get install --reinstall --allow-downgrades \
  libvirglrenderer1 libvirglrenderer-dev virgl-server pve-qemu-kvm
```

## How it works

A daily GitHub Actions job checks for a new upstream `virglrenderer`
release or a new Proxmox `pve-qemu-kvm` version. If the computed release
tag does not already exist, it rebuilds both package sets and publishes a
new GitHub Release.

- `virglrenderer` is built in a `debian:trixie` container with
  `-Ddrm-renderers=amdgpu-experimental`.
- `pve-qemu-kvm` is built from `git.proxmox.com/git/pve-qemu.git` with
  the just-built `libvirglrenderer-dev` installed, so QEMU compiles
  against the matching native-context-capable headers and library.

`virglrenderer` is versioned `1:<upstream>-0+amd1` so it outranks
Trixie's copy. `pve-qemu-kvm` is versioned
`<pve-qemu-version>+amdvirgl<virgl-version>` so it outranks the exact
stock package it was built from.

## Development

A Nix dev shell is provided for local checks:

```sh
nix develop --command bash -lc 'git diff --check && bash -n ci/build-qemu.sh && dpkg-parsechangelog -l debian/changelog && actionlint .github/workflows/build.yml'
```

## Acknowledgements

Thanks to [cmspam/xe-native-context-enablement-proxmox][xe-proxmox] for
the Proxmox workflow structure and packaging reference. This repository
adapts that approach for AMD/amdgpu and intentionally does not use the Xe
patch.

[xe-proxmox]: https://github.com/cmspam/xe-native-context-enablement-proxmox

## License

MIT.
