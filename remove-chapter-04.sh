#!/bin/bash
# remove-chapter-04.sh — Chapter 4 (Module 4: TLS bootstrapping + Flannel + kube-proxy + CoreDNS) ko poori tarah hatana
#
# Ye script Chapter 4 mein install / badli hui HAR cheez hata deta hai, taake
# VM wapas Chapter 3 + Chapter 2 wali state mein aa jaye aur Chapter 4 dobara
# zero se perform kiya ja sake.
#
# Hatata hai:
#   - Services aur unit files: flanneld, kube-proxy (dono workers par),
#     coredns (control-plane par)
#   - Binaries: /usr/local/bin/flanneld, kube-proxy, coredns;
#     CNI plugin /opt/cni/bin/flannel
#   - Configs: /etc/flannel/net-conf.json, /etc/cni/net.d/10-flannel.conflist,
#     10-bridge.conf, 99-loopback.conf, /etc/coredns, /run/flannel/subnet.env
#   - Kubeconfigs: /etc/kubernetes/flannel.conf, kube-proxy.conf, coredns.conf
#   - Control-plane par: coredns system user, Chapter 4 wale certs
#     (flannel, kube-proxy, coredns, apiserver-kubelet-client), aur
#     kube-apiserver unit file Chapter 3 wali (Lesson 06 §6.5) version par
#     wapas (Lesson 09 wale 3 flags hat jate hain)
#   - Workers par: kubelet wapas Chapter 2 wali state par — unit file,
#     70-authnz.conf (anonymous auth), 99-dns.conf hatana, bootstrap kubeconfig
#     + kubelet.conf + bootstrap client certs hatana, static Pod manifest
#     wapas banana, worker wala kubectl hatana, /etc/hosts se control-plane
#     line hatana
#   - Network: flannel.1 + cni0 interfaces aur Pod-subnet routes hatana
#   - Downloads: $HOME mein flannel / kube-proxy / coredns tarballs aur binaries
#   - Kernel module config: /etc/modules-load.d/br_netfilter.conf
#
# NAHI hatata (ye Chapter 2 / Chapter 3 ka hai, rehta hai):
#   - containerd, kubelet, etcd, kube-apiserver, kube-scheduler,
#     controller-manager, aur un ke unit files / binaries / configs
#   - /etc/cni/net.d/nerdctl-bridge.conflist (Chapter 2), jq, curl, openssl
#   - etcd ka data (/var/lib/etcd) — cluster state rehti hai; usay hatane ke
#     liye remove-chapter-03.sh hai. Isi liye bootstrap token Secret aur RBAC
#     bindings (etcd mein) bhi rehte hain — dobara apply karne par woh
#     idempotent hain ("unchanged" aaye ga), dobara join mein rukawat nahi.
#
# Script khud pehchanta hai ke ye control-plane machine hai ya worker:
# etcd service ho to control-plane wale steps, na ho to worker wale steps.
#
# Chalane ka tareeqa (har VM par, script ko wahan copy karke):
#   bash remove-chapter-04.sh
#
# Script idempotent hai — dobara chalane par bhi error nahi de ga.
# End mein verification karta hai: kuch baqi reh gaya to FAIL bataye ga aur
# exit code 1 de ga.

set -u

fail=0
say() { echo "==> $*"; }
ok()  { echo "    OK: $*"; }
warn(){ echo "    NOTE: $*"; }

# Control-plane hai ya worker? etcd service se pehchano.
IS_CP=0
if systemctl list-unit-files 2>/dev/null | grep -q "^etcd.service"; then
  IS_CP=1
  say "Machine pehchani: CONTROL-PLANE (etcd service hai)"
else
  say "Machine pehchani: WORKER (etcd service nahi hai)"
fi

say "0. Chapter 4 wale demo workloads hatana (sirf control-plane par, agar kubectl chalta ho)"
if [ "$IS_CP" -eq 1 ] && kubectl cluster-info >/dev/null 2>&1; then
  kubectl delete deployment podinfo 2>/dev/null || warn "Deployment podinfo pehle se nahi tha"
  kubectl delete service podinfo 2>/dev/null || warn "Service podinfo pehle se nahi thi"
  kubectl delete pod podinfo-worker-1 podinfo-worker-2 client-worker-1 2>/dev/null || warn "test Pods pehle se nahi the"
  kubectl delete node $(kubectl get nodes -o jsonpath='{.items[*].metadata.name}') 2>/dev/null || warn "worker Nodes kubectl se delete nahi hue (theek hai — kubelet band hote hi woh NotReady ho jayen ge)"
