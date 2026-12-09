# Chapter 1 — Module 1: Welcome + Tips & Tricks

## Kubernetes Andar Se — Very Hard Way (Phase 1)

> Slides band — ab chapter-wise, simple tareeqe se. Ye Chapter 1 hai. Isko perform karo, test karo, sab theek ho to Chapter 2 (containerd + kubelet) mile ga.

## Is chapter mein kya hai

- **Lesson 01 — Welcome:** course kya hai, Very Hard Way kyun, aur end mein kya aaye ga. Sirf bolne/smajhne ka hissa — koi command nahi.
- **Lesson 02 — Tips & Tricks:** sudoedit, systemd, journalctl — yehi tools har agle lesson mein kaam aayen ge. Ye perform karne ka hissa hai.

![Series roadmap — 13 lessons, 4 modules](diagrams/chapter-01-01-roadmap.svg)

*Diagram — poori Phase 1 ka roadmap: 13 lessons, 4 modules, bottom-up.*

## Version table — poori Phase 1 ke liye (lock kar lo)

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

**Note:** Recording ke waqt naya stable aa jaye to version change mat karo beech mein — ek series mein ek version set rakho, warna viewer confuse hoga.

## Lab environment

- Ek dedicated Linux VM (Ubuntu) Proxmox par. Viewer ke liye: WSL ya kisi bhi OS par ek Linux VM.
- Har lesson ke baad VM snapshot / note: har lesson pichle lesson ki state par banta hai, dobara zero se shuru mat karo.
- Control plane systemd services ki tarah chalega, Pod ki tarah NAHI — taake har component alag dikhe.
- Har lesson mein ek cheez pehle FAIL karke dikhao, phir fix karo. Ye course ka style hai: error pehle, samajh baad mein.

## Prerequisites — course shuru karne se pehle kya aana chahiye

1. Linux basics: file system, `ls`, `cat`, `mkdir`, `curl`, `tar`, `jq`.
2. `sudo` use karna aata ho, root aur non-root ka farq pata ho.
3. Container ka basic idea: image kya hai, container kya hai (deep abhi nahi, wo isi course mein aaye ga).
4. `kubectl` ka basic use (pod chalana aata ho) — lekin andar kya hota hai, ye nahi pata hona chahiye, wahi to seekhna hai.
5. Ek Linux VM + internet. Koi cloud account zaroori nahi, koi kubeadm / EKS zaroori nahi.

**Ye course kis ke liye NAHI hai:** Jo sirf `kubectl apply` karke cluster chalana chahta hai, us ke liye kubeadm / managed K8s kaafi hai. Ye un ke liye hai jo andar dekhna chahte hain.

---

## LESSON 01 — Welcome / Introduction (bolne ka script)

### 1.1 Kubernetes apne aap mein kya hai (2–3 minute, theory short)

- Kubernetes ek container orchestrator hai: woh decide karta hai ke container kahan chalega, kitne chalenge, mar jaye to dobara kaise chalega, aur un tak network kaise pahunche ga.
- Lekin is course mein hum Kubernetes ko "use" nahi karenge, hum usay "khol kar" dekhen ge.
- Kubernetes ek single program nahi hai. Ye kai components ka system hai: containerd, kubelet, etcd, kube-apiserver, kube-scheduler, kube-controller-manager, kube-proxy, CoreDNS, CNI. Har ek ka apna kaam hai.

### 1.2 Very Hard Way kyun? (yehi tumhari pehchan hai)

- Aam tutorial kehta hai: ye Pod hai, ye Deployment hai, `kubectl apply` karo, ho gaya.
- Yahan hum ulta chalenge — **bottom-up**: pehle worker node ke components, phir control plane, phir dono ko jor kar cluster.
- Har component ko pehle akela install karenge, test karenge, phir agle se jodenge. Is se pata chalta hai ke kaun kya karta hai, aur kaun kiske baghair kaam nahi karta.
- Jaise containerd akela container chala sakta hai, lekin Pod nahi bana sakta. kubelet akela static Pod chala sakta hai, lekin API server ke baghair cluster nahi bana sakta. Ye farq sirf karke samajh aata hai, parh kar nahi.

### 1.3 Course ka purpose — saaf lafzon mein

- Purpose ye nahi ke end mein production-ready cluster mil jaye. Course khud kehta hai: ye learning ke liye hai, production ke liye nahi.
- Kuch steps jaan boojh kar simple / insecure hain taake concept saaf dikhe. Production mein humesha security best practices, sahi certificate management, network policies, aur kubeadm / kops / managed service use karo.
- Course khatam karne ke baad viewer ko ye aana chahiye:
    - `kubectl run nginx` ke peeche kya hota hai, step by step.
    - Har component kahan rehta hai, kis port par bolta hai, kis se baat karta hai.
    - Ek component band ho jaye to kya symptom aaye ga, aur log kahan dekhen ge.
    - kubeadm / k3s / cloud ne peeche kya configure kiya hoga.

