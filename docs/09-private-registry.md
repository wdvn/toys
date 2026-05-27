# Kết nối Private Container Registry

Script `setup-registry.sh` cấu hình K3s để pull image từ private registry — hỗ trợ Docker Hub, GHCR, GitLab, và registry tự host (Harbor, Nexus, Gitea).

---

## Kiến trúc 2 lớp

```
Lớp 1 — Containerd (node-level)
   /etc/rancher/k3s/registries.yaml
   → Cấu hình trực tiếp cho containerd runtime
   → Áp dụng cho MỌI pull trên node (kể cả crictl pull thủ công)
   → Hỗ trợ: TLS tùy chỉnh, self-signed cert, mirror endpoint
   → Cần restart K3s để áp dụng

Lớp 2 — Kubernetes Secret (namespace-level)
   kubectl create secret docker-registry regcred ...
   → Pod khai báo imagePullSecrets trong spec
   → Phạm vi: 1 namespace, cần tạo riêng cho từng namespace
   → Tích hợp RBAC — kiểm soát được ai được dùng secret nào
   → Có hiệu lực ngay, không cần restart
```

> **Dùng cả 2:** Lớp 1 cho TLS/mirror config, Lớp 2 cho credential management theo namespace/team.

---

## Cài đặt nhanh

```bash
chmod +x setup-registry.sh

# Chạy interactive (được hỏi từng bước)
sudo bash setup-registry.sh

# Hoặc truyền tham số trực tiếp
sudo bash setup-registry.sh \
  --registry registry.company.com \
  --username myuser \
  --password mypass \
  --namespace default \
  --namespace staging
```

---

## Tình huống phổ biến

### Docker Hub — pull private image

```bash
# Tạo Access Token tại: https://hub.docker.com/settings/security
# (dùng token thay password cho bảo mật hơn)
sudo bash setup-registry.sh \
  -r docker.io \
  -u your-dockerhub-username \
  -p dckr_pat_xxxxxxxxxxxxxxxx \
  -n default -n production
```

### GitHub Container Registry (GHCR)

```bash
# Personal Access Token cần scope: read:packages
# Tạo tại: https://github.com/settings/tokens

# Cách an toàn: đọc token từ stdin — KHÔNG lưu vào bash history
echo "ghp_xxxxxxxxxxxxxxxxxxxx" | sudo bash setup-registry.sh \
  -r ghcr.io \
  -u your-github-username \
  --password-stdin \
  -n default
```

### GitLab Container Registry

```bash
# Deploy Token: Project → Settings → Repository → Deploy tokens
# Scope cần: read_registry
sudo bash setup-registry.sh \
  -r registry.gitlab.com \
  -u my-deploy-token-username \
  -p gldt-xxxxxxxxxxxxxxxxxxxx \
  -n default
```

### Registry nội bộ tự host (Harbor, Nexus, Gitea)

```bash
# Trường hợp 1: self-signed TLS certificate
sudo bash setup-registry.sh \
  -r registry.internal:443 \
  -u admin \
  -p password \
  --insecure \
  -n default \
  -t registry.internal:443/library/hello-world:latest   # test pull ngay

# Trường hợp 2: CA certificate tùy chỉnh (an toàn hơn --insecure)
sudo bash setup-registry.sh \
  -r registry.internal:443 \
  -u admin \
  -p password \
  --ca-file /etc/ssl/company/ca.crt \
  -n default

# Trường hợp 3: HTTP thuần (dev only, không TLS)
# Script tự phát hiện localhost/IP:port → dùng http://
sudo bash setup-registry.sh \
  -r localhost:5000 \
  -u admin \
  -p password \
  -n default
```

### Nhiều registry cùng lúc

Script **merge** vào `registries.yaml` — chạy nhiều lần không xóa config cũ:

```bash
sudo bash setup-registry.sh -r docker.io      -u user1 -p token1 -n default
sudo bash setup-registry.sh -r ghcr.io        -u user2 -p token2 -n default
sudo bash setup-registry.sh -r registry.internal -u admin -p pass -n default --insecure
```

Kết quả `registries.yaml` sau 3 lần chạy:

```yaml
mirrors:
  docker.io:
    endpoint:
      - https://registry-1.docker.io   # docker.io → endpoint thực
  ghcr.io:
    endpoint:
      - https://ghcr.io
  registry.internal:
    endpoint:
      - http://registry.internal       # tự detect HTTP

configs:
  docker.io:
    auth:
      username: user1
      password: '***'
  ghcr.io:
    auth:
      username: user2
      password: '***'
  registry.internal:
    auth:
      username: admin
      password: '***'
    tls:
      insecure_skip_verify: true
```

---

## 3 cách để Pod pull image từ private registry

### Cách 1 — `imagePullSecrets` trong Deployment (khuyến nghị cho production)

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: my-app
spec:
  template:
    spec:
      imagePullSecrets:
        - name: regcred              # ← tên secret đã tạo
      containers:
        - name: app
          image: registry.company.com/my-team/my-app:v1.2.3
