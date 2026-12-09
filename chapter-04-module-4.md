# Chapter 4 — Module 4: Cluster (Lessons 09–13)

## Kubernetes Andar Se — Very Hard Way (Phase 1)

> Worker node cluster mein join hota hai, Flannel network banata hai, kube-proxy Service ko real banata hai, CoreDNS naam deta hai — aur end mein poora cluster khara hota hai. Pehle FAIL dikhao, phir fix karo.

## Verification status — imaandari se

**Chapter 2 se link:** worker node tayyar hai (containerd 2.2.1 + kubelet v1.34.0, static Pod chal raha hai). **Chapter 3 se link:** control plane tayyar hai (etcd v3.6.4, kube-apiserver, kube-scheduler, kube-controller-manager — chaaron systemd services, `kubectl` client-cert se chalta hai). Ab hum dono ko jor kar **cluster** banate hain.

**Is chapter ka content Script 02 (Lesson 09) aur Script 03 (Lessons 10–13) se liya gaya hai.** Lessons 09–13 ka flow end-to-end perform NAHI hua — tum perform karne wale pehle shakhs ho. Is liye chapter mein **8 VERIFY boxes** hain — wahan jo cheez script mein confirm nahi thi, us ko andaze se NAHI likha, flag kar diya hai. Perform karte waqt wahan output check karke batana, main fix kar dun ga. **Update 2026-11-25:** 8 ke 8 VERIFY boxes AWS 3-VM test mein resolve ho gaye (flanneld/kube-proxy/coredns unit files verbatim, kube-proxy config mein `clientConnection.kubeconfig` zaroori, manual bridge JSON, control-plane IP, kubelet DNS file `99-dns.conf`) — chapter mein CONFIRMED ke sath likhe hain. **Update 2026-11-27 (v1.1):** §9.6 mein note add kiya — `kubectl get nodes` mein sirf 2 workers kyun aate hain (master par kubelet nahi hai, by design).

**Lab:** 3 machines — 1 control-plane + 2 workers (worker-1, worker-2). Tumhari apni Proxmox/AWS VM. Viewer WSL / kisi bhi OS par Linux VMs par repeat kare.

**Standing rule:** unit files ka content inline do, download URL nahi (Chapter 3 mein PDF se copy ki hui URL ka hyphen kha gaya tha aur etcd.service 404 hua tha). Is chapter ki 3 unit files (flanneld, kube-proxy, coredns) ka exact content script mein nahi tha — is liye un ke liye download URL bhi nahi di thi. **Update 2026-11-25:** teeno unit files lesson pages se verbatim fetch karke chapter mein CONFIRMED ke sath likh di hain (flanneld.service 729B, kube-proxy.service 265B, coredns.service 483B) — video mein URL mat dikhao, content inline use karo.

### Machine map — kaunsi machine kya karti hai

> **Machine map — 3 VMs**
>
> Is chapter mein 3 machines hain — **1 control plane + 2 workers**. Har step ke upar likha hai ke woh kis machine par chalta hai:
>
> - **[CONTROL PLANE]** — control-plane machine: etcd, kube-apiserver, kube-scheduler, kube-controller-manager, CoreDNS. `kubectl` yahin se chalta hai (client cert yahin hai).
> - **[WORKER-1]** — pehla worker: containerd, kubelet, flanneld, kube-proxy.
> - **[WORKER-2]** — doosra worker: wahi jo worker-1 par hai.
> - **[DONO WORKERS]** — jab dono workers par bilkul wahi commands chalani hon, to ek dafa likha hai — dono par chalao.
>
> **Naye lab ki example IPs (2026-11-27):** control plane — public `16.171.19.69`, private `172.31.44.204`; worker-1 — public `56.228.22.229`, private `172.31.47.138`; worker-2 — public `51.20.41.92`, private `172.31.46.135`. Cluster ke andar (apiserver, Flannel, CoreDNS, kubelet) hamesha **private IP** use hota hai — public IP sirf tumhare SSH ke liye hai. Tumhare lab ki IPs alag hon to wahi likho — har jagah bataya hai ke value kahan se leni hai (`hostname -I`).
>
> **Terminal ka rule:** har step se pehle dekho ke tum kis machine ki terminal mein ho. Ghalat machine par command chalane se ya to "file not found" aaye ga, ya cheez ghalat jagah ban jaye gi.

## Version table (locked)

| Component | Version |
| --- | --- |
| Kubernetes (kubelet, kube-apiserver, kube-scheduler, kube-controller-manager, kube-proxy, kubectl) | v1.34.0 |
| containerd | 2.2.1 |
| runc (OCI runtime) | v1.4.0 |
| nerdctl | 2.2.1 |
| CNI plugins | v1.9.0 |
| etcd / etcdctl / etcdutl | v3.6.4 |
| Flannel (flanneld) | v0.27.2 |
| Flannel CNI plugin | v1.7.1-flannel2 |
| CoreDNS | 1.12.2 |
| crictl | v1.34.0 |
| kubeletctl | v1.13 |
| auger (etcd data dekhne ke liye, Lesson 06) | 1.0.3 |

## Module 4 — poora map ek nazar mein

Ab tak worker alag tha, control plane alag tha. Module 4 mein dono jurte hain — aur network, Service routing aur DNS ke saath ye **cluster** ban jata hai, alag machines ka jhund nahi.

![Poora cluster — Phase 1 complete](diagrams/chapter-04-05-full-cluster.svg)

*Diagram 5 — Poora cluster. Control plane upar, workers neeche, Flannel VXLAN se jure hue. Sab systemd services hain — control plane koi Pod mein nahi.*

---

## LESSON 09 — Joining Nodes to the Cluster (Module 4 — pehla cluster)

### Overview

Ab tak worker node alag tha, control plane alag tha. Is lesson mein dono ko jor kar **functioning cluster** banate hain. Functioning ka matlab hai: cluster workload chala sakta hai. Networking abhi baaki hai, woh Lesson 10 mein aaye ga.

### Objectives

- "Join" karne ka matlab samajhna.
- Control plane ko configure karna ke worker nodes ko accept aur authenticate kare.
- **TLS bootstrapping** se worker node ko securely register karna.
- Node registration aur certificate approval ko observe karna.
- Worker par workload deploy karke dekhna.

### 9.1 Forming a cluster — trust problem kya hai?

- Worker node ko control plane par bharosa karna hai, aur control plane ko worker par. Dono ek doosre ko pehle se nahi jante.
- Control plane components (scheduler, controller-manager) ke certs hum ne haath se banaye aur usi machine par rakhe — woh scale nahi karta. Socho 100 nodes hon to har ek ka cert haath se banao ge?
- **TLS bootstrapping** is ka hal hai: kubelet ek temporary, low-privilege token se apiserver se ek proper client certificate maangta hai. Certificate approve aur issue ho jaye to kubelet usi se baat karta hai.

> **Samjhao — kyun zaroori hai:** Manual cert distribution seekhne ke liye theek tha (Chapter 3), lekin cluster ka matlab hi hai ke nodes aate-jate rahen. Bootstrap woh mechanism hai jo kubeadm bhi use karta hai — token do, baaki cluster khud kar le. Yehi farq hai "ek machine par components" aur "ek cluster" mein.

### 9.2 Control plane tayyar karo — 3 cheezein chahiye

**Machine: [CONTROL PLANE]** — is section ke saare steps control-plane machine par hain (PKI aur apiserver unit file wahin hain).

1. Apiserver ko kubelet se baat karne ke liye **client certificate**.
2. Naye kubelet ke liye **bootstrap token authentication**.
3. Bootstrap token ke liye **RBAC rules** taake woh certificate maang sake.

Apiserver-kubelet-client cert banao — `CN=kube-apiserver-kubelet-client/O=system:masters`:

**[CONTROL PLANE]** — ye command apiserver ke liye kubelet-client certificate banata hai (key + CSR + CA se sign), taake apiserver kubelet se baat kar sake (`kubectl logs`/`exec` isi channel se jate hain):

```bash
(
cd /etc/kubernetes/pki
sudo openssl genrsa -out apiserver-kubelet-client.key 2048
sudo openssl req -new -key apiserver-kubelet-client.key -out apiserver-kubelet-client.csr -subj "/CN=kube-apiserver-kubelet-client/O=system:masters"
sudo openssl x509 -req -in apiserver-kubelet-client.csr -out apiserver-kubelet-client.crt \
  -CA ca.crt -CAkey ca.key \
  -days 365
)
```

Apiserver ki unit file update karo — 3 naye flags add hote hain:

**[CONTROL PLANE]** — ye 3 flags naye hain (baaki sab purane hi rehte hain):

```
--kubelet-client-certificate=/etc/kubernetes/pki/apiserver-kubelet-client.crt
--kubelet-client-key=/etc/kubernetes/pki/apiserver-kubelet-client.key
--enable-bootstrap-token-auth=true
```

Ye flags kahan jate hain? Unit file `/etc/systemd/system/kube-apiserver.service` ki `ExecStart` line mein. Poori file dobara likho — Chapter 3 (§6.5) wali file hi hai, sirf aakhri 3 flags naye hain:

**[CONTROL PLANE]** — ye command poori apiserver unit file dobara likhta hai (purane flags + 3 naye), taake systemd ko nayi config mile:

```bash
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
    --client-ca-file=/etc/kubernetes/pki/ca.crt \
    --kubelet-client-certificate=/etc/kubernetes/pki/apiserver-kubelet-client.crt \
    --kubelet-client-key=/etc/kubernetes/pki/apiserver-kubelet-client.key \
    --enable-bootstrap-token-auth=true

EnvironmentFile=-/etc/default/%p

Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
```

Phir apiserver restart karo aur check karo:

**[CONTROL PLANE]** — ye commands systemd ko nayi unit file parhate hain, apiserver restart karte hain, aur check karte hain ke woh `:6443` par jawab de raha hai:

```bash
sudo systemctl daemon-reload
sudo systemctl restart kube-apiserver
kubectl cluster-info
```

> **Samjhao — mutual authentication:** Apiserver ko kubelet se baat karne ke liye bhi client cert chahiye, warna woh channel insecure hota. Dono taraf se authentication hai — kubelet apiserver ko CA se pehchanta hai, apiserver kubelet ko client cert se. Isi ko mutual TLS kehte hain. `kubectl logs` aur `kubectl exec` isi channel se jate hain — is liye ye cert Lesson 09 mein, pehle nahi, aaya.

### 9.3 Bootstrap token banao

**Machine: [CONTROL PLANE]** — token Secret `kubectl` se banta hai, aur kubectl client cert ke sath control-plane par hai.

Token ka format hai `[token-id].[token-secret]`, masalan `abcdef.0123456789abcdef`. Ye `kube-system` namespace mein ek Secret ki tarah store hota hai, special type ke sath:

**[CONTROL PLANE]** — ye command bootstrap token ko `kube-system` namespace mein Secret ki tarah save karta hai, taake kubelet baad mein is token se authenticate kar sake:

```bash
kubectl apply -f - <<EOF
apiVersion: v1
kind: Secret
metadata:
  name: bootstrap-token-abcdef
  namespace: kube-system
type: bootstrap.kubernetes.io/token
stringData:
  token-id: abcdef
  token-secret: 0123456789abcdef
  usage-bootstrap-authentication: "true"
  description: "Bootstrap token for kubelets to authenticate to the API server"
EOF
```

> **Production note bolna zaroori hai:** Production mein bootstrap tokens short-lived hone chahiye, regularly rotate hone chahiye, aur har kubelet ke liye unique hone chahiye. kubeadm har join ke liye unique, expiring token banata hai. Is course mein hum seekhne ke liye fixed token use kar rahe hain.

> **Samjhao — token kya hai aur kya nahi:** Ye token sirf pehli mulaqat ke liye hai — ek temporary pehchan. Is se kubelet sirf ek kaam kar sakta hai: certificate maangna. Is se woh Pods nahi bana sakta, Secrets nahi parh sakta, kuch aur nahi kar sakta. Asli identity certificate milne ke baad banti hai. Token ka kaam khatam, phir cert kaam karta hai.

### 9.4 RBAC — 3 ClusterRoleBindings

**Machine: [CONTROL PLANE]** — teeno bindings `kubectl` se banti hain, control-plane par.

Bootstrap token kubelet ko `system:bootstrappers` group ka member banata hai. By default is group ko kuch karne ki permission nahi hai. Is liye 3 bindings chahiye:

**1. kubelet-bootstrap** — CSR banana ki permission:

**[CONTROL PLANE]** — ye command pehli binding banata hai, jo `system:bootstrappers` group ko CSR banane ki permission deti hai:

```bash
kubectl apply -f - <<EOF
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata:
  name: kubelet-bootstrap
subjects:
  - kind: Group
    name: system:bootstrappers
    apiGroup: rbac.authorization.k8s.io
roleRef:
  kind: ClusterRole
  name: system:node-bootstrapper
  apiGroup: rbac.authorization.k8s.io
EOF
```

**2. node-autoapprove-bootstrap** — pehle node cert ko auto-approve karna:

**[CONTROL PLANE]** — ye command doosri binding banata hai, jo pehle node certificate ko auto-approve karne ki permission deti hai:

```bash
kubectl apply -f - <<EOF
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata:
  name: node-autoapprove-bootstrap
subjects:
  - kind: Group
    name: system:bootstrappers
    apiGroup: rbac.authorization.k8s.io
roleRef:
  kind: ClusterRole
  name: system:certificates.k8s.io:certificatesigningrequests:nodeclient
  apiGroup: rbac.authorization.k8s.io
EOF
```

**3. node-autoapprove-certificate-rotation** — cert expire hone ke baad renewal auto-approve karna:

**[CONTROL PLANE]** — ye command teesri binding banata hai, jo certificate renewal (rotation) ko auto-approve karne ki permission deti hai:

```bash
kubectl apply -f - <<EOF
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata:
  name: node-autoapprove-certificate-rotation
subjects:
  - kind: Group
    name: system:nodes
    apiGroup: rbac.authorization.k8s.io
roleRef:
  kind: ClusterRole
  name: system:certificates.k8s.io:certificatesigningrequests:selfnodeclient
  apiGroup: rbac.authorization.k8s.io
EOF
```

> **Samjhao — teesri binding kyun zaroori hai:** Certificates expire hote hain. Agar rotation auto-approve na ho to node cert expire hone ke baad authenticate nahi kar paye ga. Pehle 2 bindings initial bootstrap ke liye hain, teesri us ke baad ke liye hai. Bootstrap ke baad kubelet ki identity `system:node:<name>` ban jati hai, group `system:nodes` — is liye teesri binding `system:nodes` group par hai, `system:bootstrappers` par nahi.

> **Samjhao — ye 3 bindings kya nahi deti:** In mein se koi bhi kubelet ko Pods banane, Secrets parhne ya Nodes ko edit karne ki permission nahi deti. Sirf CSR banana aur apna cert renew karna. Yehi least privilege hai — har binding ka scope itna hi jitna kaam hai. RBAC ka asal matlab yehi hai.

### 9.5 Worker node tayyar karo — sirf CA copy karo

**Machine: [WORKER-1] + [CONTROL PLANE]** — is section mein worker-1 join hota hai: fake node delete control-plane par hai, kubectl install worker-1 par hai; CA copy, auth config, bootstrap kubeconfig aur kubelet flags sab **[WORKER-1]** par hain.

