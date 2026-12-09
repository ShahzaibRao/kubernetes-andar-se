# Chapter 5 — Capstone: Poora Cluster, Live Demo + Break/Fix

## Kubernetes Andar Se — Very Hard Way (Phase 1) ka finale

> Ye chapter **single-node cluster** par perform hota hai — control plane aur worker ek hi machine par (recording VM). Chapters 2–4 mein jo kuch banaya tha, woh sab is ek machine par khara hai. Agar tumhare paas Chapter 4 wala 3-machine lab (1 control-plane + 2 workers) hai to wahi commands wahan bhi chalengi — bas node ka naam `kubectl get nodes` se lo, `worker-1` / `worker-2` andaze se mat likho.

> **Verification status — imaandari se**
>
> Is chapter ka har command Chapters 2–4 se trace hota hai — koi naya tool, koi nayi file nahi. **2 VERIFY boxes** the: `nslookup` podinfo image mein hai ya nahi (§2.3), aur kubelet read-only port (§4) — ye dono cheezein chapters mein cover nahi hui thin, is liye andaze se nahi likha. **Update 2026-11-25:** dono resolve ho gaye AWS 3-VM test mein — `nslookup` image mein hai (`/usr/bin/nslookup`, FQDN resolve karta hai, chhota naam BusyBox ki wajah se nahi); read-only port `:10255` default ON hai (bina auth ke `/pods`, `/metrics` khulte hain). Break/fix mein sirf `systemctl stop` / `start` hai — koi delete, koi attack, koi jaadu nahi.

## Is chapter mein kya hai

- **Section 1 — Poora safar ek nazar mein:** worker → control plane → cluster → ek page mein.
- **Section 2 — Live demo:** asli app (podinfo) end-to-end — Deployment + Service, DNS naam se, ClusterIP se.
- **Section 3 — Break it / fix it:** ek ek component band karo, symptom dekho, logs parho, fix karo.
- **Section 4 — Ye cluster kya NAHI hai:** honest limits, aur production mein kya alag hota hai.
- **Section 5 — Phase 2 preview:** HA, kubeadm, k3s, cloud — koi command nahi, sirf direction.
- **Section 6 — Final check list:** poora Phase 1, ek jagah.

## Version table (locked)

| Component | Version |
| --- | --- |
| Kubernetes (kubelet, kube-apiserver, kube-scheduler, kube-controller-manager, kube-proxy, kubectl) | v1.34.0 |
| containerd | 2.2.1 |
| runc | v1.4.0 |
| etcd / etcdctl | v3.6.4 |
| Flannel (flanneld) | v0.27.2 |
| CoreDNS | 1.12.2 |
| crictl | v1.34.0 |

---

## 1. Poora safar ek nazar mein

Char chapters mein hum ne alag alag machines par components nahi banaye — hum ne **ek system** banaya hai, ek ek hissa jor kar:

| Chapter | Kya banaya | Us ke baghair kya nahi hota |
| --- | --- | --- |
| Chapter 2 — Worker | containerd, runc, CNI plugins, kubelet | Pod YAML se real Linux process nahi banta |
| Chapter 3 — Control Plane | etcd, kube-apiserver, kube-scheduler, kube-controller-manager | Desired state store, expose, schedule, reconcile nahi hoti |
| Chapter 4 — Cluster | TLS bootstrapping, Flannel, kube-proxy, CoreDNS | Alag machines ek cluster ki tarah behave nahi kartin |
| Chapter 5 — Capstone (ye chapter) | Proof | Sab kuch ek sath kaam karta hai — ya nahi, yehi dekhna hai |

![Poora cluster — Phase 1 complete](diagrams/chapter-04-05-full-cluster.svg)

*Diagram — Poora cluster (Chapter 4 se). Control plane upar, workers neeche, Flannel VXLAN se jure hue. Sab systemd services hain — control plane koi Pod mein nahi.*

### 1.1 Pehle state dekho — cluster zinda hai ya nahi?

Demo se pehle ye teen commands — agar in mein se koi fail ho to pehle us chapter ki troubleshooting dekho, demo par mat jao:

```bash
kubectl get nodes
kubectl get pods -A
kubectl get svc
```

```bash
sudo systemctl status etcd kube-apiserver kube-scheduler kube-controller-manager kubelet flanneld kube-proxy coredns
```

> **Bolne wali line**
>
> "Char chapters, ek cluster. Ab hum proof karen ge ke ye cluster sirf 'chal raha hai' nahi — ye **kaam kar raha hai**. Pehle asli app chalayen ge, phir ek ek component tor kar dikhayen ge ke kya toot-ta hai."