```

Ưu điểm: rõ ràng, có thể audit được, mỗi Deployment dùng secret nào là tường minh.

---

### Cách 2 — Patch ServiceAccount (tự động cho mọi Pod trong namespace)

```bash
# Cách 1: dùng flag khi chạy script
sudo bash setup-registry.sh -r registry.company.com -u user -p pass -n default --patch-sa

# Cách 2: patch thủ công
kubectl patch serviceaccount default -n default \
  -p '{"imagePullSecrets":[{"name":"regcred"}]}'

# Xác nhận
kubectl get sa default -n default -o yaml | grep -A3 imagePullSecrets
```

Sau khi patch, Pod không cần khai báo `imagePullSecrets`:

```yaml
spec:
  containers:
    - name: app
      image: registry.company.com/my-team/my-app:v1.2.3   # ← tự pull được
```

Ưu điểm: tiện lợi, không cần sửa từng Deployment.
Nhược điểm: mọi Pod trong namespace đều dùng chung credential.

---

### Cách 3 — Containerd-level only (không cần Kubernetes secret)

```bash
sudo bash setup-registry.sh -r registry.internal -u admin -p pass \
  --insecure --no-kube-secret
```

Ưu điểm: đơn giản nhất, không cần quản lý Kubernetes secret.
Nhược điểm: credential lưu trong file hệ thống `/etc/rancher/k3s/registries.yaml`, không tích hợp RBAC.

---

## Kiểm tra sau khi cấu hình

```bash
# Test pull bằng crictl (tầng containerd, không qua Kubernetes)
sudo crictl pull registry.company.com/my-image:latest

# Xem nội dung registries.yaml (password đã ẩn bởi script)
cat /etc/rancher/k3s/registries.yaml

# Kiểm tra Kubernetes secret tồn tại
kubectl get secret regcred -n default

# Giải mã secret để xem thông tin đăng nhập
kubectl get secret regcred -n default \
  -o jsonpath='{.data.\.dockerconfigjson}' | base64 -d | python3 -m json.tool

# Test bằng cách deploy Pod thực tế
kubectl run test-pull \
  --image=registry.company.com/my-image:latest \
  --restart=Never \
  --overrides='{"spec":{"imagePullSecrets":[{"name":"regcred"}]}}'

kubectl get pod test-pull   # STATUS phải là Running hoặc Completed
kubectl delete pod test-pull
```

---

## Tham số đầy đủ của setup-registry.sh

| Tham số | Mô tả |
|---|---|
| `-r, --registry <URL>` | Registry URL (docker.io, ghcr.io, registry.co:5000). Script tự bỏ `https://` prefix |
| `-u, --username <USER>` | Tên đăng nhập |
| `-p, --password <PASS>` | Mật khẩu (không khuyến nghị — xuất hiện trong shell history) |
| `--password-stdin` | Đọc từ stdin, không lưu vào history. Dùng: `echo $TOKEN \| sudo bash ...` |
| `-e, --endpoint <URL>` | Endpoint tùy chỉnh cho mirror registry |
| `-n, --namespace <NS>` | Namespace tạo pull secret (lặp lại nhiều lần được) |
| `-s, --secret-name <NAME>` | Tên secret Kubernetes (mặc định: `regcred`) |
| `--insecure` | Bỏ qua kiểm tra TLS (dùng cho self-signed cert) |
| `--ca-file <PATH>` | Đường dẫn CA certificate (an toàn hơn `--insecure`) |
| `--patch-sa` | Patch ServiceAccount `default` để mọi Pod tự dùng secret |
| `--no-restart` | Không restart K3s (cần restart thủ công sau) |
| `--no-kube-secret` | Chỉ cập nhật containerd config, bỏ qua tạo K8s secret |
| `-t, --test-image <IMAGE>` | Image để test pull sau khi cấu hình |

---

## Xóa cấu hình registry

```bash
# Xóa một registry cụ thể khỏi registries.yaml
sudo python3 - <<'EOF'
import yaml
path = '/etc/rancher/k3s/registries.yaml'
with open(path) as f:
    config = yaml.safe_load(f) or {}
registry = 'registry.old.com'    # ← đổi thành registry cần xóa
config.get('mirrors', {}).pop(registry, None)
config.get('configs', {}).pop(registry, None)
with open(path, 'w') as f:
    yaml.dump(config, f, default_flow_style=False)
print("Done")
EOF
sudo systemctl restart k3s

# Xóa Kubernetes secret
kubectl delete secret regcred -n default

# Undo patch ServiceAccount (nếu đã patch)
kubectl patch serviceaccount default -n default -p '{"imagePullSecrets": null}'
```

---

**Tiếp theo:** [Xử lý sự cố →](10-troubleshooting.md)
