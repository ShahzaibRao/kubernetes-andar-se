#!/bin/bash
# remove-chapter-02.sh — Chapter 2 (Module 2: containerd + kubelet) ko poori tarah hatana
#
# Ye script Chapter 2 mein install ki hui HAR cheez hata deta hai, taake VM wapas
# saaf ho jaye aur Chapter 2 dobara zero se perform kiya ja sake.
#
# Hatata hai: kubelet + containerd services aur unit files, binaries
# (/usr/local/bin mein containerd, ctr, runc, nerdctl, kubelet, kubeletctl, crictl),
# configs (/etc/containerd, /etc/crictl.yaml, /var/lib/kubelet/config.d,
# /etc/kubernetes/manifests), data dirs (/var/lib/containerd, /var/lib/kubelet,
# /opt/cni, /etc/cni, /var/lib/cni, /var/lib/nerdctl, /run/containerd)
# aur download ki hui tarballs / binaries ($HOME mein).
#
# NAHI hatata: iptables aur jq — ye host tools hain, Chapter 3/4 mein dobara
# kaam aayen ge. (Agar bilkul saaf chahiye to `sudo apt remove -y iptables jq`.)
#
# Chalane ka tareeqa (VM par, script ko wahan copy karke):
#   bash remove-chapter-02.sh
#
# Script idempotent hai — dobara chalane par bhi error nahi de ga.
# End mein verification karta hai: kuch baqi reh gaya to FAIL bataye ga aur
# exit code 1 de ga.

set -u

fail=0
say() { echo "==> $*"; }
ok()  { echo "    OK: $*"; }
warn(){ echo "    NOTE: $*"; }

say "1. nerdctl podinfo container hatana (agar ho)"
sudo nerdctl rm -f podinfo 2>/dev/null || warn "koi nerdctl podinfo nahi tha (theek hai)"

say "2. Services stop + disable karna"
sudo systemctl stop kubelet containerd 2>/dev/null || warn "services pehle se band thin"
sudo systemctl disable kubelet containerd 2>/dev/null || true
sudo systemctl daemon-reload

say "3. Bachay hue shim/container processes maarna"
# containerd.service mein KillMode=process hai — stop karne par bhi shim aur
# containers zinda rehte hain, aur un ke mounts busy rehte hain.
sudo pkill -f containerd-shim-runc-v2 2>/dev/null || true
sleep 2
sudo pkill -f '/pause' 2>/dev/null || true
sudo pkill -f '/podinfo' 2>/dev/null || true
sleep 1

say "4. Unit files hatana"
sudo rm -f /etc/systemd/system/kubelet.service /etc/systemd/system/containerd.service
sudo systemctl daemon-reload
sudo systemctl reset-failed kubelet containerd 2>/dev/null || true

say "5. Binaries hatana (/usr/local/bin)"
sudo rm -f /usr/local/bin/containerd /usr/local/bin/containerd-shim-runc-v2 \
  /usr/local/bin/containerd-shim-runc-v1 /usr/local/bin/containerd-shim \
  /usr/local/bin/containerd-stress /usr/local/bin/ctr /usr/local/bin/runc \
  /usr/local/bin/nerdctl /usr/local/bin/kubelet /usr/local/bin/kubeletctl \
  /usr/local/bin/crictl

say "6. Leftover mounts unmount karna (warna rm fail hota hai)"
# Static Pod ke containers band hone ke baad bhi un ke rootfs/shm mounts reh
# jate hain (Device or resource busy). Pehle unmount karo, phir delete karo.
sudo umount -R /run/containerd 2>/dev/null || true
sudo umount -R /var/lib/containerd 2>/dev/null || true
# Agar phir bhi mounts baqi hon to lazy unmount karo
for m in $(mount | grep -E ' /run/containerd| /var/lib/containerd' | awk '{print $3}' | sort -r); do sudo umount -l "$m" 2>/dev/null || true; done

