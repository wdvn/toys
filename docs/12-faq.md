# Câu hỏi thường gặp

---

**Q: Script có hỗ trợ multi-node cluster không?**

Không. Script này chỉ cài đặt single-node — 1 máy vừa là control-plane vừa là worker node.

Để thêm worker node vào K3s cluster sau khi cài, lấy token từ server node rồi chạy installer trên worker:

```bash
# Trên server node: lấy token
sudo cat /var/lib/rancher/k3s/server/node-token

# Trên worker node: cài K3s và join cluster
curl -sfL https://get.k3s.io | \
  K3S_URL=https://<server-ip>:6443 \
  K3S_TOKEN=<token-từ-trên> \
  sh -
```

Xem thêm: [K3s Quick Start — Agent nodes](https://docs.k3s.io/quick-start#install-script)

---

**Q: Sự khác nhau giữa NodePort và LoadBalancer type Service?**

```
NodePort (script này dùng):
  Traffic → <NodeIP>:<NodePort 30000-32767> → Pod
  Port: random trong dải 30000-32767
  Dùng cho: bare metal, VPS, development

LoadBalancer:
  Traffic → <External-IP>:80 → Pod
  Cloud tự động tạo Load Balancer
  Dùng cho: AWS/GCP/Azure
  Trên bare metal: cần cài thêm MetalLB
```

---

**Q: Làm sao để dùng port 80/443 tiêu chuẩn thay vì NodePort?**

**Cách 1 — hostPort** (đơn giản, phù hợp single-node):

```bash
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

Sau khi patch, NGINX Ingress lắng nghe thẳng trên port 80/443 của host.

**Cách 2 — MetalLB** (production, nhiều node):

Cài [MetalLB](https://metallb.universe.tf) để cấp External-IP cho Service type LoadBalancer. NGINX Ingress sẽ nhận được IP thật và lắng nghe port 80/443.

---

**Q: Làm sao biết log container đang bị giới hạn đúng không?**

```bash
# Kiểm tra cấu hình kubelet đang áp dụng
kubectl describe node | grep -E "containerLogMaxSize|containerLogMaxFiles"
# Kết quả mong đợi:
# containerLogMaxFiles:  3
# containerLogMaxSize:   50Mi

# Xem config containerd được K3s sinh ra
sudo grep -i "max_size\|max_file" /var/lib/rancher/k3s/agent/etc/containerd/config.toml
```

---

**Q: Tôi muốn thêm storage class để dùng Persistent Volume thì sao?**

K3s đã cài sẵn `local-path` storage class:

```bash
kubectl get storageclass
# NAME                   PROVISIONER             RECLAIMPOLICY
# local-path (default)   rancher.io/local-path   Delete
```

Dùng trong PersistentVolumeClaim:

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

Dữ liệu được lưu tại `/var/lib/rancher/k3s/storage/` trên node.

---

**Q: Script có thể chạy trên Debian hoặc CentOS không?**

- **Debian**: chạy được, `apt-get` tương tự Ubuntu
- **CentOS/RHEL/Rocky**: cần sửa hàm `install_dependencies()` trong `setup-k3s.sh`:

```bash
# Thay đoạn apt-get bằng:
dnf install -y curl ca-certificates
```

---

**Q: Sự khác biệt giữa `registries.yaml` và Kubernetes `imagePullSecret`?**

```
registries.yaml (containerd)        imagePullSecret (Kubernetes)
──────────────────────────────      ────────────────────────────────
Tầng: node (containerd)             Tầng: namespace (Kubernetes API)
Phạm vi: toàn bộ node               Phạm vi: 1 namespace
Hỗ trợ TLS/CA/mirror                Chỉ lưu credentials
Cần restart K3s                     Có hiệu lực ngay
Khó audit per-team                  Tích hợp RBAC
```

Khuyến nghị: dùng **cả hai** — `registries.yaml` cho TLS và mirror config, `imagePullSecret` cho credential management theo namespace/team.

---

**Q: Có thể dùng nhiều credentials khác nhau cho cùng 1 registry không?**

Không trực tiếp trong `registries.yaml` (1 registry = 1 credential). Nhưng với Kubernetes Secret, mỗi namespace có thể dùng credentials khác nhau:

```bash
# Namespace team-a: dùng credentials của team-a
kubectl create secret docker-registry team-a-cred \
  --docker-server=registry.company.com \
  --docker-username=team-a \
  --docker-password=token-a \
  -n team-a-ns

# Namespace team-b: dùng credentials của team-b
kubectl create secret docker-registry team-b-cred \
  --docker-server=registry.company.com \
  --docker-username=team-b \
  --docker-password=token-b \
  -n team-b-ns
```

---

**Q: Token/password lưu ở đâu và có an toàn không?**

| Vị trí | Quyền truy cập | Mức độ an toàn |
|---|---|---|
| `/etc/rancher/k3s/registries.yaml` | root only (600) | Khá an toàn |
| Kubernetes Secret | Theo RBAC | An toàn, có thể mã hóa etcd |
| `~/.bash_history` | User | **Không an toàn** |

Để không lưu password vào shell history, dùng `--password-stdin`:

```bash
# Đọc từ biến môi trường (không xuất hiện trong history)
echo "$REGISTRY_TOKEN" | sudo bash setup-registry.sh \
  -r registry.company.com -u user --password-stdin -n default
```

Để mã hóa Kubernetes Secrets trong etcd, xem [K3s Secrets Encryption](https://docs.k3s.io/security/secrets-encryption).
