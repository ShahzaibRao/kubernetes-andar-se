#!/bin/bash
# remove-chapter-03.sh — Chapter 3 (Module 3: etcd + kube-apiserver + kube-scheduler + kube-controller-manager) ko poori tarah hatana
#
# Ye script Chapter 3 mein install ki hui HAR cheez hata deta hai, taake VM wapas
# saaf ho jaye aur Chapter 3 dobara zero se perform kiya ja sake.
#
# Hatata hai: chaaron services aur unit files (etcd, kube-apiserver,
# kube-scheduler, kube-controller-manager), binaries (/usr/local/bin mein etcd,
# etcdctl, etcdutl, kube-apiserver, kubectl, kube-scheduler,
# kube-controller-manager, auger), etcd system user + group, configs aur data
# (/etc/etcd, /etc/kubernetes, /var/lib/etcd, /etc/default/etcd), bash
# completion files, kubeconfig (~/.kube), ETCDCTL lines (~/.bashrc aur
# ~/.profile se), aur download ki hui tarballs / binaries ($HOME mein).
#
# NAHI hatata: jq, curl, openssl — ye host tools hain, agle chapters mein
# dobara kaam aayen ge.
#
# Note: etcd ka data (/var/lib/etcd) hatne se cluster ka saara state (namespaces,
# Pods, ReplicaSets, Deployments) bhi khatam ho jata hai — yehi chahiye, kyunki
# state dobara ban jaye gi jab Chapter 3 dobara perform karo ge.
#
# Chalane ka tareeqa (VM par, script ko wahan copy karke):
#   bash remove-chapter-03.sh
#
# Script idempotent hai — dobara chalane par bhi error nahi de ga.
# End mein verification karta hai: kuch baqi reh gaya to FAIL bataye ga aur
# exit code 1 de ga.

set -u

fail=0
say() { echo "==> $*"; }
ok()  { echo "    OK: $*"; }
warn(){ echo "    NOTE: $*"; }

say "1. Services stop + disable karna"
sudo systemctl stop etcd kube-apiserver kube-scheduler kube-controller-manager 2>/dev/null || warn "services pehle se band thin"
sudo systemctl disable etcd kube-apiserver kube-scheduler kube-controller-manager 2>/dev/null || true
sudo systemctl daemon-reload

say "2. Bachay hue processes maarna (agar stop ke baad bhi zinda hon)"
sudo pkill -f '/usr/local/bin/etcd' 2>/dev/null || true
sudo pkill -f '/usr/local/bin/kube-apiserver' 2>/dev/null || true
sudo pkill -f '/usr/local/bin/kube-scheduler' 2>/dev/null || true
sudo pkill -f '/usr/local/bin/kube-controller-manager' 2>/dev/null || true
sleep 2

say "3. Unit files hatana"
sudo rm -f /etc/systemd/system/etcd.service \
  /etc/systemd/system/kube-apiserver.service \
  /etc/systemd/system/kube-scheduler.service \
  /etc/systemd/system/kube-controller-manager.service
sudo systemctl daemon-reload
sudo systemctl reset-failed etcd kube-apiserver kube-scheduler kube-controller-manager 2>/dev/null || true

say "4. Binaries hatana (/usr/local/bin)"
sudo rm -f /usr/local/bin/etcd /usr/local/bin/etcdctl /usr/local/bin/etcdutl \
  /usr/local/bin/kube-apiserver /usr/local/bin/kubectl \
  /usr/local/bin/kube-scheduler /usr/local/bin/kube-controller-manager \
  /usr/local/bin/auger

say "5. etcd system user aur group hatana"
sudo deluser etcd 2>/dev/null || warn "etcd user pehle se nahi tha (theek hai)"
sudo delgroup etcd 2>/dev/null || true

say "6. Configs, PKI aur data dirs hatana"
sudo rm -rf /etc/etcd /etc/kubernetes /var/lib/etcd
sudo rm -f /etc/default/etcd \
  /etc/bash_completion.d/etcdctl /etc/bash_completion.d/kubectl