> **Pehle — Chapter 3 ka fake node hata do (control-plane par)**
>
> Join se pehle fake node delete karo, warna do masle honge:
>
> **[CONTROL PLANE]** — ye command Chapter 3 wala fake node `worker-01` delete karta hai, taake us ka Pod CIDR (`10.244.0.0/24`) asli worker-1 ko mile:
>
> ```bash
> kubectl delete node worker-01
> ```
>
> **Kyun:** (1) Fake node ne controller-manager se Pod CIDR `10.244.0.0/24` pehle hi le liya hai — asli worker-1 ko phir `10.244.2.0/24` mile ga, chapter ke `10.244.0.0/24` ki jagah (AWS test 2026-11-25 mein yehi hua). Delete karne se worker-1 ko `10.244.0.0/24` aur worker-2 ko `10.244.1.0/24` mile ga, jaisa chapter mein likha hai. (2) Fake node ke Pods (Chapter 3 wale) us par Pending atke rehte hain — un ka chapter khatam ho chuka hai.

> **Worker par kubectl install karo — pehle se nahi hai**
>
> Chapter 3 mein kubectl sirf control-plane par install hua tha (§6.4). Neeche bootstrap kubeconfig ke commands `kubectl config` use karte hain, is liye worker par bhi install karo:
>
> **[WORKER-1]** — ye commands worker-1 par kubectl download karke install karte hain, taake neeche bootstrap kubeconfig ban sake:
>
> ```bash
> KUBE_VERSION=v1.34.0
> cd ~
> curl -fsSLO "https://dl.k8s.io/${KUBE_VERSION}/bin/linux/amd64/kubectl"
> sudo install -m 755 kubectl /usr/local/bin
> ```

Worker ko sirf cluster CA chahiye taake woh apiserver ki pehchan verify kar sake. **Yehi woh akela PKI material hai jo haath se copy karna hai.** Baaki sab (kubelet ka client cert aur key) bootstrap se automatically mile ga.

**[WORKER-1]** — ye commands pehle control-plane ka naam resolve karwate hain (`/etc/hosts` mein us ka private IP likh kar — naye lab ka example: `172.31.44.204`; apne lab ka IP control-plane par `hostname -I` se lo), phir CA certificate control-plane se worker-1 par copy karte hain:

```bash
echo "172.31.44.204 control-plane" | sudo tee -a /etc/hosts
sudo mkdir -p /etc/kubernetes/pki
sudo scp -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null control-plane:/etc/kubernetes/pki/ca.crt /etc/kubernetes/pki/ca.crt
```

> **Note — scp aur `control-plane` naam:** Upar wala scp is liye chalta hai ke lab mein worker se control-plane tak SSH key set hai. Agar tumhare lab mein worker ke paas control-plane ki key nahi hai, to CA apni machine se copy karo: pehle control-plane se apni machine par `scp`, phir apni machine se worker par `scp`. Aur `control-plane` hostname resolve hona chahiye — worker ki `/etc/hosts` mein control-plane machine ka private IP likho (masalan naye lab mein `172.31.44.204 control-plane` — apne lab ka IP control-plane par `hostname -I` se lo), ya bootstrap kubeconfig mein hostname ki jagah control-plane ka asli private IP likho (naye lab mein `--server=https://172.31.44.204:6443`).

> **Note:** `control-plane` yahan control-plane machine ka hostname hai. Apne lab mein hostname ya IP ke hisab se likho — `scp ubuntu@<control-plane-IP>:/etc/kubernetes/pki/ca.crt /etc/kubernetes/pki/ca.crt` bhi chalega.

kubelet API ke liye TLS lagao — Lesson 04 mein anonymous tha, ab x509 hai. File:

- Path: `/var/lib/kubelet/config.d/70-authnz.conf` — **[WORKER-1]** par hai

**[WORKER-1]** — ye command kubelet ki auth config file banata hai (anonymous band, x509 client cert on), taake kubelet API par sirf wohi pooch sake jis ke paas cluster CA se sign hua cert hai:

```bash
sudo tee /var/lib/kubelet/config.d/70-authnz.conf > /dev/null <<'EOF'
apiVersion: kubelet.config.k8s.io/v1beta1
kind: KubeletConfiguration

authentication:
  anonymous:
    enabled: false
  webhook:
    enabled: false
  x509:
    clientCAFile: /etc/kubernetes/pki/ca.crt

authorization:
  mode: AlwaysAllow
EOF
```

> **Note:** Authentication ab x509 hai, lekin authorization abhi bhi AlwaysAllow hai is stage par. Ye bhi aage secure karna hai — Lesson 04 mein kubelet API anonymous thi (koi bhi `:10250` par pooch sakta tha), ab sirf wohi pooch sakta hai jis ke paas cluster CA se sign hua client cert hai. Authentication ka darwaza band hua, authorization ka abhi baaki hai.

### Bootstrap kubeconfig — step by step (yehi woh hissa hai jo confuse karta hai)

**Machine: [WORKER-1]** — ye file worker-1 par banti hai, control-plane par NAHI.

**Ye file kya hai:** `bootstrap-kubelet.conf` ek **temporary kubeconfig** hai — kubelet ki pehli mulaqat ke liye. Is mein koi certificate nahi hai, sirf ek **token** hai (§9.3 wala `abcdef.0123456789abcdef`).

**Kyun chahiye:** kubelet ke paas abhi apna client certificate nahi hai — wohi to maangna hai. Token se woh apiserver ko kehta hai "main naya node hun, mujhe certificate do" (CSR bhejta hai). Certificate milne ke baad kubelet apna asli kubeconfig `/etc/kubernetes/kubelet.conf` mein save kar leta hai, aur aage ki saari baat usi se hoti hai — bootstrap file ki zaroorat nahi rehti.

**Path:** `/etc/kubernetes/bootstrap-kubelet.conf` — **[WORKER-1]** par.

**Step 1 — cluster batana:** neeche wala command kubeconfig mein cluster (apiserver ka address + CA) set karta hai. `--server=https://control-plane:6443` mein `control-plane` hostname hai — upar `/etc/hosts` wali entry se resolve hota hai. Agar entry na ho to hostname ki jagah control-plane ka private IP likho (naye lab mein `https://172.31.44.204:6443`).

**Step 2 — verify karo ke file bani:** aakhri command file dikhata hai — andar `server: https://control-plane:6443` aur `token: abcdef.0123456789abcdef` nazar aana chahiye.

**[WORKER-1]** — ye commands bootstrap kubeconfig banate hain (cluster + token wali identity + context), taake kubelet pehli baar token se apiserver se connect karke certificate maang sake:

```bash
sudo kubectl config set-cluster default \
    --kubeconfig=/etc/kubernetes/bootstrap-kubelet.conf \
    --certificate-authority=/etc/kubernetes/pki/ca.crt \
    --embed-certs=true \
    --server=https://control-plane:6443
sudo kubectl config set-credentials default \
    --kubeconfig=/etc/kubernetes/bootstrap-kubelet.conf \
    --token=abcdef.0123456789abcdef
sudo kubectl config set-context default \
    --kubeconfig=/etc/kubernetes/bootstrap-kubelet.conf \
    --cluster=default \
    --user=default
sudo kubectl config use-context default \
    --kubeconfig=/etc/kubernetes/bootstrap-kubelet.conf
sudo cat /etc/kubernetes/bootstrap-kubelet.conf
```

kubelet ki unit file mein 2 flags add karo:

**[WORKER-1]** — neeche pehle wali line aur nayi line dikhayi hai, taake pata chale ke kya badalna hai. File: `/etc/systemd/system/kubelet.service` (worker-1 par; Chapter 2 §4.2 se aayi hai):

```
# PEHLE (abhi ye hai):
ExecStart=/usr/local/bin/kubelet --config-dir=/var/lib/kubelet/config.d/
# BAAD MEIN (ye banao — 2 flags end mein add):
ExecStart=/usr/local/bin/kubelet --config-dir=/var/lib/kubelet/config.d/ --bootstrap-kubeconfig=/etc/kubernetes/bootstrap-kubelet.conf --kubeconfig=/etc/kubernetes/kubelet.conf
```

**[WORKER-1]** — ye command sirf `ExecStart` line badalta hai (poori file dobara likhne ki zaroorat nahi), phir systemd ko nayi config parhata hai aur kubelet restart karta hai taake bootstrap shuru ho:

```bash
sudo sed -i 's|^ExecStart=/usr/local/bin/kubelet --config-dir=/var/lib/kubelet/config.d/|ExecStart=/usr/local/bin/kubelet --config-dir=/var/lib/kubelet/config.d/ --bootstrap-kubeconfig=/etc/kubernetes/bootstrap-kubelet.conf --kubeconfig=/etc/kubernetes/kubelet.conf|' /etc/systemd/system/kubelet.service
grep '^ExecStart' /etc/systemd/system/kubelet.service
sudo systemctl daemon-reload
sudo systemctl restart kubelet
```

> **Samjhao — 2 kubeconfig kyun:** `bootstrap-kubelet.conf` temporary hai — sirf pehli baar certificate maangne ke liye (token se). `--kubeconfig` woh file hai jahan kubelet signed certificate milne ke baad apna asli kubeconfig save kare ga. Pehli baar kubelet bootstrap file se CSR bhejta hai, cert milte hi asli file ban jati hai, aur aage ki saari baat usi se hoti hai. Agli baar restart par kubelet seedha asli kubeconfig use karta hai — bootstrap file ki zaroorat nahi rehti.

### 9.6 Join flow — 6 steps, yehi video ka climax hai

**Machine: [CONTROL PLANE] + [WORKER-1]** — neeche checks control-plane par hain (`kubectl` wahin hai); loopback config worker-1 par hai.

![TLS bootstrapping — 6 steps](diagrams/chapter-04-01-node-join.svg)

*Diagram 1 — TLS bootstrapping ke 6 steps. Token se shuru, certificate par khatam.*

1. kubelet bootstrap token se apiserver se connect karta hai.
2. Apni private key banata hai, aur **CertificateSigningRequest (CSR)** bhejta hai.
3. CSR controller (controller-manager ke andar) RBAC ke hisab se CSR ko **auto-approve** karta hai.
4. controller-manager cluster CA se certificate **sign** karta hai.
5. kubelet signed certificate leta hai, aur us ke sath naya kubeconfig save karta hai.
6. kubelet naye kubeconfig + certificate se aage ki saari baat karta hai.

Check karo:

**[CONTROL PLANE]** — ye commands dekhte hain ke node register hua ya nahi, aur CSR approve hua ya nahi:

```bash
kubectl wait --for=create node worker
kubectl get nodes
kubectl get csr
```

> **Note — node ka naam:** Node ka naam worker machine ka hostname hota hai. Hamare lab mein Lesson 09 wala worker **worker-1** hai (Lesson 10 se 2 workers hain) — commands mein `worker` ki jagah apna hostname likho, masalan `kubectl wait --for=create node worker-1`.

> **Note — `kubectl get nodes` mein sirf 2 nodes kyun (master kahan hai?)**
>
> Sirf wohi machines list mein aati hain jin par **kubelet** chalta hai — kubelet hi apne aap ko apiserver se register karwata hai. Master (control plane) par kubelet install hi nahi hai: is course ke design mein master par sirf control-plane components systemd services hain (etcd, kube-apiserver, kube-scheduler, kube-controller-manager). Is liye list mein **sirf 2 workers** aate hain — ye normal hai, koi ghalti nahi.
>
> Naye lab ka example: `ip-172-31-47-138` = worker-1, `ip-172-31-46-135` = worker-2. Apne lab mein kaunsa worker kaunsa hai, ye `kubectl get nodes -o wide` se IP dekh kar pata chale ga. Master wohi machine hai jis se tum `kubectl` chala rahe ho — check karo: `kubectl cluster-info` (control plane `https://127.0.0.1:6443` par chal raha hai).
>
> ROLES column mein `<none>` bhi normal hai — humne nodes ko koi role label nahi diya. Agar saaf dikhana chaaho to (sirf dikhane ke liye, cluster par koi farq nahi) — hostname apne lab ke likho:
>
> ```bash
> kubectl label node ip-172-31-47-138 node-role.kubernetes.io/worker=worker
> kubectl label node ip-172-31-46-135 node-role.kubernetes.io/worker=worker
> ```

**Expected:** CSR status `Approved,Issued` dikhe ga. Node dikhe ga, lekin **NotReady** hoga. Ye theek hai.

Kyun NotReady? Dekho:

**[CONTROL PLANE]** — ye command node ki detail dikhata hai, taake pata chale ke NotReady kyun hai:

```bash
kubectl describe node worker
```

**[CONTROL PLANE]** — aisa output aaye to matlab hai ke kubelet ke paas network config nahi hai (upar wali `describe` ka hissa):

```
container runtime network not ready: NetworkReady=false reason:NetworkPluginNotReady message:Network plugin returns error: cni plugin not initialized
```

> **Note — Node seedha Ready bhi aa sakta hai (AWS test 2026-11-25)**
>
> Upar wala NotReady sirf tab aata hai jab worker ki `/etc/cni/net.d/` folder khaali ho. Hamare lab mein worker Chapter 2 mein nerdctl chala chuka hai, is liye wahan `/etc/cni/net.d/nerdctl-bridge.conflist` pehle se para hai (bridge `nerdctl0`, subnet `10.4.0.0/24`) — kubelet us ko valid CNI config samajh kar seedha `NetworkReady=true` report karta hai, aur Node foran **Ready** ho jata hai. Dono workers AWS test mein CSR `Approved,Issued` ke sath seedha Ready aaye — loopback file ki zaroorat hi nahi pari. Agar tumhara Node seedha Ready aaye to ye step skip karo — loopback sirf us soorat mein lagao jab `kubectl describe node` mein upar wala `NetworkPluginNotReady` dikhe.

> **Samjhao — NotReady ka matlab:** kubelet ke paas network config nahi hai. Node register ho gaya, cert mil gaya, kubelet apiserver se baat kar raha hai — lekin kubelet kehta hai "main Pod ka network nahi bana sakta". Is ka workaround hai loopback CNI config — sirf Ready karne ke liye, asli networking Lesson 10 mein aaye gi:
>
> - Path: `/etc/cni/net.d/99-loopback.conf` — **[WORKER-1]** par hai

**[WORKER-1]** — ye command loopback CNI config banata hai (sirf `lo` interface), taake kubelet "network ready" report kare aur Node Ready ho jaye:

```bash
sudo tee /etc/cni/net.d/99-loopback.conf > /dev/null <<'EOF'
{
  "cniVersion": "0.3.1",
  "name": "lo",
  "type": "loopback"
}
EOF
```

**[CONTROL PLANE]** — ye commands wait karte hain ke Node Ready ho jaye, phir nodes ki list dikhate hain:

```bash
kubectl wait --for=condition=Ready node worker
kubectl get nodes
```

> **Samjhao — loopback kya karta hai aur kya nahi:** Ye config sirf Pod ke network namespace mein loopback interface (`lo`) banati hai. Is se kubelet kehta hai "network ready hai" aur Node Ready ho jata hai. Lekin is se Pod-to-Pod networking nahi banti — Pod ka koi IP nahi hota, koi bridge nahi, koi route nahi. Ye sirf ek placeholder hai taake join flow poora dikhe. Asli network Lesson 10 mein Flannel se aaye gi — aur tab ye file hat jaye gi.

### 9.7 Pehla workload — cluster kaam kar raha hai

**Machine: [CONTROL PLANE] + [DONO WORKERS]** — safai wale steps mein likha hai ke kaunsa kis machine par hai; ReplicaSet aur checks control-plane par hain.

