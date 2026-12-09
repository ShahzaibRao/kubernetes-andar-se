Kubernetes Andar Se — Chapter 3

# Module 3: Control Plane
Lessons 05–08

etcd · kube-apiserver · kube-scheduler · kube-controller-manager — haath se install, configure, systemd service, observe. Pehle FAIL dikhao, phir fix karo.

**Kubernetes v1.34.0** **etcd v3.6.4** **containerd 2.2.1**

> **HTML version — Copy button**
>
> Ye HTML file browser mein kholo — **har command block ke upar right side par Copy button** hai. Click karo, command copy ho jaye gi, terminal mein paste karo. PDF mein button possible nahi hai (PDF static hota hai), is liye PDF sirf parhne/print ke liye hai — kaam ke liye HTML version use karo.

> **Verification status — imaandari se**
>
> **Chapter 2 se link:** worker node tayyar hai (containerd 2.2.1 + kubelet v1.34.0, static Pod chal raha hai). Ab hum **control-plane machine** par jate hain. Worker aur control plane **alag machines** hain — yehi bottom-up approach hai.
>
> **Is chapter ka content Script 02 (Lessons 05–08) se liya gaya hai.** Lesson 05–08 ka flow Eilaf ne end-to-end apni taraf se run NAHI kiya — tum perform karne wale pehle shakhs ho. **v2.2 (2026-11-24):** download steps mein `cd ~` add kiya — `/etc/etcd/pki` mein curl `error 23` deta hai (folder etcd user ki hai, write nahi hoti). **v2.1:** server.cnf aur apiserver.cnf ki IP wali line fix ki (`hostname -I`) — AWS par `grep 'eth'` khaali aata tha, openssl `bad ip address` par fail hota tha aur `server.crt` banta hi nahi tha (Lesson 05 perform mein etcd crash loop ki wajah yehi nikli); cert banne ke baad `ls -l` check bhi add kiya. Saare unit files ka content inline hai — koi download URL nahi, 404 ka masla khatam. Jo steps Script mein "perform karke likh do" wale the, un mein se 2 confirm ho gaye (etcd EnvironmentFile, controller-manager signing flags). **v2.3 (2026-11-25):** §6.5 bhi confirm ho gaya — AWS instance (51.21.169.244) par end-to-end test: kubectl client-cert switch kaam karta hai, `kubectl cluster-info` bina insecure flag ke chalta hai, token unset karne ke baad bhi sab chalta hai. **v2.4 (2026-11-27):** §6.1 mein `jq` install add kiya — naye clean control-plane par §6.3 `jq: command not found` se fail hota tha (naye 3-VM verification mein mila).
>
> **Lab:** tumhari apni Proxmox/AWS VM. Viewer WSL / kisi bhi OS par Linux VM par repeat kare.

## Version table (locked)

| Component | Version |
| --- | --- |
| Kubernetes | v1.34.0 |
| etcd | v3.6.4 |
| containerd | 2.2.1 |
| runc | v1.4.0 |
| nerdctl | 2.2.1 |
| CNI plugins | v1.9.0 |
| Flannel | v0.27.2 |
| CoreDNS | 1.12.2 |
| crictl | v1.34.0 |
| auger | 1.0.3 |

## Control plane — poora map ek nazar mein

Control plane ke 4 components hain. Sirf **apiserver** etcd se baat karta hai — baaki sab apiserver se baat karte hain. Yehi access control ka pehla darwaza hai.

![Control plane map](diagrams/chapter-03-01-control-plane-map.svg)

*Diagram 1 — Control plane ka map. Har teer ek API call hai; har call apiserver se guzarti hai.*

## LESSON 05 — etcd (Control Plane ka pehla component)

**etcd** distributed key-value store hai — cluster ke saare state ka primary data store. Configuration, state, metadata — sab yahin hai. Ye cluster ka "source of truth" hai. Originally CoreOS ne banaya, ab CNCF maintain karta hai.

### 5.1 etcd kya hai? Raft aur quorum

- etcd **Raft consensus algorithm** use karta hai taake kai nodes par data consistent rahe.
- Cluster tab tak chalta hai jab tak majority (quorum) healthy ho. **1 member** wala cluster seekhne ke liye hai — 1 mar jaye to sab khatam. **3 members** mein 1 mar sakta hai, **5** mein 2 mar sakte hain. Is liye production mein odd number rakhte hain.
- **Sab se zaroori baat:** sirf kube-apiserver etcd se seedha baat karta hai. Koi aur component seedha etcd ko nahi chhoota.

![etcd Raft quorum and /registry key tree](diagrams/chapter-03-02-etcd-raft.svg)

*Diagram 2 — etcd: Raft quorum + /registry key tree. Kubernetes ke saare objects yahin store hote hain.*

### 5.2 etcd install karna — step by step

```
ETCD_VERSION=v3.6.4
```

```
cd ~
curl -fsSLO https://github.com/etcd-io/etcd/releases/download/${ETCD_VERSION}/etcd-${ETCD_VERSION}-linux-amd64.tar.gz
tar xzvof etcd-${ETCD_VERSION}-linux-amd64.tar.gz
sudo install -m 755 etcd-${ETCD_VERSION}-linux-amd64/{etcd,etcdctl,etcdutl} /usr/local/bin
etcdctl completion bash | sudo tee /etc/bash_completion.d/etcdctl
```

etcd ke liye alag system user banao (etcd apni files ka malik ho, root na ho):

```
sudo adduser \
    --system \
    --group \
    --disabled-login \
    --disabled-password \
    --home /var/lib/etcd \
    etcd
```

systemd unit file — **content neeche hai, koi URL nahi**. Ek paste mein file ban jaye gi:

```
sudo tee /etc/systemd/system/etcd.service > /dev/null <<'EOF'
[Unit]
Description=etcd - Highly-available key value store
Documentation=https://etcd.io
After=network.target
Wants=network-online.target

[Service]
Type=notify

User=etcd
WorkingDirectory=/var/lib/etcd

ExecStart=/usr/local/bin/etcd

Environment=ETCD_DATA_DIR=/var/lib/etcd
EnvironmentFile=-/etc/default/%p

Restart=on-failure
RestartSec=5

LimitNOFILE=65536

[Install]
WantedBy=multi-user.target
EOF
```

> **Video mein kya bolna hai — file ke andar kya hai**
>
> `[Unit]` — naam aur description, network ke baad start ho. `[Service]` — `Type=notify` matlab etcd khud bataye ga ke ready hai; `User=etcd` (root nahi chalata); `WorkingDirectory=/var/lib/etcd` (data yahin store hoga); `ExecStart` — binary ka rasta; `EnvironmentFile=-/etc/default/etcd` — TLS settings §5.4 mein isi file mein jayen ge, is liye ye line zaroori hai; `Restart=on-failure` — mar jaye to dobara uthao. `[Install]` — boot par start ho.

Service start karo:

```
sudo systemctl daemon-reload
sudo systemctl enable --now etcd
```

### 5.3 Pehle plain HTTP par — dekhna ke andar kya hai