---

## 2. Live demo — real app end-to-end

Demo app wahi **podinfo** hai jo poore course mein use hui hai — `ghcr.io/stefanprodan/podinfo:latest`. Chapter 4 (§11.2) wala Deployment + Service dobara banate hain. Agar Chapter 4 ka Deployment abhi bhi hai to `kubectl apply` idempotent hai — wahi cheez dobara lagaye ga, duplicate nahi banaye ga.

### 2.1 Deployment + Service banao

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

> **Samjhao — is YAML mein kya kya chhupa hai**
>
> Deployment kehta hai "3 replicas chahiye" — controller-manager (Chapter 3, Lesson 08) ReplicaSet banata hai, ReplicaSet Pods banata hai, scheduler (Lesson 07) har Pod ko Node deta hai, kubelet (Chapter 2, Lesson 04) CRI se container chalata hai. Service kehti hai "in Pods ko ek stable naam/IP do" — apiserver ClusterIP deta hai, controller-manager EndpointSlice mein 3 Pods ki list rakhta hai. **Ek YAML, paanch components ka kaam.** Yehi woh chain hai jo char chapters se ban rahi hai.

### 2.2 Pods + Service check karo

```bash
kubectl get pods -l app=podinfo -o wide
kubectl get svc podinfo
kubectl get endpointslices -l kubernetes.io/service-name=podinfo
```

**Expected:** 3 Pods `Running`, Service ko ClusterIP mila hua, EndpointSlice mein 3 Pods hain.

> **Samjhao — EndpointSlice kyun dekho**
>
> Service sirf ek naam hai — asal list EndpointSlice mein hai. Agar EndpointSlice khaali hai to kube-proxy ke paas likhne ke liye koi rule nahi hai, aur ClusterIP timeout kare ga. Is liye ClusterIP test karne se pehle EndpointSlice check karo — yehi woh jagah hai jahan controller-manager ka kaam dikhta hai.

### 2.3 DNS test — naam se

Pod ke andar se naam se request karo — `deploy/podinfo` ka Pod hi client banta hai:

> **Pehle — Deployment ko restart karo (AWS test 2026-11-25)**
>
> Agar `curl http://podinfo:80` se `Could not resolve host: podinfo` aaye aur Pod ki `/etc/resolv.conf` mein `nameserver 127.0.0.53` dikhe (node ka DNS, cluster DNS nahi), to ghabrao mat — Deployment ke Pods Chapter 4 §11.2 mein bane the, **kubelet DNS config (§12.5) se pehle**. kubelet `resolv.conf` sirf Pod banate waqt likhta hai, purane Pods ki nahi badalta. Fix:
>
> ```bash
> kubectl rollout restart deployment/podinfo
> kubectl rollout status deployment/podinfo --timeout=90s
> ```
>
> Naye Pods mein `nameserver` control-plane ka IP hoga, phir neeche wale test chalenge.

```bash
kubectl exec deploy/podinfo -- curl -fsS "http://podinfo:80"
```

**Chalega to DNS kaam kar raha hai.** Pod ne `podinfo` ko CoreDNS se ClusterIP mein badla, phir kube-proxy ne traffic backend Pod tak pahunchaya.

Pod ki `/etc/resolv.conf` dekho — nameserver aur search domains kubelet ne likhe hain:

```bash
kubectl exec deploy/podinfo -- cat /etc/resolv.conf
```

**Expected:** `nameserver` control-plane machine ka IP (clusterDNS, Chapter 4 §12.5), aur search domains `default.svc.cluster.local svc.cluster.local cluster.local`.

Baaki 3 naam forms bhi try karo — charon ek hi ClusterIP par resolve hote hain:

```bash
kubectl exec deploy/podinfo -- curl -fsS --max-time 5 "http://podinfo.default:80"
kubectl exec deploy/podinfo -- curl -fsS --max-time 5 "http://podinfo.default.svc:80"
kubectl exec deploy/podinfo -- curl -fsS --max-time 5 "http://podinfo.default.svc.cluster.local:80"
```

