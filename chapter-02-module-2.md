# Chapter 2 — Module 2: Worker Node (containerd + kubelet)
## Kubernetes Andar Se — Very Hard Way (Phase 1)

> Chapter 1 ke baad ye Chapter 2 hai: pehla asli component (containerd) aur doosra (kubelet). End mein tumhare node par ek Pod chal raha hoga — bina kisi API server ke.

## Verification status (imaandari se)

- **Lesson 03 + Lesson 04 — dono poori VM-verified hain** (2026-11-25, AWS test instance 51.21.169.244, Ubuntu 22.04): containerd 2.2.1, runc FAIL phir fix, nerdctl + CNI, podinfo :9898 par 200; kubelet 1.34.0 active, healthz `ok`, static Pod `podinfo-ip-172-31-41-45` Running, `curl -k https://<ip>:10250/pods` se Pod dikhta hai, `sudo crictl pods` aur `kubeletctl pods` se bhi dikhta hai. Is test mein mile fixes chapter mein lag gaye hain: `apt update` pehle, config.toml §3.2 mein, nerdctl 2.2.1 ka naya error text, kubeletctl `--server` bare host, crictl `sudo` ke sath.
- **crictl install command Script 01 mein nahi tha** (sirf `crictl pods` likha tha) — ye gap hai, is liye install step + config file is chapter mein add ki hai (URL verify karke).

## Is chapter mein kya hai

- **Lesson 03 — containerd:** worker node ka pehla component. Install, FAIL, fix, nerdctl, CNI, podinfo live.
- **Lesson 04 — kubelet:** node agent. Install, insecure API :10250, static Pod, namespace ka farq, CRI + pause container, kubeletctl/crictl.

**Pattern har lesson mein:** Download → Haath se Configure → systemd service ki tarah Run → Observe karo ke kya hua. Har lesson mein ek cheez pehle FAIL karke dikhao, phir fix karo.

---

## LESSON 03 — containerd

### 3.1 containerd kya hai?

- containerd ek **high-level container runtime** hai. Ye Docker se nikla tha, ab CNCF maintain karta hai.
- Kubernetes mein ye 5 kaam karta hai:
  1. **Container Lifecycle Management:** container banana, start, stop, delete karna.
  2. **Image Management:** registry se image pull karna, store karna, manage karna.
  3. **Storage Management:** container filesystem aur volume mounts sambhalna.
  4. **Network Management:** CNI plugins ke sath mil kar container networking karna.
  5. **Runtime Management:** low-level runtime (runc) se baat karna.
- **Kya vs Kaise:** containerd decide karta hai **KYA** karna hai (kaunsa container, kaunsi image, kaunsa network, kaunsa storage). runc karta hai **KAISE** (process kaise banega, isolation kaise hogi).
- containerd khud container process start NAHI karta. Woh kaam woh OCI runtime ko deta hai.

```text
kubelet
  │ CRI
  ▼
containerd ── image pull + store
  │
  ▼
containerd-shim
  │
  ▼
runc ──▶ container

CNI plugins (/opt/cni/bin) — network
```

![containerd stack](diagrams/chapter-02-01-containerd-stack.svg)

*Diagram — containerd stack: CLI se kernel tak. containerd KYA karta hai, runc KAISE.*

### 3.2 containerd install karna — step by step

**Pehle host tools install karo — YE STEP MISS MAT KARNA.** CNI bridge plugin ko NAT/masquerade ke liye `iptables` chahiye hota hai. Agar `iptables` na ho to `nerdctl run` is error par fail hota hai: `failed to call cni.Setup: plugin type="bridge" failed (add): failed to locate iptables`. (VM par verify hua: bina iptables ke `nerdctl run hello-world` fail, install ke baad chal gaya.) `jq` bhi chahiye — Chapter 2 mein output parhne ke liye use hota hai.

```bash
CONTAINERD_VERSION=2.2.1
```