else
  warn "kubectl nahi chalta yahan — cluster objects haath se hatane honge (ya remove-chapter-03.sh se etcd data hate ga)"
fi

say "1. Services stop + disable karna"
sudo systemctl stop flanneld kube-proxy coredns 2>/dev/null || warn "services pehle se band thin"
sudo systemctl disable flanneld kube-proxy coredns 2>/dev/null || true
sudo systemctl daemon-reload

say "2. Bachay hue processes maarna (agar stop ke baad bhi zinda hon)"
sudo pkill -f '/usr/local/bin/flanneld' 2>/dev/null || true
sudo pkill -f '/usr/local/bin/kube-proxy' 2>/dev/null || true
sudo pkill -f '/usr/local/bin/coredns' 2>/dev/null || true
sleep 2

say "3. Unit files hatana"
sudo rm -f /etc/systemd/system/flanneld.service \
  /etc/systemd/system/kube-proxy.service \
  /etc/systemd/system/coredns.service
sudo systemctl daemon-reload
sudo systemctl reset-failed flanneld kube-proxy coredns 2>/dev/null || true

say "4. Binaries hatana"
sudo rm -f /usr/local/bin/flanneld /usr/local/bin/kube-proxy /usr/local/bin/coredns \
  /opt/cni/bin/flannel

say "5. Network interfaces hatana (flannel.1 / cni0) aur Pod routes saaf karna"
sudo ip link del flannel.1 2>/dev/null || warn "flannel.1 pehle se nahi tha"
sudo ip link del cni0 2>/dev/null || warn "cni0 pehle se nahi tha (Chapter 2 ka bridge ho sakta hai — dobara ban jaye ga)"
# Pod-subnet routes jo Flannel ne banaye the (agar reh gaye hon)
sudo ip route del 10.244.0.0/16 2>/dev/null || true
for r in 10.244.0.0/24 10.244.1.0/24 10.244.2.0/24; do
  sudo ip route del "$r" 2>/dev/null || true
done

say "6. Configs aur dirs hatana (Flannel / kube-proxy / CoreDNS)"
sudo rm -rf /etc/flannel /etc/coredns /run/flannel
sudo rm -f /etc/cni/net.d/10-flannel.conflist \
  /etc/cni/net.d/10-bridge.conf \
  /etc/cni/net.d/99-loopback.conf
sudo rm -f /etc/kubernetes/flannel.conf \
  /etc/kubernetes/kube-proxy.conf \
  /etc/kubernetes/coredns.conf
sudo rm -rf /etc/kubernetes/kube-proxy
sudo rm -f /etc/modules-load.d/br_netfilter.conf
# br_netfilter / vxlan modules unload karne ki koshish (na ho to koi baat nahi)
sudo modprobe -r br_netfilter 2>/dev/null || true
sudo modprobe -r vxlan 2>/dev/null || true

if [ "$IS_CP" -eq 1 ]; then
  say "7. Control-plane: coredns user, Chapter 4 wale certs hatana"
  sudo deluser coredns 2>/dev/null || warn "coredns user pehle se nahi tha (theek hai)"
  sudo delgroup coredns 2>/dev/null || true
  sudo rm -f /etc/kubernetes/pki/flannel.crt /etc/kubernetes/pki/flannel.key /etc/kubernetes/pki/flannel.csr \
    /etc/kubernetes/pki/kube-proxy.crt /etc/kubernetes/pki/kube-proxy.key /etc/kubernetes/pki/kube-proxy.csr \
    /etc/kubernetes/pki/coredns.crt /etc/kubernetes/pki/coredns.key /etc/kubernetes/pki/coredns.csr \
    /etc/kubernetes/pki/apiserver-kubelet-client.crt /etc/kubernetes/pki/apiserver-kubelet-client.key /etc/kubernetes/pki/apiserver-kubelet-client.csr

  say "8. Control-plane: kube-apiserver unit wapas Chapter 3 (§6.5) version par"
  sudo tee /etc/systemd/system/kube-apiserver.service > /dev/null <<'EOF'