> **Pehle — 2 safaiyan zaroori hain (AWS test 2026-11-25 mein dono ghaltiyan mili)**
>
> **1. Chapter 3 wala ReplicaSet delete karo:**
>
> **[CONTROL PLANE]** — ye command purana ReplicaSet delete karta hai, taake naya manifest purane Pods ko replace karne ki bajaye naye Pod banaye:
>
> ```bash
> kubectl delete replicaset podinfo
> ```
>
> **Kyun:** Chapter 3 (§8.2) mein bhi `podinfo` naam ka ReplicaSet bana tha (3 replicas). Agar §9.7 wala manifest usi naam par `apply` karo ge to purana ReplicaSet sirf update hoga — aur **ReplicaSet template change se purane Pods replace nahi karta** (rollout sirf Deployment karta hai). Test mein yehi hua: RS `1 current / 1 desired` dikhata raha, lekin naya Pod bana hi nahi — purana Pod (fake node par Pending) hi count hota raha. Delete karke dobara banao to naya Pod banta hai.
>
> **2. Static Pod dono workers se hatao:**
>
> **[DONO WORKERS]** — ye command har worker par static Pod manifest delete karta hai, taake `:9898` port khaali ho aur §9.7 wala Pod schedule ho sake:
>
> ```bash
> sudo rm /etc/kubernetes/manifests/podinfo.yaml
> ```
>
> **Kyun:** Chapter 2 (§4.4) ka static Pod `podinfo` hostNetwork par `:9898` sun raha hai — dono workers par. §9.7 wala Pod bhi hostNetwork `:9898` mangta hai. Scheduler ne test mein saaf mana kar diya: `FailedScheduling: 0/2 nodes are available: 2 node(s) didn't have free ports for the requested pod ports`. Static Pod ka kaam (kubelet prove karna) khatam ho chuka hai — usay hatane ke baad port khaali hota hai aur §9.7 wala Pod schedule hota hai.

ReplicaSet banao, 1 replica, hostNetwork (kyunki asli Pod networking abhi nahi hai):

**[CONTROL PLANE]** — ye command 1 replica wala ReplicaSet banata hai (hostNetwork, kyunki Pod networking abhi nahi hai):

```bash
kubectl apply -f - <<EOF
apiVersion: apps/v1
kind: ReplicaSet
metadata:
  name: podinfo
spec:
  replicas: 1
  selector:
    matchLabels:
      app: podinfo
  template:
    metadata:
      labels:
        app: podinfo
    spec:
      hostNetwork: true
      containers:
        - name: podinfo
          image: ghcr.io/stefanprodan/podinfo:latest
          ports:
            - containerPort: 9898
EOF
```

**[CONTROL PLANE]** — ye commands dekhte hain ke ReplicaSet bana, Pod Running hua, aur kis node par hai:

```bash
kubectl get replicaset podinfo
kubectl get pods -l app=podinfo -w
kubectl get pods -l app=podinfo -o wide
```

> **Samjhao — hostNetwork kyun:** Pod networking abhi nahi hai (sirf loopback config hai), is liye Pod ko host ka network namespace de diya — Pod seedha worker machine ke network par chalta hai, apna IP nahi hota. Ye sirf is demo ke liye hai. Lesson 10 mein Flannel aane ke baad Pods ko apna Pod IP mile ga aur hostNetwork ki zaroorat nahi rahe gi.

> **Bolne wali line:** "Worker node cluster ka hissa ban gaya, aur us par workload chal raha hai. Ab tak hum ne cluster banaya hai, lekin Pod networking abhi baaki hai — woh agla lesson hai."

### 9.8 Summary — joining

- TLS bootstrapping: temporary token → CSR → auto-approve → sign → cert. Manual cert distribution ki zaroorat khatam.
- Mutual authentication: apiserver kubelet ko cert se pehchanta hai, kubelet apiserver ko CA se pehchanta hai.
- RBAC: 3 bindings — CSR banana, pehla cert auto-approve, rotation auto-approve.
- Node registration: kubelet bootstrap kubeconfig se Node object banata hai, scheduling ke liye available hota hai.

### Lesson 09 — check list

- [ ] Bootstrap token Secret `kube-system` mein hai (`bootstrap-token-abcdef`)
- [ ] 3 ClusterRoleBindings hain: `kubelet-bootstrap`, `node-autoapprove-bootstrap`, `node-autoapprove-certificate-rotation`
- [ ] `kubectl get csr` — CSR status `Approved,Issued`
- [ ] `kubectl get nodes` — worker `Ready` (loopback config ke baad, ya seedha Ready agar nerdctl CNI config pehle se ho)
- [ ] ReplicaSet `podinfo` se 1 Pod `Running` hai (hostNetwork)
- [ ] `kubectl cluster-info` — apiserver `:6443` par jawab deta hai

---

## Pehle — doosra worker (worker-2) join karo

**Machine: [WORKER-2] + [CONTROL PLANE]** — join ke steps worker-2 par hain, checks control-plane par hain.

Lesson 10 se cluster mein 2 workers hain: worker-1 aur worker-2. Lesson 09 wala worker ab **worker-1** hai.

worker-2 ko Lesson 09 (§9.5) ke steps se join karo — **sab [WORKER-2] par, isi order mein**: kubectl install karo → CA copy karo (`/etc/kubernetes/pki/ca.crt`) → `70-authnz.conf` banao → bootstrap kubeconfig banao (`/etc/kubernetes/bootstrap-kubelet.conf`) → kubelet unit file mein 2 flags add karo → kubelet restart karo. Token (§9.3) aur RBAC (§9.4) dobara banane ki zaroorat nahi — woh ek dafa control-plane par ban chuke hain, dono workers wahi token use karte hain. Dono nodes Ready hone chahiye:

**[CONTROL PLANE]** — ye command dono nodes ki haalat dikhata hai:

```bash
kubectl get nodes
```

**Expected:** worker-1 aur worker-2 dono `Ready`.

Pod CIDR kahan se aaya, check karo (control-plane machine par):

**[CONTROL PLANE]** — ye commands har node ko mila Pod CIDR dikhate hain:

```bash
kubectl get node worker-1 -o jsonpath='{.spec.podCIDR}{"\n"}'
kubectl get node worker-2 -o jsonpath='{.spec.podCIDR}{"\n"}'
```

**Expected:** worker-1 `10.244.0.0/24`, worker-2 `10.244.1.0/24`. (Ye values test lab ki hain — agar fake node §9.5 se pehle delete nahi hua to worker-1 ko `10.244.2.0/24` bhi mil sakta hai; apne node ka asli CIDR upar wali command se lo.)

> **Samjhao — ye CIDR kis ne diya:** Lesson 08 mein controller-manager ko `--cluster-cidr=10.244.0.0/16` aur `--allocate-node-cidrs=true` diye the. Us ne 10.244.0.0/16 ko kaat kar har Node ko ek /24 diya (default /24, `--node-cidr-mask-size` se badal sakte ho). Ye metadata khud networking nahi banata — sirf assignment hai. Networking abhi bhi missing hai.

> **Samjhao — 2 workers kyun zaroori hain:** Ek worker par cross-node networking test nahi ho sakti. Same-node Pod-to-Pod to bridge se bhi chal jata hai — asli test tab hota hai jab Pod ek machine par ho aur client doosri par. Is liye Lesson 10 se pehle doosra worker join karna zaroori hai.

---

## LESSON 10 — Network (Flannel)

### Overview

- **Network addon** woh missing piece hai jo cluster networking ko nodes ke across kaam karwata hai. Node-level CNI setup akela kaafi nahi hai — cluster-level coordination chahiye: subnet allocation, routing, tunnel setup.
- Kuch addon routes distribute karte hain (BGP — manual `ip route add` ko automate karna). Doosre overlay use karte hain (VXLAN) — jo tab bhi kaam karta hai jab underlying network Pod subnets ke beech direct routing allow na kare. Zyada portable hai.
- **Overlay network kya hai:** Physical network ke upar ek virtual network. worker-1 ka Pod jab worker-2 ke Pod ko packet bhejta hai, overlay us packet ko wrap (encapsulate) karke normal node-to-node network se bhejta hai. Receiving node unwrap karke destination Pod ko de deta hai. Pods aise baat karte hain jaise ek hi network par hon, halanke alag machines par hain.
- **VXLAN** common encapsulation protocol hai, Flannel jaisay addon use karte hain.

### Objectives

- CNI, network addon, aur Pod-to-Pod communication samajhna.
- Pehle manual bridge + manual routes se dikhana ke routing hi missing piece hai.
- Flannel install/configure karna (daemon + CNI plugin).
- Cross-node connectivity verify karna.

### 10.1 Pehle manual bridge — same node chalta hai, cross-node nahi

**Machine: [DONO WORKERS] + [CONTROL PLANE]** — bridge config dono workers par (har worker apna subnet); kubectl wale tests control-plane par hain.

Har worker par manual bridge CNI config banao. worker-1 par subnet `10.244.0.0/24`, worker-2 par `10.244.1.0/24` (ye values test lab ki hain — apne node ka asli Pod CIDR `kubectl get node <node> -o jsonpath='{.spec.podCIDR}'` se check karo, wahi likho):

- Path: `/etc/cni/net.d/10-bridge.conf` — **[DONO WORKERS]** par hai (har worker apni file, apna subnet)

**[WORKER-1]** — ye command worker-1 par bridge CNI config banata hai (bridge `cni0`, subnet `10.244.0.0/24`), taake containerd Pods ko is subnet se IP de sake:

```bash
sudo tee /etc/cni/net.d/10-bridge.conf > /dev/null <<'EOF'
{
  "cniVersion": "0.3.1",
  "name": "bridge",
  "type": "bridge",
  "bridge": "cni0",
  "isGateway": true,
  "ipMasq": true,
  "ipam": {
    "type": "host-local",
    "ranges": [[{"subnet": "10.244.0.0/24"}]],
    "routes": [{"dst": "0.0.0.0/0"}]
  }
}
EOF
```

**[WORKER-2]** — wahi command worker-2 par chalao, sirf subnet badal kar `10.244.1.0/24` likho (apne node ka asli Pod CIDR check karke).

> **CONFIRMED — manual bridge CNI JSON ka exact content (AWS test 2026-11-25)**
>
> Upar wala JSON live test mein kaam karta hai — Pods ko subnet se IP mile (`10.244.2.2`, `10.244.2.3` worker-1 par; `10.244.1.2` worker-2 par), same-node curl chala. **Subnet hamesha node ka asli Pod CIDR likho** — pehle check karo: `kubectl get node <node> -o jsonpath='{.spec.podCIDR}'`. Chapter ke `10.244.0.0/24` (worker-1) + `10.244.1.0/24` (worker-2) us soorat mein milte hain jab Lesson 09 se pehle fake node `worker-01` delete kar diya ho (§9.5 wala note). Is test mein worker-01 join ke baad delete hua tha, is liye us ne `10.244.0.0/24` pehle hi le liya tha aur worker-1 ko `10.244.2.0/24` mila — JSON waisa hi hai, sirf subnet value apne node ki likho. worker-2 par us ka apna subnet likhna hai — ye step bhoolna sab se aam ghalti hai.

> **Samjhao — har field kya karti hai:** `bridge: cni0` — ek Linux bridge banega jis se Pods ke veth pair jurenge. `isGateway: true` — bridge Pods ka default gateway banta hai. `ipMasq: true` — Pod se bahar (cluster se bahar) jane wale traffic ka source IP masquerade hota hai, warna jawab wapas nahi aata. `ipam.host-local` — IP allocation local file se hoti hai, har node apne subnet se IP deta hai. `routes 0.0.0.0/0` — Pod ka default route bridge ki taraf hai.

Same-node test karo:

**[CONTROL PLANE]** — ye command 2 test Pods banata hai (dono worker-1 par, `nodeName` se), taake same-node curl test ho sake:

```bash
kubectl apply -f - <<EOF
apiVersion: v1
kind: Pod
metadata:
  name: podinfo-worker-1
spec:
  nodeName: worker-1
  containers:
    - name: podinfo
      image: ghcr.io/stefanprodan/podinfo:latest
      ports:
        - containerPort: 9898
---
apiVersion: v1
kind: Pod
metadata:
  name: client-worker-1
spec:
  nodeName: worker-1
  containers:
    - name: curl
      image: ghcr.io/stefanprodan/podinfo:latest
      command: ["sh", "-c", "sleep infinity"]
EOF
```

**[CONTROL PLANE]** — ye commands Pods ke Ready hone ka wait karte hain, phir client Pod se podinfo ka `/version` mangte hain:

```bash
kubectl wait --for=condition=Ready pod podinfo-worker-1 client-worker-1
PODINFO_IP=$(kubectl get pod podinfo-worker-1 -o jsonpath='{.status.podIP}')
kubectl exec client-worker-1 -- curl -fsS "http://${PODINFO_IP}:9898/version"
```

**Same node par chalega.** Ab cross-node test karo — pehle FAIL dikhao:

**[CONTROL PLANE]** — ye command podinfo Pod worker-2 par banata hai, taake cross-node test ho sake (yehi FAIL dikhana hai):

```bash
kubectl apply -f - <<EOF
apiVersion: v1
kind: Pod
metadata:
  name: podinfo-worker-2
spec:
  nodeName: worker-2
  containers:
    - name: podinfo
      image: ghcr.io/stefanprodan/podinfo:latest
      ports:
        - containerPort: 9898
EOF
```

**[CONTROL PLANE]** — ye commands worker-2 wale Pod ka IP nikalte hain aur worker-1 ke client se curl karte hain — timeout aana chahiye (fail ka proof):

```bash
kubectl wait --for=condition=Ready pod podinfo-worker-2
PODINFO_IP=$(kubectl get pod podinfo-worker-2 -o jsonpath='{.status.podIP}')
kubectl exec client-worker-1 -- curl -fsS --max-time 5 "http://${PODINFO_IP}:9898/version"
```

**Timeout hoga.** Kyunki worker-1 ko nahi pata ke `10.244.1.0/24` kahan hai, aur worker-2 ko nahi pata ke `10.244.0.0/24` kahan hai.

> **Samjhao — yehi fail poori lesson ka point hai:** Dono machines ke paas apna subnet hai, lekin doosre ka rasta nahi hai. Routing hi missing piece hai. Bridge ne local wiring kar di, lekin cluster-level coordination abhi bhi nahi hai. Pod ban gaya, IP mil gaya, Ready bhi hai — lekin doosre node se baat nahi kar sakta. Yehi woh farq hai jo "Pod chal raha hai" aur "cluster kaam kar raha hai" mein hai.

### 10.2 Manual routes — routing hi missing piece hai, proof

**Machine: [WORKER-1] + [WORKER-2] + [CONTROL PLANE]** — routes dono workers par hain; curl wala check control-plane par (`kubectl exec`) hai.

Dono workers par haath se routes add karo (doosre worker ka IP apne lab se lo, `ip addr` se — `<worker-1-IP>`/`<worker-2-IP>` se murad doosre worker ka private IP hai; naye lab mein worker-1 `172.31.47.138`, worker-2 `172.31.46.135`):

**[WORKER-1] + [WORKER-2]** — har worker par apni wali line chalao (worker-1 doosre ka subnet worker-2 ke IP se, worker-2 ulta):

```bash
# worker-1 par:
sudo ip route add 10.244.1.0/24 via <worker-2-IP>
# worker-2 par:
sudo ip route add 10.244.0.0/24 via <worker-1-IP>
```

Wahi cross-node curl dobara chalao — **ab chalega.**