```bash
sudo apt update
sudo apt install -y iptables jq
```

> **Trap — fresh VM par `apt install` fail hota hai:** naye AWS VM par apt cache khaali hoti hai, is liye `sudo apt install -y iptables` seedha chalao to `E: Package 'iptables' has no installation candidate` aaye ga. Pehle `sudo apt update` zaroor chalao, phir install karo. (AWS test VM par verify hua: 2026-11-25.)

```bash
curl -fsSLO "https://github.com/containerd/containerd/releases/download/v${CONTAINERD_VERSION}/containerd-${CONTAINERD_VERSION}-linux-amd64.tar.gz"
sudo tar xzvfC "containerd-${CONTAINERD_VERSION}-linux-amd64.tar.gz" /usr/local
```

- systemd unit file download karo (tarball mein service file NAHI hoti):

```bash
sudo wget -P /etc/systemd/system "https://raw.githubusercontent.com/containerd/containerd/v${CONTAINERD_VERSION}/containerd.service"
```

- containerd ki default config file banao — **ye step miss mat karna, warna §3.4 wala sed `config.toml: No such file or directory` de ga:**

```bash
sudo mkdir -p /etc/containerd
containerd config default | sudo tee /etc/containerd/config.toml > /dev/null
wc -l /etc/containerd/config.toml
```

- Service start karo:

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now containerd
```

- Check karo:

```bash
sudo systemctl status containerd
sudo journalctl -u containerd.service
```

- **Bolne wali line:** "Mubarak ho, containerd chal raha hai — lekin abhi is se container nahi chalega, kyunki OCI runtime abhi nahi hai. Yehi hum agle step mein dekhte hain."

### 3.3 containerd ke sath interact karna — `ctr`

- containerd ka apna CLI hai `ctr`. Ye Docker CLI jaisa nahi, ye low-level hai.
- `ctr` ko pehle image **manually pull** karni padti hai, phir run karna padta hai:

```bash
sudo ctr images pull ghcr.io/sagikazarmark/docker-hello-world:latest
```

```bash
sudo ctr run --rm ghcr.io/sagikazarmark/docker-hello-world:latest hello
```

- **Ye command FAIL hogi — aur fail honi chahiye, video mein dikhao:**

```text
ctr: failed to create shim task: OCI runtime create failed:
unable to retrieve OCI runtime error
(open /run/containerd/io.containerd.runtime.v2.task/default/hello/log.json: no such file or directory):
exec: "runc": executable file not found in $PATH
```

- Samjhao: containerd ne image pull kar li, lekin process banane ke liye runc chahiye, jo abhi nahi hai. Is liye fail hua.

### 3.4 OCI runtime install karna — runc, aur containerd-shim kya hai?

- **OCI Runtime Specification:** ye standard batata hai ke low-level par container kaise banta, start hota, manage hota hai. Is se containerd kisi bhi OCI-compliant runtime ke sath kaam kar sakta hai, bina code change kiye.
- Pehle Docker Engine monolithic tha — sab kuch ek jagah. Phir ecosystem ne modular tareeqa apnaya: high-level runtime (containerd) + low-level runtime (runc) + network (CNI).
- **containerd-shim kya hai?** Ye containerd aur OCI runtime ke beech halka sa bridge process hai. Ye container ko chalata rehta hai agar containerd crash bhi ho jaye, I/O sambhalta hai, aur process khatam hone par usay reap karta hai.
- Doosre OCI runtimes: `crun` (cgroups/namespaces, behtar performance) aur `gVisor` (user-space kernel, VM jaisi isolation). Reference runtime `runc` hai, sab se zyada use aur test hua hua.

runc install karo:

```bash
RUNC_VERSION=v1.4.0
```

```bash
curl -fsSLO "https://github.com/opencontainers/runc/releases/download/${RUNC_VERSION}/runc.amd64"
sudo install -m 755 runc.amd64 /usr/local/bin/runc
```

- containerd ko systemd cgroup driver use karne ke liye configure karo. File: `/etc/containerd/config.toml`

```toml
version = 3