Pehle etcd plain HTTP par chalta hai, taake tum dekh sako ke andar kya store hota hai. Ye **seekhne ke liye** hai, production mein nahi.

```
curl http://127.0.0.1:2379/health
etcdctl endpoint health
```

Key-value likho aur parho:

```
etcdctl put foo bar
etcdctl get foo
etcdctl get foo --print-value-only
```

Hierarchical keys samjhao:

```
etcdctl put /foo bar
etcdctl put /foo/bar baz
etcdctl put /foo/bar/baz bat
etcdctl get --prefix /foo --keys-only
```

> **Bolne wali line**
>
> "Yehi key-value pattern hai jo aage /registry ke neeche Kubernetes objects ke liye use hoga. Prefix se poora tree nikal sakte ho."

### 5.4 TLS se secure karna — apna CA, server cert, client cert

etcd ka apna CA hai, Kubernetes wale CA se **alag**. Sirf 2 certificates sign karta hai: etcd ka server cert, aur ek client cert (jo etcdctl aur apiserver share karenge).

CA banao:

```
sudo mkdir -p /etc/etcd/pki
cd /etc/etcd/pki
```

```
sudo openssl genrsa -out ca.key 4096
sudo openssl req -x509 -new -nodes -key ca.key -out ca.crt -subj "/CN=etcd" -sha256 -days 3650
```

Server cert ke liye config file (SANs mein localhost, hostname, 127.0.0.1, ::1, aur host ka eth IP):

```
cat <<EOF | sudo tee server.cnf
[ req ]
default_bits       = 2048
distinguished_name = req_distinguished_name
req_extensions     = req_ext
prompt             = no

[ req_distinguished_name ]
CN = server

[ req_ext ]
subjectAltName = @alt_names

[ alt_names ]
DNS.1 = localhost
DNS.2 = $(hostname)
IP.1  = 127.0.0.1
IP.2  = ::1
IP.3 = $(hostname -I | awk '{print $1}')
EOF
```

> **Zaroori fix — IP wali line (Lesson 05 perform mein mila)**
>
> Pehle yahan `ip ... | grep 'eth'` likha tha — AWS par interface ka naam `eth0` nahi, `ens5` hota hai, is liye grep se kuch nahi milta tha, `IP.3` khaali rehta tha, aur openssl `bad ip address` keh kar fail ho jata tha — `server.crt` banta hi nahi tha. `hostname -I` interface ka naam dekhe baghair pehla IP deta hai, is liye ye line ab theek hai.

```
sudo openssl genrsa -out server.key 2048
sudo openssl req -new -key server.key -out server.csr -config server.cnf
sudo openssl x509 -req -in server.csr -out server.crt \
  -CA ca.crt -CAkey ca.key \
  -days 365 -extfile server.cnf -extensions req_ext
```

Check karo — `server.crt` bana ya nahi. Agar file na ho to aage mat barho, wapas upar wale step ki output dekho:

```
ls -l server.crt
```

```
sudo chown -R etcd:etcd .
```

Client cert — CA se client certificate banao, CN=client:

```
sudo openssl genrsa -out client.key 2048
sudo openssl req -new -key client.key -out client.csr -subj "/CN=client"
sudo openssl x509 -req -in client.csr -out client.crt \
  -CA ca.crt -CAkey ca.key \
  -days 365
```

Client key sab users ko readable rakho taake etcdctl chala sake:

```
sudo chmod 644 client.key
```

etcd ko TLS par lao:

```
cat <<EOF | sudo tee -a /etc/default/etcd

ETCD_LISTEN_CLIENT_URLS=https://0.0.0.0:2379

ETCD_CLIENT_CERT_AUTH=true
ETCD_CERT_FILE=/etc/etcd/pki/server.crt
ETCD_KEY_FILE=/etc/etcd/pki/server.key
ETCD_TRUSTED_CA_FILE=/etc/etcd/pki/ca.crt

ETCD_NAME=$(hostname)
ETCD_ADVERTISE_CLIENT_URLS=https://$(hostname):2379

EOF
```

```
sudo systemctl restart etcd
```

> **Confirmed — EnvironmentFile pehle se hai**
>
> Upar wali unit file mein `EnvironmentFile=-/etc/default/etcd` pehle se likha hai, is liye neeche wali TLS settings load hongi. Phir bhi check kar lo:
>
> ```
> grep -i environmentfile /etc/systemd/system/etcd.service
> ```

etcdctl ke liye environment variables set karo (taake har baar cert flags na likhne paden):

```
cat <<EOF | tee -a $HOME/.bashrc $HOME/.profile

export ETCDCTL_CACERT=/etc/etcd/pki/ca.crt
export ETCDCTL_CERT=/etc/etcd/pki/client.crt
export ETCDCTL_KEY=/etc/etcd/pki/client.key
export ETCDCTL_ENDPOINTS=https://127.0.0.1:2379
EOF
```

Check karo:

```
bash --login -c "etcdctl endpoint health"
```

> **Samjhao — TLS sirf encryption nahi hai**
>
> mTLS se client authentication bhi hoti hai. `ETCD_CLIENT_CERT_AUTH=true` ka matlab hai: bina client cert ke koi etcd ko chhoo bhi nahi sakta. Is liye sirf apiserver ke paas client cert hai.

**Perform karke verify karo:** `etcdctl endpoint health` TLS ke baad chalna chahiye; bina client cert ke `curl https://127.0.0.1:2379/health` fail hona chahiye — yehi mTLS ka proof hai.

### 5.5 Summary — etcd

- etcd cluster state ka single source of truth hai, Raft se consistent, quorum se zinda.
- Sirf apiserver us se baat karta hai.
- TLS + mTLS se encrypted aur authenticated hai. Apna CA alag hai.
- **Dependency yaad rakho:** etcd ke baghair apiserver kuch store nahi kar sakta. etcd mar jaye to cluster ka dimagh mar jata hai — is liye Phase 2 mein HA aur backup aaye ga.

### Lesson 05 — check list

- [ ] `etcdctl endpoint health` — healthy
- [ ] `etcdctl put foo bar` + `get foo` — kaam karta hai
- [ ] Bina client cert ke `curl https://127.0.0.1:2379/health` — fail hota hai (mTLS proof)
- [ ] `sudo systemctl status etcd` — active (running)

## LESSON 06 — kube-apiserver (Control plane ka dil)

**kube-apiserver** control plane ka frontend aur central hub hai. Cluster ki har operation isi se guzarti hai. Yehi woh component hai jo etcd se seedha baat karta hai, aur baaki sab us se baat karte hain.

Har request **3 darwazon** se guzarti hai: **authentication** (tum kaun ho), **authorization** (tum kya kar sakte ho), **validation** (request sahi hai ya nahi) — phir ja kar state tak pahunchti hai.

![apiserver request pipeline and two CAs](diagrams/chapter-03-03-apiserver-pipeline.svg)

*Diagram 3 — Har request 3 darwazon se guzarti hai. Do alag CA: etcd ka apna, Kubernetes ka apna.*

### 6.1 Install karna

Pehle `jq` install karo — ye §6.3 aur §6.6 mein JSON output parhne ke liye chahiye (fresh VM par pehle se nahi hota):

