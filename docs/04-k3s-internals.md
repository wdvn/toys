# Giải thích chi tiết setup-k3s.sh

Script thực hiện **8 bước** theo thứ tự. Trang này giải thích *tại sao* mỗi bước được thiết kế như vậy.

---

## Bước 1 — Kiểm tra quyền root

```bash
check_root()
```

Script kiểm tra biến `$EUID` (Effective User ID). Root luôn có EUID = 0.
Nếu không phải root, script dừng **ngay lập tức** với thông báo lỗi rõ ràng, thay vì chạy được 3–4 bước rồi mới thất bại ở giữa chừng và để lại hệ thống ở trạng thái dở dang.

---

## Bước 2 — Kiểm tra hệ điều hành

```bash
check_os()
```

Đọc file `/etc/os-release` (chuẩn freedesktop.org, có trên mọi Linux hiện đại) để xác nhận đang chạy trên Ubuntu. Nếu là distro khác, script vẫn tiếp tục nhưng in cảnh báo để người dùng biết.

---

## Bước 3 — Cài đặt gói phụ thuộc

```bash
install_dependencies()
```

Cài 3 gói cần thiết nếu chưa có:

| Gói | Vai trò |
|---|---|
| `curl` | Tải script cài đặt K3s và NGINX Ingress manifest |
| `ca-certificates` | Xác thực chứng chỉ HTTPS khi tải |
| `apt-transport-https` | Cho phép `apt` tải package qua HTTPS |

Mỗi gói được kiểm tra bằng `dpkg-query` trước — chỉ cài những gói chưa có, tránh lãng phí thời gian update toàn bộ apt cache.

---

## Bước 4 — Tạo file cấu hình K3s

```bash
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

### Tại sao dùng `config.yaml` thay vì CLI flags?

K3s đọc file này tự động mỗi khi khởi động — không cần nhớ hay hardcode flags vào systemd service. Dễ audit, dễ backup, dễ thay đổi sau này.

### Tại sao tắt Traefik?

K3s mặc định cài Traefik làm Ingress Controller. Script tắt Traefik để nhường chỗ cho NGINX Ingress Controller (phổ biến hơn trong cộng đồng, tài liệu phong phú hơn, hành vi quen thuộc hơn).

### Tại sao giới hạn log ở tầng Kubelet?

- Kubelet quản lý vòng đời của **mọi container** trên node
- Cấu hình `kubelet-arg` áp dụng cho 100% container — cả system pods lẫn app pods
- Không cần cấu hình lại từng Deployment hay Pod riêng lẻ
- Đây là lớp giới hạn triệt để nhất trong kiến trúc K3s/containerd

### Cơ chế rotate log hoạt động thế nào?

```
Container ghi log liên tục vào file-1.log
    │
    ▼ (file đạt 50 MB)
file-1.log    → đổi tên → file-1.log.1
file-1.log.1  → đổi tên → file-1.log.2
file-1.log.2  → đổi tên → file-1.log.3
file-1.log.3  → XÓA (vượt giới hạn max-files=3)
    │
    ▼
file-1.log mới (trống) ← container tiếp tục ghi vào đây

Tổng dung lượng log tối đa mỗi container: 50 MB × 3 = 150 MB
```

### Tính idempotent của bước này

Script tính MD5 hash của nội dung mới và nội dung hiện tại:
- Hash giống nhau → bỏ qua, không ghi lại
- Hash khác → backup file cũ (`config.yaml.bak.<timestamp>`) rồi ghi mới

---

## Bước 5 — Cài đặt K3s

```bash
install_k3s()
```

```bash
curl -sfL https://get.k3s.io | INSTALL_K3S_CHANNEL=stable sh -
```

Lệnh này:
1. Tải script cài đặt chính thức từ Rancher/K3s
2. `INSTALL_K3S_CHANNEL=stable` → luôn lấy phiên bản stable mới nhất tại thời điểm chạy
3. K3s installer tự đọc `/etc/rancher/k3s/config.yaml` đã tạo ở Bước 4
4. Tạo binary `/usr/local/bin/k3s` và các symlinks (`kubectl`, `crictl`, v.v.)
5. Tạo và bật `k3s.service` (systemd)

**Nếu K3s đã cài sẵn**, script kiểm tra:
- Service đang chạy → bỏ qua hoàn toàn
- Service không chạy → `systemctl restart k3s`

---

## Bước 6 — Chờ K3s sẵn sàng

```bash
wait_for_k3s()
```

Script không thể tiếp tục ngay vì K3s cần ~30–60 giây để:
- Khởi động API server (port 6443)
- Kéo và khởi động container images (CoreDNS, metrics-server, v.v.)
- Node chuyển sang trạng thái `Ready`

**Cơ chế chờ 2 tầng:**

```
Tầng 1: Polling API server (timeout 180s)
   Cứ 5 giây: kubectl get nodes
   → Chờ cho đến khi API phản hồi được

Tầng 2: kubectl wait (timeout 120s)
   kubectl wait node --all --for=condition=Ready
   → Chờ node thực sự Ready, không chỉ API phản hồi
   → Đảm bảo core pods cũng đã khởi động
```

Nếu timeout → script dừng và in lệnh chẩn đoán:
```bash
journalctl -u k3s --no-pager -n 100
```

---

## Bước 7 — Cấu hình KUBECONFIG

```bash
setup_kubeconfig()
```

**Vấn đề:** K3s tạo kubeconfig tại `/etc/rancher/k3s/k3s.yaml` với quyền `600` và owner `root`. User thường không đọc được.

**Giải pháp:**

```
/etc/rancher/k3s/k3s.yaml  (root:root, 600)
          │
          │  cp → chown → chmod 600
          ▼
~/.kube/config  (your-user:your-user, 600)
```

Script cũng ghi dòng sau vào `~/.bashrc`, `~/.zshrc`, `~/.profile` (nếu tồn tại):

```bash
export KUBECONFIG="${HOME}/.kube/config"
```

Dùng marker comment để kiểm tra trước — không ghi trùng nếu chạy lại.

**Phát hiện user thực:**
Script dùng `$SUDO_USER` (biến do `sudo` set) để biết user thực là ai, không phải root. Điều này quan trọng vì `~` khi chạy bằng `sudo` trỏ về `/root`, không phải home của user.

---

## Bước 8 — Cài đặt NGINX Ingress Controller

```bash
install_nginx_ingress()
```

**4 hành động theo thứ tự:**

1. **Query GitHub API** để lấy tag của release mới nhất (`controller-vX.Y.Z`), fallback về `v1.11.2` nếu không có mạng
2. **`kubectl apply`** manifest từ provider `baremetal` — phù hợp VPS/server vật lý không có cloud Load Balancer
3. **`kubectl wait deployment`** chờ NGINX Ingress Controller sẵn sàng (timeout 5 phút)
4. **Annotate IngressClass** `nginx` làm default — mọi Ingress resource không cần khai báo `ingressClassName: nginx`

**Tại sao dùng manifest "baremetal"?**

Cloud providers tự động tạo Load Balancer khi Service type = `LoadBalancer`. Trên VPS không có tính năng đó. Manifest `baremetal` dùng Service type `NodePort` — traffic vào qua `<NodeIP>:<NodePort>`.

```
Cloud:      Internet → Cloud LB (port 80/443) → NGINX Pod
Bare Metal: Internet → NodeIP:NodePort (30000-32767) → NGINX Pod
```

---

**Xem thêm:**
- [Cấu trúc file tạo ra →](05-file-structure.md)
- [Xác minh cài đặt →](06-verify.md)