[plugins."io.containerd.cri.v1.runtime".containerd.runtimes.runc.options]
  SystemdCgroup = true
```

- **Samjhao — SystemdCgroup = true kyun zaroori hai:** cgroups CPU, memory, I/O ko limit aur isolate karte hain. Agar systemd aur runtime alag alag cgroup tree manage karenge to memory / CPU pressure mein instability aaye gi. systemd init hai, to dono ko ek hi tree use karna chahiye.
- File mein ye change karo:

```bash
sudo sed -i 's/SystemdCgroup = false/SystemdCgroup = true/' /etc/containerd/config.toml
grep 'SystemdCgroup' /etc/containerd/config.toml
```

- **Agar `config.toml: No such file or directory` aaye to §3.2 wala config step miss hua hai** — wahi commands dobara chalao, phir sed dobara:

```bash
sudo mkdir -p /etc/containerd
containerd config default | sudo tee /etc/containerd/config.toml > /dev/null
wc -l /etc/containerd/config.toml
```

- Restart karo:

```bash
sudo systemctl restart containerd
```

- Ab wahi command dobara chalao — ab chalegi:

```bash
sudo ctr run --rm ghcr.io/sagikazarmark/docker-hello-world:latest hello
```

- **Bolne wali line:** "Pehle fail hua tha kyunki runc nahi tha. Ab runc hai, to container chal gaya. Yehi farq hai high-level aur low-level runtime ka."

### 3.5 nerdctl install karna — aur kyun?

- `ctr` low-level hai, rozana use ke liye dostana nahi hai, khaas tor par jise Docker CLI aata hai.
- `nerdctl` (contaiNERD CTL) Docker CLI jaisa interface deta hai containerd ke upar.

Install karo:

```bash
NERDCTL_VERSION=2.2.1
```

```bash
curl -fsSLO "https://github.com/containerd/nerdctl/releases/download/v${NERDCTL_VERSION}/nerdctl-${NERDCTL_VERSION}-linux-amd64.tar.gz"
tar xzvof "nerdctl-${NERDCTL_VERSION}-linux-amd64.tar.gz"
sudo install -m 755 nerdctl /usr/local/bin
```

- `ctr` ke muqable mein `nerdctl` image pull aur network setup khud kar leta hai. Test karo:

```bash
sudo nerdctl run --rm ghcr.io/stefanprodan/podinfo:latest /home/app/podinfo --version
```

- **Ye bhi FAIL hogi — dikhao:**

```text
level=fatal msg="failed to verify networking settings: failed to create default network: needs CNI plugin "bridge" to be installed in CNI_PATH ("/opt/cni/bin"), see https://github.com/containernetworking/plugins/releases: exec: "/opt/cni/bin/bridge": stat /opt/cni/bin/bridge: no such file or directory"
```

- (nerdctl 2.2.1 mein ye error naye alfaz mein aata hai — purane versions mein `failed to call cni.Setup: plugin type="bridge"...` likha hota tha. Wajah wahi hai: bridge plugin `/opt/cni/bin` mein nahi hai.)

> **Trap — `subnet 10.4.0.0/24 overlaps with other one on this address space` aaye to:** Ye bridge-plugin error NAHI hai — ye leftover `nerdctl0` bridge hai. Pichli dafa Chapter 2 chala kar remove script se saaf kiya ho, tab bhi kernel bridge `nerdctl0` (10.4.0.1/24) reh jata tha (remove script mein bridge delete nahi tha — rehearsal 2026-11-25 mein mila, ab script mein step 6b hai). Fix: `sudo ip link del nerdctl0` chalao, phir yehi command dobara chalao. Bridge check karo: `ip -brief addr | grep nerdctl0`.

- Samjhao: `nerdctl` by default bridge network banana chahta hai. Bridge plugin `/opt/cni/bin` mein nahi hai, is liye fail hua. `ctr` ye koshish karta hi nahi, is liye woh pehle chal gaya tha.
- Temporary workaround (sirf samajhne ke liye, production mein nahi):

```bash
sudo nerdctl run --net host --rm ghcr.io/stefanprodan/podinfo:latest /home/app/podinfo --version
```

- **Bolne wali line:** "Ye sirf workaround hai. Production mein CNI plugins install karo ge, jo agle step mein karte hain."

### 3.6 CNI plugins install karna

- containerd process execution OCI runtime ko deta hai, waise hi network configuration CNI ko deta hai.
- **CNI (Container Network Interface)** ek specification hai: container runtime network namespace kaise banaye, IP kaise de, container aur host ke beech connectivity kaise kare.
- Plugins kahan hote hain: `/opt/cni/bin` — ye convention hai, runtime aur network add-on dono yahin dekhte hain.

Install karo:

```bash
CNI_PLUGINS_VERSION=v1.9.0
```

```bash
curl -fsSLO "https://github.com/containernetworking/plugins/releases/download/${CNI_PLUGINS_VERSION}/cni-plugins-linux-amd64-${CNI_PLUGINS_VERSION}.tgz"
sudo mkdir -p /opt/cni/bin
sudo tar xzvofC "cni-plugins-linux-amd64-${CNI_PLUGINS_VERSION}.tgz" /opt/cni/bin
```

- Ab podinfo chalao:

```bash
sudo nerdctl run -d --name podinfo -p 9898:9898 ghcr.io/stefanprodan/podinfo:latest
sudo nerdctl ps
```

- Verify karo:

```bash
PODINFO_IP=$(sudo nerdctl inspect --format '{{ .NetworkSettings.IPAddress }}' podinfo)
curl -f "http://${PODINFO_IP}:9898"
```

- **Check pass hona chahiye:** podinfo jawab deta hai port 9898 par (VM par verify hua: `{"version": "6.17.0"...}` aur `localhost:9898` → 200).

### 3.7 Summary — containerd lesson

- containerd CNCF ka industry-standard high-level runtime hai, Docker se nikla.
- Ye image, storage, network, lifecycle manage karta hai, lekin process runc se banwata hai.
- OCI standard se koi bhi compliant runtime use ho sakta hai. CNI standard se network plugin alag hota hai.
- `ctr` low-level hai, `nerdctl` Docker jaisa hai. Dono containerd se baat karte hain, lekin alag namespace mein containers dekhte hain (ye kubelet lesson mein aaye ga).
- **Dependency yaad rakho:** kubelet ke baghair containerd akela container chala sakta hai, lekin Pod nahi bana sakta. Yehi agle lesson ki taraf ishara hai.

### Lesson 03 ka check

- [ ] containerd 2.2.1 install, service active (running)
- [ ] `ctr run` pehle FAIL hua (runc missing), phir runc 1.4.0 ke baad chala
- [ ] SystemdCgroup = true, restart ke baad service theek
- [ ] nerdctl 2.2.1 install; `nerdctl run` pehle FAIL hua (bridge plugin missing)
- [ ] CNI 1.9.0 install; podinfo :9898 par jawab de raha hai

---

## LESSON 04 — kubelet

### 4.1 kubelet kya hai?

- kubelet har node par chalne wala **primary node agent** hai. Ye Kubernetes ke "haath aur paon" hai: control plane se Pod specification leta hai, aur node par usay asal mein chala kar dikhata hai.
- kubelet ek continuous reconciliation loop mein kaam karta hai:
  1. **Watches:** API server se Pod specifications dekhta hai.
  2. **Compares:** desired state (kya chalna chahiye) vs actual state (kya chal raha hai).
  3. **Takes action:** farq khatam karne ke liye container banata / rokta hai.
  4. **Reports:** status wapas control plane ko bhejta hai.
- kubelet khud container nahi chalata. Woh containerd ya CRI-O jaise runtime ko kehta hai. Is ke liye woh **CRI** use karta hai, taake runtime badla bhi ja sake bina kubelet ko dobara compile kiye.

### 4.2 kubelet install karna — step by step

```bash
KUBE_VERSION=v1.34.0
```

```bash
curl -fsSLO "https://dl.k8s.io/${KUBE_VERSION}/bin/linux/amd64/kubelet"
sudo install -m 755 kubelet /usr/local/bin
```

- systemd unit file — **content neeche hai, koi URL nahi**. Ek paste mein file ban jaye gi:

```bash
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
```
- Unit file mein kya hai (parh kar verify kiya): `ExecStart=/usr/local/bin/kubelet --config-dir=/var/lib/kubelet/config.d/` — kubelet us folder ki saari config files ko alphabetical order mein merge karta hai, is liye number prefix (50-, 70-, 99-) se order control hota hai. `After=containerd.service` aur `Requires=containerd.service` — kubelet containerd ke baghair nahi chalega.
- Pehle sirf runtime kaise baat kare, ye configure karo. File: `/var/lib/kubelet/config.d/99-cri.conf`

```yaml
apiVersion: kubelet.config.k8s.io/v1beta1
kind: KubeletConfiguration