```bash
sudo apt update && sudo apt install -y jq
```

```
KUBE_VERSION=v1.34.0
```

```
cd ~
curl -fsSLO https://dl.k8s.io/${KUBE_VERSION}/bin/linux/amd64/kube-apiserver
sudo install -m 755 kube-apiserver /usr/local/bin
```

> **Trap — download hamesha home directory mein karo**
>
> Agar tum `/etc/etcd/pki` jaisi folder mein ho to curl `Failure writing output (23)` dega — woh folder `etcd` user ki hai, ubuntu user wahan file nahi likh sakta. Is liye har download se pehle `cd ~` karo — upar wali command mein ye line pehle se hai.

systemd unit file — **content neeche hai, koi URL nahi**. Note karo: asli unit file ka ExecStart khaali hai (`/usr/local/bin/kube-apiserver`), flags hum khud is line mein likhte hain:

```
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
    --etcd-servers=https://127.0.0.1:2379

EnvironmentFile=-/etc/default/%p

Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
```

> **Video mein kya bolna hai — file ke andar kya hai**
>
> `After=etcd.service` + `Requires=etcd.service` — apiserver etcd ke baghair uth hi nahi sakta, yehi dependency hai. ExecStart mein 2 kaam: **Service IPs** (`--service-cluster-ip-range=10.96.0.0/12`) aur **ServiceAccount keys** (sa.pub/sa.key — token sign karne ke liye), aur **etcd se baat** (ca.crt + client.crt + client.key — wahi client cert jo §5.4 mein banaya tha).

Service-account keys banao:

```
sudo mkdir -p /etc/kubernetes/pki
cd /etc/kubernetes/pki
```

```
sudo openssl genrsa -out sa.key 2048
sudo openssl rsa -in sa.key -pubout -out sa.pub
```

```
cd
```

Upar wali file ke ExecStart mein ye flags pehle se likhe hain — dobara likhne ki zaroorat nahi.

> **Samjhao**
>
> `10.96.0.0/12` woh range hai jahan se Service IPs milengi. Pehla address `10.96.0.1` `kubernetes` Service ko jaye ga — is liye woh apiserver cert ke SANs mein hona chahiye (neeche §6.5 dekho).

Service start karo:

```
sudo systemctl daemon-reload
sudo systemctl enable --now kube-apiserver
```

### 6.2 Authentication aur authorization — staged, pehle fail dikhao

Default mein anonymous + AlwaysAllow ka combination invalid hai — apiserver anonymous ko khud disable kar deta hai. Is liye pehle token lagate hain.

Static token file banao:

```
echo "iximiuz,admin,admin,system:masters" | sudo tee /etc/kubernetes/tokens.csv
```

Unit file **dobara likho** — purani overwrite ho jaye gi. Baaki sab waisa hi hai, sirf 3 lines add hui hain (auth ke liye):

```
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
    --authorization-mode=Node,RBAC

EnvironmentFile=-/etc/default/%p

Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF
```

> **Samjhao**
>
> Authorization modes order mein evaluate hote hain, aur default deny hai. `Node` kubelet ko apne Node tak limit karta hai, `RBAC` baaki sab ko role se control karta hai.

Restart karo:

```
sudo systemctl daemon-reload
sudo systemctl restart kube-apiserver
```

### 6.3 curl se API se seedha baat karna

Bina token ke fail hona chahiye — dikhao:

```
curl -f -k https://localhost:6443/api/v1/namespaces
```

Token ke sath chalega:

```
curl -f -k -H "Authorization: Bearer iximiuz" https://localhost:6443/api/v1/namespaces
```

```
curl -f -k https://127.0.0.1:6443/api/v1/namespaces \
    -H "Authorization: Bearer iximiuz" \
    | jq -r '.items[].metadata.name'
```

Namespace banao, parho, patch karo — sab curl se:

```
curl -f -k https://127.0.0.1:6443/api/v1/namespaces \
    -H "Authorization: Bearer iximiuz" \
    -X POST \
    -H "Content-Type: application/json" \
    -d '{
      "apiVersion": "v1",
      "kind": "Namespace",
      "metadata": {
        "name": "test-curl"
      }
    }'
```

```
curl -f -k https://127.0.0.1:6443/api/v1/namespaces/test-curl \
    -H "Authorization: Bearer iximiuz" | jq
```

```
curl -f -k https://127.0.0.1:6443/api/v1/namespaces/test-curl \
    -H "Authorization: Bearer iximiuz" \
    -X PATCH \
    -H "Content-Type: application/merge-patch+json" \
    -d '{"metadata": {"labels": {"foo": "bar"}}}'
```

```
curl -f -k https://127.0.0.1:6443/api/v1/namespaces/test-curl \
    -H "Authorization: Bearer iximiuz" | jq '.metadata.labels'
```

> **Bolne wali line**
>
> "kubectl bhi andar se yahi karta hai — HTTP request bhejta hai. kubectl koi jaadu nahi hai, ye API ka dostana chehra hai."

### 6.4 kubectl — CLI install aur pehla kubeconfig

```
KUBE_VERSION=v1.34.0
```

```
cd ~
curl -fsSLO https://dl.k8s.io/${KUBE_VERSION}/bin/linux/amd64/kubectl
sudo install -m 755 kubectl /usr/local/bin
kubectl completion bash | sudo tee /etc/bash_completion.d/kubectl
```

Pehla kubeconfig — token + insecure-skip-tls-verify (seekhne ke liye, production mein **kabhi nahi**):

```
kubectl config set-cluster default \
    --insecure-skip-tls-verify \
    --server=https://localhost:6443
kubectl config set-credentials default --token=iximiuz
kubectl config set-context default --cluster=default --user=default
kubectl config use-context default
```

Check karo:

```
kubectl cluster-info
kubectl get namespaces
kubectl create namespace test-kubectl
kubectl get namespace test-kubectl
```

### 6.5 TLS se secure karna — Kubernetes CA, apiserver cert, admin cert

Kubernetes CA banao (ye etcd wale CA se **alag** hai):

```
sudo mkdir -p /etc/kubernetes/pki
cd /etc/kubernetes/pki
```

```
sudo openssl genrsa -out ca.key 2048
sudo openssl req -x509 -new -nodes -key ca.key -out ca.crt -subj "/CN=kubernetes" -sha256 -days 3650
```

apiserver cert ke liye config (SANs yaad rakho — yehi woh list hai jo aksar bhool jati hai):

```
cat <<EOF | sudo tee apiserver.cnf
[ req ]
default_bits       = 2048
distinguished_name = req_distinguished_name
req_extensions     = req_ext
prompt             = no

[ req_distinguished_name ]
CN = kube-apiserver

[ req_ext ]
subjectAltName = @alt_names

[ alt_names ]
DNS.1 = localhost
DNS.2 = kubernetes
DNS.3 = kubernetes.default
DNS.4 = kubernetes.default.svc
DNS.5 = kubernetes.default.svc.cluster.local
DNS.6 = control-plane
IP.1  = 127.0.0.1
IP.2  = ::1
IP.3  = 10.96.0.1
IP.4  = $(hostname -I | awk '{print $1}')
EOF
```