> **CONFIRMED — nslookup podinfo image mein hai (AWS test 2026-11-25)**
>
> `kubectl exec deploy/podinfo -- which nslookup` → `/usr/bin/nslookup` — tool image mein **hai** (BusyBox nslookup). Lekin do baatein yaad rakho:
>
> - **FQDN se kaam karta hai:** `nslookup podinfo.default.svc.cluster.local` → `Address: 10.99.247.131` (Service ka ClusterIP) — CoreDNS se seedha proof.
> - **Chhota naam nahi:** `nslookup podinfo` → `server can't find podinfo.cluster.local: NXDOMAIN`, aur `nslookup podinfo.default` bhi NXDOMAIN. BusyBox nslookup search domains ko us tarah nahi chalata jis tarah glibc resolver (curl) chalata hai — is liye chhote naam `curl http://podinfo:80` se test karo (woh charon forms mein chalta hai), `nslookup` sirf FQDN ke liye use karo.

### 2.4 Service test — ClusterIP se

ClusterIP nikalo, phir us par request karo:

```bash
CLUSTER_IP=$(kubectl get svc podinfo -o jsonpath='{.spec.clusterIP}')
kubectl exec deploy/podinfo -- curl -fsS "http://${CLUSTER_IP}:80"
```

Kai baar chalao — har baar alag Pod jawab de sakta hai (random pick). Yehi load balancing hai, iptables mode mein.

iptables mein rule dekho — ClusterIP kisi machine par nahi hai, woh sirf ek rule hai:

```bash
sudo iptables -t nat -L KUBE-SERVICES -n | grep podinfo
```

> **Bolne wali line**
>
> "ClusterIP kisi machine par nahi hai. Woh sirf ek iptables rule hai. kube-proxy woh rule likhta hai, aur har packet us rule se guzarta hai."

### 2.5 Self-healing bhi dikhao — Pod delete karo, Service chalta rahe

Ek Pod delete karo, phir dobara ClusterIP par request karo:

```bash
POD_NAME=$(kubectl get pods -l app=podinfo -o jsonpath='{.items[0].metadata.name}')
kubectl delete pod $POD_NAME
kubectl get pods -l app=podinfo
kubectl get endpointslices -l kubernetes.io/service-name=podinfo
kubectl exec deploy/podinfo -- curl -fsS "http://${CLUSTER_IP}:80"
```

**Expected:** naya Pod aa jata hai (controller-manager ne replacement banaya), EndpointSlice update hota hai, aur ClusterIP ab bhi jawab deta hai. Client ko kuch pata nahi chalta — woh ClusterIP par hi request bhejta rehta hai.

> **Samjhao — yehi poora chain hai**
>
> Pod delete hote hi controller-manager naya Pod banata hai → EndpointSlice update hota hai → kube-proxy rules dobara likhta hai → traffic naye Pod tak jata hai. Teen lessons ka kaam ek curl mein dikhta hai. Agar is mein se ek bhi component band ho to chain wahin toot-ti hai — aur wahi hum Section 3 mein dikhayen ge.

### 2.6 Poora request path — ek dafa phir, ab sab jor kar

![Demo — ek request ka safar](diagrams/chapter-05-01-demo-flow.svg)

*Diagram 1 — Ek request ka safar. Pehle DNS (CoreDNS), phir data (kube-proxy). Do alag kaam, do alag components.*

Client Pod `curl http://podinfo:80` chalata hai:

1. Resolver `/etc/resolv.conf` parhta hai, search domain lagata hai: `.default.svc.cluster.local`.
2. DNS query control-plane machine ke IP (`clusterDNS`) ko jati hai.
3. **CoreDNS** API se `podinfo` Service dhoond kar us ka ClusterIP deta hai.
4. Client Pod ClusterIP `:80` se connect karta hai.
5. **kube-proxy** packet ko intercept karta hai (iptables DNAT) aur backend Pods mein se ek par bhejta hai.
6. Packet **Flannel** ke banaye hue Pod network se backend Pod tak jata hai (cross-node ho to VXLAN tunnel se).
7. Jawab wahi rasta wapas aata hai.

### Demo — check list

- [ ] Deployment `podinfo` — 3 Pods `Running`
- [ ] Service `podinfo` ko ClusterIP mila, EndpointSlice mein 3 Pods hain
- [ ] `curl http://podinfo:80` Pod ke andar se chalta hai (DNS proof)
- [ ] 4 naam forms chalte hain (`podinfo`, `podinfo.default`, `podinfo.default.svc`, `podinfo.default.svc.cluster.local`)
- [ ] ClusterIP par curl chalta hai, kai baar chalane par alag Pods jawab dete hain
- [ ] `iptables -t nat -L KUBE-SERVICES` mein podinfo ki entry dikhti hai
- [ ] Pod delete karne ke baad replacement aata hai aur ClusterIP ab bhi chalta hai