containerRuntimeEndpoint: unix:///var/run/containerd/containerd.sock
cgroupDriver: systemd
```

- File banane ka command:

```bash
sudo mkdir -p /var/lib/kubelet/config.d
sudoedit /var/lib/kubelet/config.d/99-cri.conf
```

- Service start karo:

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now kubelet
```

- Check karo:

```bash
sudo systemctl status kubelet
sudo journalctl -u kubelet.service
```

### 4.3 kubelet API — port 10250

- kubelet ek HTTP API deta hai, aam tor par port **10250** par: Pod logs, exec sessions, node metrics, health.
- Aam tor par ye TLS + authentication / authorization se secure hota hai. Is lesson mein hum seekhne ke liye usay disable karenge — **production mein KABHI mat karna.**
- Config file: `/var/lib/kubelet/config.d/70-authnz.conf`

```yaml
apiVersion: kubelet.config.k8s.io/v1beta1
kind: KubeletConfiguration

authentication:
  anonymous:
    enabled: true
  webhook:
    enabled: false

authorization:
  mode: AlwaysAllow
```

- **Samjhao — ye insecure kyun hai, aur kyun kar rahe hain:** Abhi API server nahi hai, is liye hum dekhna chahte hain ke kubelet akela kya karta hai. Lesson 09 (Joining Nodes) mein anonymous access band kar den ge. Har insecure step ke sath ye bolna zaroori hai: "Ye sirf seekhne ke liye hai."
- Restart karo, phir check karo:

```bash
sudo systemctl restart kubelet
curl -k https://localhost:10250/healthz
```

- **Check pass hona chahiye:** `ok` jawab aaye.

### 4.4 Static Pods — API server ke baghair Pod

- **Static Pod** woh Pod hai jo kubelet seedha manage karta hai, API server ke zariye nahi.
- kubelet ek directory ko monitor karta hai. Us mein Pod manifest rakho to kubelet khud us Pod ko bana aur restart karta hai.
- kubelet API server mein us ka **mirror Pod** bhi banata hai, taake `kubectl get pods` mein dikhe — lekin us mirror Pod ko API se control nahi kar sakte, sirf kubelet kar sakta hai.
- **Static Pod kyun zaroori hai?** Chicken-and-egg problem: control plane chalane ke liye Pod chahiye, Pod chalane ke liye control plane chahiye. Static Pod se control plane ke components ko kubelet se chala sakte hain, bina API server ke.

**Pehle Lesson 03 wala podinfo hata do — warna port 9898 clash hoga.** Lesson 03 mein `nerdctl run` se podinfo port 9898 pakde hue hai. Static Pod bhi `hostNetwork: true` se 9898 par aaye ga — dono ek sath nahi chal sakte:

```bash
sudo nerdctl rm -f podinfo
```