> **Yehi fix yahan bhi — IP wali line**
>
> `grep 'eth'` AWS par khaali aata hai (interface `ens5` hota hai) — is liye `hostname -I` use karo, warna openssl `bad ip address` par fail hoga aur `apiserver.crt` nahi banega.

```
sudo openssl genrsa -out apiserver.key 2048
sudo openssl req -new -key apiserver.key -out apiserver.csr -config apiserver.cnf
sudo openssl x509 -req -in apiserver.csr -out apiserver.crt \
  -CA ca.crt -CAkey ca.key \
  -days 365 -extfile apiserver.cnf -extensions req_ext
```

Check karo — `apiserver.crt` bana ya nahi:

```
ls -l apiserver.crt
```

Admin cert — `O=system:masters` yaad rakho, yehi RBAC group hai:

```
sudo openssl genrsa -out admin.key 2048
sudo openssl req -new -key admin.key -out admin.csr -subj "/CN=admin/O=system:masters"
sudo openssl x509 -req -in admin.csr -out admin.crt \
  -CA ca.crt -CAkey ca.key \
  -days 365
```

```
sudo chmod 644 admin.key
```

> **Samjhao — O field ka jaadu**
>
> Certificate mein `O=system:masters` likha hai, RBAC us field ko user ka group parhta hai. `system:masters` group ko cluster-admin milta hai. Is liye admin cert se har kaam ho jata hai — aur is liye is cert ko sambhal kar rakhna hai.

Unit file **dobara likho** — TLS wali 3 lines add hui hain:

```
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
```

> **Note**
>
> Bina TLS flags ke apiserver khud self-signed cert bana leta hai — unreliable authentication, client warnings. Is liye hum apne cert lagate hain.

Restart karo, phir kubectl ko token se hata kar CA + client cert par lao:

```
sudo systemctl daemon-reload
sudo systemctl restart kube-apiserver
```

> **VERIFY — kubectl ko client cert par lana — CONFIRMED 2026-11-25 (AWS test)**
>
> Neeche wale commands scheduler wale kubeconfig pattern (§7.2) se banaye gaye hain — AWS instance par end-to-end test mein kaam karte hain: `kubectl cluster-info` bina `--insecure-skip-tls-verify` ke chalta hai, server `https://127.0.0.1:6443` ho jata hai, aur `client-certificate-data` + `client-key-data` embed hote hain. Note: switch ke baad purana `token:` kubeconfig mein para rehta hai (set-credentials usay nahi hatata) — kubectl phir bhi chalta hai, lekin saaf karne ke liye `kubectl config unset users.default.token` chalao; us ke baad bhi sab kaam karta hai (test kiya hua).
>
> ```
> kubectl config set-cluster default \
>     --certificate-authority=/etc/kubernetes/pki/ca.crt \
>     --embed-certs=true \
>     --server=https://127.0.0.1:6443
> kubectl config set-credentials default \
>     --client-certificate=/etc/kubernetes/pki/admin.crt \
>     --client-key=/etc/kubernetes/pki/admin.key \
>     --embed-certs=true
> kubectl config set-context default --cluster=default --user=default
> kubectl config use-context default
> ```
>
> Check karo: `kubectl cluster-info` ab CA verify karke chalna chahiye, bina `--insecure-skip-tls-verify` ke. Agar token ab bhi kubeconfig mein para ho to `kubectl config unset users.default.token` se hatao.

### 6.6 Data etcd mein — /registry ke neeche protobuf

Namespace banaya tha, woh etcd mein kahan gaya? Dekho:

```
etcdctl get --prefix /registry --keys-only
etcdctl get --prefix /registry/namespaces --keys-only
etcdctl get /registry/namespaces/default --print-value-only
```

> **Trap — `error reading server preface: EOF` aaye to**
>
> Is ka matlab hai etcdctl TLS ke baghair (plain HTTP) ja raha hai ya client cert nahi de raha. Pehle check karo ke is shell mein vars hain:
>
> ```
> env | grep ETCDCTL
> ```
>
> Agar khaali aaye to vars load karo — ya to `source ~/.bashrc` karo ya **nayi shell kholo** (purani shell mein §5.4 wale vars nahi hote). Phir dobara chalao. etcd ke log mein is waqt `rejected connection ... TLS handshake` dikhe ga — woh isi reject ki nishani hai, koi kharabi nahi.

> **Note — `source ~/.bashrc` interactive shell mein chalta hai**
>
> Terminal mein khuli shell interactive hoti hai, wahan `source ~/.bashrc` se vars lag jate hain. Agar tum commands kisi script ya one-liner ssh se chala rahe ho (non-interactive shell), to `.bashrc` ke upar wala interactive-check vars ko rok deta hai — us soorat mein `bash --login -c "etcdctl endpoint health"` use karo (login shell `.profile` se vars parhta hai, jahan hum ne vars likhe hain).

Objects **protobuf** mein store hote hain, plain JSON nahi. Is liye seedha parhna mushkil hai.

**auger 1.0.3** se decode karo — pehle install karo (chapter mein install step missing tha):

```
cd ~
curl -fsSLO https://github.com/etcd-io/auger/releases/download/v1.0.3/auger_1.0.3_linux_amd64.tar.gz
tar xzvof auger_1.0.3_linux_amd64.tar.gz
sudo install -m 755 auger /usr/local/bin
auger version
```

> **Note — auger kahan se aaya**
>
> auger ab `etcd-io/auger` par hai — purana `jpbetz/auger` repo archived ho gaya hai. Version 1.0.3 hi hai (verify kiya hua).

Decode karo — `etcdctl get` ka output pipe karo, khaali `auger decode` stdin par wait kare ga:

```
etcdctl get /registry/namespaces/default | auger decode
etcdctl get /registry/namespaces/default | auger decode -o json | jq
```

> **Bolne wali line**
>
> "kubectl kehte hai ke namespace ban gaya. etcd kehte hai ke /registry/namespaces/test-curl ke neeche ek protobuf blob para hai. Dono ek hi sach hain, do zubaanon mein."

### 6.7 Summary — apiserver

- apiserver hi woh darwaza hai jis se cluster state tak jate hain. Sirf wahi etcd se baat karta hai.
- Har request authn → authz → validation se guzarti hai.
- TLS encryption + certificate authentication dono deta hai.
- kubectl API ka dostana chehra hai, kubeconfig us ka address book hai.
- **Dependency yaad rakho:** etcd ke baghair apiserver kuch store nahi kar sakta. apiserver ke baghair koi component kuch nahi kar sakta — scheduler, controller-manager, kubelet sab isi se baat karte hain.
- Config paths: `/etc/kubernetes/pki/{ca.crt,ca.key,apiserver.crt,apiserver.key,admin.crt,admin.key,sa.pub,sa.key}`, `/etc/kubernetes/tokens.csv`, `/etc/systemd/system/kube-apiserver.service`, `/etc/etcd/pki/{ca.crt,client.crt,client.key}`. Port `:6443`.

### Lesson 06 — check list