[Unit]
Description=Kubernetes API Server
Documentation=https://kubernetes.io
After=etcd.service
Requires=etcd.service

[Service]
Type=notify

ExecStart=/usr/local/bin/kube-apiserver \
    --service-cluster-ip-range=10.96.0.0/12 \
    --service-account-issuer=https://kubernetes.default.svc.cluster.local \
    --service-account-key-file=/etc/kubernetes/pki/sa.pub \
    --service-account-signing-key-file=/etc/kubernetes/pki/sa.key \
    --etcd-cafile=/etc/etcd/pki/ca.crt \
    --etcd-certfile=/etc/etcd/pki/client.crt \
    --etcd-keyfile=/etc/etcd/pki/client.key \
    --etcd-servers=https://127.0.0.1:2379 \
    --anonymous-auth=false \
    --token-auth-file=/etc/kubernetes/tokens.csv \
    --authorization-mode=Node,RBAC \
    --tls-cert-file=/etc/kubernetes/pki/apiserver.crt \
    --tls-private-key-file=/etc/kubernetes/pki/apiserver.key \
    --client-ca-file=/etc/kubernetes/pki/ca.crt

EnvironmentFile=-/etc/default/%p

Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
  sudo systemctl daemon-reload
  # Apiserver restart karo taake Lesson 09 wale flags hat jayen (sirf agar chal raha ho)
  if sudo systemctl is-active --quiet kube-apiserver; then
    sudo systemctl restart kube-apiserver
    sleep 3
    sudo systemctl is-active kube-apiserver || warn "kube-apiserver restart ke baad active nahi hai — status check karo"
  fi
else
  say "7. Worker: kubelet wapas Chapter 2 wali state par"
  # Unit file — Chapter 2 wali (sirf --config-dir, koi bootstrap flags nahi)
  sudo tee /etc/systemd/system/kubelet.service > /dev/null <<'EOF'
[Unit]
Description=Kubernetes Kubelet
Documentation=https://kubernetes.io
After=containerd.service
Requires=containerd.service

[Service]
Type=notify

ExecStart=/usr/local/bin/kubelet --config-dir=/var/lib/kubelet/config.d/

ExecStartPre=-/bin/mkdir -p /var/lib/kubelet/config.d/

Restart=on-failure
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF
  # 70-authnz.conf — Chapter 2 wali (anonymous auth, x509 nahi)
  sudo tee /var/lib/kubelet/config.d/70-authnz.conf > /dev/null <<'EOF'
apiVersion: kubelet.config.k8s.io/v1beta1
kind: KubeletConfiguration

authentication:
  anonymous:
    enabled: true
  webhook:
    enabled: false

authorization:
  mode: AlwaysAllow
EOF
  # Chapter 4 wali kubelet cheezein hatana
  sudo rm -f /var/lib/kubelet/config.d/99-dns.conf \
    /etc/kubernetes/bootstrap-kubelet.conf \
    /etc/kubernetes/kubelet.conf
  sudo rm -f /var/lib/kubelet/pki/kubelet-client-*.pem \
    /var/lib/kubelet/pki/kubelet-client-current.pem
  sudo rm -rf /etc/kubernetes/pki
  # Static Pod manifest wapas banana (Chapter 2 §4.4 wala — Lesson 09 mein hataya tha)
  sudo mkdir -p /etc/kubernetes/manifests
  sudo tee /etc/kubernetes/manifests/podinfo.yaml > /dev/null <<'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: podinfo
spec:
  hostNetwork: true
  containers:
    - name: podinfo
      image: ghcr.io/stefanprodan/podinfo:latest
      ports:
        - containerPort: 9898