> **Trap — AWS par routes ke baad bhi timeout aaye to (AWS test 2026-11-25)**
>
> Agar routes sahi lagne ke baad bhi cross-node curl timeout kare (aur worker machine se seedha `curl http://<pod-IP>:9898` bhi timeout kare, jabke `ip route get` sahi rasta dikhaye aur `ip_forward=1` ho), to wajah **EC2 source/destination check** hai. AWS har instance ke network interface par ye check lagata hai: jis packet mein instance na source ho na destination, woh drop ho jata hai. Pod-IP wala packet (source `10.244.2.3`, destination `10.244.1.2`) is check mein phans jata hai — host se bheja hua packet bhi, kyunki destination Pod ka IP hai, instance ka nahi. Is ka hal: dono worker instances par source/destination check band karo (AWS console → EC2 → instance → Actions → Networking → Change source/destination check → Disable; ya CLI: `aws ec2 modify-instance-attribute --instance-id <worker-instance-id> --no-source-dest-check`). **Flannel (§10.5) ko is ki zaroorat nahi** — VXLAN packet ko encapsulate karke node-to-node bhejta hai (source/destination dono instance ke apne IP hote hain), is liye Flannel ke baad cross-node curl check ke baghair bhi chalta hai (test mein chala). Is liye §10.2 ka proof AWS par ya to check band karke dikhao, ya sirf samjha kar Flannel par jao.

> **Bolne wali line:** "Sirf 2 routes ne cross-node networking fix kar di. Koi jaadu nahi hua — routing hi missing thi. Ab routes hata do, kyunki ye manual kaam Flannel automate kare ga."

**[WORKER-1] + [WORKER-2]** — har worker par apni wali line se manual route wapas hatao, taake Flannel ke routes se conflict na ho:

```bash
# worker-1 par:
sudo ip route del 10.244.1.0/24 via <worker-2-IP>
# worker-2 par:
sudo ip route del 10.244.0.0/24 via <worker-1-IP>
```

> **Samjhao — routes hatana kyun zaroori hai:** Manual routes proof ke liye the — ke problem routing thi, kuch aur nahi. Agar routes rehne do ge to Flannel ke routes se conflict hoga, aur debug karte waqt pata nahi chale ga ke traffic kis raste se ja raha hai. Proof ke baad safai karo, phir automation lagao.

### 10.3 Flannel kya hai — 2 components

Flannel sab se purana aur simple network addon hai. Production mein aaj kal kam milta hai, lekin seekhne ke liye perfect hai.

2 components hain:

- **Daemon (flanneld)** — har node par chalta hai, cluster-level coordination karta hai.
- **CNI plugin** — Pod networking configure karta hai.

Flannel kaise kaam karta hai:

1. Per-node Pod CIDR use karta hai (cluster-wide `10.244.0.0/16` se).
2. flanneld systemd service ke tor par har worker par chalta hai, Node subnet assignments ko Kubernetes API se watch karta hai.
3. Flannel CNI config install karta hai taake containerd Pod networking ko `flannel` plugin ko delegate kare.
4. VXLAN overlay set karta hai taake alag nodes ke subnets ke beech traffic tunnel ho.

> **Samjhao — split yaad rakho:** Node-level setup (containerd CNI plugin se Pod ko local network mein wire karta hai) vs Cluster-level coordination (Flannel node-local Pod networks ko cluster bhar mein jorta hai). Yehi split poore course mein hai — har cheez ka ek local hissa aur ek cluster hissa hota hai. Bridge local tha, Flannel cluster hai.

![Flannel VXLAN overlay](diagrams/chapter-04-02-flannel-overlay.svg)

*Diagram 2 — Flannel overlay. Pod ka packet cni0 se flannel.1 tak, VXLAN tunnel se doosre node tak, wahan unwrap hokar Pod tak.*

### 10.4 Flannel ke prerequisites — cert + kubeconfig + RBAC (control-plane par)

**Machine: [CONTROL PLANE]** — is section ke saare steps control-plane par hain (CA aur kubectl wahin hain).

Flannel ko API server se baat karni hai, is liye us ki apni identity hai: `system:flannel`.

Certificate banao — `CN=system:flannel`:

**[CONTROL PLANE]** — ye command Flannel ke liye client certificate banata hai (`CN=system:flannel`), taake flanneld apiserver se authenticate kar sake:

```bash
(
cd /etc/kubernetes/pki
sudo openssl genrsa -out flannel.key 2048
sudo openssl req -new -key flannel.key -out flannel.csr -subj "/CN=system:flannel"
sudo openssl x509 -req -in flannel.csr -out flannel.crt \
  -CA ca.crt -CAkey ca.key \
  -days 365
)
```

kubeconfig banao — `/etc/kubernetes/flannel.conf`:

**[CONTROL PLANE]** — ye commands Flannel ka kubeconfig banate hain (`/etc/kubernetes/flannel.conf`), taake flanneld is cert se apiserver se baat kare:

```bash
sudo kubectl config set-cluster default \
    --kubeconfig=/etc/kubernetes/flannel.conf \
    --certificate-authority=/etc/kubernetes/pki/ca.crt \
    --embed-certs=true \
    --server=https://control-plane:6443
sudo kubectl config set-credentials default \
    --kubeconfig=/etc/kubernetes/flannel.conf \
    --client-certificate=/etc/kubernetes/pki/flannel.crt \
    --client-key=/etc/kubernetes/pki/flannel.key \
    --embed-certs=true
sudo kubectl config set-context default \
    --kubeconfig=/etc/kubernetes/flannel.conf \
    --cluster=default \
    --user=default
sudo kubectl config use-context default \
    --kubeconfig=/etc/kubernetes/flannel.conf
```

> **Note:** Server `https://control-plane:6443` hai — control-plane machine ka hostname. Apne lab mein hostname ke hisab se likho — agar resolve na ho to control-plane ka private IP likho (naye lab mein `https://172.31.44.204:6443`).

RBAC banao — Flannel ko sirf woh permissions do jo us ko chahiye (pods get, nodes get/list/watch, nodes/status patch):

**[CONTROL PLANE]** — ye command Flannel ko sirf woh permissions deta hai jo us ko chahiye (pods get, nodes get/list/watch, nodes/status patch):

```bash
kubectl apply -f - <<EOF
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata:
  name: system:flannel
rules:
  - apiGroups:
      - ""
    resources:
      - pods
    verbs:
      - get
  - apiGroups:
      - ""
    resources:
      - nodes
    verbs:
      - get
      - list
      - watch
  - apiGroups:
      - ""
    resources:
      - nodes/status
    verbs:
      - patch
---
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata:
  name: system:flannel
roleRef:
  apiGroup: rbac.authorization.k8s.io
  kind: ClusterRole
  name: system:flannel
subjects:
  - apiGroup: rbac.authorization.k8s.io
    kind: User
    name: system:flannel
EOF
```

> **Samjhao — least privilege:** Flannel ko poora cluster-admin nahi diya. Sirf nodes parhne aur node status patch karne ki permission hai. Yehi RBAC ka asal matlab hai — har component ko sirf woh jo us ko chahiye. Flannel ko nodes/status patch kyun chahiye? Kyunki woh Node par apna subnet lease announce karta hai — yehi woh tareeqa hai jis se baaki nodes ko pata chalta hai ke is node ka subnet kaunsa hai.

> **Samjhao — CN username banta hai:** `subjects` mein `kind: User` hai, `ServiceAccount` nahi. Jab component client certificate se authenticate karta hai, to cert ka Common Name (CN) username ban jata hai. Cert mein `CN=system:flannel` hai, is liye ClusterRoleBinding us user ko permissions deta hai. Yehi pattern scheduler, controller-manager aur CoreDNS mein bhi hai.

### 10.5 Flannel install karna — worker-1 par

**Machine: [WORKER-1]** — is section ke saare steps worker-1 par hain (worker-2 §10.7 mein aaye ga).

**[WORKER-1]** — ye commands Flannel ke versions set karte hain, taake neeche download commands mein version likhna na pare:

```bash
FLANNEL_VERSION=v0.27.2
FLANNEL_PLUGIN_VERSION=v1.7.1-flannel2
```

**[WORKER-1]** — ye commands flanneld aur CNI plugin download karke install karte hain (`/usr/local/bin/flanneld`, `/opt/cni/bin/flannel`):

```bash
cd ~
curl -fsSLO "https://github.com/flannel-io/flannel/releases/download/${FLANNEL_VERSION?}/flannel-${FLANNEL_VERSION?}-linux-amd64.tar.gz"
curl -fsSLO "https://github.com/flannel-io/cni-plugin/releases/download/${FLANNEL_PLUGIN_VERSION?}/cni-plugin-flannel-linux-amd64-${FLANNEL_PLUGIN_VERSION?}.tgz"
tar xzvof "flannel-${FLANNEL_VERSION?}-linux-amd64.tar.gz"
tar xzvof "cni-plugin-flannel-linux-amd64-${FLANNEL_PLUGIN_VERSION?}.tgz"
sudo install -m 755 flanneld /usr/local/bin
sudo install -m 755 flannel-amd64 /opt/cni/bin/flannel
```

> **Note — `cd ~` pehle:** Download hamesha home directory se chalao. Kisi root-owned folder (masalan `/etc/flannel` ya `/etc/kubernetes/pki`) mein curl `error 23` deta hai — ubuntu user wahan write nahi kar sakta. Yehi ghalti Chapter 3 (Lesson 06) mein hui thi.

systemd unit file:

> **CONFIRMED — flanneld.service unit file ka exact content (lesson page se verbatim fetch, AWS test 2026-11-25)**
>
> Neeche content iximiuz lesson page se verbatim hai (729 bytes, fetch karke verify kiya) — koi download URL nahi, seedha heredoc se file banao:
>
> **[WORKER-1]** — ye command flanneld ki unit file banata hai, taake systemd usay service ki tarah chala sake:
>
> ```
> sudo tee /etc/systemd/system/flanneld.service > /dev/null <<'EOF'
> [Unit]
> Description=Flannel Network Fabric
> Documentation=https://github.com/flannel-io/flannel
> After=network-online.target
> Wants=network-online.target
>
> [Service]
> Type=notify
>
> ExecStart=/usr/local/bin/flanneld \
>   --ip-masq \
>   --kube-subnet-mgr \
>   --kube-api-url=https://control-plane:6443 \
>   --kubeconfig-file=/etc/kubernetes/flannel.conf \
>   --net-config-path=/etc/flannel/net-conf.json
>
> # This is necessary for flannel to work correctly outside of the cluster
> # Otherwise it complains about missing pod details
> Environment="NODE_NAME=%H"
>
> Restart=on-failure
> RestartSec=3
>
> NoNewPrivileges=true
> CapabilityBoundingSet=CAP_NET_ADMIN CAP_NET_RAW
> AmbientCapabilities=CAP_NET_ADMIN CAP_NET_RAW
>
> [Install]
> WantedBy=multi-user.target
> EOF
> ```

**Unit file ke flags samjhao:**

- `--kube-subnet-mgr` — Pod subnet assignments ko Kubernetes API se parho (Node `.spec.podCIDR`), local etcd se nahi.
- `--kube-api-url` — API server endpoint.
- `--kubeconfig-file` — Flannel ke client cert wala kubeconfig.
- `--ip-masq` — Cluster Pod network se bahar jane wale traffic ke liye IP masquerading (SNAT).
- `--net-config-path` — Network config file (`net-conf.json`).
- `NODE_NAME=%H` — Flannel ko batata hai ke woh kis node par hai. Pod mein ye downward API se milta, systemd service mein `%H` (hostname) se milta hai.

Network config banao — `/etc/flannel/net-conf.json`:

**[WORKER-1]** — ye command Flannel ki config folder banata hai:

```bash
sudo mkdir -p /etc/flannel
```

**[WORKER-1]** — ye command network config file banata hai (VXLAN backend, poora Pod network `10.244.0.0/16`):

```bash
sudo tee /etc/flannel/net-conf.json > /dev/null <<'EOF'
{
    "Network": "10.244.0.0/16",
    "EnableNFTables": false,
    "Backend": {
        "Type": "vxlan"
    }
}
EOF
```

> **Note:** `EnableNFTables: false` is liye hai ke environment iptables use karta hai. Flannel newer systems par nftables default karta hai, jo conflict kare ga.

Flannel CNI plugin config banao — `/etc/cni/net.d/10-flannel.conflist`:

**[WORKER-1]** — ye command Flannel ki CNI config banata hai (flannel plugin + portmap chain), taake containerd naye Pods ka network Flannel se banwaye:

```bash
sudo tee /etc/cni/net.d/10-flannel.conflist > /dev/null <<'EOF'
{
  "name": "cbr0",
  "cniVersion": "1.0.0",
  "plugins": [
    {
      "type": "flannel",
      "delegate": {
        "hairpinMode": true,
        "isDefaultGateway": true
      }
    },
    {
      "type": "portmap",
      "capabilities": {
        "portMappings": true
      }
    }
  ]
}
EOF
```

> **Samjhao — conflist kya hai:** Ye ek chain hai, single plugin config nahi. `flannel` plugin bridge aur IPAM internally handle karta hai, phir `portmap` us ke baad chalta hai.
>
> - `name: cbr0` — logical network name, CNI IPAM state track karne ke liye.
> - `delegate.hairpinMode` — Pod apne hi Service IP se khud ko reach kar sakta hai.
> - `delegate.isDefaultGateway` — Bridge Pods ka default gateway banta hai (manual bridge config mein `isGateway` wala role).
> - `type: portmap` — `hostPort` mappings enable karta hai.

> **Samjhao — Flannel CNI plugin andar se bridge hi hai:** Wohi bridge plugin jo tum ne manual configure kiya tha, us ko delegate karta hai. Farq ye hai ke Flannel subnet automatically deta hai, Node ke Pod CIDR assignment se. Aur ab alag `99-loopback.conf` ki zaroorat nahi — conflist use karte waqt containerd Pod ke network namespace mein loopback interface automatically configure karta hai.

kubeconfig worker par copy karo:

**[WORKER-1]** — ye command Flannel ka kubeconfig control-plane se worker-1 par copy karta hai (control-plane hostname §9.5 wali `/etc/hosts` entry se resolve hota hai — na ho to `ubuntu@<cp-private-ip>` likho):

```bash
sudo scp control-plane:/etc/kubernetes/flannel.conf /etc/kubernetes/flannel.conf
```

> **Zaroori — kubeconfig ko readable banao (AWS test 2026-11-25)**
>
> Copy ke baad file par `chmod 644` chalao, warna flanneld start nahi hoga:
>
> **[WORKER-1]** — ye command kubeconfig ko readable banata hai, warna flanneld `permission denied` de kar mar jata hai:
>
> ```bash
> sudo chmod 644 /etc/kubernetes/flannel.conf
> ```
>
> **Kyun:** flanneld unit file mein `CapabilityBoundingSet=CAP_NET_ADMIN CAP_NET_RAW` hai — us ke paas `CAP_DAC_OVERRIDE` nahi hai, jo root ko har file parhne deta hai. Agar file mode `600` aur kisi aur user ki ho (scp se copy karne par aisa hi hota hai), to flanneld journal mein `Failed to create SubnetManager: ... open /etc/kubernetes/flannel.conf: permission denied` de kar mar jata hai. `644` karne se woh parh sakta hai.

