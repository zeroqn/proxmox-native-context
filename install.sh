#!/usr/bin/env bash
set -euo pipefail

REPO=zeroqn/proxmox-native-context
PKGS=(libvirglrenderer1 libvirglrenderer-dev virgl-server pve-qemu-kvm)

if [[ $EUID -ne 0 ]]; then
  echo "Run as root (sudo)." >&2
  exit 1
fi

tmpdir=$(mktemp -d)
trap 'rm -rf "$tmpdir"' EXIT
cd "$tmpdir"

echo "Querying latest release of $REPO..."
urls=$(curl -fsSL "https://api.github.com/repos/$REPO/releases/latest" \
  | python3 -c 'import json,sys; print("\n".join(a["browser_download_url"] for a in json.load(sys.stdin)["assets"]))')

if [[ -z "$urls" ]]; then
  echo "No assets found on latest release." >&2
  exit 1
fi

want=()
for pkg in "${PKGS[@]}"; do
  match=$(echo "$urls" | grep -E "/${pkg}_[^/]+\.deb$" | head -1 || true)
  if [[ -z "$match" ]]; then
    echo "Missing $pkg .deb in latest release." >&2
    exit 1
  fi
  want+=("$match")
done

echo "Downloading:"
for u in "${want[@]}"; do
  echo "  $u"
  curl -fsSL -O "$u"
done

echo "Installing..."
apt-get install -y --reinstall ./*.deb

echo "Holding packages so apt upgrade does not replace them..."
apt-mark hold "${PKGS[@]}"

echo
echo "Done. The pve-qemu-kvm rebuild only takes effect for VMs started"
echo "afterwards, so stop and start (not just reboot) your VMs, or migrate"
echo "them, to pick up drm_native_context."
