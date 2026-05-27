# Xử lý sự cố

Tập hợp các lỗi phổ biến và cách chẩn đoán/khắc phục.

---

## setup-k3s.sh bị lỗi giữa chừng

```bash
# Xem log chi tiết của K3s service
sudo journalctl -u k3s --no-pager -n 100

# Kiểm tra K3s service status
sudo systemctl status k3s

# Xem file cấu hình đã được ghi đúng chưa
cat /etc/rancher/k3s/config.yaml
```

Script có thể chạy lại an toàn (idempotent) — chạy lại từ đầu để tiếp tục từ bước bị lỗi.

---

## `kubectl` báo lỗi "connection refused"

**Triệu chứng:** `The connection to the server localhost:6443 was refused`

```bash
# K3s có đang chạy không?
sudo systemctl status k3s

# Khởi động lại nếu đang dừng
sudo systemctl restart k3s

# Kiểm tra KUBECONFIG đã được set chưa
echo $KUBECONFIG
ls -la ~/.kube/config

# Thử với KUBECONFIG tường minh (không dùng biến môi trường)
KUBECONFIG=/etc/rancher/k3s/k3s.yaml kubectl get nodes

# Nếu K3s chạy bình thường nhưng kubectl vẫn lỗi → reload shell
source ~/.bashrc
```

---

## `kubectl` báo "permission denied" khi đọc ~/.kube/config

**Triệu chứng:** `error: error loading config file "/home/user/.kube/config": open ... permission denied`

```bash
# Sửa lại owner và quyền
sudo chown $(whoami):$(whoami) ~/.kube/config
chmod 600 ~/.kube/config
```

---

## Pod bị trạng thái `ImagePullBackOff` hoặc `ErrImagePull`

**Triệu chứng:** Pod không thể kéo image từ Docker Hub hoặc registry khác.

```bash
# Xem lý do cụ thể trong Events
kubectl describe pod <tên-pod> -n <namespace>
# Tìm phần "Events:" ở cuối output

# Nguyên nhân thường gặp:
# 1. Tên image sai hoặc tag không tồn tại
# 2. Không có kết nối Internet
# 3. Rate limit của Docker Hub (cần đăng nhập)

# Kiểm tra DNS và Internet từ trong cluster
kubectl run test-dns --image=busybox --rm -it --restart=Never -- \
  nslookup registry-1.docker.io
```

Nếu cần pull từ private registry, xem [Kết nối Private Registry](09-private-registry.md).

---

## Pod bị `ImagePullBackOff` sau khi cấu hình private registry

**Triệu chứng:** Đã chạy `setup-registry.sh` nhưng Pod vẫn không pull được image.

```bash
# Bước 1: Xem Events chi tiết
kubectl describe pod <tên-pod> -n <namespace> | grep -A15 "Events:"
# Tìm: "Failed to pull image", "unauthorized", "not found"

# Bước 2: Test pull ở tầng containerd (bypass Kubernetes hoàn toàn)
sudo crictl pull <registry>/<image>:<tag>
```

**Đọc kết quả:**
- `crictl pull` thành công → vấn đề ở Kubernetes secret, không phải containerd
- `crictl pull` cũng lỗi → vấn đề ở `registries.yaml` hoặc credentials

```bash
# Kiểm tra registries.yaml đã đúng chưa
cat /etc/rancher/k3s/registries.yaml

# Kiểm tra Kubernetes secret có đúng registry URL không
kubectl get secret regcred -n <namespace> \
  -o jsonpath='{.data.\.dockerconfigjson}' | base64 -d | python3 -m json.tool

# Xem log K3s khi pull
sudo journalctl -u k3s --no-pager -n 50 | grep -i "pull\|image\|registry\|error"
```

---

## NGINX Ingress không forward traffic đúng

**Triệu chứng:** Request đến NodePort nhưng nhận được 404 hoặc 502.

```bash
# Ingress resource có được nhận diện không?
kubectl get ingress -A
kubectl describe ingress <tên-ingress> -n <namespace>
# Tìm dòng "Address:" — nếu trống là NGINX chưa nhận

# Xem log NGINX để biết lỗi cụ thể
kubectl logs -n ingress-nginx deployment/ingress-nginx-controller --tail=50

# Service backend có tồn tại không?
kubectl get svc <tên-service> -n <namespace>

# Service có endpoints (Pod nào đang nhận traffic) không?
kubectl get endpoints <tên-service> -n <namespace>
# Nếu ENDPOINTS = <none> → Pod không running hoặc selector label sai

# So sánh selector của Service với label của Pod
kubectl get svc <tên-service> -n <namespace> -o yaml | grep selector -A5
kubectl get pods -n <namespace> --show-labels
```

**Lỗi 404:** Ingress rule không match host/path → kiểm tra `host:` trong Ingress resource
**Lỗi 502:** Service/Pod không phản hồi → kiểm tra Pod logs và endpoints

---

## Timeout khi chờ K3s khởi động

**Triệu chứng:** Script báo "Timeout 180s: K3s API không phản hồi"

Nguyên nhân thường gặp:

| Nguyên nhân | Kiểm tra |
|---|---|
| RAM quá thấp | `free -h` |
| Firewall block port 6443 | `sudo ufw status` |
| DNS không phân giải được | `nslookup get.k3s.io` |
| Disk đầy | `df -h /` |

```bash
# Mở ports cần thiết
sudo ufw allow 6443/tcp    # K3s API server
sudo ufw allow 10250/tcp   # Kubelet

# Xem log K3s để biết lỗi cụ thể
sudo journalctl -u k3s --no-pager -n 100

# Kiểm tra K3s process có chạy không
ps aux | grep k3s
```

---

## Lỗi TLS khi kết nối private registry

**Triệu chứng:** `x509: certificate signed by unknown authority`

```bash
# Giải pháp 1: bỏ qua xác thực TLS (nhanh, nhưng kém an toàn)
sudo bash setup-registry.sh -r registry.internal -u user -p pass --insecure

# Giải pháp 2: lấy CA cert từ registry (an toàn hơn)
openssl s_client -showcerts -connect registry.internal:443 </dev/null 2>/dev/null \
  | openssl x509 -outform PEM > /tmp/registry-ca.crt

# Xem thông tin cert để xác nhận đúng cert
openssl x509 -in /tmp/registry-ca.crt -noout -text | grep -E "Issuer:|Subject:|Not After"

# Chạy lại script với CA cert
sudo bash setup-registry.sh \
  -r registry.internal -u user -p pass \
  --ca-file /tmp/registry-ca.crt -n default
```

---

## Xóa và cài lại từ đầu

Nếu mọi thứ rối và muốn bắt đầu lại hoàn toàn:

```bash
# Bước 1: Gỡ K3s hoàn toàn
sudo /usr/local/bin/k3s-uninstall.sh

# Bước 2: Xóa kubeconfig
rm -rf ~/.kube/
sed -i '/K3s kubeconfig/d; /export KUBECONFIG.*\.kube\/config/d' ~/.bashrc

# Bước 3: Cài lại từ đầu
sudo bash setup-k3s.sh
source ~/.bashrc
```

> **Lưu ý:** `k3s-uninstall.sh` xóa toàn bộ dữ liệu cluster. Backup trước nếu cần.