> **Zaroori — kernel module `br_netfilter` load karo (AWS test 2026-11-25)**
>
> Flannel ko `br_netfilter` module chahiye — AWS Ubuntu image mein woh load nahi hota, is liye flanneld `Failed to check br_netfilter: stat /proc/sys/net/bridge/bridge-nf-call-iptables: no such file or directory` de kar fail hota hai. Pehle load karo, phir service start karo:
>
> **[WORKER-1]** — ye commands kernel modules load karte hain (`br_netfilter` aur `vxlan` foran) aur reboot ke baad bhi load karwate hain:
>
> ```bash
> sudo modprobe br_netfilter
> sudo modprobe vxlan
> echo br_netfilter | sudo tee /etc/modules-load.d/br_netfilter.conf
> ```
>
> Pehli line foran load karti hai, teesri line reboot ke baad bhi load karwaye gi.

Service start karo:

**[WORKER-1]** — ye commands systemd ko nayi unit file parhate hain aur flanneld start + enable karte hain:

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now flanneld
```

> **Zaroori — manual bridge config hatao (AWS test 2026-11-25)**
>
> Flannel start hone ke baad `/etc/cni/net.d/10-bridge.conf` delete karo:
>
> **[WORKER-1]** — ye command purani manual bridge config delete karta hai, taake naye Pods Flannel conflist se banen (warna containerd pehli file `10-bridge.conf` hi uthata rehta hai):
>
> ```bash
> sudo rm /etc/cni/net.d/10-bridge.conf
> ```
>
> **Kyun:** containerd CNI config alphabetically pehli file uthata hai — `10-bridge.conf` `10-flannel.conflist` se pehle aati hai, is liye Flannel install ke baad bhi naye Pods manual bridge se bante rehte hain (check: `/var/lib/cni/networks/` mein sirf `bridge` dikhe ga, `cbr0` nahi). Hataane ke baad naye Pods Flannel conflist se bante hain (`/var/lib/cni/networks/cbr0` ban jata hai, aur `/run/flannel/subnet.env` mein node ka subnet dikhta hai). Purane Pods ko delete karke dobara banao taake woh bhi Flannel se banen.

### 10.6 Same-node check — Flannel ke baad bhi chalna chahiye

**Machine: [CONTROL PLANE] + [WORKER-1]** — test Pods aur curl control-plane par hain; route table worker-1 par hai.

Test Pods dobara banao (control-plane par):

**[CONTROL PLANE]** — ye command test Pods dobara banata hai (Flannel ke baad wale):

```bash
kubectl apply -f - <<EOF
apiVersion: v1
kind: Pod
metadata:
  name: podinfo-worker-1
spec:
  nodeName: worker-1
  containers:
    - name: podinfo
      image: ghcr.io/stefanprodan/podinfo:latest
      ports:
        - containerPort: 9898
---
apiVersion: v1
kind: Pod
metadata:
  name: client-worker-1
spec:
  nodeName: worker-1
  containers:
    - name: curl
      image: ghcr.io/stefanprodan/podinfo:latest
      command: ["sh", "-c", "sleep infinity"]
EOF
```

**[CONTROL PLANE]** — ye commands Pods ke Ready hone ka wait karte hain aur un ki list dikhate hain:

```bash
kubectl wait --for=condition=Ready pod podinfo-worker-1 client-worker-1
kubectl get pods -o wide
```

**[CONTROL PLANE]** — ye commands podinfo ka IP nikalte hain aur client Pod se `/version` mangte hain (same-node check):

```bash
PODINFO_IP=$(kubectl get pod podinfo-worker-1 -o jsonpath='{.status.podIP}')
kubectl exec client-worker-1 -- curl -fsS "http://${PODINFO_IP}:9898/version"
```

Route table check karo (worker-1 par):

**[WORKER-1]** — ye command worker-1 ki route table dikhata hai, taake pata chale ke local subnet `cni0` par hai:

```bash
ip route show
```

**Expected:** local Pod subnet `10.244.0.0/24 dev cni0` dikhe ga (ye value test lab ki hai — apne node ka asli Pod CIDR check karo). Abhi Flannel interface nahi dikhe ga — sirf ek worker hai, tunnel karne ke liye doosra node nahi hai. Flannel ne `cni0` interface wahi bridge plugin se dobara banaya jo tum ne pehle manual use kiya tha.

### 10.7 Flannel worker-2 par — same steps, same files

**Machine: [WORKER-2]** — ye 6 steps worker-2 par dohraye jate hain, §10.5 wali hi files aur commands se.

worker-2 par wahi 6 steps dohraye:

1. flanneld aur CNI plugin download + install
2. systemd unit file
3. `/etc/flannel/net-conf.json`
4. `/etc/cni/net.d/10-flannel.conflist`
5. kubeconfig copy (control-plane se)
6. daemon-reload + flanneld start

> **Samjhao — files identical hain:** Manual bridge setup mein har node ko alag subnet apni CNI config mein likhna parta tha. Flannel mein sab config files dono workers par same hain, kyunki Flannel Node ka assigned Pod CIDR Kubernetes se khud parhta hai. Yehi automation ka matlab hai — config ek dafa likho, har node khud apna hissa dhoond le.

### 10.8 Cross-node check — ab chalega

**Machine: [CONTROL PLANE]** — dono checks `kubectl` se hain, control-plane par.

**[CONTROL PLANE]** — ye commands worker-2 wale Pod ke Ready hone ka wait karte hain aur Pods ki list dikhate hain:

```bash
kubectl wait --for=condition=Ready pod podinfo-worker-2
kubectl get pods -o wide
```

**[CONTROL PLANE]** — ye commands worker-2 wale Pod ka IP nikalte hain aur worker-1 ke client se curl karte hain — ab chalega (cross-node proof):

```bash
PODINFO_IP=$(kubectl get pod podinfo-worker-2 -o jsonpath='{.status.podIP}')
kubectl exec client-worker-1 -- curl -fsS "http://${PODINFO_IP}:9898/version"
```

**Ab chalega.** Wahi check jo pehle timeout hota tha, ab jawab deta hai.

> **Bolne wali line:** "client-worker-1 ne 10.244.1.x ko packet bheja, Flannel ne us ko encapsulate karke worker-2 tak pahunchaya, worker-2 ke Flannel ne unwrap karke podinfo ko de diya. Yehi VXLAN hai."

### 10.9 VXLAN in action — route table parho

**Machine: [WORKER-1] + [WORKER-2]** — route table har worker par us ki apni hoti hai.

worker-1 par:

**[WORKER-1]** — ye command worker-1 ki route table dikhata hai:

```bash
ip route show
```

**Expected:** local `10.244.0.0/24` cni0 par, aur `10.244.1.0/24` flannel.1 par (ye values test lab ki hain — apne node ke asli Pod CIDR se match karo).

Poori tasveer:

1. `10.244.0.0/24` ka traffic local rehta hai, cni0 par.
2. `10.244.1.0/24` ka traffic flannel.1 se jata hai.
3. Flannel us ko encapsulate karke node network se worker-2 tak le jata hai.

worker-2 par bhi check karo — wahan `10.244.0.0/24` flannel.1 par dikhe ga.

> **Samjhao — route table hi sach hai:** `ip route show` se zyada imaandari se kuch nahi batata ke packet kahan jaye ga. Flannel ne koi jaadu nahi kiya — us ne sirf routes aur ek tunnel interface banaya. Jo cheez tum ne §10.2 mein haath se ki thi, wohi cheez Flannel ne automate kar di — plus encapsulation, taake underlying network ko Pod subnets ke baare mein kuch pata hone ki zaroorat na ho.

### 10.10 Summary — Network

- Pod-to-Pod reachability 3 cheezon se banti hai: CNI plugin (local wiring), Pod CIDR assignment (controller-manager), aur cluster coordination (Flannel + VXLAN).
- Manual routes se proof hua ke routing hi missing piece thi. Flannel woh routing automate karta hai.
- **Dependency yaad rakho:** Flannel ke baghair cross-node Pod baat nahi kar sakte. Flannel apiserver par dependent hai (Node Pod CIDR parhne ke liye). Flannel band ho to cross-node traffic band.
- **Security note:** VXLAN traffic plain hai — encrypt nahi hota. Production mein WireGuard backend ya NetworkPolicy chahiye hoti hai. Yehi woh jagah hai jahan Cilium/Calico ka zikr aaye ga Phase 2 mein.

### Lesson 10 — check list

- [ ] Manual bridge se same-node curl chala, cross-node timeout hua (fail dikhaya)
- [ ] Manual routes se cross-node chala, phir routes hata diye
- [ ] `flanneld` dono workers par active (running) hai
- [ ] `ip route show` — worker-1 par `10.244.1.0/24 dev flannel.1`, worker-2 par `10.244.0.0/24 dev flannel.1`
- [ ] Cross-node curl — client-worker-1 se podinfo-worker-2 ka `/version` jawab deta hai
- [ ] `kubectl get nodes` — dono workers `Ready`

---

## LESSON 11 — kube-proxy

### Overview

Flannel ke baad Pods ek doosre ko IP se reach kar sakte hain. Lekin **Pod IPs ephemeral hain** — ye ek feature hai, lekin client ke liye sar dard hai.

Har baar jab naya version deploy ho, scale ho, ya Pod reschedule ho, naye Pods naye IP ke sath aate hain. Frontend agar backend ko `10.244.x.x` se connect kare, to woh address Pod replace hote hi invalid ho jata hai.

3 replicas hon to kaunsa IP use kare? Load balance kaise ho? Ek Pod mar jaye aur naya alag IP se aaye to kya ho?

Hardcoding Pod IPs hal nahi hai. **Stable endpoint** chahiye jo Pods ke peeche abstract kare.

### Objectives

- Service kya hai, ClusterIP kya hai, EndpointSlice kya hai — samajhna.
- kube-proxy install/configure karna (iptables mode).
- ClusterIP ko kaam karte hue dekhna (pehle timeout, phir jawab).

### 11.1 Service kya hai — Pod IP vs ClusterIP

| Concept | Address | Lifetime | Example |
| --- | --- | --- | --- |
| **Pod IP** | Pod CIDR se | Pod se bandha (ephemeral) | `10.244.0.2` |
| **ClusterIP** | Service CIDR se | Service se bandha (stable) | `10.96.0.10` |

**Service** ek Kubernetes resource hai jo Pods ke set ko stable network identity deta hai. Service banate hi Kubernetes us ko **ClusterIP** deta hai — virtual IP, dedicated range (service CIDR, `10.96.0.0/12`) se, jo Service ki zindagi bhar kabhi nahi badalta.

Service **label selector** se target Pods dhoondta hai. Control plane continuously track karta hai ke kaunse Pods selector se match karte hain, aur un ki current IPs **EndpointSlices** mein maintain karta hai.

Matlab:

- Clients **ClusterIP** se connect karte hain (kabhi nahi badalta).
- ClusterIP ek **Pod IP** par route hota hai (jo kabhi bhi badal sakta hai).
- Pods scale up/down hon to EndpointSlices automatically update hote hain.

> **Samjhao — ClusterIP virtual hai:** Pod IP ki tarah kisi network interface se bandha nahi hai. Us ke peeche koi Pod ya container nahi hai. Ye sirf ek frontend hai jo ek real Pod IP par rewrite hota hai. Kisi ko packets intercept karke destination rewrite karna hai — woh "kisi" **kube-proxy** hai.

![kube-proxy — Service routing](diagrams/chapter-04-03-kube-proxy-service.svg)

*Diagram 3 — kube-proxy. ClusterIP virtual hai — asal kaam KUBE-SERVICES chain mein DNAT karta hai.*

### 11.2 Pehle FAIL dikhao — Service banao, ClusterIP timeout

**Machine: [CONTROL PLANE]** — is section ke saare steps `kubectl` se hain, control-plane par.

> **Pehle — Lesson 09 wala ReplicaSet hata do**
>
> **[CONTROL PLANE]** — ye command purana ReplicaSet delete karta hai, taake Deployment ke Pods ginne mein larai na ho:
>
> ```bash
> kubectl delete replicaset podinfo
> ```
>
> **Kyun:** §9.7 mein bhi `podinfo` naam ka standalone ReplicaSet bana tha (1 replica, hostNetwork). §11.2 wala Deployment bhi `app: podinfo` label use karta hai — agar purana RS rehne do ge to dono ek doosre ke Pods ginne lagen ge (selector same hai) aur replica count larne lage ga. §9.7 ka kaam khatam ho chuka hai, is liye usay delete karo, phir Deployment banao.

3 replicas wala Deployment + Service banao (control-plane par):

**[CONTROL PLANE]** — ye command 3 replicas wala Deployment aur us ki Service banata hai (ClusterIP ke sath):

```bash
kubectl apply -f - <<EOF
apiVersion: apps/v1
kind: Deployment
metadata:
  name: podinfo
spec:
  replicas: 3
  selector:
    matchLabels:
      app: podinfo
  template:
    metadata:
      labels:
        app: podinfo
    spec:
      containers:
        - name: podinfo
          image: ghcr.io/stefanprodan/podinfo:latest
          ports:
            - containerPort: 9898
---
apiVersion: v1
kind: Service
metadata:
  name: podinfo
spec:
  selector:
    app: podinfo
  ports:
    - port: 80
      targetPort: 9898
EOF
```

**[CONTROL PLANE]** — ye commands Service ka ClusterIP, EndpointSlice aur Pods dikhate hain:

```bash
kubectl get svc podinfo
kubectl get endpointslices -l kubernetes.io/service-name=podinfo
kubectl get pods -l app=podinfo -o wide
```

> **Samjhao:** Service ko ClusterIP mil gaya, EndpointSlice mein 3 Pods hain. Lekin ClusterIP par request timeout hogi — kyunki woh address kisi machine par nahi hai. Sirf ek rule hai, jo abhi likha hi nahi gaya.

**[CONTROL PLANE]** — ye commands Service ka ClusterIP nikalte hain aur Pod ke andar se us par curl karte hain — timeout aana chahiye (fail ka proof):

```bash
CLUSTER_IP=$(kubectl get svc podinfo -o jsonpath='{.spec.clusterIP}')
kubectl exec deploy/podinfo -- curl -fsS --max-time 5 "http://${CLUSTER_IP}:80"
```

**Timeout hoga.** Yehi woh fail hai jo kube-proxy fix kare ga.

> **Samjhao — timeout kyun, error kyun nahi:** ClusterIP kisi interface par nahi hai, is liye packet ka koi jawab dene wala nahi — na reject, na route. Packet bhej diya, jawab kabhi nahi aaya, `--max-time 5` par curl haar maan gaya. Yehi virtual IP ka symptom hai: timeout, connection refused nahi. Debug karte waqt ye farq yaad rakho — timeout matlab "koi sun hi nahi raha", refused matlab "sun raha hai lekin mana kar diya".

### 11.3 kube-proxy install karna — har worker par

**Machine: [DONO WORKERS] + [CONTROL PLANE]** — install, unit file, config aur service dono workers par hain; cert + kubeconfig control-plane par bante hain (neeche likha hai).

kube-proxy **har worker** par chalta hai. Woh Services aur EndpointSlices ko watch karta hai, aur iptables rules likhta hai.

Install karo (har worker par):

**[DONO WORKERS]** — ye command Kubernetes version set karta hai, taake neeche download mein version likhna na pare:

```bash
KUBE_VERSION=v1.34.0
```

**[DONO WORKERS]** — ye commands kube-proxy binary download karke install karte hain:

```bash
cd ~
curl -fsSLO https://dl.k8s.io/${KUBE_VERSION?}/bin/linux/amd64/kube-proxy
sudo install -m 755 kube-proxy /usr/local/bin
```

> **Note — `cd ~` pehle:** Download hamesha home directory se chalao (Chapter 3, Lesson 06 wali ghalti — root-owned folder mein curl `error 23` deta hai).

systemd unit file:

> **CONFIRMED — kube-proxy.service unit file ka exact content (lesson page se verbatim fetch, AWS test 2026-11-25)**
>
> Neeche content iximiuz lesson page se verbatim hai (265 bytes, fetch karke verify kiya) — koi download URL nahi, seedha heredoc se file banao. Note karo: ExecStart mein **sirf** `--config` flag hai — kubeconfig ka path unit file mein nahi hai, woh `config.yaml` ke andar `clientConnection.kubeconfig` se aata hai (neeche dekho):
>
> **[DONO WORKERS]** — ye command kube-proxy ki unit file banata hai (sirf `--config` flag — kubeconfig ka rasta `config.yaml` se aata hai):
>
> ```
> sudo tee /etc/systemd/system/kube-proxy.service > /dev/null <<'EOF'
> [Unit]
> Description=Kubernetes service proxy
> Documentation=https://github.com/kubernetes/kubernetes
>
> [Service]
> ExecStart=/usr/local/bin/kube-proxy --config=/etc/kubernetes/kube-proxy/config.yaml
>
> Restart=on-failure
> RestartSec=3
>
> [Install]
> WantedBy=multi-user.target
> EOF
> ```

Certificate + kubeconfig — scheduler/controller-manager wala hi pattern hai (AWS test 2026-11-25 mein confirm hua):

- Cert: `CN=system:kube-proxy`, Kubernetes CA se sign — **[CONTROL PLANE] par banao** (CA wahin hai), phir kubeconfig file workers par copy karo.
- Kubeconfig: `/etc/kubernetes/kube-proxy.conf`, server `https://control-plane:6443` (worker par; `/etc/hosts` mein `control-plane` entry §9.5 se honi chahiye — na ho to control-plane ka private IP likho, naye lab mein `https://172.31.44.204:6443`), `--embed-certs=true`.