---

## 3. Break it / fix it — ek component band karo, kya toot-ta hai

**Rules — video mein ye pehle bolo:**

- Ek waqt mein **sirf ek** component band karo. Fix karo, verify karo, phir agla toro.
- Band karne se **pehle symptom predict karo** — phir band karo, phir dekho ke predict sahi tha ya nahi. Yehi asal seekh hai.
- Har test ke baad sab kuch dobara green hona chahiye — `kubectl get nodes` Ready, `kubectl get pods -l app=podinfo` Running, ClusterIP curl chalta hua.
- Sirf `systemctl stop` / `start` — koi file delete nahi, koi config change nahi.

![Break / fix map](diagrams/chapter-05-02-break-fix-map.svg)

*Diagram 2 — Break/fix map. Har component band karne par kya toot-ta hai, aur kya chalta rehta hai.*

### 3.1 kube-scheduler band — naya Pod Pending rehta hai

**Predict karo:** Scheduler naya Pod assign nahi kare ga. Pehle se chalte Pods par koi farq nahi pare ga — woh pehle hi assign ho chuke hain.

Band karo:

```bash
sudo systemctl stop kube-scheduler
sudo systemctl status kube-scheduler
```

**Expected:** `inactive (dead)`.

Naya Pod banao — `nodeName` baghair (Chapter 3 §7.3 wala pattern, naya naam taake purane Pod se clash na ho):

```bash
kubectl apply -f - <<EOF
apiVersion: v1
kind: Pod
metadata:
  name: podinfo-test
spec:
  automountServiceAccountToken: false
  containers:
    - name: podinfo
      image: ghcr.io/stefanprodan/podinfo:latest
EOF
```

```bash
kubectl get pod podinfo-test -o jsonpath='{.spec.nodeName}'
kubectl describe pod podinfo-test
```

**Symptom:** `nodeName` khaali hai, Pod `Pending` hai — aur Events mein **kuch nahi** hai. Koi `FailedScheduling` bhi nahi — kyunki scheduler hai hi nahi jo try kare aur fail ho. Ye farq yaad rakho: scheduler chal raha ho aur node na mile to `FailedScheduling` event aata hai; scheduler band ho to event hi nahi aata, Pod bas khamoshi se Pending rehta hai.

Logs dekho — service band hai, is liye nayi lines nahi aayen gi, sirf band hone se pehle wali dikhen gi:

```bash
sudo journalctl -u kube-scheduler -n 100 --no-pager
```

**Kyun:** Scheduler hi `spec.nodeName` likhta hai (Binding se). Woh band ho to Pod banta hai, lekin kisi Node par assign nahi hota. Controller-manager Pod bana sakta hai, kubelet usay chala sakta hai — lekin beech mein scheduler ke baghair Pod Node tak pahunchta hi nahi.

Fix karo:

```bash
sudo systemctl start kube-scheduler
kubectl get pod podinfo-test -o jsonpath='{.spec.nodeName}'
```

**Expected:** `nodeName` mein node ka naam aa jaye ga — scheduler wapas aate hi Pod ko assign kar de ga. Test Pod hata do:

```bash
kubectl delete pod podinfo-test
```

### 3.2 kubelet band — Node NotReady ho jata hai

**Predict karo:** Node NotReady ho jaye ga. Us Node ke Pods ki status update nahi aaye gi — lekin containers chalte rahen ge, kyunki kubelet band hone se chalta hua container nahi marta.

Band karo (worker machine par — single-node cluster mein wahi machine hai):

```bash
sudo systemctl stop kubelet
```

```bash
kubectl get nodes
```

**Symptom:** Node `NotReady` dikhe ga — thori der mein, jab heartbeat band ho jaye ga. Node ka naam `kubectl get nodes` se lo:

```bash
NODE=$(kubectl get nodes -o jsonpath='{.items[0].metadata.name}')
kubectl describe node $NODE
```

Logs dekho:

```bash
sudo journalctl -u kubelet -n 100 --no-pager
```

**Kyun:** kubelet hi Node ki heartbeat aur status apiserver ko bhejta hai (Chapter 2 §4.1 — Reports step). Woh band ho to apiserver ko pata hi nahi chalta ke Node zinda hai ya nahi — is liye woh usay NotReady kar deta hai. Container ab bhi chal rahe hain, kyunki containerd alag process hai aur kubelet band hone se container nahi marte — yehi woh farq hai jo Chapter 2 mein containerd-shim ke baare mein seekha tha.

