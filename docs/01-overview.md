# Tổng quan & Kiến trúc hệ thống

## Script này làm gì?

`setup-k3s.sh` tự động hóa toàn bộ quá trình cài đặt một cụm Kubernetes đơn node (single-node) với các thành phần sau:

| Thành phần | Mô tả |
|---|---|
| **K3s** (stable) | Kubernetes nhẹ, tối ưu cho single-node và edge |
| **NGINX Ingress Controller** | Điều hướng HTTP/HTTPS traffic vào đúng service |
| **Kubelet Log Limit** | Giới hạn log mỗi container: 50 MB, tối đa 3 file rotate |
| **KUBECONFIG** | Tự động cấu hình để dùng `kubectl` không cần `sudo` |

---

## Tại sao dùng K3s thay vì Kubernetes đầy đủ?

```
Kubernetes đầy đủ           K3s (script này dùng)
─────────────────────        ──────────────────────
RAM: ~2–4 GB overhead        RAM: ~512 MB overhead
Cài đặt: phức tạp            Cài đặt: 1 lệnh curl
Nhiều binary riêng lẻ        1 binary duy nhất (~60 MB)
Phù hợp: cluster lớn         Phù hợp: dev, staging, VPS nhỏ
```

---

## Script có tính Idempotent — nghĩa là gì?

Bạn có thể **chạy script nhiều lần** mà không sợ lỗi. Mỗi bước đều kiểm tra trước:

- K3s đã cài rồi → bỏ qua, không cài lại
- Config không đổi → bỏ qua, không ghi đè
- NGINX Ingress đã có → bỏ qua, không deploy lại

---

## Kiến trúc hệ thống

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

## Luồng hoạt động khi có request đến

```
User Browser
    │  GET http://app.example.com
    ▼
Server IP : NodePort (vd: 192.168.1.100:31080)
    │
    ▼
NGINX Ingress Controller (Pod trong ingress-nginx namespace)
    │  Đọc Ingress resource: host=app.example.com → service=app-svc:80
    ▼
Service (ClusterIP)
    │  Load balance đến các Pod
    ▼
Pod(s) chạy ứng dụng của bạn
```

---

**Tiếp theo:** [Yêu cầu hệ thống →](02-requirements.md)
