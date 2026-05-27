# Gỡ cài đặt

---

## Gỡ K3s hoàn toàn

K3s cung cấp sẵn script gỡ cài đặt được tạo ra khi cài:

```bash
sudo /usr/local/bin/k3s-uninstall.sh
```

Script này sẽ:
- Dừng và xóa `k3s.service`
- Xóa binary `/usr/local/bin/k3s` và tất cả symlinks
- Xóa toàn bộ dữ liệu tại `/var/lib/rancher/k3s/` (etcd, certificates, images)
- Xóa file cấu hình tại `/etc/rancher/k3s/`

> **Cảnh báo:** Lệnh này xóa **toàn bộ dữ liệu cluster** bao gồm Persistent Volumes.
> Backup dữ liệu quan trọng trước khi chạy.

---

## Xóa kubeconfig của user

```bash
# Xóa thư mục .kube
rm -rf ~/.kube/

# Xóa dòng export KUBECONFIG khỏi shell rc files
sed -i '/K3s kubeconfig/d; /export KUBECONFIG.*\.kube\/config/d' ~/.bashrc
sed -i '/K3s kubeconfig/d; /export KUBECONFIG.*\.kube\/config/d' ~/.zshrc 2>/dev/null || true
sed -i '/K3s kubeconfig/d; /export KUBECONFIG.*\.kube\/config/d' ~/.profile
```

---

## Gỡ chỉ NGINX Ingress (giữ K3s)

```bash
kubectl delete namespace ingress-nginx
kubectl delete ingressclass nginx
```

Sau khi xóa, có thể cài lại bằng cách chạy lại `setup-k3s.sh`:

```bash
sudo bash setup-k3s.sh
```

Script sẽ nhận thấy K3s đã cài, bỏ qua cài lại, và chỉ deploy lại NGINX Ingress.

---

## Gỡ cấu hình Private Registry

```bash
# Xóa file cấu hình containerd
sudo rm -f /etc/rancher/k3s/registries.yaml
sudo systemctl restart k3s

# Xóa Kubernetes imagePullSecret (lặp lại cho từng namespace)
kubectl delete secret regcred -n default
kubectl delete secret regcred -n staging

# Undo patch ServiceAccount (nếu đã patch)
kubectl patch serviceaccount default -n default \
  -p '{"imagePullSecrets": null}'
```

---

## Gỡ toàn bộ (clean slate)

```bash
# 1. Gỡ K3s
sudo /usr/local/bin/k3s-uninstall.sh

# 2. Xóa kubeconfig
rm -rf ~/.kube/
sed -i '/K3s kubeconfig/d; /export KUBECONFIG.*\.kube\/config/d' ~/.bashrc

# 3. Xóa CA certs đã copy (nếu có)
sudo rm -f /etc/rancher/k3s/*.crt

# 4. Reload shell
source ~/.bashrc

# Xác nhận: các lệnh này phải báo "not found" hoặc "no such file"
which k3s
which kubectl
ls ~/.kube/
```