Fix karo:

```bash
sudo systemctl start kubelet
kubectl get nodes
```

**Expected:** Node dobara `Ready` ho jaye ga.

> **Note — healthz ab `Unauthorized` dega (AWS test 2026-11-25)**
>
> Chapter 2 (§4.3) mein `curl -k https://localhost:10250/healthz` se `ok` aata tha — kyunki tab kubelet API anonymous thi. Chapter 4 §9.5 ke baad kubelet authentication **x509** hai (anonymous band), is liye bina client cert ke healthz `Unauthorized` deta hai — ye **sahi** hai, kubelet kharab nahi hai. Cert ke sath check karo (worker par, kubelet ka apna client cert):
>
> ```bash
> sudo curl -sk --cert /var/lib/kubelet/pki/kubelet-client-current.pem --key /var/lib/kubelet/pki/kubelet-client-current.pem --cacert /etc/kubernetes/pki/ca.crt https://localhost:10250/healthz
> ```
>
> Is se `ok` aaye ga. Node Ready hona hi kubelet ke theek hone ka asal proof hai.

### 3.3 etcd band — apiserver kuch store nahi kar sakta

**Predict karo:** `kubectl` error dega — apiserver etcd tak nahi pahunch sakta. Chalte Pods chalte rahen ge, lekin cluster mein kuch naya nahi ban paye ga.

Band karo (control-plane machine par) — **flag zaroori hai**:

```bash
sudo systemctl stop --job-mode=ignore-dependencies etcd
```

> **Kyun `--job-mode=ignore-dependencies` — warna demo hi nahi banta (AWS test 2026-11-25)**
>
> Seedha `sudo systemctl stop etcd` chalao ge to systemd apiserver ko bhi band kar de ga — kyunki apiserver unit mein `Requires=etcd.service` hai (Chapter 3 §6.1), aur required unit band hote hi requiring unit bhi band hoti hai. Test mein yehi hua: etcd `active` hi raha (stop job cancel ho gaya), lekin apiserver `deactivating` mein atak gaya, scheduler aur controller-manager bhi mar gaye (restart limit kha kar `inactive`), aur `kubectl` ne `connection refused` diya — matlab §3.4 wala symptom, §3.3 wala nahi. `--job-mode=ignore-dependencies` sirf etcd ko band karta hai, apiserver chalta rehta hai — tabhi asli §3.3 symptom dikhta hai.

```bash
kubectl get nodes
```

**Symptom:** `kubectl` error deta hai — apiserver zinda hai, request le raha hai, lekin jawab nahi de sakta:

```
Error from server (Timeout): the server was unable to return a response in the time allotted, but may still be processing the request (get nodes)
```

Apiserver ke logs mein etcd se connect na hone ki lines dikhen gi:

```bash
sudo journalctl -u kube-apiserver -n 100 --no-pager
```

> **Samjhao — apiserver zinda hai, dimagh band hai**
>
> Apiserver process chal raha hai — woh request sun raha hai. Lekin har request ka jawab etcd se aata hai, aur etcd band hai. Is liye apiserver request le to leta hai, poori nahi kar sakta. Yehi dependency hai: apiserver etcd ke baghair kuch store nahi kar sakta (Chapter 3, dependency map). `connection refused` aur `Timeout` mein farq yaad rakho — refused matlab darwaza band hai (§3.4), Timeout matlab darwaza khula hai lekin peeche dimagh band hai (ye section).

Fix karo:

```bash
sudo systemctl start etcd
bash --login -c "etcdctl endpoint health"
kubectl get nodes
```

**Expected:** `etcdctl endpoint health` healthy bataye ga, aur `kubectl` dobara chalne lage ga.

### 3.4 kube-apiserver band — kubectl kaam hi nahi karta

**Predict karo:** `kubectl` ki har command fail hogi. Chalte Pods chalte rahen ge — kubelet local state se un ko chalata rehta hai, apiserver ke baghair bhi (Chapter 2 ka static Pod bina apiserver ke chalta tha, yehi proof hai).

Band karo:

```bash
sudo systemctl stop kube-apiserver
```

```bash
kubectl get nodes
```

**Symptom:** `kubectl` connection refused deta hai — `:6443` par koi sun hi nahi raha. Koi error object nahi, koi event nahi — seedha connection refused, kyunki darwaza hi band hai.

```bash
sudo systemctl status kube-apiserver
sudo journalctl -u kube-apiserver -n 100 --no-pager
```