EOF
  # Worker wala kubectl hatana (Chapter 4 §9.5 mein install hua tha)
  sudo rm -f /usr/local/bin/kubectl "$HOME/kubectl"
  # /etc/hosts se control-plane line hatana (Chapter 4 §9.5 mein add hui thi)
  sudo sed -i '/[[:space:]]control-plane$/d' /etc/hosts
  sudo systemctl daemon-reload
  # Kubelet restart karo taake Chapter 2 wali config lag jaye (sirf agar chal raha ho)
  if sudo systemctl is-active --quiet kubelet; then
    sudo systemctl restart kubelet
    sleep 3
    sudo systemctl is-active kubelet || warn "kubelet restart ke baad active nahi hai — status check karo"
  fi

  say "8. Worker: coredns user (agar ghalti se bana ho to) hatana"
  sudo deluser coredns 2>/dev/null || true
  sudo delgroup coredns 2>/dev/null || true
fi

say "9. Download ki hui tarballs aur binaries hatana ($HOME)"
rm -rf "$HOME/flannel-v0.27.2-linux-amd64"
rm -f "$HOME/flannel-v0.27.2-linux-amd64.tar.gz" \
  "$HOME/cni-plugin-flannel-linux-amd64-v1.7.1-flannel2.tgz" \
  "$HOME/flanneld" "$HOME/flannel-amd64" \
  "$HOME/kube-proxy" \
  "$HOME/coredns_1.12.2_linux_amd64.tgz" "$HOME/coredns" \
  "$HOME/flannel.conf" "$HOME/kube-proxy.conf"
# flannel tarball se README.md / LICENSE bhi $HOME mein aate hain — sirf tab
# hatao jab woh waqai flannel ke hon (warna user ki apni files ko haath mat lagao)
if [ -f "$HOME/README.md" ] && grep -qi flannel "$HOME/README.md" 2>/dev/null; then
  rm -f "$HOME/README.md"
fi
if [ -f "$HOME/LICENSE" ] && head -1 "$HOME/LICENSE" 2>/dev/null | grep -qi "apache license"; then
  rm -f "$HOME/LICENSE"
fi

say "10. Verification — kuch baqi to nahi?"
# Services
for s in flanneld kube-proxy coredns; do
  if systemctl list-unit-files 2>/dev/null | grep -q "^${s}.service"; then
    echo "    FAIL: service baqi hai: ${s}.service"; fail=1
  else
    ok "service nahi hai: ${s}"
  fi
done
# Processes
for p in flanneld kube-proxy coredns; do
  if pgrep -f "/usr/local/bin/${p}" >/dev/null 2>&1; then
    echo "    FAIL: process abhi bhi chal raha hai: $p"; fail=1
  else
    ok "process nahi hai: $p"
  fi
done
# Binaries
for b in flanneld kube-proxy coredns; do
  if [ -x "/usr/local/bin/${b}" ]; then
    echo "    FAIL: binary baqi hai: /usr/local/bin/${b}"; fail=1
  else
    ok "binary nahi hai: ${b}"
  fi
done
if [ -e /opt/cni/bin/flannel ]; then
  echo "    FAIL: baqi hai: /opt/cni/bin/flannel"; fail=1
else
  ok "nahi hai: /opt/cni/bin/flannel"
fi
# Dirs / files
for d in /etc/flannel /etc/coredns /run/flannel \
  /etc/cni/net.d/10-flannel.conflist \
  /etc/cni/net.d/10-bridge.conf \
  /etc/cni/net.d/99-loopback.conf \
  /etc/kubernetes/flannel.conf \
  /etc/kubernetes/kube-proxy.conf \
  /etc/kubernetes/coredns.conf \
  /etc/kubernetes/kube-proxy \
  /etc/systemd/system/flanneld.service \
  /etc/systemd/system/kube-proxy.service \
  /etc/systemd/system/coredns.service \
  /etc/modules-load.d/br_netfilter.conf; do
  if [ -e "$d" ]; then
    echo "    FAIL: baqi hai: $d"; fail=1
  else
    ok "nahi hai: $d"
  fi
done
# Network interfaces
for iface in flannel.1 cni0; do
  if ip link show "$iface" >/dev/null 2>&1; then
    echo "    FAIL: interface baqi hai: $iface"; fail=1
  else
    ok "interface nahi hai: $iface"
  fi