- [ ] Bina token ke `curl https://localhost:6443/api/v1/namespaces` — fail hota hai
- [ ] Token ke sath — namespaces list aati hai
- [ ] `kubectl cluster-info` + `kubectl get namespaces` — chalte hain
- [ ] `kubectl create namespace test-kubectl` — banta hai
- [ ] TLS ke baad `kubectl cluster-info` bina insecure flag ke — chalta hai
- [ ] `etcdctl get --prefix /registry/namespaces --keys-only` — namespaces dikhte hain

## LESSON 07 — kube-scheduler

**kube-scheduler** ka kaam hai naye banne wale Pods ko Nodes par assign karna. Bas. Woh Pod nahi chalata, woh sirf decide karta hai ke Pod kis Node par chalega.

![Scheduler Binding flow](diagrams/chapter-03-04-scheduler-binding.svg)

*Diagram 4 — Scheduler: Pod → watch → Node chuno → Binding likho. Bas itna hi kaam hai.*

### 7.1 Scheduler install karne se PEHLE — woh sirf ek field likhta hai

> **Pehle ye karo — default ServiceAccount banao**
>
> Pod banane se pehle ye command chalao, warna `serviceaccount "default" not found` aaye ga:
>
> ```
> kubectl create serviceaccount default
> kubectl get serviceaccount
> ```
>
> **Kyun?** `default` ServiceAccount controller-manager banata hai — aur woh Lesson 08 mein install hoga, abhi nahi. `automountServiceAccountToken: false` se farq nahi parta — apiserver Pod create karte waqt SA ko lookup karta hi hai. Lesson 08 ke baad ye kaam khud hone lage ga.

Pehle ye demo karo: Pod banao, us ka `spec.nodeName` khaali hoga:

```
kubectl apply -f - <<EOF
apiVersion: v1
kind: Pod
metadata:
  name: podinfo-unscheduled
spec:
  automountServiceAccountToken: false
  containers:
    - name: podinfo
      image: ghcr.io/stefanprodan/podinfo:latest
EOF
```

```
kubectl get pod podinfo-unscheduled -o jsonpath='{.spec.nodeName}'
```

**Output khaali hai — Pod unscheduled hai.**

Haath se ek fake Node banao (abhi koi asli worker nahi hai):

```
kubectl apply -f - <<EOF
apiVersion: v1
kind: Node
metadata:
  name: worker-01
status:
  capacity:
    cpu: "4"
    memory: 8Gi
    pods: "110"
  allocatable:
    cpu: "4"
    memory: 8Gi
    pods: "110"
  conditions:
    - type: Ready
      status: "True"
EOF
```

> **Kyun — capacity aur allocatable zaroori hain**
>
> Scheduler node ki `status.allocatable` se dekhta hai ke kitne Pod fit honge. Agar capacity/allocatable khaali ho to scheduler samajhta hai ke node par **0 Pod** fit honge — aur `FailedScheduling: Too many pods` de ga. Asli cluster mein ye kubelet bharta hai; fake node mein humein khud likhna parta hai.

Agar node pehle se bana hua hai (baghair capacity ke) to us ka status patch karo — `kubectl apply` dobara status nahi badalta:

```
kubectl patch node worker-01 --subresource=status --type=merge -p '{"status":{"capacity":{"cpu":"4","memory":"8Gi","pods":"110"},"allocatable":{"cpu":"4","memory":"8Gi","pods":"110"}}}'
```

> **Trap — node par not-ready taint lag sakti hai**
>
> Node banane ke baad taints check karo — agar `node.kubernetes.io/not-ready` taint lagi ho to scheduler Pod ko us node par nahi bhejega (`FailedScheduling: had untolerated taint`). Manifest mein taint nahi likhi — phir bhi node par aa sakti hai:
>
> ```
> kubectl get node worker-01 -o jsonpath='{.spec.taints}'
> kubectl taint nodes worker-01 node.kubernetes.io/not-ready-
> ```
>
> **Wajah (AWS test 2026-11-25 se pata chali):** taint apiserver ke built-in admission plugin **`TaintNodesByCondition`** lagata hai — apiserver start hote waqt log mein dikhta hai (`Loaded 13 mutating admission controller(s)... TaintNodesByCondition...`). Node create karte waqt plugin Ready condition nahi dekh pata (manifest mein `Ready: True` likha ho to bhi), is liye `node.kubernetes.io/not-ready:NoSchedule` taint laga deta hai. Pod ki default toleration sirf `NoExecute` ke liye hoti hai, is liye ye `NoSchedule` taint scheduling rok deti hai. Taint hatane ke baad wapas nahi aati — aur node ki kisi bhi update (jaise §7.1 wala capacity status patch) par admission dobara check karke khud bhi hata sakta hai, is liye kabhi ye taint "khud hi gayab" bhi lage gi.

Direct `nodeName` se Pod banao:

```
kubectl apply -f - <<EOF
apiVersion: v1
kind: Pod
metadata:
  name: podinfo-node-name
spec:
  nodeName: worker-01
  automountServiceAccountToken: false
  containers:
    - name: podinfo
      image: ghcr.io/stefanprodan/podinfo:latest
EOF
```

```
kubectl get pod podinfo-node-name -o jsonpath='{.spec.nodeName}'
```

Ab manual **Binding** se unscheduled Pod ko assign karo — yehi woh kaam hai jo scheduler karta hai:

```
curl -f -k https://127.0.0.1:6443/api/v1/namespaces/default/pods/podinfo-unscheduled/binding \
    --cacert /etc/kubernetes/pki/ca.crt \
    --cert /etc/kubernetes/pki/admin.crt \
    --key /etc/kubernetes/pki/admin.key \
    -X POST \
    -H "Content-Type: application/json" \
    -d '{
      "apiVersion": "v1",
      "kind": "Binding",
      "metadata": {
        "name": "podinfo-unscheduled"
      },
      "target": {
        "apiVersion": "v1",
        "kind": "Node",
        "name": "worker-01"
      }
    }'
```

```
kubectl get pod podinfo-unscheduled -o jsonpath='{.spec.nodeName}'
kubectl get pods -o wide
```

> **Bolne wali line**
>
> "Scheduler ka poora kaam yehi hai — Binding subresource se `spec.nodeName` likhna. Pod mostly immutable hoti hai, is liye poora Pod update nahi, sirf Binding se node set karte hain. Ye samajh lo to scheduling ka aadha raaz khul gaya."

### 7.2 Scheduler install karna

```
KUBE_VERSION=v1.34.0
```

```
cd ~
curl -fsSLO https://dl.k8s.io/${KUBE_VERSION?}/bin/linux/amd64/kube-scheduler
sudo install -m 755 kube-scheduler /usr/local/bin
```

> **Note — `${KUBE_VERSION?}`**
>
> `?` ka matlab hai: agar `KUBE_VERSION` set nahi hai to shell error dega. Is liye pehle wali line (`KUBE_VERSION=v1.34.0`) zaroor chalao, warna download fail hoga.

systemd unit file — **content neeche hai, koi URL nahi**:

```
sudo tee /etc/systemd/system/kube-scheduler.service > /dev/null <<'EOF'
[Unit]
Description=Kubernetes Scheduler
Documentation=https://kubernetes.io
After=kube-apiserver.service
Wants=kube-apiserver.service

[Service]
ExecStart=/usr/local/bin/kube-scheduler --kubeconfig=/etc/kubernetes/scheduler.conf

Restart=on-failure
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF
```

Scheduler ke liye certificate banao — `CN=system:kube-scheduler`:

```
cd /etc/kubernetes/pki
sudo openssl genrsa -out scheduler.key 2048
sudo openssl req -new -key scheduler.key -out scheduler.csr -subj "/CN=system:kube-scheduler"
sudo openssl x509 -req -in scheduler.csr -out scheduler.crt \
  -CA ca.crt -CAkey ca.key \
  -days 365
```

```
cd
```

kubeconfig banao — `/etc/kubernetes/scheduler.conf`:

```
sudo kubectl config set-cluster default \
    --kubeconfig=/etc/kubernetes/scheduler.conf \
    --certificate-authority=/etc/kubernetes/pki/ca.crt \
    --embed-certs=true \
    --server=https://127.0.0.1:6443
sudo kubectl config set-credentials default \
    --kubeconfig=/etc/kubernetes/scheduler.conf \
    --client-certificate=/etc/kubernetes/pki/scheduler.crt \
    --client-key=/etc/kubernetes/pki/scheduler.key \
    --embed-certs=true
sudo kubectl config set-context default \
    --kubeconfig=/etc/kubernetes/scheduler.conf \
    --cluster=default \
    --user=default
sudo kubectl config use-context default \
    --kubeconfig=/etc/kubernetes/scheduler.conf
```

> **Samjhao — `--embed-certs=true` kyun**
>
> kubeconfig file mein certs embed ho jate hain, alag files ka rasta nahi rakhna padta. File kahin bhi le jao, certs sath hain.

Service start karo:

```
sudo systemctl daemon-reload
sudo systemctl enable --now kube-scheduler
```

### 7.3 Scheduling dekhna

> **Test sahi tarah karo — nodeName baghair Pod banao**
>
> Check wale Pod mein `nodeName: worker-01` mat likhna. Asli test ye hai: `nodeName` ke **baghair** Pod banao, phir dekho ke scheduler khud `nodeName` likhta hai ya nahi. Agar tum `nodeName` likh kar banao ge to scheduler ka kaam test hi nahi hoga.

```
kubectl apply -f - <<EOF
apiVersion: v1
kind: Pod
metadata:
  name: podinfo-scheduler
spec:
  automountServiceAccountToken: false
  containers:
    - name: podinfo
      image: ghcr.io/stefanprodan/podinfo:latest
EOF
```

```
kubectl get pod podinfo-scheduler -o jsonpath='{.spec.nodeName}'
```

**Expected:** `worker-01` aaye. Pod **Pending** rahe ga — kyunki us Node se koi kubelet attached nahi hai. Ye theek hai, yehi lesson hai: scheduler ne apna kaam kar diya (node chun liya), ab kubelet ka kaam baaki hai.

> **Agar nodeName khaali rahe — Events mein wajah dekho**
>
> `kubectl describe pod podinfo-scheduler` mein `FailedScheduling` ki wajah dekho:
>
> - `untolerated taint {node.kubernetes.io/not-ready: }` — node par not-ready taint hai: `kubectl taint nodes worker-01 node.kubernetes.io/not-ready-` (agar "not found" aaye to taint pehle hi hat chuki hai — doosra point dekho)
> - `Too many pods` — fake node ki `status.allocatable` khaali hai, scheduler samajhta hai 0 Pod fit honge. §7.1 wala status patch chalao, phir scheduler khud bind kar de ga.

> **Samjhao — scheduler decide kaise karta hai**
>
> Unscheduled Pods ko watch karta hai, phir resources, node affinity, Pod priorities aur doosre factors dekh kar best Node chunta hai. Default scheduler ko custom scheduler se replace bhi kar sakte ho — scheduling framework is ke liye bana hai.

### 7.4 Summary — scheduler

- Scheduler sirf ek field likhta hai: `spec.nodeName`, Binding se.
- Woh Pod nahi chalata, woh sirf jagah decide karta hai.
- **Dependency yaad rakho:** Scheduler apiserver ke baghair kuch nahi dekh sakta. Scheduler ke baghair Pod unscheduled rehta hai — banta hai, chalta nahi.

### Lesson 07 — check list

- [ ] `kubectl get pod podinfo-unscheduled -o jsonpath='{.spec.nodeName}'` — pehle khaali, Binding ke baad `worker-01`
- [ ] `kubectl get pod podinfo-scheduler -o jsonpath='{.spec.nodeName}'` — `worker-01` (scheduler ne khud likha)
- [ ] podinfo-scheduler **Pending** hai — theek hai, kubelet abhi attached nahi
- [ ] `sudo systemctl status kube-scheduler` — active (running)

## LESSON 08 — kube-controller-manager

**kube-controller-manager** woh component hai jo Kubernetes ko "simple data store" se "self-healing, declarative system" banata hai. Ye core control loops chalata hai.

![Reconciliation loop and cascading](diagrams/chapter-03-05-reconciliation-loop.svg)

*Diagram 5 — Reconciliation loop (Observe → Compare → Act) aur cascading: Deployment → ReplicaSet → Pod → kubelet.*

### 8.1 Reconciliation loop kya hai?

- Har controller ek loop mein kaam karta hai: **Observe → Compare → Act.**
- Desired state (tum ne kaha 3 replicas chahiye) vs Actual state (kitne chal rahe hain) — farq ho to controller farq khatam karta hai.
- Controllers 3 qisam ke hote hain: **Core** (ReplicaSet, Deployment, Job, Namespace, ServiceAccount, Node Lifecycle), **Cloud** (cloud-controller-manager, cloud-specific logic), **Custom** (operators, tumhare apne resources ke liye).
- **Cascading composition samjhao:** Deployment → ReplicaSet banata hai → ReplicaSet Pod banata hai → Scheduler Node chunta hai → kubelet container chalata hai. Har controller sirf apna kaam karta hai, doosre par bharosa karta hai.

### 8.2 Controller ke baghair zindagi — pehle demo karo

ReplicaSet banao, 3 replicas:

```
kubectl apply -f - <<EOF
apiVersion: apps/v1
kind: ReplicaSet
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
      automountServiceAccountToken: false
      containers:
        - name: podinfo
          image: ghcr.io/stefanprodan/podinfo:latest
EOF
```

```
kubectl get replicaset podinfo
kubectl get pods -l app=podinfo
```

**Output: No resources found.** API server ne ReplicaSet store kar liya, lekin Pod kisi ne nahi banaye. Kyunki Pod banana controller ka kaam hai, apiserver ka nahi. Yehi farq hai jo log bhool jate hain.

### 8.3 Install karna

```
KUBE_VERSION=v1.34.0
```

```
cd ~
curl -fsSLO https://dl.k8s.io/${KUBE_VERSION?}/bin/linux/amd64/kube-controller-manager
sudo install -m 755 kube-controller-manager /usr/local/bin
```

