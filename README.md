# K3s Single-Node Cluster Setup

> Script tự động cài đặt cụm Kubernetes nhẹ (K3s) trên Ubuntu, tích hợp NGINX Ingress Controller và giới hạn log container — dành cho môi trường development, staging hoặc self-hosted production nhỏ.

---

## Mục lục

1. [Tổng quan](#1-tổng-quan)
2. [Kiến trúc hệ thống](#2-kiến-trúc-hệ-thống)
3. [Yêu cầu hệ thống](#3-yêu-cầu-hệ-thống)
4. [Cài đặt nhanh](#4-cài-đặt-nhanh)
5. [Giải thích chi tiết từng bước](#5-giải-thích-chi-tiết-từng-bước)
6. [Cấu trúc file sau khi cài đặt](#6-cấu-trúc-file-sau-khi-cài-đặt)
7. [Xác minh cài đặt thành công](#7-xác-minh-cài-đặt-thành-công)
8. [Hướng dẫn sử dụng cơ bản](#8-hướng-dẫn-sử-dụng-cơ-bản)
9. [Expose ứng dụng qua Ingress](#9-expose-ứng-dụng-qua-ingress)
10. [Xử lý sự cố](#10-xử-lý-sự-cố)
11. [Gỡ cài đặt](#11-gỡ-cài-đặt)
12. [Câu hỏi thường gặp](#12-câu-hỏi-thường-gặp)

---

## 1. Tổng quan

### Script này làm gì?

`setup-k3s.sh` tự động hóa toàn bộ quá trình cài đặt một cụm Kubernetes đơn node (single-node) với các thành phần sau:

| Thành phần | Mô tả |
|---|---|
| **K3s** (stable) | Kubernetes nhẹ, tối ưu cho single-node và edge |
| **NGINX Ingress Controller** | Điều hướng HTTP/HTTPS traffic vào đúng service |
| **Kubelet Log Limit** | Giới hạn log mỗi container: 50 MB, tối đa 3 file rotate |
| **KUBECONFIG** | Tự động cấu hình để dùng `kubectl` không cần `sudo` |

### Tại sao dùng K3s thay vì Kubernetes đầy đủ?

```
Kubernetes đầy đủ           K3s (script này dùng)
─────────────────────        ──────────────────────
RAM: ~2–4 GB overhead        RAM: ~512 MB overhead
Cài đặt: phức tạp            Cài đặt: 1 lệnh curl
Nhiều binary riêng lẻ        1 binary duy nhất (~60MB)
Phù hợp: cluster lớn         Phù hợp: dev, staging, VPS nhỏ
```

### Script có tính Idempotent — nghĩa là gì?

Bạn có thể **chạy script nhiều lần** mà không sợ lỗi. Mỗi bước đều kiểm tra trước:
- K3s đã cài rồi → bỏ qua, không cài lại
- Config không đổi → bỏ qua, không ghi đè
- NGINX Ingress đã có → bỏ qua, không deploy lại

---

## 2. Kiến trúc hệ thống

```
┌─────────────────────────────────────────────────────────────┐
│                        Ubuntu Server                         │
│                                                              │
│  ┌──────────────────────────────────────────────────────┐   │
│  │                   K3s (Kubernetes)                    │   │
│  │                                                       │   │
│  │  ┌─────────────────┐    ┌──────────────────────────┐ │   │
│  │  │   kube-system    │    │      ingress-nginx        │ │   │
│  │  │                  │    │                           │ │   │
│  │  │  • CoreDNS       │    │  • ingress-nginx-         │ │   │
│  │  │  • metrics-      │    │    controller (Pod)       │ │   │
│  │  │    server        │    │  • NodePort Service       │ │   │
│  │  │  • local-path-   │    │    HTTP  → :3xxxx         │ │   │
│  │  │    provisioner   │    │    HTTPS → :3xxxx         │ │   │
│  │  └─────────────────┘    └──────────────────────────┘ │   │
│  │                                                       │   │
│  │  ┌──────────────────────────────────────────────────┐│   │
│  │  │              Your Apps (namespace tùy chọn)       ││   │
│  │  │   Deployment → Service → Ingress resource         ││   │
│  │  └──────────────────────────────────────────────────┘│   │
│  └──────────────────────────────────────────────────────┘   │
│                                                              │
│  Files quan trọng:                                           │
│  • /etc/rancher/k3s/config.yaml   ← Cấu hình K3s            │
│  • /etc/rancher/k3s/k3s.yaml      ← Kubeconfig (root)       │
│  • ~/.kube/config                 ← Kubeconfig (user)        │
└─────────────────────────────────────────────────────────────┘

Internet/LAN
     │
     ▼
NodeIP:NodePort (HTTP/HTTPS)
     │
     ▼
NGINX Ingress Controller
     │  (dựa vào Host header / path)
     ├──────────────────► Service A → Pod A
     ├──────────────────► Service B → Pod B
     └──────────────────► Service C → Pod C
```

---

## 3. Yêu cầu hệ thống

### Phần cứng tối thiểu

| Tài nguyên | Tối thiểu | Khuyến nghị |
|---|---|---|
| CPU | 1 vCPU | 2 vCPU |
| RAM | 512 MB | 1 GB trở lên |
| Disk | 4 GB | 20 GB trở lên |
| Network | Có kết nối Internet | — |

### Phần mềm

- **Hệ điều hành**: Ubuntu 20.04 LTS / 22.04 LTS / 24.04 LTS
- **Quyền**: Tài khoản có quyền `sudo`
- **Kết nối Internet**: Để tải K3s và NGINX Ingress manifest

### Kiểm tra trước khi bắt đầu

```bash
# Kiểm tra phiên bản Ubuntu
lsb_release -a

# Kiểm tra RAM còn trống
free -h

# Kiểm tra disk còn trống
df -h /

# Kiểm tra kết nối Internet
curl -s https://get.k3s.io | head -5
```

---

## 4. Cài đặt nhanh

### Bước 1 — Tải script về máy

```bash
# Clone repo (nếu dùng git)
git clone <repo-url>
cd dev_setup

# Hoặc tải trực tiếp file script
wget <url>/setup-k3s.sh
```

### Bước 2 — Cấp quyền thực thi

```bash
chmod +x setup-k3s.sh
```

> **Tại sao cần `chmod +x`?**
> Trên Linux, file mới tạo không có quyền thực thi (execute) mặc định. Lệnh `chmod +x` thêm bit `x` (execute) để shell cho phép chạy file này như một chương trình.

### Bước 3 — Chạy script

```bash
sudo bash setup-k3s.sh
```

> **Tại sao cần `sudo`?**
> Script cần cài phần mềm hệ thống, tạo file trong `/etc/`, quản lý systemd service — tất cả đều yêu cầu quyền root.

### Bước 4 — Reload shell sau khi cài xong

```bash
source ~/.bashrc
```

### Bước 5 — Kiểm tra nhanh

```bash
kubectl get nodes
# NAME        STATUS   ROLES                  AGE   VERSION
# ubuntu      Ready    control-plane,master   2m    v1.31.x+k3s1
```

---

## 5. Giải thích chi tiết từng bước

Script thực hiện **8 bước** theo thứ tự. Đây là giải thích từng bước cho người mới:

---

### Bước 1 — Kiểm tra quyền root

```
check_root()
```

Script kiểm tra biến `$EUID` (Effective User ID). Root luôn có EUID = 0. Nếu không phải root, script dừng ngay với thông báo lỗi thay vì chạy rồi thất bại ở giữa chừng.

---

### Bước 2 — Kiểm tra hệ điều hành

```
check_os()
```

Đọc file `/etc/os-release` (chuẩn Linux) để xác nhận đang chạy trên Ubuntu. Nếu là distro khác, script vẫn tiếp tục nhưng cảnh báo.

---

### Bước 3 — Cài đặt gói phụ thuộc

```
install_dependencies()
```

Cài 3 gói cần thiết nếu chưa có:
- `curl` — tải script K3s và manifest NGINX
- `ca-certificates` — xác thực chứng chỉ HTTPS
- `apt-transport-https` — cho phép `apt` tải qua HTTPS

---

### Bước 4 — Tạo file cấu hình K3s

```
configure_k3s()  →  /etc/rancher/k3s/config.yaml
```

Đây là bước quan trọng nhất về mặt cấu hình. Script tạo file:

```yaml
# /etc/rancher/k3s/config.yaml
disable:
  - traefik                        # Tắt Ingress mặc định của K3s

kubelet-arg:
  - "container-log-max-size=50Mi"  # Giới hạn mỗi file log ≤ 50 MiB
  - "container-log-max-files=3"    # Giữ tối đa 3 file (rotate tự động)
```

**Tại sao tắt Traefik?**
K3s mặc định cài Traefik làm Ingress Controller. Vì chúng ta muốn dùng NGINX Ingress (phổ biến hơn, tài liệu nhiều hơn), Traefik bị tắt để tránh xung đột cổng.

**Tại sao giới hạn log ở tầng Kubelet?**
- Kubelet quản lý vòng đời của mọi container trên node
- Cấu hình tại đây áp dụng cho **100% container** — cả system lẫn app
- Không cần cấu hình lại từng Deployment hay từng Pod

**Cơ chế rotate log hoạt động thế nào?**
```
Khi container ghi log:
  file-1.log (50 MB đầy) → đổi tên thành file-1.log.1
  file-1.log.1 → file-1.log.2
  file-1.log.2 → file-1.log.3
  file-1.log.3 → XÓA (vượt giới hạn 3 file)

Tổng dung lượng log tối đa mỗi container: 50 MB × 3 = 150 MB
```

---

### Bước 5 — Cài đặt K3s

```
install_k3s()
```

```bash
curl -sfL https://get.k3s.io | INSTALL_K3S_CHANNEL=stable sh -
```

Lệnh này:
1. Tải script cài đặt chính thức từ K3s
2. `INSTALL_K3S_CHANNEL=stable` → luôn lấy phiên bản stable mới nhất
3. K3s tự đọc `/etc/rancher/k3s/config.yaml` đã tạo ở Bước 4
4. Tạo và bật `k3s.service` (systemd)

**Nếu K3s đã cài sẵn**, script kiểm tra xem service có đang chạy không:
- Đang chạy → bỏ qua hoàn toàn
- Không chạy → khởi động lại service

---

### Bước 6 — Chờ K3s sẵn sàng

```
wait_for_k3s()
```

Script không tiếp tục ngay lập tức vì K3s cần ~30–60 giây để:
- Khởi động API server
- Tải container images
- Khởi động CoreDNS, metrics-server

**Cơ chế chờ 2 tầng:**

```
Tầng 1: Polling API server (timeout 180s)
   Cứ 5 giây thử kubectl get nodes
   Cho đến khi API trả lời được

Tầng 2: kubectl wait (timeout 120s)
   kubectl wait node --all --for=condition=Ready
   → Chờ node thực sự ở trạng thái Ready, không chỉ API phản hồi
```

---

### Bước 7 — Cấu hình KUBECONFIG

```
setup_kubeconfig()
```

Vấn đề: K3s tạo file kubeconfig tại `/etc/rancher/k3s/k3s.yaml` chỉ root mới đọc được (permission 600, owner root).

Script giải quyết bằng cách:

```
/etc/rancher/k3s/k3s.yaml  (root only)
          │
          │  cp + chown + chmod 600
          ▼
~/.kube/config  (thuộc về user thực, ví dụ: luynt)
```

Ngoài ra, script thêm dòng này vào `~/.bashrc`, `~/.zshrc`, `~/.profile`:

```bash
export KUBECONFIG="${HOME}/.kube/config"
```

Sau đó bạn chỉ cần `source ~/.bashrc` là dùng `kubectl` bình thường mà không cần `sudo`.

---

### Bước 8 — Cài đặt NGINX Ingress Controller

```
install_nginx_ingress()
```

1. **Tự động lấy phiên bản mới nhất** từ GitHub API
2. **Apply manifest** dành cho bare metal (server vật lý / VPS không có cloud load balancer)
3. **Chờ deployment Available** (timeout 5 phút)
4. **Đặt làm default IngressClass** — mọi Ingress resource không cần khai báo `ingressClassName: nginx`

**Tại sao dùng manifest "baremetal"?**

Cloud providers (AWS, GCP, Azure) tự động tạo Load Balancer khi bạn tạo Service type `LoadBalancer`. Trên VPS hoặc máy thật, không có tính năng đó. Manifest `baremetal` tạo Service type `NodePort` thay thế — traffic vào qua `<NodeIP>:<NodePort>`.

---

## 6. Cấu trúc file sau khi cài đặt

```
/
├── etc/
│   └── rancher/
│       └── k3s/
│           ├── config.yaml          ← Cấu hình K3s (disable traefik, log limit)
│           └── k3s.yaml             ← Kubeconfig gốc (chỉ root đọc được)
│
├── usr/
│   └── local/
│       ├── bin/
│       │   ├── k3s                  ← Binary K3s chính
│       │   ├── kubectl              ← Symlink → k3s
│       │   ├── crictl               ← CLI quản lý container runtime
│       │   └── k3s-uninstall.sh     ← Script gỡ cài đặt K3s
│       └── lib/
│           └── systemd/
│               └── system/
│                   └── k3s.service  ← Systemd service file
│
└── home/
    └── <your-user>/
        └── .kube/
            └── config               ← Kubeconfig copy (user có thể đọc)
```

---

## 7. Xác minh cài đặt thành công

Chạy lần lượt các lệnh sau (không cần sudo):

```bash
# 1. Kiểm tra node
kubectl get nodes
# Kết quả mong đợi: STATUS = Ready

# 2. Xem tất cả pods hệ thống
kubectl get pods -n kube-system
# Kết quả mong đợi: tất cả STATUS = Running hoặc Completed

# 3. Kiểm tra NGINX Ingress
kubectl get pods -n ingress-nginx
# Kết quả mong đợi: ingress-nginx-controller-xxx STATUS = Running

# 4. Kiểm tra NodePort của NGINX Ingress
kubectl get svc -n ingress-nginx
# Kết quả mong đợi: TYPE = NodePort, PORT(S) = 80:3xxxx/TCP,443:3xxxx/TCP

# 5. Xác nhận IngressClass default
kubectl get ingressclass
# Kết quả mong đợi: nginx  (default)

# 6. Xác nhận giới hạn log
kubectl describe node | grep -A3 "containerLogMaxSize\|containerLogMaxFiles"
# Kết quả mong đợi: containerLogMaxSize: 50Mi, containerLogMaxFiles: 3
```

**Output mẫu sau khi cài đặt thành công:**

```
$ kubectl get nodes
NAME       STATUS   ROLES                  AGE    VERSION
ubuntu-1   Ready    control-plane,master   5m     v1.31.2+k3s1

$ kubectl get pods -n ingress-nginx
NAME                                        READY   STATUS    RESTARTS   AGE
ingress-nginx-controller-57d66b4598-xkp9l   1/1     Running   0          3m

$ kubectl get ingressclass
NAME    CONTROLLER             PARAMETERS   AGE
nginx   k8s.io/ingress-nginx   <none>       3m    ← (default)
```

---

## 8. Hướng dẫn sử dụng cơ bản

### Các lệnh kubectl thường dùng

```bash
# ── Xem trạng thái ──────────────────────────────────────────────────────────

# Xem tất cả nodes
kubectl get nodes

# Xem tất cả pods trong mọi namespace
kubectl get pods --all-namespaces

# Xem chi tiết một pod (logs, events, lý do crash)
kubectl describe pod <tên-pod> -n <namespace>

# Xem log của pod
kubectl logs <tên-pod> -n <namespace>

# Xem log realtime (follow)
kubectl logs -f <tên-pod> -n <namespace>

# ── Triển khai ứng dụng ─────────────────────────────────────────────────────

# Apply một file YAML
kubectl apply -f myapp.yaml

# Xóa resource từ file YAML
kubectl delete -f myapp.yaml

# Scale số lượng pod
kubectl scale deployment <tên-deployment> --replicas=3

# ── Debug ───────────────────────────────────────────────────────────────────

# Truy cập shell bên trong pod
kubectl exec -it <tên-pod> -n <namespace> -- /bin/sh

# Port-forward để test nhanh không qua Ingress
kubectl port-forward svc/<tên-service> 8080:80 -n <namespace>
# Sau đó mở http://localhost:8080 trên máy của bạn

# Xem events gần đây (hữu ích khi debug lỗi)
kubectl get events -n <namespace> --sort-by='.lastTimestamp'
```

### Deploy ứng dụng mẫu (Nginx hello world)

```bash
# Tạo file hello.yaml
cat <<'EOF' > hello.yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: hello
spec:
  replicas: 1
  selector:
    matchLabels:
      app: hello
  template:
    metadata:
      labels:
        app: hello
    spec:
      containers:
      - name: hello
        image: nginxdemos/hello:plain-text
        ports:
        - containerPort: 80
---
apiVersion: v1
kind: Service
metadata:
  name: hello-svc
spec:
  selector:
    app: hello
  ports:
  - port: 80
    targetPort: 80
EOF

# Deploy
kubectl apply -f hello.yaml

# Kiểm tra
kubectl get pods
kubectl get svc

# Test nhanh qua port-forward
kubectl port-forward svc/hello-svc 8080:80
# Mở tab mới: curl http://localhost:8080
```

---

## 9. Expose ứng dụng qua Ingress

Sau khi deploy ứng dụng có Service, tạo Ingress resource để NGINX định tuyến traffic:

### Bước 1 — Lấy NodePort của NGINX Ingress

```bash
kubectl get svc -n ingress-nginx ingress-nginx-controller
# Ví dụ output:
# NAME                       TYPE       CLUSTER-IP    PORT(S)
# ingress-nginx-controller   NodePort   10.43.x.x     80:31080/TCP,443:31443/TCP
#                                                          ↑         ↑
#                                                       HTTP port   HTTPS port
```

### Bước 2 — Lấy IP của node

```bash
kubectl get nodes -o wide
# Ví dụ: INTERNAL-IP = 192.168.1.100
```

### Bước 3 — Tạo Ingress resource

```yaml
# ingress-hello.yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: hello-ingress
  # Không cần khai báo ingressClassName vì đã đặt nginx làm default
spec:
  rules:
  - host: hello.example.com     # ← Thay bằng domain của bạn
    http:
      paths:
      - path: /
        pathType: Prefix
        backend:
          service:
            name: hello-svc     # ← Tên Service đã tạo
            port:
              number: 80
```

```bash
kubectl apply -f ingress-hello.yaml
```

### Bước 4 — Kiểm tra

```bash
# Kiểm tra Ingress đã được nhận diện
kubectl get ingress
kubectl describe ingress hello-ingress

# Test bằng curl (thay NodePort và IP thực tế của bạn)
curl -H "Host: hello.example.com" http://192.168.1.100:31080
```

> **Lưu ý về DNS**: Trong môi trường local/dev, bạn có thể thêm dòng sau vào `/etc/hosts` của máy client để không cần DNS thật:
> ```
> 192.168.1.100   hello.example.com
> ```
> Sau đó truy cập `http://hello.example.com:31080` trên browser.

---

## 10. Xử lý sự cố

### Script bị lỗi giữa chừng

```bash
# Xem log chi tiết của K3s service
sudo journalctl -u k3s --no-pager -n 100

# Kiểm tra K3s service status
sudo systemctl status k3s

# Xem file cấu hình đã được ghi đúng chưa
cat /etc/rancher/k3s/config.yaml
```

### `kubectl` báo lỗi "connection refused"

```bash
# Kiểm tra K3s có đang chạy không
sudo systemctl status k3s

# Khởi động lại nếu cần
sudo systemctl restart k3s

# Kiểm tra KUBECONFIG có đúng không
echo $KUBECONFIG
ls -la ~/.kube/config

# Thử với KUBECONFIG tường minh
KUBECONFIG=/etc/rancher/k3s/k3s.yaml kubectl get nodes
```

### `kubectl` báo lỗi "permission denied" khi đọc ~/.kube/config

```bash
# Sửa lại quyền
sudo chown $(whoami):$(whoami) ~/.kube/config
chmod 600 ~/.kube/config
```

### Pod bị trạng thái `ImagePullBackOff` hoặc `ErrImagePull`

```bash
# Xem lý do cụ thể
kubectl describe pod <tên-pod>

# Thường do: tên image sai, tag không tồn tại, hoặc không có Internet
# Kiểm tra Internet từ trong pod (nếu pod đang Pending/Running)
kubectl run test-dns --image=busybox --rm -it --restart=Never -- nslookup google.com
```

### NGINX Ingress không forward traffic đúng

```bash
# Kiểm tra Ingress có được nhận diện không
kubectl get ingress --all-namespaces
kubectl describe ingress <tên-ingress>

# Xem log của NGINX Ingress Controller
kubectl logs -n ingress-nginx deployment/ingress-nginx-controller

# Đảm bảo Service backend tồn tại và đúng tên
kubectl get svc
```

### Timeout khi chờ K3s

Nếu script báo timeout ở Bước 6, nguyên nhân thường là:
1. **RAM quá thấp** (dưới 512 MB)
2. **Firewall block port** 6443 (K3s API server)
3. **DNS không phân giải được** để tải container images

```bash
# Kiểm tra RAM
free -h

# Kiểm tra firewall (Ubuntu dùng ufw)
sudo ufw status

# Cho phép các port cần thiết
sudo ufw allow 6443/tcp   # K3s API server
sudo ufw allow 10250/tcp  # Kubelet
```

---

## 11. Gỡ cài đặt

### Gỡ K3s hoàn toàn

K3s cung cấp sẵn script gỡ cài đặt:

```bash
# Dừng và gỡ K3s (xóa toàn bộ cluster, dữ liệu, config)
sudo /usr/local/bin/k3s-uninstall.sh
```

> **Cảnh báo**: Lệnh này xóa **toàn bộ dữ liệu** của cluster bao gồm Persistent Volumes. Hãy backup dữ liệu quan trọng trước.

### Xóa kubeconfig của user

```bash
rm -rf ~/.kube/

# Xóa dòng export KUBECONFIG khỏi .bashrc (nếu muốn)
sed -i '/K3s kubeconfig/d; /export KUBECONFIG.*\.kube\/config/d' ~/.bashrc
```

### Gỡ chỉ NGINX Ingress (giữ K3s)

```bash
kubectl delete namespace ingress-nginx
kubectl delete ingressclass nginx
```

---

## 12. Câu hỏi thường gặp

**Q: Script có hỗ trợ multi-node cluster không?**

Không. Script này chỉ cài đặt single-node (1 máy vừa là control-plane vừa là worker). Để thêm node worker vào K3s cluster, xem [tài liệu chính thức của K3s](https://docs.k3s.io/quick-start#install-script).

---

**Q: Sự khác nhau giữa NodePort và LoadBalancer type Service?**

```
NodePort:    traffic → <NodeIP>:<NodePort(30000-32767)> → Pod
             Dùng cho: bare metal, VPS, development
             Port: random trong dải 30000-32767

LoadBalancer: traffic → <External-IP>:80 → Pod
              Dùng cho: cloud (AWS/GCP/Azure) tự tạo LB
              Muốn dùng trên bare metal: cần cài thêm MetalLB
```

---

**Q: Làm sao để dùng port 80/443 tiêu chuẩn thay vì NodePort?**

Có 2 cách:

1. **hostPort** (đơn giản, single-node): Patch NGINX Ingress deployment để bind thẳng port 80/443 của host
2. **MetalLB** (production): Cài thêm MetalLB, cấp External-IP cho Service type LoadBalancer

```bash
# Cách 1: patch hostPort (nhanh nhất cho dev/staging)
kubectl patch deployment ingress-nginx-controller \
  -n ingress-nginx \
  --type=json \
  -p='[
    {"op":"add","path":"/spec/template/spec/containers/0/ports/-",
     "value":{"name":"http-host","containerPort":80,"hostPort":80,"protocol":"TCP"}},
    {"op":"add","path":"/spec/template/spec/containers/0/ports/-",
     "value":{"name":"https-host","containerPort":443,"hostPort":443,"protocol":"TCP"}}
  ]'
```

---

**Q: Làm sao biết log container đang bị giới hạn đúng không?**

```bash
# Kiểm tra cấu hình kubelet đang áp dụng
kubectl describe node | grep -A5 "containerLogMaxSize\|containerLogMaxFiles"

# Xem trực tiếp config của kubelet
sudo cat /var/lib/rancher/k3s/agent/etc/containerd/config.toml | grep -i log
```

---

**Q: Tôi muốn thêm storage class để dùng Persistent Volume thì sao?**

K3s đã cài sẵn `local-path` storage class:

```bash
kubectl get storageclass
# NAME                   PROVISIONER             RECLAIMPOLICY
# local-path (default)   rancher.io/local-path   Delete
```

Dùng trong PVC:

```yaml
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: my-pvc
spec:
  accessModes: [ReadWriteOnce]
  storageClassName: local-path
  resources:
    requests:
      storage: 1Gi
```

---

**Q: Script có thể chạy trên Debian hoặc CentOS không?**

Script được tối ưu cho Ubuntu (dùng `apt-get`). Trên Debian có thể chạy được vì cú pháp `apt-get` tương tự. Trên CentOS/RHEL cần sửa phần `install_dependencies()` để dùng `yum` hoặc `dnf`.

---

## Tham khảo

- [K3s Documentation](https://docs.k3s.io)
- [kubernetes/ingress-nginx](https://kubernetes.github.io/ingress-nginx/)
- [Kubernetes Documentation](https://kubernetes.io/docs)