say "6b. Leftover network interfaces hatana (nerdctl0 / cni0 bridges)"
# nerdctl apna default bridge `nerdctl0` (10.4.0.1/24) banata hai, aur bridge CNI
# plugin `cni0` banata hai. Ye kernel interfaces hain — dirs delete karne se
# nahi hatte. Agar reh jayen to dobara Chapter 2 chalane par nerdctl ye error
# deta hai: `subnet 10.4.0.0/24 overlaps with other one on this address space`.
# (Rehearsal 2026-11-25 mein yahi mila tha — remove script ke baad bhi
# nerdctl0 zinda tha, is liye §3.5/§3.6 fail hue the.)
sudo ip link del nerdctl0 2>/dev/null || true
sudo ip link del cni0 2>/dev/null || true
sudo ip link del flannel.1 2>/dev/null || true

say "7. Configs aur data dirs hatana"
sudo rm -rf /etc/containerd /etc/crictl.yaml \
  /var/lib/containerd /var/lib/kubelet \
  /etc/kubernetes /opt/cni /etc/cni /var/lib/cni /var/lib/nerdctl \
  /run/containerd

say "8. Download ki hui tarballs aur binaries hatana ($HOME)"
rm -f "$HOME"/containerd-*.tar.gz "$HOME"/cni-plugins-*.tgz \
  "$HOME"/crictl-*.tar.gz "$HOME"/nerdctl-*.tar.gz \
  "$HOME"/kubelet "$HOME"/kubeletctl_linux_amd64 "$HOME"/runc.amd64 \
  "$HOME"/nerdctl "$HOME"/containerd-rootless-setuptool.sh \
  "$HOME"/containerd-rootless.sh

say "9. Verification — kuch baqi to nahi?"
# Services
for s in kubelet containerd; do
  if systemctl list-unit-files 2>/dev/null | grep -q "^${s}.service"; then
    echo "    FAIL: service baqi hai: ${s}.service"; fail=1
  else
    ok "service nahi hai: ${s}"
  fi
done
# Binaries
for b in containerd ctr runc nerdctl kubelet kubeletctl crictl containerd-shim-runc-v2 containerd-stress; do
  if command -v "$b" >/dev/null 2>&1; then
    echo "    FAIL: binary baqi hai: $b ($(command -v "$b"))"; fail=1
  else
    ok "binary nahi hai: $b"
  fi
done
# Dirs / files
for d in /etc/containerd /var/lib/containerd /var/lib/kubelet /etc/kubernetes \
  /opt/cni /etc/cni /var/lib/cni /var/lib/nerdctl /run/containerd /etc/crictl.yaml \
  /etc/systemd/system/kubelet.service /etc/systemd/system/containerd.service; do
  if [ -e "$d" ]; then
    echo "    FAIL: baqi hai: $d"; fail=1
  else
    ok "nahi hai: $d"
  fi
done
# Ports
if ss -tlnp 2>/dev/null | grep -q ':10250' || sudo ss -tlnp 2>/dev/null | grep -q ':10250'; then
  echo "    FAIL: port 10250 abhi bhi sun raha hai"; fail=1
else
  ok "port 10250 band hai"
fi
# Leftover bridge interfaces (nerdctl0 / cni0 / flannel.1)
for iface in nerdctl0 cni0 flannel.1; do
  if ip link show "$iface" >/dev/null 2>&1; then
    echo "    FAIL: bridge baqi hai: $iface"; fail=1
  else
    ok "bridge nahi hai: $iface"
  fi
done
# Leftover Pod-network routes
if ip route show 2>/dev/null | grep -qE '10\.4\.0\.0/24|10\.244\.0\.0/16'; then
  echo "    FAIL: Pod-network route baqi hai:"; ip route show | grep -E '10\.4\.0\.0/24|10\.244\.0\.0/16'; fail=1
else
  ok "koi Pod-network route nahi hai"
fi

if [ "$fail" -eq 0 ]; then
  echo
  echo "CLEAN: Chapter 2 poori tarah hat gaya — VM saaf hai, dobara perform kar sakte ho."
  exit 0
else
  echo
  echo "NOT CLEAN: upar wali FAIL lines dekho — kuch baqi reh gaya hai."
  exit 1
fi