- Static Pod by default band hota hai, enable karna padta hai:

```bash
sudo mkdir -p /etc/kubernetes/manifests
```

- Config file: `/var/lib/kubelet/config.d/50-static-pods.conf`

```yaml
apiVersion: kubelet.config.k8s.io/v1beta1
kind: KubeletConfiguration

staticPodPath: /etc/kubernetes/manifests
```

- Pehla static Pod — podinfo (yehi app poore course mein use hogi). File: `/etc/kubernetes/manifests/podinfo.yaml`

```yaml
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
```

- **Samjhao — `hostNetwork: true` kya hai:** Pod host ka network namespace use karta hai, apna alag nahi banata. Pod host ka IP share karta hai, to port 9898 seedha localhost par milta hai. Static Pods jo host se seedha baat karna chahte hain, un ke liye ye aam hai.
- **Note:** Static Pod Kubernetes API objects jaise Secrets, ConfigMaps, ServiceAccounts ko reference NAHI kar sakta. Sirf node par maujood cheezein, jaise hostPath ya emptyDir, use kar sakta hai.
- Restart + verify:

```bash
sudo systemctl restart kubelet
curl -sfk https://localhost:10250/pods | jq '.items[0].metadata'
curl http://localhost:9898 | jq
```

- Pod ka naam `podinfo-worker` dikhe ga — static Pod ke naam ke sath node ka naam lag jata hai taake cluster mein unique rahe.

### 4.5 Containerd namespace ka farq — container dikhe ga kyun nahi?

- Pod chal raha hai, lekin ye command khaali dikhaye gi:

```bash
sudo nerdctl ps
sudo ctr container ls
```

- Wajah: containerd containers ko namespaces mein organize karta hai (Kubernetes jaisa). Kubernetes `k8s.io` namespace use karta hai, `nerdctl` / `ctr` by default `default` namespace dekhte hain.
- Check karo:

```bash
sudo ctr namespace ls
sudo nerdctl ps --namespace k8s.io
sudo ctr --namespace k8s.io container ls
```

- **Bolne wali line:** "Container gayab nahi hua, bas doosre namespace mein hai. Yehi woh choti cheez hai jo debugging mein ghanton zaya karti hai agar pata na ho."

### 4.6 CRI — Container Runtime Interface (deep, yehi Pod ka asal raaz hai)

- **CRI** ek gRPC API hai jo kubelet ko container runtime se baat karne ka standard tareeqa deta hai. Ye Kubernetes ka apna hissa hai (OCI aur CNI Kubernetes-agnostic hain, CRI nahi).
- Pehle Kubernetes mein sirf Docker tha, koi CRI nahi tha, kubelet Docker se tightly coupled tha. Phir CRI aaya, Docker ka implementation shim layer (dockershim) mein gaya. CRI ko Kubernetes v1.20 mein deprecate, v1.24 mein remove kar diya gaya. Docker use karna ho to `cri-dockerd` use hota hai (wahi dockershim, doosre naam se).
- CRI API ki 2 services hain:
  - **RuntimeService:** Pod sandbox aur containers manage karta hai (create, start, stop, remove).
  - **ImageService:** images manage karta hai (pull, list, remove).
- kubelet jab Pod banata hai to ye calls karta hai:
  1. **Create Pod:** `RunPodSandbox`
  2. **Start container:** `CreateContainer` + `StartContainer`
  3. **Pull image:** `PullImage`
  4. **Pod status:** `PodSandboxStatus`