**[CONTROL PLANE]** — ye commands kube-proxy ka certificate banate hain (`CN=system:kube-proxy`) aur us ka kubeconfig (`/etc/kubernetes/kube-proxy.conf`) banate hain, taake kube-proxy apiserver se authenticate kar sake:

```bash
# control-plane par:
(
cd /etc/kubernetes/pki
sudo openssl genrsa -out kube-proxy.key 2048
sudo openssl req -new -key kube-proxy.key -out kube-proxy.csr -subj "/CN=system:kube-proxy"
sudo openssl x509 -req -in kube-proxy.csr -out kube-proxy.crt \
  -CA ca.crt -CAkey ca.key \
  -days 365
)
sudo kubectl config set-cluster default \
    --kubeconfig=/etc/kubernetes/kube-proxy.conf \
    --certificate-authority=/etc/kubernetes/pki/ca.crt \
    --embed-certs=true \
    --server=https://control-plane:6443
sudo kubectl config set-credentials default \
    --kubeconfig=/etc/kubernetes/kube-proxy.conf \
    --client-certificate=/etc/kubernetes/pki/kube-proxy.crt \
    --client-key=/etc/kubernetes/pki/kube-proxy.key \
    --embed-certs=true
sudo kubectl config set-context default \
    --kubeconfig=/etc/kubernetes/kube-proxy.conf \
    --cluster=default \
    --user=default
sudo kubectl config use-context default \
    --kubeconfig=/etc/kubernetes/kube-proxy.conf
```

Phir file har worker par copy karo — **har worker par ye chalao** (§9.5 wale CA copy aur §10.5 wale flannel.conf copy ki tarah, worker se control-plane se pull karo):

**[DONO WORKERS]** — ye commands kube-proxy ka kubeconfig control-plane se har worker par copy karte hain aur readable banate hain, taake kube-proxy usay parh sake:

```bash
sudo scp control-plane:/etc/kubernetes/kube-proxy.conf /etc/kubernetes/kube-proxy.conf
sudo chmod 644 /etc/kubernetes/kube-proxy.conf
```

Config file banao — `/etc/kubernetes/kube-proxy/config.yaml`:

**[DONO WORKERS]** — ye command kube-proxy ki config file banata hai (iptables mode + Pod network range + kubeconfig ka rasta — `clientConnection.kubeconfig` zaroori hai, neeche CONFIRMED box dekho):

```bash
sudo mkdir -p /etc/kubernetes/kube-proxy
sudo tee /etc/kubernetes/kube-proxy/config.yaml > /dev/null <<'EOF'
apiVersion: kubeproxy.config.k8s.io/v1alpha1
kind: KubeProxyConfiguration
mode: iptables
clusterCIDR: 10.244.0.0/16
clientConnection:
  kubeconfig: /etc/kubernetes/kube-proxy.conf
EOF
```

> **CONFIRMED — `clientConnection.kubeconfig` zaroori hai (AWS test 2026-11-25)**
>
> Sirf 2 fields (`mode` + `clusterCIDR`) se kube-proxy **start nahi hota** — journal mein ye error aata hai: `Neither kubeconfig file nor master URL was specified, falling back to in-cluster config` aur phir `unable to load in-cluster configuration, KUBERNETES_SERVICE_HOST and KUBERNETES_SERVICE_PORT must be defined`. Unit file mein sirf `--config` hai, is liye kubeconfig ka rasta **config file ke andar** dena parta hai: `clientConnection.kubeconfig: /etc/kubernetes/kube-proxy.conf`. Ye field lagane ke baad kube-proxy dono workers par `active` hua aur `KUBE-SERVICES` chain mein `default/podinfo cluster IP` rule likha. Is ke baghair aur koi field zaroori nahi nikli — 3 fields kaafi hain.

> **Samjhao — 2 fields yaad rakho:** `mode: iptables` (rules kaise likhe jayen) aur `clusterCIDR: 10.244.0.0/16` (Pod network ka range, taake kube-proxy jaan sake ke Pod IPs kahan hain).

Service start karo (har worker par):

**[DONO WORKERS]** — ye commands systemd ko nayi unit file parhate hain aur kube-proxy start + enable karte hain:

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now kube-proxy
```

### 11.4 Rules dekho — KUBE-SERVICES chain

**Machine: [DONO WORKERS]** — iptables rules har worker par hain; kisi bhi worker par check karo.

**[DONO WORKERS]** — ye command kisi bhi worker par chalao (rule dono par hota hai) — KUBE-SERVICES chain mein podinfo ki entry dikhata hai:

```bash
sudo iptables -t nat -L KUBE-SERVICES -n | grep podinfo
```

> **Samjhao — iptables mode kaise kaam karta hai:** Har Service ko `KUBE-SERVICES` chain mein entry milti hai jo destination ko us ke Pods mein se ek par rewrite karti hai, random pick karke. Ye DNAT hai — packet ka destination address badal jata hai, Pod ko pata bhi nahi chalta ke request ClusterIP par aayi thi.

> **Bolne wali line:** "ClusterIP kisi machine par nahi hai. Woh sirf ek iptables rule hai. kube-proxy woh rule likhta hai, aur har packet us rule se guzarta hai."

### 11.5 Check karo — ClusterIP ab jawab deta hai

**Machine: [CONTROL PLANE]** — dono checks `kubectl` se hain, control-plane par.

**[CONTROL PLANE]** — ye commands Service ka ClusterIP nikalte hain aur Pod ke andar se us par curl karte hain — ab jawab aana chahiye:

```bash
CLUSTER_IP=$(kubectl get svc podinfo -o jsonpath='{.spec.clusterIP}')
kubectl exec deploy/podinfo -- curl -fsS "http://${CLUSTER_IP}:80"
```

**Ab jawab aaye ga.** Kai baar chalao — har baar alag Pod jawab de sakta hai (random pick). Yehi load balancing hai, iptables mode mein.

Pod delete karke bhi check karo — EndpointSlice update hoga, aur request ab bhi chalegi:

**[CONTROL PLANE]** — ye commands ek Pod delete karte hain, phir EndpointSlice aur ClusterIP dobara check karte hain (self-healing ka proof):

```bash
kubectl delete pod -l app=podinfo --field-selector=status.phase=Running --grace-period=0 --force 2>/dev/null || kubectl delete pod $(kubectl get pods -l app=podinfo -o jsonpath='{.items[0].metadata.name}')
kubectl get endpointslices -l kubernetes.io/service-name=podinfo
kubectl exec deploy/podinfo -- curl -fsS "http://${CLUSTER_IP}:80"
```

> **Samjhao — self-healing ka networking hissa:** Pod delete hote hi controller-manager (Lesson 08) naya Pod banata hai, EndpointSlice update hota hai, aur kube-proxy rules dobara likhta hai. Client ko kuch pata nahi chalta — woh ClusterIP par hi request bhejta rehta hai. Yehi woh chain hai jo 3 lessons se ban rahi hai: controller-manager Pod banata hai → EndpointSlice update hota hai → kube-proxy rule likhta hai → traffic naye Pod tak jata hai.

### 11.6 Summary — kube-proxy

- Service stable identity deta hai, ClusterIP virtual hai, EndpointSlice Pods ki current list rakhta hai.
- kube-proxy woh component hai jo ClusterIP ko real banata hai — iptables rules se.
- **Dependency yaad rakho:** kube-proxy ke baghair Service sirf ek naam hai, us par traffic nahi jata. kube-proxy apiserver par dependent hai (Services + EndpointSlices watch karne ke liye). kube-proxy band ho to naye rules nahi likhe jate — purane rules rehte hain, lekin naye Pods/Services kaam nahi karte.
- **Aage ka ishara:** iptables mode simple hai, lekin bade clusters mein IPVS ya eBPF (Cilium) use hota hai. Yehi woh jagah hai jahan Phase 2 mein Cilium ka zikr aaye ga.

### Lesson 11 — check list

- [ ] Service `podinfo` ko ClusterIP mila, EndpointSlice mein 3 Pods hain
- [ ] kube-proxy install se pehle ClusterIP par timeout aaya (fail dikhaya)
- [ ] `sudo iptables -t nat -L KUBE-SERVICES -n` — podinfo ki entry dikhti hai
- [ ] ClusterIP curl ab jawab deta hai, kai baar chalane par alag Pods jawab dete hain
- [ ] Pod delete karne ke baad EndpointSlice update hua aur ClusterIP ab bhi chalta hai
- [ ] `kube-proxy` dono workers par active (running) hai

---

## LESSON 12 — CoreDNS

### Overview

Ab tak Pods ko IP se reach kar sakte ho, aur Service ko ClusterIP se. Lekin **naam** se nahi. `curl http://podinfo:80` abhi fail hoga — kyunki koi DNS nahi hai jo `podinfo` ko ClusterIP mein badle.

**CoreDNS** flexible, extensible DNS server hai, Go mein likha, CNCF graduated project, Kubernetes ka default cluster DNS (Kubernetes 1.13 se, kube-dns ki jagah).

CoreDNS Kubernetes API ko watch karta hai Services aur Endpoints ke liye, phir current cluster state ke hisab se DNS queries ka jawab deta hai. Jab Pod poochta hai "podinfo.default.svc.cluster.local ka IP kya hai?", CoreDNS matching Service dhoond kar us ka ClusterIP wapas deta hai.

Zyada tar distributions mein CoreDNS cluster ke andar Deployment ke tor par chalta hai. Is course mein hum us ko bhi haath se install karte hain — **control-plane machine par systemd service** ke tor par, baaki har component ki tarah.

### Objectives

- CoreDNS ka role samajhna.
- Scratch se install/configure karna (Corefile).
- DNS-based service discovery ko action mein dekhna.
- Poora request path samajhna: Pod → DNS → ClusterIP → kube-proxy → Pod.

### 12.1 Pehle FAIL dikhao — naam se nahi chalega

**Machine: [CONTROL PLANE]** — ye check `kubectl exec` se hai, control-plane par.

Client Pod se naam se try karo:

**[CONTROL PLANE]** — ye command client Pod ke andar se naam se curl karta hai — fail hona chahiye (DNS abhi nahi hai):

```bash
kubectl exec client -- curl -fsS --max-time 5 "http://podinfo:80"
```

**Fail hoga.** IP se chalta hai (Lesson 11), naam se nahi. Kyunki Pod ke `/etc/resolv.conf` mein jo DNS hai, woh abhi kuch jawab nahi deta.

> **Note — `client` kaunsa Pod hai:** Yahan `client` se murad ek shell wala Pod hai — Lesson 10 ka `client-worker-1` hi use karo. Agar tumhare Pod ka naam alag hai to commands mein wahi naam likho.

> **Samjhao:** IP yaad rakhna insaan ka kaam nahi hai. Naam se kaam karna DNS ka kaam hai. Yehi CoreDNS ka kaam hai. Ab tak har check mein IP copy-paste karna parta tha — `$(kubectl get pod ... -o jsonpath=...)` — yehi woh takleef hai jo DNS khatam karta hai.

![CoreDNS — naam se ClusterIP tak](diagrams/chapter-04-04-coredns.svg)

*Diagram 4 — CoreDNS. Pod naam poochta hai, CoreDNS API se Service dhoond kar ClusterIP deta hai, phir kube-proxy Pod tak pahuncha deta hai.*

### 12.2 Prerequisites — cert + kubeconfig + RBAC (control-plane par)

**Machine: [CONTROL PLANE]** — is section ke saare steps control-plane par hain.

CoreDNS ko bhi API server se authenticate karna hai. Us ki apni identity hai: `system:coredns`.

Certificate banao — `CN=system:coredns`:

**[CONTROL PLANE]** — ye command CoreDNS ke liye client certificate banata hai (`CN=system:coredns`):

```bash
(
cd /etc/kubernetes/pki
sudo openssl genrsa -out coredns.key 2048
sudo openssl req -new -key coredns.key -out coredns.csr -subj "/CN=system:coredns"
sudo openssl x509 -req -in coredns.csr -out coredns.crt \
  -CA ca.crt -CAkey ca.key \
  -days 365
)
```

kubeconfig banao — `/etc/kubernetes/coredns.conf`:

**[CONTROL PLANE]** — ye commands CoreDNS ka kubeconfig banate hain (`/etc/kubernetes/coredns.conf`) — server `127.0.0.1:6443` is liye ke CoreDNS control-plane par hi chalta hai:

```bash
sudo kubectl config set-cluster default \
    --kubeconfig=/etc/kubernetes/coredns.conf \
    --certificate-authority=/etc/kubernetes/pki/ca.crt \
    --embed-certs=true \
    --server=https://127.0.0.1:6443
sudo kubectl config set-credentials default \
    --kubeconfig=/etc/kubernetes/coredns.conf \
    --client-certificate=/etc/kubernetes/pki/coredns.crt \
    --client-key=/etc/kubernetes/pki/coredns.key \
    --embed-certs=true
sudo kubectl config set-context default \
    --kubeconfig=/etc/kubernetes/coredns.conf \
    --cluster=default \
    --user=default
sudo kubectl config use-context default \
    --kubeconfig=/etc/kubernetes/coredns.conf
```

RBAC banao — CoreDNS ko sirf parhne ki permission chahiye (list + watch):

**[CONTROL PLANE]** — ye command CoreDNS ko sirf parhne ki permission deta hai (Services, Endpoints, Pods, Namespaces + EndpointSlices — list + watch):

