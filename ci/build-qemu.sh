#!/usr/bin/env bash
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive

: "${VIRGL_VER:?VIRGL_VER must be set}"

PMX_KEY_FPR="24B30F06ECC1836A4E5EFECBA7BCD1420BFE778E"
PMX_KEYRING_DEB="http://download.proxmox.com/debian/pve/dists/trixie/pve-no-subscription/binary-amd64/proxmox-archive-keyring_4.0_all.deb"

echo "::group::Install bootstrap tools"
apt-get update
apt-get install -y --no-install-recommends \
  build-essential \
  ca-certificates \
  curl \
  devscripts \
  dpkg-dev \
  equivs \
  fakeroot \
  git \
  gnupg \
  jq \
  make \
  wget

echo "::endgroup::"

echo "::group::Enable Proxmox repositories"
workdir=$(mktemp -d)
curl -fsSL "$PMX_KEYRING_DEB" -o "$workdir/proxmox-archive-keyring.deb"
dpkg-deb -x "$workdir/proxmox-archive-keyring.deb" "$workdir/keyring"
actual_fpr=$(gpg --show-keys --with-colons "$workdir/keyring/usr/share/keyrings/proxmox-release-trixie.gpg" \
  | awk -F: '$1 == "fpr" { print $10; exit }')
if [[ "$actual_fpr" != "$PMX_KEY_FPR" ]]; then
  echo "Unexpected Proxmox Trixie release key fingerprint: $actual_fpr" >&2
  exit 1
fi
install -Dm0644 "$workdir/keyring/usr/share/keyrings/proxmox-release-trixie.gpg" /usr/share/keyrings/proxmox-release-trixie.gpg
apt-get install -y --no-install-recommends "$workdir/proxmox-archive-keyring.deb"
rm -rf "$workdir"

sed -i 's/^Components: main$/Components: main contrib non-free non-free-firmware/' /etc/apt/sources.list.d/debian.sources

cat >/etc/apt/sources.list.d/proxmox.sources <<'EOF'
Types: deb deb-src
URIs: http://download.proxmox.com/debian/pve
Suites: trixie
Components: pve-no-subscription
Signed-By: /usr/share/keyrings/proxmox-release-trixie.gpg
EOF

apt-get update
echo "::endgroup::"

echo "::group::Install rebuilt virglrenderer packages"
apt-get install -y --no-install-recommends /host/virgl/*.deb
apt-mark hold libvirglrenderer1 libvirglrenderer-dev virgl-server
apt-cache policy libvirglrenderer1 libvirglrenderer-dev virgl-server
echo "::endgroup::"

echo "::group::Fetch pve-qemu source"
rm -rf /host/pve-qemu
mkdir -p /host/pve-qemu
cd /host/pve-qemu
git clone --depth=1 https://git.proxmox.com/git/pve-qemu.git .
BASE=$(dpkg-parsechangelog -SVersion)
UPSTREAM=${BASE%-*}
DATE=$(date -R)
QEMU_VER_LOG=${QEMU_VER:-$BASE}
echo "Building pve-qemu-kvm ${QEMU_VER_LOG} against virglrenderer ${VIRGL_VER}"

tmpcl=$(mktemp)
cat >"$tmpcl" <<EOF
pve-qemu-kvm (${BASE}+amdvirgl${VIRGL_VER//./}) trixie; urgency=medium

  * Rebuild against virglrenderer ${VIRGL_VER} with AMD/amdgpu native-context support.

 -- GitHub Actions <actions@github.com>  ${DATE}

EOF
cat debian/changelog >>"$tmpcl"
mv "$tmpcl" debian/changelog
echo "::endgroup::"

echo "::group::Install pve-qemu build dependencies"
mk-build-deps -i -t 'apt-get -y --no-install-recommends' debian/control
rm -f pve-qemu-kvm-build-deps_*.deb
echo "::endgroup::"

echo "::group::Build pve-qemu-kvm"
make "pve-qemu-kvm-${UPSTREAM}"
cd "pve-qemu-kvm-${UPSTREAM}"
dpkg-buildpackage -b -us -uc
echo "::endgroup::"

echo "::group::Collect artifacts"
mkdir -p /host/out
find /host/pve-qemu -maxdepth 1 -type f -name 'pve-qemu-kvm_*.deb' ! -name '*-dbgsym_*' -exec cp -v {} /host/out/ \;
ls -la /host/out
echo "::endgroup::"