- **Pod sandbox kya hai?** Ye woh shared environment hai jis mein Pod ke containers chalte hain. kubelet pehle sandbox banata hai, phir us mein containers launch karta hai.
- **Pause container kyun hai?** Linux namespaces ko zinda rehne ke liye ek running process chahiye. Traditional runtimes (Docker, containerd) sandbox set up karne ke liye ek `pause` container banate hain — ye container kuch karta nahi, bas namespaces ko hold karta hai, taake Pod ke saare containers wahi network, IPC, UTS namespace share kar saken. Pause container mar jaye to Pod ka shared environment toot jata hai.
- **Diagram bol kar samjhao:** Pod → 1 pause container (sandbox) + N app containers, sab ek hi network namespace mein, alag alag mount / process namespace mein (jo share karna ho wo share, baaki alag).

![kubelet aur CRI — do raaste](diagrams/chapter-02-02-kubelet-cri.svg)

*Diagram — kubelet ke do raaste: API server se CRI ke zariye, ya static Pod seedha manifest dir se.*

![Pod banna — CRI calls ki tartib](diagrams/chapter-02-03-pod-create-sequence.svg)

*Diagram — Pod banna: RunPodSandbox (pause) → PullImage → Create + Start → Running Pod.*

### 4.7 kubeletctl aur crictl install karna

- Versions: crictl v1.34.0, kubeletctl v1.13.
- `crictl` containerd se usi CRI interface ke zariye baat karta hai jis se kubelet baat karta hai, is liye woh `k8s.io` namespace ke containers dekh sakta hai.

**kubeletctl install karo:**

```bash
curl -fsSLO https://github.com/cyberark/kubeletctl/releases/download/v1.13/kubeletctl_linux_amd64
sudo install -m 755 kubeletctl_linux_amd64 /usr/local/bin/kubeletctl
kubeletctl version
```

```bash
kubeletctl pods -s localhost -i
```

- **Trap — `--server` ko bare host/IP do, poora URL nahi:** `kubeletctl pods --server https://localhost:10250 --ignoreconfig` likho ge to kubeletctl panic karta hai (nil response), kyunki `--server` sirf host/IP leta hai, URL nahi. Port default 10250 hai, is liye likhne ki zaroorat nahi. (AWS test VM par verify hua: 2026-11-25.)

**crictl install karo** (Script 01 mein is ka install command nahi tha — ye gap hai, URL verify karke add kiya hai):

```bash
curl -fsSLO https://github.com/kubernetes-sigs/cri-tools/releases/download/v1.34.0/crictl-v1.34.0-linux-amd64.tar.gz
sudo tar xzvof crictl-v1.34.0-linux-amd64.tar.gz -C /usr/local/bin
crictl --version
```

- crictl ko batana padta hai ke containerd ka socket kahan hai. Config file: `/etc/crictl.yaml`

```yaml
runtime-endpoint: unix:///var/run/containerd/containerd.sock
image-endpoint: unix:///var/run/containerd/containerd.sock
```

```bash
sudoedit /etc/crictl.yaml
sudo crictl pods
sudo crictl ps
```

- **Note — crictl ko `sudo` chahiye:** containerd ka socket root-only hai. Bina `sudo` ke `crictl pods` ye error de ga: `dial unix /var/run/containerd/containerd.sock: connect: permission denied`. (AWS test VM par verify hua: 2026-11-25.)

> **Security note — ye API abhi insecure hai:** kubelet API abhi anonymous + AlwaysAllow hai — bina kisi credential ke koi bhi :10250 se Pod list dekh sakta hai. Ye flaw hai, seekhne ke liye khula rakha hai. Lesson 09 (Joining Nodes) mein x509 auth se band hota hai — wahan fix dikhaya jaye ga.

### 4.8 Summary — kubelet lesson