```bash
kubectl apply -f - <<EOF
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata:
  name: system:coredns
rules:
  - apiGroups: [""]
    resources: ["endpoints", "services", "pods", "namespaces"]
    verbs: ["list", "watch"]
  - apiGroups: ["discovery.k8s.io"]
    resources: ["endpointslices"]
    verbs: ["list", "watch"]
---
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata:
  name: system:coredns
subjects:
  - apiGroup: rbac.authorization.k8s.io
    kind: User
    name: system:coredns
roleRef:
  apiGroup: rbac.authorization.k8s.io
  kind: ClusterRole
  name: system:coredns
EOF
```

> **Samjhao — CN username banta hai:** `subjects` mein `kind: User` hai, `ServiceAccount` nahi. Jab component client certificate se authenticate karta hai, to cert ka Common Name (CN) username ban jata hai. Cert mein `CN=system:coredns` hai, is liye ClusterRoleBinding us user ko permissions deta hai. Yehi pattern Flannel, scheduler, controller-manager mein bhi tha.

> **Samjhao — sirf list + watch kyun:** CoreDNS kuch banata ya badalta nahi — woh sirf Services aur Endpoints ko parhta hai aur un ke hisab se jawab deta hai. Is liye us ko `create`, `update` ya `delete` ki permission nahi chahiye. Jo component sirf parhta hai, us ko sirf parhne ki permission do — yehi least privilege hai.

### 12.3 CoreDNS install karna

**Machine: [CONTROL PLANE]** — CoreDNS control-plane machine par systemd service hai, is liye install bhi yahin hota hai.

**[CONTROL PLANE]** — ye command CoreDNS ka version set karta hai:

```bash
COREDNS_VERSION=1.12.2
```

**[CONTROL PLANE]** — ye commands CoreDNS binary download karke install karte hain:

```bash
cd ~
curl -fsSLO "https://github.com/coredns/coredns/releases/download/v${COREDNS_VERSION}/coredns_${COREDNS_VERSION}_linux_amd64.tgz"
tar xzf coredns_${COREDNS_VERSION}_linux_amd64.tgz
sudo install -m 755 coredns /usr/local/bin
```

> **Note — `cd ~` pehle:** Download hamesha home directory se chalao (Chapter 3, Lesson 06 wali ghalti — root-owned folder mein curl `error 23` deta hai).

CoreDNS ke liye alag system user banao:

**[CONTROL PLANE]** — ye command CoreDNS ke liye alag system user banata hai (login disabled), taake woh root ke tor par na chale:

```bash
sudo adduser \
    --system \
    --group \
    --disabled-login \
    --disabled-password \
    --home /var/lib/coredns \
    coredns
```

kubeconfig us user ko parhne do:

**[CONTROL PLANE]** — ye command kubeconfig ki ownership coredns user ko deta hai, taake woh usay parh sake:

```bash
sudo chown coredns:coredns /etc/kubernetes/coredns.conf
```

> **Samjhao — alag user kyun:** CoreDNS root ke tor par nahi chalega — us ka apna system user hai, apna home hai, login disabled hai. Yehi wohi pattern hai jo etcd ke sath tha (Lesson 05). Har component ka apna user, apni files, apni permissions — ek component compromise ho to doosre ki files nahi khol sakta.

### 12.4 Corefile — CoreDNS ki config

**Machine: [CONTROL PLANE]** — Corefile aur unit file dono control-plane par hain.

CoreDNS **Corefile** se configure hota hai. Banao — `/etc/coredns/Corefile`:

**[CONTROL PLANE]** — ye command CoreDNS ki config folder banata hai:

```bash
sudo mkdir -p /etc/coredns
```

> **Pehle — `bind` wali line apne interface se badlo:** Neeche Corefile mein `bind eth0` likha hai. AWS par interface `ens5` hota hai — apne lab mein `ip -brief addr` se naam check karke wohi likho, warna CoreDNS ghalat interface par sunega aur DNS query pahunche gi hi nahi. (Purane test (2026-11-25) mein `bind ens5` se CoreDNS `.:53 on 172.31.41.45` par utha tha — naye lab mein `.:53 on 172.31.44.204` par uthe ga.)

**[CONTROL PLANE]** — ye command Corefile banata hai (DNS zone, Kubernetes plugin, forward, cache — har line ka matlab neeche breakdown mein hai). Neeche `bind eth0` likha hai — apne lab ke interface se badlo (AWS par `ens5` hota hai, `ip -brief addr` se check karo):

```bash
sudo tee /etc/coredns/Corefile > /dev/null <<'EOF'
.:53 {
    bind eth0
    errors
    health {
        lameduck 5s
    }
    ready
    kubernetes cluster.local in-addr.arpa ip6.arpa {
        kubeconfig /etc/kubernetes/coredns.conf
        pods insecure
        fallthrough in-addr.arpa ip6.arpa
        ttl 30
    }
    forward . /etc/resolv.conf {
        max_concurrent 1000
    }
    cache 30
    loop
    reload
    loadbalance
}
EOF
```

**Corefile breakdown — har line samjhao:**

- `bind eth0` — sirf node ke network interface par suno (sab interfaces par nahi).
- `errors` — errors ko stdout par log karo.
- `health` — health check endpoint expose karo.
- `ready` — readiness endpoint `:8181/ready` par.
- `kubernetes cluster.local` — Kubernetes plugin enable karo: `svc.cluster.local` naam API ko watch karke resolve karo.
- `kubeconfig /etc/kubernetes/coredns.conf` — API server se authenticate karo kubeconfig se (kyunki CoreDNS cluster ke bahar systemd service hai, Pod nahi — Pod hota to ServiceAccount token mount hota).
- `forward . /etc/resolv.conf` — Non-cluster queries (jaise `google.com`) ko node ke upstream DNS ko forward karo.
- `cache 30` — DNS responses 30 second cache karo.
- `loop` — Forwarding loops detect karke roko.
- `reload` — Corefile change ho to automatically reload karo.
- `loadbalance` — A records ki order randomize karo (round-robin).

> **Samjhao — `bind eth0` ka matlab:** CoreDNS sirf us interface par sunta hai jo `eth0` hai. Apne lab mein interface ka naam check karo (`ip -brief addr`) — AWS par interface `ens5` hota hai, `eth0` nahi. Agar bind ghalat interface par ho to DNS query pahunche gi hi nahi. Yehi wohi `eth` wali ghalti hai jo Lesson 05 mein server.cnf ki IP line mein hui thi — interface ka naam andaze se mat likho, `ip` se check karo.

systemd unit file:

> **CONFIRMED — coredns.service unit file ka exact content (lesson page se verbatim fetch, AWS test 2026-11-25)**
>
> Neeche content iximiuz lesson page se verbatim hai (483 bytes, fetch karke verify kiya) — koi download URL nahi, seedha heredoc se file banao:
>
> **[CONTROL PLANE]** — ye command CoreDNS ki unit file banata hai, taake systemd usay `coredns` user ke tor par chala sake:
>
> ```
> sudo tee /etc/systemd/system/coredns.service > /dev/null <<'EOF'
> [Unit]
> Description=CoreDNS DNS server
> Documentation=https://coredns.io
> After=network.target
> After=kube-apiserver.service
> Wants=kube-apiserver.service
>
> [Service]
> CapabilityBoundingSet=CAP_NET_BIND_SERVICE
> AmbientCapabilities=CAP_NET_BIND_SERVICE
> NoNewPrivileges=true
> User=coredns
> WorkingDirectory=/var/lib/coredns
> ExecStart=/usr/local/bin/coredns -conf=/etc/coredns/Corefile
> ExecReload=/bin/kill -SIGUSR1 $MAINPID
> Restart=on-failure
> RestartSec=5
>
> [Install]
> WantedBy=multi-user.target
> EOF
> ```
>
> Samjhao: CoreDNS `coredns` user ke tor par chalta hai, minimum capabilities ke sath — `CAP_NET_BIND_SERVICE` us ko port 53 par sunne deta hai bina root bane. Service kube-apiserver par depend karti hai, aur fail hone par automatically restart hoti hai.

> **Samjhao — least privilege, dobara:** Port 53 privileged hai (1024 se neeche), lekin CoreDNS root nahi hai — sirf ek capability hai. Yehi security ka asal pattern hai: root ki poori taqat nahi, sirf woh ek kaam jo chahiye. `CAP_NET_BIND_SERVICE` ka matlab hai "neeche wale port par sun sakte ho" — aur kuch nahi.

Service start karo:

**[CONTROL PLANE]** — ye commands systemd ko nayi unit file parhate hain aur CoreDNS start + enable karte hain:

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now coredns
```

### 12.5 kubelet ko DNS batana — clusterDNS + clusterDomain

**Machine: [DONO WORKERS] + [CONTROL PLANE]** — 99-dns.conf aur kubelet restart dono workers par hain; resolv.conf check control-plane par (`kubectl exec`) hai.

Pods ko pata hona chahiye ke DNS kahan hai. kubelet har Pod ke `/etc/resolv.conf` mein DNS server likhta hai.

Kubelet config mein set karo (config.d mein nayi file, 99-cri.conf wale pattern se):

- `clusterDNS: [172.31.44.204]` — CoreDNS ka address (control-plane machine ka private IP — naye lab ka example; apne lab ka IP likho).
- `clusterDomain: cluster.local`

> **CONFIRMED — control-plane IP aur file ka naam (AWS test 2026-11-25)**
>
> `172.16.0.2` iximiuz lab ka control-plane IP hai — universal nahi hai. **Apne lab mein apne control-plane VM ka asli IP likho** (`hostname -I` ya `ip -brief addr` se lo). Purane test (2026-11-25) mein control-plane ka private IP `172.31.41.45` tha, wahi likha aur DNS chala tha — naye lab mein `172.31.44.204` hai, wahi likho. Agar ghalat IP likha to Pod ka DNS query kisi aur machine par jaye ga aur naam kabhi resolve nahi hoga.
>
> File ka naam: lesson page par naam nahi likha tha — `99-dns.conf` use kiya (config.d merge pattern se, koi bhi naam chalta hai) aur live verify hua: kubelet restart ke baad naye Pod ki `/etc/resolv.conf` mein `nameserver 172.31.44.204` (naye lab mein; purane test mein `172.31.41.45` tha) aur search domains `default.svc.cluster.local svc.cluster.local cluster.local` aaye. File dono workers par banao:
>
> **[DONO WORKERS]** — ye command kubelet ko DNS batata hai (clusterDNS = control-plane ka IP, clusterDomain = cluster.local), taake naye Pods ki resolv.conf mein sahi nameserver aaye:
>
> ```bash
> sudo tee /var/lib/kubelet/config.d/99-dns.conf > /dev/null <<'EOF'
> apiVersion: kubelet.config.k8s.io/v1beta1
> kind: KubeletConfiguration
>
> clusterDNS:
>   - 172.31.44.204
> clusterDomain: cluster.local
> EOF
> ```
>
> Note: `172.31.44.204` naye lab ka example hai — apne lab mein apne control-plane ka private IP likho (`hostname -I` se lo).

Kubelet restart karo (dono workers par):

**[DONO WORKERS]** — ye commands systemd ko nayi config parhate hain aur kubelet dono workers par restart karte hain, taake naye Pods ko naya DNS mile:

```bash
sudo systemctl daemon-reload
sudo systemctl restart kubelet
```

Check karo — client Pod ke andar:

**[CONTROL PLANE]** — ye command client Pod ke andar ki resolv.conf dikhata hai, taake nameserver aur search domains check ho sakein:

```bash
kubectl exec client -- cat /etc/resolv.conf
```

**Expected:** `nameserver 172.31.44.204` (naye lab ka example; `172.16.0.2` sirf iximiuz lab ka IP tha, tumhara apna IP aaye ga), aur search domains `default.svc.cluster.local svc.cluster.local cluster.local`.

> **Samjhao — resolv.conf kaun likhta hai:** Ye file kubelet likhta hai, har Pod banate waqt. Pod ke andar koi khud DNS set nahi karta — kubelet `clusterDNS` se nameserver aur `clusterDomain` se search domains likhta hai. Is liye kubelet restart ke baad **naye** Pods mein hi naya DNS aaye ga — purane Pods ki resolv.conf nahi badle gi. Isi liye check ke liye naya Pod banao ya purana delete karke dobara banao.

### 12.6 DNS verify karo — 4 naam, ek hi jawab

**Machine: [CONTROL PLANE]** — dono checks `kubectl exec` se hain, control-plane par.

**[CONTROL PLANE]** — ye command client Pod se chhote naam `podinfo` par curl karta hai — ab chalega (DNS ka proof):

```bash
kubectl exec client -- curl -fsS --max-time 5 "http://podinfo:80"
```

**Ab chalega.** Client Pod ne `podinfo` ko Service ke ClusterIP se resolve kiya CoreDNS ke zariye, aur kube-proxy ne traffic ko backend Pod tak pahunchaya.

Baaki 3 forms bhi try karo:

**[CONTROL PLANE]** — ye commands baaki 3 naam forms try karte hain (namespace-qualified, svc, FQDN) — charon ek hi ClusterIP par resolve hone chahiye:

```bash
# Namespace-qualified
kubectl exec client -- curl -fsS --max-time 5 "http://podinfo.default:80"
# With svc prefix
kubectl exec client -- curl -fsS --max-time 5 "http://podinfo.default.svc:80"
# Fully qualified domain name
kubectl exec client -- curl -fsS --max-time 5 "http://podinfo.default.svc.cluster.local:80"
```

**Charon forms ek hi ClusterIP par resolve hote hain.** Chhote forms is liye chalte hain ke `/etc/resolv.conf` mein search domains hain jo kubelet ne likhe hain.

> **Samjhao — search domains kya karte hain:** Pod jab `podinfo` likhta hai to resolver pehle `podinfo.default.svc.cluster.local` try karta hai, phir `podinfo.svc.cluster.local`, phir `podinfo.cluster.local`. Pehla hi match kar jata hai. Is liye chhota naam likhna kaafi hai — poora FQDN likhne ki zaroorat nahi. Lekin doosre namespace ki Service ke liye poora naam likhna parta hai — `podinfo.default` ya FQDN — kyunki search domains sirf apne namespace ke liye hain.

### 12.7 Poori tasveer — ek request ka safar

Client Pod `curl http://podinfo:80` chalata hai:

1. Client Pod ka resolver `/etc/resolv.conf` parhta hai aur pehla search domain lagata hai: `.default.svc.cluster.local`.
2. DNS query `172.31.44.204` (naye lab mein control-plane ka private IP, `clusterDNS` se — `172.16.0.2` sirf iximiuz lab ka IP tha) ko bhejta hai.
3. Packet network se control-plane machine tak jata hai.
4. **CoreDNS** (systemd service) query leta hai aur Kubernetes API se `podinfo` Service dhoondta hai.
5. CoreDNS Service ka ClusterIP wapas deta hai (masalan `10.96.23.42` — example hai, tumhara `kubectl get svc podinfo` se mile ga).
6. Client Pod us ClusterIP `:80` se connect karta hai.
7. **kube-proxy** packet ko intercept karta hai (iptables DNAT) aur us ko podinfo backend Pods mein se ek par bhejta hai.
8. Request Pod tak pahunchti hai, aur jawab wahi rasta wapas aata hai.

> **Bolne wali line:** "Is module ke har networking component ne apna hissa dala: Flannel Pod network ke liye, kube-proxy Service routing ke liye, CoreDNS naam ke liye. Teenon ke baghair ek bhi request poori nahi hoti."

### 12.8 Summary — CoreDNS