systemd unit file — **content neeche hai, koi URL nahi**. Saare flags pehle se andar hain — CSR signing aur ServiceAccount keys ke flags bhi:

```
sudo tee /etc/systemd/system/kube-controller-manager.service > /dev/null <<'EOF'
[Unit]
Description=Kubernetes Controller Manager
Documentation=https://kubernetes.io
After=kube-apiserver.service
Wants=kube-apiserver.service

[Service]
ExecStart=/usr/local/bin/kube-controller-manager \
    --allocate-node-cidrs=true \
    --client-ca-file=/etc/kubernetes/pki/ca.crt \
    --cluster-cidr=10.244.0.0/16 \
    --cluster-name=kubernetes \
    --cluster-signing-cert-file=/etc/kubernetes/pki/ca.crt \
    --cluster-signing-key-file=/etc/kubernetes/pki/ca.key \
    --controllers=*,bootstrapsigner,tokencleaner \
    --kubeconfig=/etc/kubernetes/controller-manager.conf \
    --root-ca-file=/etc/kubernetes/pki/ca.crt \
    --service-account-private-key-file=/etc/kubernetes/pki/sa.key \
    --service-cluster-ip-range=10.96.0.0/12 \
    --use-service-account-credentials=true

Restart=on-failure
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF
```

Certificate banao — `CN=system:kube-controller-manager`:

```
(
cd /etc/kubernetes/pki
sudo openssl genrsa -out controller-manager.key 2048
sudo openssl req -new -key controller-manager.key -out controller-manager.csr -subj "/CN=system:kube-controller-manager"
sudo openssl x509 -req -in controller-manager.csr -out controller-manager.crt \
  -CA ca.crt -CAkey ca.key \
  -days 365
)
```

kubeconfig banao — `/etc/kubernetes/controller-manager.conf` (scheduler wale pattern se):

```
sudo kubectl config set-cluster default \
    --kubeconfig=/etc/kubernetes/controller-manager.conf \
    --certificate-authority=/etc/kubernetes/pki/ca.crt \
    --embed-certs=true \
    --server=https://127.0.0.1:6443
sudo kubectl config set-credentials default \
    --kubeconfig=/etc/kubernetes/controller-manager.conf \
    --client-certificate=/etc/kubernetes/pki/controller-manager.crt \
    --client-key=/etc/kubernetes/pki/controller-manager.key \
    --embed-certs=true
sudo kubectl config set-context default \
    --kubeconfig=/etc/kubernetes/controller-manager.conf \
    --cluster=default \
    --user=default
sudo kubectl config use-context default \
    --kubeconfig=/etc/kubernetes/controller-manager.conf
```

> **Samjhao — controller-manager ke flags mein 3 cheezein khaas hain**
>
> `--cluster-signing-cert-file` (CSR sign karne ke liye CA cert), CA private key (CSR sign karne ke liye), aur ServiceAccount tokens sign karne ke liye private key. Har controller apne service account se authenticate karta hai.

> **Confirmed — signing flags pehle se file mein hain**
>
> Upar wali file mein `--cluster-signing-cert-file`, `--cluster-signing-key-file` aur `--service-account-private-key-file` pehle se likhe hain. CSR signing Lesson 09 mein kaam aaye ga. Note karo: `--cluster-cidr=10.244.0.0/16` bhi yahin hai — Node ko Pod network ka /24 slice yahin se mile ga.

Service start karo:

```
sudo systemctl daemon-reload
sudo systemctl enable --now kube-controller-manager
```

### 8.4 Controllers in action — self-healing aur cascading

Ab wahi ReplicaSet ke Pods dikhen ge:

> **Note — Pods aane mein 10–20 second lag sakte hain**
>
> Controller-manager start hote hi Pods foran nahi bante — us ko pehle apiserver se ReplicaSet parhna, phir Pods banana, phir scheduler ko assign karna hota hai. Agar start ke foran baad `kubectl get pods -l app=podinfo` par `No resources found` aaye to ghabrao mat — 15 second ruk kar dobara chalao. AWS test (2026-11-25) mein Pods ~15 second baad aaye the.

```
kubectl get pods -l app=podinfo
```

**Expected: 3 Pods.** Ek Pod delete karo, replacement aaye ga:

```
POD_NAME=$(kubectl get pods -l app=podinfo -o jsonpath='{.items[0].metadata.name}')
kubectl delete pod $POD_NAME
kubectl get pods -l app=podinfo
```

> **Note — delete kiya hua Pod `Terminating` mein atak sakta hai**
>
> `kubectl get pods` mein delete kiya hua Pod `Terminating` status mein dikhe ga aur wahan atka rahe ga — ye is setup mein **normal** hai. Pod ko asal mein maar kar confirm karna kubelet ka kaam hai, aur is VM par kubelet nahi hai (Chapter 2 ka worker alag machine hai). Self-healing ka proof replacement Pod hai: ReplicaSet ne delete hote hi naya Pod bana diya (`DESIRED 3, CURRENT 3`), purana `Terminating` us ka rasta nahi rokta. Agar Terminating Pod ko zabardasti hatana ho to `kubectl delete pod <name> --force --grace-period=0` chalao — lekin seekhne ke liye usay rehne do, yehi dikhata hai ke controller aur kubelet ke kaam alag hain.

> **Bolne wali line**
>
> "Tum ne Pod delete kiya, controller ne wapas bana diya. Tum ne kuch nahi kaha, controller ne desired state dekhi (3 chahiye), actual dekha (2 hain), farq khatam kar diya. Yehi self-healing hai."

Deployment se cascading dekho:

```
kubectl apply -f - <<EOF
apiVersion: apps/v1
kind: Deployment
metadata:
  name: nginx
spec:
  replicas: 2
  selector:
    matchLabels:
      app: nginx
  template:
    metadata:
      labels:
        app: nginx
    spec:
      automountServiceAccountToken: false
      containers:
        - name: nginx
          image: nginx:latest
EOF
```

```
kubectl get deployment nginx
kubectl get replicasets -l app=nginx
kubectl get pods -l app=nginx
```

> **Trap — nginx Pods `NODE <none>` + `FailedScheduling` dikhen to (AWS test 2026-11-25)**
>
> Ye **expected** hai, koi ghalti nahi. Fake node worker-01 ke peeche koi kubelet nahi hai, is liye woh apna status/lease kabhi renew nahi karta. Node banne ke ~2 minute baad Node Lifecycle Controller (controller-manager ke andar) us ko **NotReady** mark kar deta hai — `Ready` condition `Unknown`, reason `NodeStatusUnknown`, message `Kubelet stopped posting node status` — aur `node.kubernetes.io/unreachable:NoSchedule` taint laga deta hai. Us ke baad banne wale naye Pods (jaise nginx wale) schedule nahi hote: `0/1 nodes are available: 1 node(s) had untolerated taint {node.kubernetes.io/unreachable: }`.
>
> Cascading ka proof phir bhi poora hai: Deployment ne ReplicaSet banaya, ReplicaSet ne Pods banaye — Pods **exist** karte hain, sirf kisi node par assign nahi hue. Podinfo wale Pods pehle assign ho gaye the (node tab Ready tha), is liye un ka `NODE worker-01` dikhta hai. Asli workers Chapter 4 mein join honge — tab scheduler Pods ko real nodes par bhejega, aur fake node worker-01 ko Chapter 4 mein delete kar denge.