**Kyun:** Apiserver hi woh darwaza hai jis se cluster state tak jate hain (Chapter 3, Lesson 06). Woh band ho to scheduler, controller-manager, kubelet — koi bhi apiserver se baat nahi kar sakta. Lekin jo Pods pehle se chal rahe hain, woh chalte rehte hain — kubelet un ko local containerd se chalata hai, apiserver se pooch kar nahi.

Fix karo:

```bash
sudo systemctl start kube-apiserver
kubectl cluster-info
kubectl get nodes
```

**Expected:** `kubectl cluster-info` dobara jawab de, Nodes `Ready` dikhen.

> **Note — stop `deactivating` mein atak sakta hai (AWS test 2026-11-25)**
>
> `systemctl stop kube-apiserver` ke baad service `deactivating (stop-sigterm)` mein 14+ second atki rehti hai (apiserver SIGTERM par foran nahi marta) aur `Job for kube-apiserver.service canceled` dikh sakta hai — ghabrao mat, seedha `sudo systemctl start kube-apiserver` chalao, woh wapas aa jata hai. Start ke baad scheduler aur controller-manager ka status bhi check karo (`sudo systemctl is-active kube-scheduler kube-controller-manager`) — apiserver band rehte hue woh crash-loop karke restart limit kha sakte hain; agar `inactive` dikhen to un ko bhi `start` karo.

### 3.5 Break/fix — check list

- [ ] Scheduler band: naya Pod Pending, koi event nahi — start karne par nodeName aa gaya
- [ ] Kubelet band: Node NotReady — start karne par dobara Ready, `:10250/healthz` se `ok`
- [ ] etcd band: `kubectl` error, apiserver logs mein etcd connection fail — start karne par `etcdctl endpoint health` healthy
- [ ] Apiserver band: `kubectl` connection refused — start karne par `kubectl cluster-info` chalta hai
- [ ] Har test ke baad demo dobara green: `kubectl get pods -l app=podinfo` Running, ClusterIP curl chalta hai

---

## 4. Ye cluster kya NAHI hai — honest limits

Phase 1 ka maqsad foundation tha, production nahi. Video mein ye limits **khud bolo** — chhupana nahi. Jo banda limits jaanta hai, wohi production mein sahi faisle karta hai.

| Limit | Kya matlab hai | Production mein kya alag hota hai |
| --- | --- | --- |
| Single etcd, no quorum | 1 member hai — mar jaye to sab khatam (Chapter 3 §5.1) | 3 ya 5 etcd members, quorum se zinda |
| Kubelet authorization AlwaysAllow | Authentication x509 hai, lekin authorization abhi bhi AlwaysAllow hai (Chapter 4 §9.5) | Authorization webhook / RBAC — har request check hoti hai |
| Manual certs, 365 din | Saare certs haath se banaye, koi rotation automation nahi (sirf kubelet cert rotation auto-approve hai, Chapter 4 §9.4) | Automated rotation, short-lived certs |
| Static token `iximiuz` abhi bhi hai | `/etc/kubernetes/tokens.csv` mein fixed token hai, kabhi rotate nahi hua (Chapter 3 §6.2) | Token file khatam — sirf client certs, short-lived |
| VXLAN traffic plain hai | Flannel overlay encrypt nahi hota (Chapter 4 §10.10) | WireGuard backend ya Cilium — encrypted overlay |
| Koi backup nahi | etcd ka snapshot/backup schedule koi nahi hai | Scheduled etcd snapshots + restore drill |
| Koi monitoring nahi | Metrics, alerts, dashboards kuch nahi hai | Prometheus + Grafana, alerts |
| Lab-specific values | `clusterDNS` aur Corefile `bind` mein lab ke IP/interface hain (Chapter 4 §12.4–12.5) | Har environment ke hisab se config, hardcoded IP nahi |

> **CONFIRMED — kubelet read-only port `:10255` default ON hai (AWS test 2026-11-25)**
>
> Kubelet ka read-only port (`--read-only-port`, aam tor par `:10255`) chapters mein configure nahi hua — aur default se **on** hai. Live check (worker par):
>
> ```bash
> curl -s --max-time 3 http://localhost:10255/healthz
> ```
>
> Jawab: `ok` — bina kisi certificate ya token ke. Aur sirf healthz nahi — `http://localhost:10255/pods` poori PodList deta hai, `/metrics` aur `/stats/summary` bhi `200` dete hain. Matlab: jo bhi worker machine tak pahunch sakta hai, woh bina auth ke Pods aur metrics parh sakta hai. Ye plain HTTP hota hai, TLS nahi.
>
> Video mein yehi bolo — "secure hai" mat kaho. Band karne ke liye kubelet config mein `readOnlyPort: 0` set karo (Chapter 2 wali `70-authnz.conf` jaisi file mein) — ye Phase 2 ki hardening list mein jaye ga.