done
# Pod-network routes (Flannel wali)
if ip route show 2>/dev/null | grep -q "dev flannel.1"; then
  echo "    FAIL: flannel.1 wali routes abhi bhi hain"; fail=1
else
  ok "koi flannel.1 route nahi hai"
fi
# coredns user
if id coredns >/dev/null 2>&1; then
  echo "    FAIL: coredns user abhi bhi hai"; fail=1
else
  ok "coredns user nahi hai"
fi
# Ports: VXLAN 8472/udp aur kube-proxy healthz 10256
if ss -uln 2>/dev/null | grep -q ":8472 " || sudo ss -uln 2>/dev/null | grep -q ":8472 "; then
  echo "    FAIL: VXLAN port 8472 abhi bhi sun raha hai"; fail=1
else
  ok "VXLAN port 8472 band hai"
fi
if ss -tln 2>/dev/null | grep -q ":10256 " || sudo ss -tln 2>/dev/null | grep -q ":10256 "; then
  echo "    FAIL: kube-proxy healthz port 10256 abhi bhi sun raha hai"; fail=1
else
  ok "kube-proxy port 10256 band hai"
fi
# Control-plane extra checks
if [ "$IS_CP" -eq 1 ]; then
  for f in /etc/kubernetes/pki/flannel.crt /etc/kubernetes/pki/kube-proxy.crt \
    /etc/kubernetes/pki/coredns.crt /etc/kubernetes/pki/apiserver-kubelet-client.crt; do
    if [ -e "$f" ]; then
      echo "    FAIL: baqi hai: $f"; fail=1
    else
      ok "nahi hai: $f"
    fi
  done
  if grep -q "kubelet-client-certificate" /etc/systemd/system/kube-apiserver.service 2>/dev/null; then
    echo "    FAIL: apiserver unit mein abhi bhi kubelet-client flags hain"; fail=1
  else
    ok "apiserver unit Chapter 3 version par hai"
  fi
  if grep -q "enable-bootstrap-token-auth" /etc/systemd/system/kube-apiserver.service 2>/dev/null; then
    echo "    FAIL: apiserver unit mein abhi bhi bootstrap flag hai"; fail=1
  else
    ok "apiserver unit mein bootstrap flag nahi hai"
  fi
else
  # Worker extra checks
  for f in /var/lib/kubelet/config.d/99-dns.conf \
    /etc/kubernetes/bootstrap-kubelet.conf \
    /etc/kubernetes/kubelet.conf; do
    if [ -e "$f" ]; then
      echo "    FAIL: baqi hai: $f"; fail=1
    else
      ok "nahi hai: $f"
    fi
  done
  if grep -q "bootstrap-kubeconfig" /etc/systemd/system/kubelet.service 2>/dev/null; then
    echo "    FAIL: kubelet unit mein abhi bhi bootstrap flag hai"; fail=1
  else
    ok "kubelet unit Chapter 2 version par hai"
  fi
  if grep -q "x509" /var/lib/kubelet/config.d/70-authnz.conf 2>/dev/null; then
    echo "    FAIL: 70-authnz.conf mein abhi bhi x509 hai"; fail=1
  else
    ok "70-authnz.conf Chapter 2 version par hai (anonymous)"
  fi
  if grep -q "[[:space:]]control-plane$" /etc/hosts 2>/dev/null; then
    echo "    FAIL: /etc/hosts mein control-plane line abhi bhi hai"; fail=1
  else
    ok "/etc/hosts mein control-plane line nahi hai"
  fi
  if [ -e /etc/kubernetes/manifests/podinfo.yaml ]; then
    ok "static Pod manifest wapas hai: /etc/kubernetes/manifests/podinfo.yaml"
  else
    echo "    FAIL: static Pod manifest wapas nahi bana"; fail=1
  fi
fi

if [ "$fail" -eq 0 ]; then
  echo
  echo "CLEAN: Chapter 4 poori tarah hat gaya — VM Chapter 3 + Chapter 2 wali state mein hai, dobara perform kar sakte ho."
  exit 0
else
  echo
  echo "NOT CLEAN: upar wali FAIL lines dekho — kuch baqi reh gaya hai."
  exit 1
fi