![kubectl apply ke peeche kya hota hai](diagrams/chapter-01-02-kubectl-apply-flow.svg)

*Diagram — `kubectl run` ke peeche step by step: kubectl se container running tak.*

### 1.4 Course khatam karne ke baad kya fayda hoga

- Interview mein "Pod kya hai" ka jawab nahi, "Pod banta kaise hai" ka jawab de sako ge.
- Production mein Pod Pending hai, CrashLoop hai, Node NotReady hai — to guess nahi, component by component debug kar sako ge.
- Aage CRD aur custom plugin design karna ho to pata hoga ke kin cheezon ko zehen mein rakhna hai.
- Ye skill har us DevOps engineer ko alag karta hai jo sirf YAML apply karta hai.

### 1.5 Har bande ko ye course kyun karna chahiye (1 minute)

- Kyunki Kubernetes duniya mein sab se zyada use hone wala orchestrator hai, lekin zyada log usay black box ki tarah chalate hain.
- Jo andar samajhta hai, wohi tootne par theek kar sakta hai, aur wohi aage design kar sakta hai.

---

## LESSON 02 — Tips & Tricks (PERFORM KARO — ye lesson chota hai, lekin har video mein kaam aaye ga)

### Step 1 — Config files edit karna: sudoedit

Config files root ki hoti hain. Seedha `nano /etc/containerd/config.toml` likho ge to permission error aaye ga. Sahi tareeqa `sudoedit` hai — editor kholta hai, save karte hi file root ki ban jati hai, safe hai.

**Practice (test file par):**

```bash
sudoedit /etc/k8s-test.txt
```

- Andar ek line likho (masalan `test`), save karo, editor se bahar aao.
- Verify karo:

```bash
cat /etc/k8s-test.txt
```

- `sudo su` se poora shell root ban jata hai — course mein kabhi kabhi zaroorat padti hai, lekin har command mein `sudo` lagana behtar aadat hai. Video mein batao ke kab `sudo su` use kar rahe ho aur kyun.
- `sudo` ke baghair system files mat chhedo, aur root shell ko aise hi khula mat chhoro.

### Step 2 — systemd basics (har component isi tarah chalega)

Har component ki unit file is jagah hoti hai:

```bash
/etc/systemd/system/<service>.service
# masalan: /etc/systemd/system/containerd.service, kubelet.service
```

Unit file change karo to pehle reload, phir restart:

```bash
sudo systemctl daemon-reload
sudo systemctl restart containerd
```

Ek hi command mein enable + start:

```bash
sudo systemctl enable --now containerd
sudo systemctl enable --now kubelet
```

- `enable` ka matlab hai: boot par khud start ho. `--now` ka matlab hai: abhi bhi start kar do.

**Practice (abhi containerd/kubelet install nahi hue, is liye&#32;`ssh`&#32;service par practice karo — woh VM par chal rahi hai):**

```bash
sudo systemctl status ssh --no-pager
```

### Step 3 — Troubleshooting: service na chale to kya karna hai

Pehle status dekho:

```bash
sudo systemctl status containerd
sudo systemctl status kubelet
sudo systemctl status etcd
```

Phir logs dekho (yehi asal debugging hai):

```bash
sudo journalctl -u containerd.service
sudo journalctl -u kubelet.service
sudo journalctl -u kubelet.service -f
```

- `-f` ka matlab hai live logs dekhna (follow). Bahar aane ke liye `Ctrl+C`.
- Rule: error ko chhupao mat. Video mein error dikhao, phir log parho, phir fix karo. Viewer ko yehi seekhna hai.
- Service edit karni ho to unit file edit karo, phir `daemon-reload` + `restart` — reload bhool jao ge to purani config chalti rahe gi.

**Practice (ssh par):**

```bash
sudo journalctl -u ssh --no-pager -n 20
```

### Is lesson ka check

- [x] `sudoedit` se test file edit karke save kar li — `cat` se verify hua
- [x] `systemctl status` chala sake (ssh par practice)
- [x] `journalctl -u` se logs dekh sake, `-f` live dekh sake
- [x] `daemon-reload` ka matlab pata hai — unit file badlo to reload zaroori

Agar ye sab theek hai, to agle lessons mein hum command par nahi, concept par focus karenge.

---

## Agla: Chapter 2 — Module 2: Worker Node (containerd + kubelet)

Chapter 1 test karke batao — sab theek ho to Chapter 2 dunga: Lesson 03 containerd (pehla asli component) aur Lesson 04 kubelet.