> **Samjhao**
>
> Deployment ne ReplicaSet banaya, ReplicaSet ne Pods banaye. Tum ne sirf Deployment kaha tha, baaki controllers ne apna apna kaam kiya.

### 8.5 Summary — controller-manager

- Ek binary mein darjanon controllers hain, operational simplicity ke liye.
- Reconciliation loop hi Kubernetes ko declarative banata hai.
- **Dependency yaad rakho:** controller-manager ke baghair API sirf store hai, system nahi. Scheduler ke baghair Pod assign nahi hota, controller-manager ke baghair Pod banta hi nahi. Dono apiserver par dependent hain.
- **Aage ka ishara:** controller-manager CSR sign bhi karta hai (Lesson 09 mein kaam aaye ga) aur Node ko Pod network ka /24 slice bhi deta hai (`--allocate-node-cidrs`, 10.244.0.0/16).

### Lesson 08 — check list

- [ ] `kubectl get pods -l app=podinfo` — 3 Pods
- [ ] Ek Pod delete karo — replacement aa jata hai (self-healing)
- [ ] `kubectl get deployment nginx` + `get replicasets -l app=nginx` + `get pods -l app=nginx` — cascading dikhta hai
- [ ] `sudo systemctl status kube-controller-manager` — active (running)

## Dependency map — kaun kis par dependent hai

![Startup and dependency order](diagrams/chapter-03-06-startup-order.svg)

*Diagram 6 — Startup order = dependency order. Koi component apne dependency se pehle nahi uth sakta.*

| Component | Dependent hai | Baghair is ke kya toot-ta hai |
| --- | --- | --- |
| etcd | kuch nahi (single member) | apiserver kuch store nahi kar sakta — cluster ka dimagh band |
| apiserver | etcd | koi component kuch nahi kar sakta — scheduler, controller, kubelet sab isi se baat karte hain |
| scheduler | apiserver | Pod unscheduled rehta hai — banta hai, chalta nahi |
| controller-manager | apiserver | ReplicaSet/Deployment se Pod nahi banta, CSR sign nahi hota, Node ko Pod CIDR nahi milta |
| kubelet (worker) | apiserver + containerd | Node register nahi hota, Pod nahi chalta |

## Certificate inventory — kaunsa cert kahan hai

| Cert | Location | CN / O | Kaun use karta hai |
| --- | --- | --- | --- |
| etcd CA | /etc/etcd/pki/ca.crt | CN=etcd | etcd server + client certs sign karta hai |
| etcd server | /etc/etcd/pki/server.crt | CN=server | etcd |
| etcd client | /etc/etcd/pki/client.crt | CN=client | etcdctl + apiserver |
| K8s CA | /etc/kubernetes/pki/ca.crt | CN=kubernetes | saare K8s component certs sign karta hai |
| apiserver | /etc/kubernetes/pki/apiserver.crt | CN=kube-apiserver | apiserver TLS |
| admin | /etc/kubernetes/pki/admin.crt | CN=admin, O=system:masters | kubectl admin (RBAC group system:masters) |
| scheduler | /etc/kubernetes/pki/scheduler.crt | CN=system:kube-scheduler | kube-scheduler |
| controller-manager | /etc/kubernetes/pki/controller-manager.crt | CN=system:kube-controller-manager | kube-controller-manager |
| apiserver-kubelet-client | /etc/kubernetes/pki/apiserver-kubelet-client.crt | CN=kube-apiserver-kubelet-client, O=system:masters | apiserver → kubelet |
| kubelet (bootstrap se) | /var/lib/kubelet/pki/ | CN=system:node:<name> | kubelet → apiserver |

Sab certs 365 din ke hain (CA 3650 din). Expiry check: `openssl x509 -in <file> -noout -dates -subject`

**Do CA yaad rakho:** etcd ka apna CA, Kubernetes ka apna CA — alag alag. Milana mat.

## Troubleshooting — control plane

```
sudo systemctl status etcd kube-apiserver kube-scheduler kube-controller-manager
sudo journalctl -u kube-apiserver -n 100 --no-pager
sudo journalctl -u etcd -n 100 --no-pager
bash --login -c "etcdctl endpoint health"
kubectl cluster-info
kubectl get nodes
kubectl get csr
```

- Apiserver nahi uth raha? Pehle etcd check karo — apiserver ka sab se pehla dependency etcd hai.
- CSR Pending hai? RBAC bindings check karo (Lesson 09 ke 3 ClusterRoleBindings).
- Node NotReady hai? `kubectl describe node` — NetworkReady=false matlab CNI config missing hai.

## Chapter 3 — final check list

- [ ] etcd healthy hai, TLS par hai, bina client cert ke fail hota hai
- [ ] apiserver :6443 par hai, token auth + Node,RBAC authorization on hai
- [ ] kubectl token se client cert par aa gaya hai, bina insecure flag ke chalta hai
- [ ] `etcdctl get --prefix /registry --keys-only` — objects dikhte hain
- [ ] scheduler Pod ko nodeName likhta hai (nodeName baghair test)
- [ ] ReplicaSet se 3 Pods bante hain, delete karne par replacement aata hai
- [ ] Deployment → ReplicaSet → Pod cascading dikhta hai
- [ ] Chaaron services active (running) hain

## Cleanup — Chapter 3 hatana (dobara perform karne ke liye)

Chapter 3 dobara zero se perform karna ho, ya VM ko recording ke liye saaf rakhna ho, to remove script chalao (VM par copy karke):

```
bash remove-chapter-03.sh
```

Script kya hatata hai: chaaron services + unit files (etcd, kube-apiserver, kube-scheduler, kube-controller-manager), saare binaries (`/usr/local/bin` se), etcd system user + group, `/etc/etcd`, `/etc/kubernetes`, `/var/lib/etcd` (is se cluster ka saara state — namespaces, Pods, ReplicaSets — bhi khatam ho jata hai), `/etc/default/etcd`, kubeconfig (`~/.kube`), `.bashrc`/`.profile` se ETCDCTL lines, aur download ki hui tarballs/binaries. End mein khud verification karta hai — `CLEAN` aaye to VM saaf hai, dobara perform kar sakte ho.

Script kahan hai: `~/workspace/kubernetes-teaching/chapters/remove-chapter-03.sh`

**Aage:** Chapter 4 = Module 4 (Lessons 09–13) — worker join, Flannel network, kube-proxy, CoreDNS. Chapter 3 perform + test karke batana, phir Chapter 4 dun ga.

---
Kubernetes Andar Se — Chapter 3 (Module 3: Control Plane) · Source: Script 02, Lessons 05–08 · Versions: Kubernetes v1.34.0, etcd v3.6.4 · v2.4, 2026-11-27 (naye 3-VM verification: §6.1 mein jq install add hua)
