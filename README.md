# K3s Single-Node Cluster Setup

> Bộ script tự động cài đặt K3s trên Ubuntu — tích hợp NGINX Ingress, giới hạn log container, và kết nối Private Container Registry.

---

## Scripts

| Script | Mục đích | Thứ tự |
|---|---|---|
| [`setup-k3s.sh`](setup-k3s.sh) | Cài K3s stable + NGINX Ingress + Kubelet log limit | **1 — chạy trước** |
| [`setup-registry.sh`](setup-registry.sh) | Kết nối Private Container Registry | 2 — sau khi K3s đã chạy |

---

## Cài đặt nhanh

```bash
# 1. Cấp quyền thực thi
chmod +x setup-k3s.sh setup-registry.sh

# 2. Cài K3s (~5 phút)
sudo bash setup-k3s.sh

# 3. Áp dụng KUBECONFIG vào shell hiện tại
source ~/.bashrc

# 4. Kiểm tra
kubectl get nodes
# NAME       STATUS   ROLES                  AGE   VERSION
# ubuntu-1   Ready    control-plane,master   2m    v1.31.x+k3s1
```

---

## Những gì được cài đặt

```
K3s (stable)
├── NGINX Ingress Controller   — NodePort, đặt làm default IngressClass
├── CoreDNS                    — DNS nội bộ cho cluster
├── local-path StorageClass    — Persistent Volume đơn giản
└── metrics-server             — Hỗ trợ kubectl top

Cấu hình tự động:
├── Traefik bị tắt             — nhường chỗ cho NGINX Ingress
├── Log limit: 50Mi / 3 files  — áp dụng cho toàn bộ container (Kubelet)
└── KUBECONFIG → ~/.kube/config — kubectl dùng được không cần sudo
```

---

## Tài liệu chi tiết

| # | Tài liệu | Nội dung |
|---|---|---|
| 01 | [Tổng quan & Kiến trúc](docs/01-overview.md) | Script làm gì, sơ đồ luồng traffic, so sánh K3s vs Kubernetes |
| 02 | [Yêu cầu hệ thống](docs/02-requirements.md) | Hardware, OS, ports cần mở, checklist trước khi chạy |
| 03 | [Cài đặt nhanh](docs/03-quickstart.md) | 5 bước từ zero đến cluster đang chạy |
| 04 | [Giải thích setup-k3s.sh](docs/04-k3s-internals.md) | Từng bước script làm gì và tại sao |
| 05 | [Cấu trúc file](docs/05-file-structure.md) | Tất cả file/thư mục được tạo ra trên hệ thống |
| 06 | [Xác minh cài đặt](docs/06-verify.md) | Checklist 7 lệnh xác nhận cluster hoạt động đúng |
| 07 | [Sử dụng kubectl](docs/07-kubectl-usage.md) | Cheatsheet lệnh + deploy app Nginx mẫu |
| 08 | [Ingress](docs/08-ingress.md) | Expose app qua domain, TLS, path routing, rate limit |
| 09 | [Private Registry](docs/09-private-registry.md) | Docker Hub, GHCR, GitLab, self-hosted, nhiều registry |
| 10 | [Xử lý sự cố](docs/10-troubleshooting.md) | 7 tình huống lỗi phổ biến kèm lệnh chẩn đoán |
| 11 | [Gỡ cài đặt](docs/11-uninstall.md) | Gỡ K3s, NGINX Ingress, registry config |
| 12 | [FAQ](docs/12-faq.md) | Multi-node, NodePort vs LB, port 80/443, bảo mật credential |

---

## Yêu cầu hệ thống tóm tắt

| | Tối thiểu | Khuyến nghị |
|---|---|---|
| OS | Ubuntu 20.04 LTS | Ubuntu 22.04 / 24.04 LTS |
| CPU | 1 vCPU | 2 vCPU |
| RAM | 512 MB | 1 GB |
| Disk | 4 GB | 20 GB |

---

## Tham khảo

- [K3s Documentation](https://docs.k3s.io)
- [K3s Private Registry](https://docs.k3s.io/installation/private-registry)
- [kubernetes/ingress-nginx](https://kubernetes.github.io/ingress-nginx/)
- [Kubernetes Documentation](https://kubernetes.io/docs)
