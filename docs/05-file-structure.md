# Cấu trúc file sau khi cài đặt

Sau khi `setup-k3s.sh` chạy xong, các file và thư mục sau được tạo ra trên hệ thống:

## Sơ đồ tổng quan

```
/
├── etc/
│   └── rancher/
│       └── k3s/
│           ├── config.yaml          ← Cấu hình K3s (do script tạo)
│           ├── k3s.yaml             ← Kubeconfig gốc (chỉ root đọc được)
│           └── registries.yaml      ← Cấu hình registry (sau khi chạy setup-registry.sh)
│
├── usr/
│   └── local/
│       ├── bin/
│       │   ├── k3s                  ← Binary K3s chính (~60 MB)
│       │   ├── kubectl              ← Symlink → k3s kubectl
│       │   ├── crictl               ← Symlink → k3s crictl (CLI containerd)
│       │   ├── ctr                  ← Symlink → k3s ctr (CLI containerd nâng cao)
│       │   └── k3s-uninstall.sh     ← Script gỡ cài đặt hoàn toàn
│       └── lib/
│           └── systemd/
│               └── system/
│                   └── k3s.service  ← Systemd service file
│
├── var/
│   └── lib/
│       └── rancher/
│           └── k3s/
│               ├── agent/           ← Runtime data (containerd, kubelet)
│               │   └── etc/
│               │       └── containerd/
│               │           └── config.toml  ← Config containerd (do K3s sinh ra)
│               └── server/          ← etcd data, certificates, manifests
│                   ├── db/          ← etcd database (state của cluster)
│                   ├── tls/         ← Certificates (API server, kubelet, v.v.)
│                   └── manifests/   ← Static manifests tự động deploy
│
└── home/
    └── <your-user>/
        └── .kube/
            └── config               ← Kubeconfig copy (user có thể đọc, mode 600)
```

---

## Mô tả các file quan trọng

### `/etc/rancher/k3s/config.yaml`

File cấu hình K3s. K3s đọc file này mỗi khi service khởi động.
Được tạo bởi script với nội dung:

```yaml
disable:
  - traefik
kubelet-arg:
  - "container-log-max-size=50Mi"
  - "container-log-max-files=3"
```

### `/etc/rancher/k3s/k3s.yaml`

Kubeconfig gốc. Chứa địa chỉ API server, certificate, và token xác thực.
Chỉ `root` đọc được (mode 600). Script copy file này sang `~/.kube/config`.

### `~/.kube/config`

Bản copy của `k3s.yaml` dành cho user thường. Script gán `chown` và `chmod 600` đúng owner.
Đây là file mà lệnh `kubectl` mặc định đọc khi biến `KUBECONFIG` không được set.

### `/usr/local/bin/k3s`

Binary duy nhất chứa toàn bộ K3s. Các lệnh phổ biến như `kubectl`, `crictl`, `ctr` đều là symlink trỏ về binary này với argument đầu tiên khác nhau.

```bash
# Các lệnh tương đương
kubectl get nodes
k3s kubectl get nodes

crictl ps
k3s crictl ps
```

### `/usr/local/bin/k3s-uninstall.sh`

Script gỡ K3s hoàn toàn do installer tạo ra. Xóa binary, service, dữ liệu etcd, certificates.

> **Cảnh báo:** Chạy script này sẽ xóa **toàn bộ dữ liệu cluster** không thể khôi phục.

### `/var/lib/rancher/k3s/server/db/`

Thư mục chứa database etcd (embedded). Đây là "bộ não" của cluster — lưu toàn bộ trạng thái: Deployments, Services, ConfigMaps, Secrets, v.v.

Nếu muốn backup cluster state:
```bash
sudo cp -r /var/lib/rancher/k3s/server/db/ /backup/k3s-db-$(date +%Y%m%d)/
```

---

## Xem nhanh nội dung sau khi cài

```bash
# Kiểm tra config K3s
cat /etc/rancher/k3s/config.yaml

# Kiểm tra kubeconfig của user
cat ~/.kube/config | grep server   # địa chỉ API server

# Kiểm tra systemd service
systemctl status k3s
cat /usr/local/lib/systemd/system/k3s.service

# Kiểm tra binary
ls -lh /usr/local/bin/k3s*
kubectl version --client
```

---

**Tiếp theo:** [Xác minh cài đặt thành công →](06-verify.md)
