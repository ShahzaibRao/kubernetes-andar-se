# Kubernetes Andar Se — Phase 1: The Very Hard Way

Kubernetes ka complete course, Urdu mein, bilkul shuru se andar tak. Ye course un ke liye hai jo Kubernetes chala to lete hain — Pods deploy karte hain, `kubectl` use karte hain — lekin ye nahi jaante ke andar kya hota hai. `kubectl apply` dabate hi API server, etcd, scheduler, kubelet, containerd aur network ke andar asal mein kya chalta hai?

Is course mein har cheez haath se banayi gayi hai, live, real VMs par, real output ke saath. Kuch staged nahi, kuch fake nahi. Har chapter mein security bhi saath chalti hai: pehle flaw dikhate hain, phir usay fix karte hain.

Course videos Open Source Foundation Pakistan (OSFP) ke saath publish ho rahe hain. Video ka code (HyperFrames) alag repo mein hai: [kubernetes-andar-se-videos](https://github.com/ShahzaibRao/kubernetes-andar-se-videos).

## Chapters

| Chapter | Kya hai |
|---|---|
| [Chapter 1 — Welcome + Tips & Tricks](chapter-01-module-1.md) | Kubernetes architecture, `kubectl` ke peeche kya hota hai, Very Hard Way kyun, lab setup, sudoedit + systemd + journalctl. |
| [Chapter 2 — Worker Node](chapter-02-module-2.md) | containerd, runc, nerdctl, CNI, kubelet, static Pods aur pause container ka raaz. |
| [Chapter 3 — Control Plane](chapter-03-module-3.md) | etcd aur Raft, mTLS, kube-apiserver, kubectl, scheduler aur controller-manager — self-healing system. |
| [Chapter 4 — Cluster Networking](chapter-04-module-4.md) | TLS bootstrapping, worker join, Flannel VXLAN, kube-proxy aur CoreDNS — poora request ka safar. |
| [Chapter 5 — Capstone](chapter-05-capstone.md) | Poora cluster ek saath, break/fix demos — scheduler, kubelet, etcd aur apiserver band kar ke fix karna. |

Har chapter ke saath diagrams hain (`diagrams/`, SVG) aur chapter khatam karne ke baad lab saaf karne ke liye remove scripts (`remove-chapter-02.sh`, `remove-chapter-03.sh`, `remove-chapter-04.sh`).

Blog par har chapter ka article bhi hai:

- Chapter 1: https://raoshahzaib.site/blog/kubernetes-andar-se-chapter-1-welcome-tips-tricks/
- Chapter 2: https://raoshahzaib.site/blog/kubernetes-andar-se-chapter-2-worker-node-containerd-kubelet/
- Chapter 3: https://raoshahzaib.site/blog/kubernetes-andar-se-chapter-3-control-plane/
- Chapter 4: https://raoshahzaib.site/blog/kubernetes-andar-se-chapter-4-cluster-flannel-kube-proxy-coredns/
- Chapter 5: https://raoshahzaib.site/blog/kubernetes-andar-se-chapter-5-capstone-live-demo-break-fix/

## Locked versions (poori Phase 1 ke liye)

| Component | Version |
|---|---|
| Kubernetes | v1.34.0 |
| containerd | 2.2.1 |
| runc | v1.4.0 |
| nerdctl | 2.2.1 |
| CNI plugins | v1.9.0 |
| etcd | v3.6.4 |
| Flannel | v0.27.2 |
| CoreDNS | 1.12.2 |
| crictl | v1.34.0 |

## Kaise use karen

1. Chapters tartib se parhen — har chapter agle ki buniyad hai.
2. Commands apni lab VMs (Ubuntu 22.04) par khud chalao — har code block copy-paste ke liye hai.
3. Koi step skip mat karo: jo error aaye, usay parho, phir fix karo. Yehi asal debugging hai.
4. Chapter dobara karna ho to us ka remove script chalao (masalan workers par `bash remove-chapter-02.sh`), phir chapter phir se shuru karo.

## Is repo mein aur kya hai

`lesson-*`, `presenter/`, `phase1-scripts/` aur `DECK-INDEX.md` course ka purana terminal-slides kit hai (Chapter 0 / Bootstrap ke waqt ka) — ab use nahi hota, reference ke liye rakha hai.

## Creator

Rao Shahzaib — DevOps Engineer. Blog: https://raoshahzaib.site/blog