> **Note — Chapter 4 ke VERIFY boxes**
>
> Chapter 4 ke 8 VERIFY boxes (manual bridge JSON, flanneld/kube-proxy/coredns unit files, kube-proxy config mein `clientConnection.kubeconfig`, control-plane IP, kubelet DNS config file ka naam) **sab resolve ho gaye** — AWS 3-VM test 2026-11-25 mein, Chapter 4 mein CONFIRMED ke sath likhe hain.

---

## 5. Phase 2 preview — aage kya hai

![Phase 2 — HA cluster](diagrams/chapter-05-03-phase2-ha.svg)

*Diagram 3 — Phase 2 ka sketch. Har cheez 2+ dafa — ek mar jaye to doosra sambhal le.*

Phase 1 mein hum ne Kubernetes ko haath se banaya, ek ek component ko dekh kar. Phase 2 mein hum is ko production ki taraf le jayen ge:

- **HA etcd** — alag alag VMs par 3 members, quorum ke sath. Ek mar jaye to cluster chalta rehta hai.
- **Multiple masters** — 2+ control-plane nodes, load balancer ke peeche. Ek master mar jaye to apiserver ab bhi milta hai.
- **Multiple workers** — 2+ nodes, workload distribute hota hai.
- **kubeadm se** — ab jab haath se sab kuch kar liya, to dekho ke kubeadm tumhare liye kya generate karta hai. Har file, har flag pehchano ge — kyunki tum ne woh sab haath se likha hai.
- **k3s se** — lightweight distribution, wahi components, chhota package.
- **Cloud par** — managed control plane ka andar kya hota hai, ab andaza nahi — pata hai.
- **Proxmox lab** — apni VMs par, iximiuz playground ke baghair.

> **Bolne wali line**
>
> "Phase 1 mein hum ne Kubernetes ko haath se banaya, ek ek component ko dekh kar. Phase 2 mein hum is ko production ki taraf le jayen ge — multiple etcd, multiple master, multiple worker, kubeadm se, k3s se, aur cloud par. Wahan hum woh sab karen ge jo Phase 1 mein chhora tha: HA, backup, aur security."

**Viewer ke liye homework (Chapter 4 §13.4 se):**

1. Cluster dobara banao, is baar memory se ya apni automation se.
2. Apne manual setup ko `kubeadm` se compare karo — pehchano ke woh tumhare liye kya generate karta hai.
3. Ek subsystem replace karo: masalan Flannel + kube-proxy ki jagah Cilium try karo.
4. Production wali cheezein add karo jo course ne chhori hain: highly available control plane, backups, tighter security, monitoring.

---

## 6. Final check list — poora Phase 1, ek jagah

### Chapter 2 — Worker

- [ ] containerd 2.2.1 install, service active (running)
- [ ] `ctr run` pehle FAIL hua (runc missing), phir runc 1.4.0 ke baad chala
- [ ] SystemdCgroup = true, restart ke baad service theek
- [ ] nerdctl 2.2.1 install; CNI 1.9.0 install; podinfo :9898 par jawab de raha hai
- [ ] kubelet 1.34.0 install, service active (running)
- [ ] `curl -k https://localhost:10250/healthz` → `ok`
- [ ] Static Pod podinfo chal raha hai — `curl http://localhost:9898` jawab de raha hai
- [ ] `nerdctl ps` khaali, `nerdctl ps --namespace k8s.io` mein podinfo dikha
- [ ] kubeletctl + crictl install, `crictl pods` se Pod dikha

### Chapter 3 — Control Plane

- [ ] etcd healthy hai, TLS par hai, bina client cert ke fail hota hai
- [ ] apiserver :6443 par hai, token auth + Node,RBAC authorization on hai
- [ ] kubectl token se client cert par aa gaya hai, bina insecure flag ke chalta hai
- [ ] `etcdctl get --prefix /registry --keys-only` — objects dikhte hain
- [ ] scheduler Pod ko nodeName likhta hai (nodeName baghair test)
- [ ] ReplicaSet se 3 Pods bante hain, delete karne par replacement aata hai
- [ ] Deployment → ReplicaSet → Pod cascading dikhta hai
- [ ] Chaaron services active (running) hain