- kubelet har node ka agent hai, control plane aur runtime ke beech bridge hai.
- Ye API server se Pod spec leta hai, containerd se CRI ke zariye container banwata hai, aur status wapas bhejta hai.
- Static Pod API server ke baghair chalta hai — yehi control plane ko Pod ki tarah chalane ka raasta hai.
- kubelet API :10250 par hai. Is lesson mein anonymous + AlwaysAllow hai — insecure, Lesson 09 mein band hoga.
- **Dependency yaad rakho:** containerd ke baghair kubelet kuch nahi kar sakta. API server ke baghair kubelet static Pod to chala sakta hai, lekin cluster ka hissa nahi ban sakta. Yehi agle module ki taraf ishara hai.

### Lesson 04 ka check

- [ ] kubelet 1.34.0 install, service active (running)
- [ ] 99-cri.conf, 70-authnz.conf (insecure note bola?), 50-static-pods.conf — teeno files jagah par
- [ ] `curl -k https://localhost:10250/healthz` → `ok`
- [ ] Static Pod podinfo chal raha hai — `curl http://localhost:9898` jawab de raha hai
- [ ] `nerdctl ps` khaali, `nerdctl ps --namespace k8s.io` mein podinfo dikha
- [ ] kubeletctl + crictl install, `crictl pods` se Pod dikha
- [ ] kubelet API ki insecure haalat (anonymous + AlwaysAllow) samjhayi — Lesson 09 mein x509 auth se band hogi

---

## Dependency map — kaun kis par dependent hai (Module 2)

| Component | Dependent hai | Baghair is ke kya toot-ta hai |
|---|---|---|
| runc | containerd | containerd container create nahi kar sakta — "runc not found" |
| CNI plugins (/opt/cni/bin) | containerd / nerdctl | Pod/container ko network nahi milta |
| containerd | kubelet | kubelet Pod chala nahi sakta |
| kubelet | containerd + CRI | Pod nahi banta, Node register nahi hota |
| crictl | containerd CRI socket | kubelet ke Pods `nerdctl ps` mein nahi dikhte — crictl se dekho |
| kubeletctl | kubelet API :10250 | kubelet API ko debug nahi kar sakte |

## Troubleshooting — har fail par yehi order

```bash
sudo systemctl status <service>
sudo journalctl -u <service> -n 100 --no-pager
sudo systemctl daemon-reload
sudo systemctl restart <service>
ss -tlnp | grep -E '10250|2379|6443'
```

- Config file ka syntax check karo pehle, phir service restart karo. Log parhne se pehle symptom predict karo.
- Certificate expiry check: `openssl x509 -in <cert>.crt -noout -dates -subject`

---

## Agla: Chapter 3 — Module 3: Control Plane (etcd, kube-apiserver, kube-scheduler, kube-controller-manager)

Chapter 2 perform karke batao — sab theek ho to Chapter 3 dunga.

---

## Cleanup — Chapter 2 hatana (remove script)

Chapter 2 dobara perform karna ho, ya VM saaf karni ho, to ye script sab kuch hata deta hai — services, binaries, config files, data dirs:

```bash
bash remove-chapter-02.sh
```

Script: `remove-chapter-02.sh` (chapter ke sath hai — pehle VM par copy karo, phir chalao). Ye stop/disable karta hai: kubelet, containerd. Hata deta hai: binaries (`/usr/local/bin` mein containerd, ctr, runc, nerdctl, kubelet, kubeletctl, crictl), configs (`/etc/containerd`, `/etc/crictl.yaml`, `/var/lib/kubelet/config.d`, `/etc/kubernetes/manifests`), data dirs (`/var/lib/containerd`, `/var/lib/kubelet`, `/opt/cni`, `/etc/cni`, `/var/lib/cni`, `/var/lib/nerdctl`, `/run/containerd`), unit files (`containerd.service`, `kubelet.service`) aur download ki hui tarballs. `iptables` aur `jq` nahi hatata — wo host tools hain, dobara kaam aayen ge. Script ke end mein verification bhi hai (koi service/binary/dir baqi to nahi).