say "7. kubeconfig aur ETCDCTL lines hatana ($HOME)"
rm -rf "$HOME/.kube"
# Sirf ETCDCTL wali export lines hatate hain, baaki .bashrc/.profile ko nahi chhedate
sed -i '/^export ETCDCTL_/d' "$HOME/.bashrc" "$HOME/.profile" 2>/dev/null || true

say "8. Download ki hui tarballs aur binaries hatana ($HOME)"
rm -rf "$HOME/etcd-v3.6.4-linux-amd64"
rm -f "$HOME/etcd-v3.6.4-linux-amd64.tar.gz" \
  "$HOME/kube-apiserver" "$HOME/kubectl" "$HOME/kube-scheduler" \
  "$HOME/kube-controller-manager" \
  "$HOME/auger_1.0.3_linux_amd64.tar.gz" "$HOME/auger" "$HOME/augerctl"
# auger tarball se LICENSE + README.md bhi $HOME mein aate hain — sirf tab
# hatao jab woh waqai auger ke hon (warna user ki apni files ko haath mat lagao)
if [ -f "$HOME/README.md" ] && grep -qi auger "$HOME/README.md" 2>/dev/null; then
  rm -f "$HOME/README.md"
fi
if [ -f "$HOME/LICENSE" ] && head -1 "$HOME/LICENSE" 2>/dev/null | grep -qi "apache license"; then
  rm -f "$HOME/LICENSE"
fi

say "9. Verification — kuch baqi to nahi?"
# Services
for s in etcd kube-apiserver kube-scheduler kube-controller-manager; do
  if systemctl list-unit-files 2>/dev/null | grep -q "^${s}.service"; then
    echo "    FAIL: service baqi hai: ${s}.service"; fail=1
  else
    ok "service nahi hai: ${s}"
  fi
done
# Processes
for p in etcd kube-apiserver kube-scheduler kube-controller-manager; do
  if pgrep -f "/usr/local/bin/${p}" >/dev/null 2>&1; then
    echo "    FAIL: process abhi bhi chal raha hai: $p"; fail=1
  else
    ok "process nahi hai: $p"
  fi
done
# Binaries
for b in etcd etcdctl etcdutl kube-apiserver kubectl kube-scheduler kube-controller-manager auger; do
  if command -v "$b" >/dev/null 2>&1; then
    echo "    FAIL: binary baqi hai: $b ($(command -v "$b"))"; fail=1
  else
    ok "binary nahi hai: $b"
  fi
done
# Dirs / files
for d in /etc/etcd /etc/kubernetes /var/lib/etcd /etc/default/etcd \
  /etc/bash_completion.d/etcdctl /etc/bash_completion.d/kubectl \
  "$HOME/.kube" \
  /etc/systemd/system/etcd.service \
  /etc/systemd/system/kube-apiserver.service \
  /etc/systemd/system/kube-scheduler.service \
  /etc/systemd/system/kube-controller-manager.service; do
  if [ -e "$d" ]; then
    echo "    FAIL: baqi hai: $d"; fail=1
  else
    ok "nahi hai: $d"
  fi
done
# etcd user
if id etcd >/dev/null 2>&1; then
  echo "    FAIL: etcd user abhi bhi hai"; fail=1
else
  ok "etcd user nahi hai"
fi
# ETCDCTL lines
if grep -q '^export ETCDCTL_' "$HOME/.bashrc" "$HOME/.profile" 2>/dev/null; then
  echo "    FAIL: ETCDCTL lines abhi bhi .bashrc/.profile mein hain"; fail=1
else
  ok "ETCDCTL lines nahi hain"
fi
# Ports
for port in 2379 6443 10259 10257; do
  if ss -tln 2>/dev/null | grep -q ":${port} " || sudo ss -tln 2>/dev/null | grep -q ":${port} "; then
    echo "    FAIL: port ${port} abhi bhi sun raha hai"; fail=1
  else
    ok "port ${port} band hai"
  fi
done

if [ "$fail" -eq 0 ]; then
  echo
  echo "CLEAN: Chapter 3 poori tarah hat gaya — VM saaf hai, dobara perform kar sakte ho."
  exit 0
else
  echo
  echo "NOT CLEAN: upar wali FAIL lines dekho — kuch baqi reh gaya hai."
  exit 1
fi