### Chapter 4 — Cluster

- [ ] Bootstrap token + 3 RBAC bindings + TLS bootstrapping 6 steps + CSR Approved,Issued
- [ ] Node Ready (loopback sirf tab jab `/etc/cni/net.d/` khaali ho — nerdctl config ho to seedha Ready) + pehla workload chala
- [ ] Manual bridge (same-node chala, cross-node timeout) → manual routes (proof) → Flannel (cross-node chala)
- [ ] `ip route show` — doosre node ka subnet `flannel.1` par dikhta hai
- [ ] Service + ClusterIP timeout (fail) → kube-proxy → KUBE-SERVICES rules → ClusterIP jawab
- [ ] Pod delete karne ke baad EndpointSlice update hua aur ClusterIP ab bhi chalta hai
- [ ] Naam se fail → CoreDNS → 4 naam forms chalte hain + poora request path samajh aaya
- [ ] Har lesson mein fail pehle dikhaya, phir fix, phir check — koi error chhupaya nahi

### Chapter 5 — Capstone (ye chapter)

- [ ] Demo: Deployment 3 Pods Running, Service ClusterIP + EndpointSlice mein 3 Pods
- [ ] DNS: `curl http://podinfo:80` Pod ke andar se chalta hai, 4 naam forms chalte hain
- [ ] Service: ClusterIP curl chalta hai, iptables mein KUBE-SERVICES entry dikhti hai
- [ ] Self-healing: Pod delete karne ke baad replacement aata hai, ClusterIP ab bhi chalta hai
- [ ] Break/fix: scheduler, kubelet, etcd, apiserver — chaaron band kiye, symptom predict kiya, logs parhe, fix kiya, dobara green kiya
- [ ] Limits video mein bole — koi limit chhupayi nahi

### Closing note

Bohat se "Kubernetes problems" asal mein bohat aam Linux, networking, ya certificate problems nikaltay hain — jab tumhe pata ho ke kahan dekhna hai. Yehi Very Hard Way ka asal faida hai.

Kubernetes monolith nahi hai. Ye focused components ka set hai jo well-defined APIs se baat karte hain. containerd aur kubelet worker-side bridge hain — Kubernetes objects aur real Linux processes ke beech. etcd source of truth hai, lekin taqreeban koi us se seedha baat nahi karta — API server us ke samne khara hai. Scheduler placement decide karta hai, controller-manager actual state ko desired state se milata rehta hai. Networking ek feature nahi hai — concerns ka stack hai: Pod-to-Pod reachability, Service routing, aur DNS-based discovery. Certificates, kubeconfigs, bootstrap tokens, aur RBAC ceremony nahi hain — yehi woh tareeqa hai jis se components ke beech trust banta hai.

Har flag ya config file yaad rakhne ki zaroorat nahi hai. Jo zaroori hai woh ye hai ke tumhe pata ho ke har component kis cheez ka zimmedar hai, kis par dependent hai, aur us ke gayab hone par failure kaisa dikhta hai. Ye samajh kubeadm use karo ya managed control plane, har jagah kaam aati hai.

## Cleanup — demo hatana (cluster khara rehta hai)

Chapter 5 kuch install nahi karta — sirf demo + stop/start hai. Demo ke baad cluster waisa hi khara rehta hai jaisa Chapter 4 ke end par tha. Agar demo workload hatana ho to:

```bash
kubectl delete deployment podinfo
kubectl delete service podinfo
kubectl delete pod podinfo-worker-1 podinfo-worker-2 client-worker-1
kubectl delete deployment nginx
```

Aur agar break/fix mein koi component band reh gaya ho to usay start karo aur green verify karo:

```bash
sudo systemctl start etcd kube-apiserver kube-scheduler kube-controller-manager
kubectl get nodes
kubectl get pods -A
```

Poora cluster dobara zero se banana ho to remove scripts chalao (har VM par apni wali): workers par `bash remove-chapter-02.sh` + `bash remove-chapter-04.sh` (worker hissa), control-plane par `bash remove-chapter-03.sh` + `bash remove-chapter-04.sh` (control-plane hissa). Scripts `~/workspace/kubernetes-teaching/chapters/` mein hain.

**Phase 1 complete. Phase 2 mein milte hain.**

---
*Kubernetes Andar Se — Chapter 5 (Capstone) · Source: Chapters 2–4 · Versions: Kubernetes v1.34.0, etcd v3.6.4, Flannel v0.27.2, CoreDNS 1.12.2 · v1.0, 2026-11-25*