- CoreDNS API ko watch karke DNS jawab deta hai. Service ka naam → ClusterIP.
- Corefile plugin-based hai — har line ka matlab hai.
- **Dependency yaad rakho:** CoreDNS ke baghair naam se kuch nahi chalta, sirf IP se. CoreDNS apiserver par dependent hai. CoreDNS band ho to DNS fail, lekin IP se traffic ab bhi chalega — yehi farq hai jo debug karte waqt kaam aata hai.

### Lesson 12 — check list

- [ ] `kubectl exec client -- curl http://podinfo:80` — CoreDNS se pehle fail, baad mein chalega
- [ ] `coredns` service control-plane par active (running) hai
- [ ] Client Pod ki `/etc/resolv.conf` — nameserver control-plane ka IP, search domains `default.svc.cluster.local svc.cluster.local cluster.local`
- [ ] 4 naam forms — `podinfo`, `podinfo.default`, `podinfo.default.svc`, `podinfo.default.svc.cluster.local` — sab chalte hain
- [ ] IP se curl ab bhi chalta hai (CoreDNS band karke check karo — IP wala rasta alag hai)

---

## LESSON 13 — Conclusion

### Overview

Mubarak ho! Ab tumhare paas woh cheez hai jo zyada tar Kubernetes users ne kabhi haath se nahi banayi: ek cluster jis ke internals tum asal mein explain kar sakte ho.

Plain Linux machines se functioning Kubernetes cluster tak, ek component at a time. Koi magic installer nahi, koi invisible defaults nahi. Sirf building blocks aur un ke beech interfaces.

### 13.1 Kya banaya — poora Phase 1 ek nazar mein

| Module | Building blocks | Kyun zaroori hai |
| --- | --- | --- |
| Worker Node | containerd, runc, CNI plugins, kubelet | Yahan Pod YAML se real Linux process banta hai |
| Control Plane | etcd, kube-apiserver, kube-scheduler, kube-controller-manager | Yahan desired state store hoti hai, expose hoti hai, schedule hoti hai, reconcile hoti hai |
| Cluster | TLS bootstrapping, Flannel, kube-proxy, CoreDNS | Yahan alag machines ek Kubernetes cluster ki tarah behave karna shuru karti hain |

### 13.2 Kya seekha — 6 baatein jo yaad rakhni hain

- Kubernetes **monolith nahi hai**. Ye focused components ka set hai jo well-defined APIs se baat karte hain.
- containerd aur kubelet worker-side bridge hain — Kubernetes objects aur real Linux processes ke beech.
- etcd source of truth hai, lekin taqreeban koi us se seedha baat nahi karta. API server us ke samne khara hai aur baaki system ko possible banata hai.
- Scheduler aur controller-manager ka kaam alag hai: ek placement decide karta hai, doosra actual state ko desired state se milata rehta hai.
- Cluster networking ek feature nahi hai. Ye concerns ka stack hai: Pod-to-Pod reachability, Service routing, aur DNS-based discovery.
- Certificates, kubeconfigs, bootstrap tokens, aur RBAC ceremony nahi hain. Yehi woh tareeqa hai jis se components ke beech trust banta hai.

> **Bolne wali line:** "Bohat se 'Kubernetes problems' asal mein bohat aam Linux, networking, ya certificate problems nikaltay hain — jab tumhe pata ho ke kahan dekhna hai. Yehi Very Hard Way ka asal faida hai."

### 13.3 Kya nahi kiya — Phase 1 ki limits (imandari se bolo)

Course mein **nahi hai:** HA control plane, backups, tighter security, monitoring.

Ye deliberate hai — Phase 1 ka maqsad foundation tha, production nahi.

**Phase 2 ka trailer yahin se banao:** HA, multiple etcd, kubeadm/k3s/cloud — wahan production-style cluster deploy karen ge. Conclusion Phase 1 ka end hai, series ka end nahi.

### 13.4 Agle steps — practical exercises (viewer ke liye homework)

1. Cluster dobara banao, is baar memory se ya apni automation se.
2. Apne manual setup ko `kubeadm` se compare karo — pehchano ke woh tumhare liye kya generate karta hai.
3. Ek subsystem replace karo: masalan Flannel + kube-proxy ki jagah Cilium try karo.
4. Production wali cheezein add karo jo course ne chhori hain: highly available control plane, backups, tighter security, monitoring.

**Aakhri exercise (video mein karo):** Ek ek component band karo, aur logs parhne se pehle symptom predict karo. Har flag ya config file yaad rakhne ki zaroorat nahi hai. Jo zaroori hai woh ye hai ke tumhe pata ho ke har component kis cheez ka zimmedar hai, kis par dependent hai, aur us ke gayab hone par failure kaisa dikhta hai. Ye samajh kubeadm use karo ya managed control plane, har jagah kaam aati hai.

### 13.5 Phase 2 ka trailer — Rao bolen ge

> "Phase 1 mein hum ne Kubernetes ko haath se banaya, ek ek component ko dekh kar. Phase 2 mein hum is ko production ki taraf le jayen ge — multiple etcd, multiple master, multiple worker, kubeadm se, k3s se, aur cloud par. Wahan hum woh sab karen ge jo Phase 1 mein chhora tha: HA, backup, aur security — har lesson mein flaw dikha kar us ka fix samjhaya tha."

---

## Dependency map — kaun kis par dependent hai (Module 4)

| Component | Dependent hai | Baghair is ke kya toot-ta hai |
| --- | --- | --- |
| kubelet (worker) | apiserver + containerd | Node register nahi hota, Pod nahi chalta |
| TLS bootstrapping | apiserver + controller-manager (CSR sign) + RBAC | Naya node join nahi kar sakta — cert hi nahi milta |
| controller-manager | apiserver | Node ko Pod CIDR nahi milta — Flannel ke paas subnet hi nahi hota |
| Flannel (flanneld) | apiserver (Node Pod CIDR) + kubelet (CNI config) | Cross-node Pod traffic band — same-node chalta hai, doosre node par timeout |
| kube-proxy | apiserver (Services + EndpointSlices) | ClusterIP timeout — Service sirf ek naam rehta hai, traffic Pod tak nahi jata |
| CoreDNS | apiserver (Services + Endpoints) | Naam se kuch nahi chalta — sirf IP se; DNS fail, baaki traffic chalta hai |
| Pod-to-Pod | Flannel + CNI plugin + Pod CIDR | Pod ban jata hai lekin doosre node se baat nahi kar sakta |
| Service → Pod | kube-proxy + EndpointSlice + Flannel | Naam/IP se Service milti hai lekin backend Pod tak request nahi pahunchti |

**Troubleshooting order — hamesha neeche se upar check karo:** Node NotReady hai? Pehle kubelet, phir CNI config. Pod IP se nahi chal raha? Pehle Flannel, phir routes. ClusterIP timeout? Pehle kube-proxy, phir EndpointSlice. Naam se nahi chal raha? Pehle CoreDNS, phir kubelet ki DNS config, phir resolv.conf.

## Certificate inventory — Module 4 mein naye certs

Chapter 3 wali inventory ke sath ye naye certs bhi yaad rakho (sab 365 din ke hain, CA 3650 din):

| Cert | Location | CN / O | Kaun use karta hai |
| --- | --- | --- | --- |
| apiserver-kubelet-client | /etc/kubernetes/pki/apiserver-kubelet-client.crt | CN=kube-apiserver-kubelet-client, O=system:masters | apiserver → kubelet (logs, exec) |
| kubelet (bootstrap se) | /var/lib/kubelet/pki/ | CN=system:node:<name> | kubelet → apiserver |
| flannel | /etc/kubernetes/pki/flannel.crt | CN=system:flannel | flanneld → apiserver |
| kube-proxy | /etc/kubernetes/pki/kube-proxy.crt | CN=system:kube-proxy | kube-proxy → apiserver |
| coredns | /etc/kubernetes/pki/coredns.crt | CN=system:coredns | CoreDNS → apiserver |

Expiry check: `openssl x509 -in <file> -noout -dates -subject`

**Do CA yaad rakho:** etcd ka apna CA, Kubernetes ka apna CA — alag alag. Milana mat. Aur teesri baat: har component ka CN hi us ki pehchan hai — RBAC binding CN par hoti hai, is liye cert banate waqt CN ghalat likha to permission nahi mile gi.

## Troubleshooting — Module 4

**Machine: [CONTROL PLANE] + [WORKERS]** — neeche har command ke upar comment mein likha hai ke woh kis machine par chalti hai:

```bash
# [DONO WORKERS] — worker services ki haalat dekho:
sudo systemctl status kubelet flanneld kube-proxy
# [CONTROL PLANE] — CoreDNS ki haalat dekho:
sudo systemctl status coredns
# [DONO WORKERS] — kubelet ke logs (worker par):
sudo journalctl -u kubelet -n 100 --no-pager
# [DONO WORKERS] — flanneld ke logs (worker par):
sudo journalctl -u flanneld -n 100 --no-pager
# [DONO WORKERS] — kube-proxy ke logs (worker par):
sudo journalctl -u kube-proxy -n 100 --no-pager
# [CONTROL PLANE] — CoreDNS ke logs (control-plane par):
sudo journalctl -u coredns -n 100 --no-pager
# [CONTROL PLANE] — nodes, CSR, Pods, Service, EndpointSlices:
kubectl get nodes
kubectl get csr
kubectl get pods -o wide
kubectl get svc
kubectl get endpointslices -l kubernetes.io/service-name=podinfo
# [DONO WORKERS] — route table (worker par):
ip route show
# [DONO WORKERS] — KUBE-SERVICES chain (worker par):
sudo iptables -t nat -L KUBE-SERVICES -n | grep podinfo
# [CONTROL PLANE] — Pod ki resolv.conf (kubectl se):
kubectl exec client-worker-1 -- cat /etc/resolv.conf
```

- CSR Pending hai? RBAC bindings check karo (Lesson 09 ke 3 ClusterRoleBindings) — `kubectl get clusterrolebinding | grep -E "kubelet-bootstrap|node-autoapprove"`.
- Node NotReady hai? `kubectl describe node` — NetworkReady=false matlab CNI config missing hai (loopback ya Flannel conflist check karo).
- Cross-node curl timeout? `ip route show` — doosre node ka subnet `flannel.1` par hai ya nahi? Flannel chal raha hai ya nahi? Manual routes to nahi reh gaye?
- ClusterIP timeout? `sudo iptables -t nat -L KUBE-SERVICES -n` — rule hai ya nahi? kube-proxy chal raha hai? EndpointSlice mein Pods hain?
- Naam se fail, IP se chalta hai? `kubectl exec <pod> -- cat /etc/resolv.conf` — nameserver control-plane ka IP hai ya nahi? CoreDNS chal raha hai? Kubelet restart ke baad Pod naya banaya ya purana hi hai?
- Pod ka DNS query kahi nahi ja raha? Corefile mein `bind eth0` — apne lab ka interface naam check karo (`ip -brief addr`) — AWS par `ens5` hota hai.

## Chapter 4 — final check list (poora Phase 1 complete)

- [ ] Lesson 09: bootstrap token + 3 RBAC bindings + TLS bootstrapping 6 steps + CSR Approved,Issued + Node Ready (loopback sirf tab jab `/etc/cni/net.d/` khaali ho) + pehla workload — sab perform hua?
- [ ] Lesson 10: manual bridge (same-node chala, cross-node timeout) → manual routes (proof) → Flannel (cross-node chala) + VXLAN route table — sab perform hua?
- [ ] Lesson 11: Service + ClusterIP timeout (fail) → kube-proxy → KUBE-SERVICES rules → ClusterIP jawab + Pod delete ke baad bhi chalta hai — sab perform hua?
- [ ] Lesson 12: naam se fail → CoreDNS → 4 naam forms chalte hain + poora request path samajh aaya — sab perform hua?
- [ ] Lesson 13: kya banaya / kya seekha / kya nahi kiya / agle steps — sab bola?
- [ ] Har lesson mein fail pehle dikhaya, phir fix, phir check — koi error chhupaya nahi?
- [ ] Har component systemd service hai, koi Pod mein control plane nahi?
- [ ] Koi iximiuz playground / promotion video mein nahi aaya?
- [ ] Har lesson ke end par dependency bola: kaun kis par dependent hai, kiske baghair kya toot-ta hai?
- [ ] Certificates inventory poori hai? (Chapter 3 + Module 4 ke naye certs)
- [ ] Cluster ka final state: 1 control-plane, 2 workers, Flannel, kube-proxy, CoreDNS — sab systemd services, `kubectl get nodes` Ready, `kubectl get pods -A` chal raha hai?

## Cleanup — Chapter 4 hatana (dobara perform karne ke liye)

Chapter 4 dobara zero se perform karna ho, ya VMs ko recording ke liye saaf rakhna ho, to remove script chalao — **[CONTROL PLANE] + [DONO WORKERS]** — har VM par (control-plane par bhi, dono workers par bhi) apni copy karke:

**[CONTROL PLANE] + [DONO WORKERS]** — ye command Chapter 4 ki safai script chalata hai (har VM par apni copy):

```
bash remove-chapter-04.sh
```

Script khud pehchanta hai ke machine control-plane hai ya worker (etcd service se). Script kya hatata hai: Flannel, kube-proxy, CoreDNS (services + unit files + binaries + CNI plugin), Flannel/Kube-proxy/CoreDNS kubeconfigs aur certs, `/etc/flannel`, `/etc/coredns`, CNI conflist/bridge/loopback configs, `flannel.1`/`cni0` interfaces aur Pod routes, coredns user, download ki hui tarballs, aur `br_netfilter` module config. Control-plane par kube-apiserver unit file Chapter 3 (§6.5) wali version par wapas aati hai (Lesson 09 wale 3 flags hat jate hain). Workers par kubelet Chapter 2 wali state par wapas aata hai (unit file, anonymous authnz, static Pod manifest dobara banta hai, bootstrap files hat jati hain). Cluster ke demo workloads (Deployment/Service podinfo, test Pods, worker Nodes) bhi hat jate hain — sirf tab jab `kubectl` control-plane par chalta ho.

**Nahi hatata:** Chapter 2/3 ka kuch bhi — containerd, kubelet, etcd, apiserver, scheduler, controller-manager aur un ka data rehta hai. etcd ka data rehne se cluster state (namespaces, RBAC bindings, bootstrap token Secret) bhi rehti hai — dobara Chapter 4 karne par woh idempotent apply se dobara lag jati hai, rukawat nahi. Poora cluster zero se hatana ho to teeno scripts reverse order mein chalao: pehle `remove-chapter-04.sh`, phir control-plane par `remove-chapter-03.sh`, phir workers par `remove-chapter-02.sh`.

Script kahan hai: `~/workspace/kubernetes-teaching/chapters/remove-chapter-04.sh`

**Aage:** Phase 2 — HA + production-style cluster: multiple etcd on different nodes/VMs, multiple master + worker nodes, kubeadm, k3s, aur cloud. **Update 2026-11-25:** Chapter 4 AWS 3-VM lab par end-to-end test ho gaya — 8 VERIFY boxes resolve ho gaye (upar CONFIRMED), remove script ban gaya aur verify ho gaya.

---

*Kubernetes Andar Se — Chapter 4 (Module 4: Cluster) · Source: Script 02 Lesson 09, Script 03 Lessons 10–13 · Versions: Kubernetes v1.34.0, Flannel v0.27.2, CoreDNS 1.12.2 · v1.1, 2026-11-27 (§9.6: nodes note add hua)*
