# Cài đặt nhanh

> Hoàn thành trong ~5 phút. Đọc [Yêu cầu hệ thống](02-requirements.md) trước nếu đây là lần đầu.

---

## Bước 1 — Tải script về máy

```bash
# Clone toàn bộ repo
git clone <repo-url>
cd dev_setup

# Hoặc chỉ tải 2 script cần thiết
wget <url>/setup-k3s.sh
wget <url>/setup-registry.sh   # tùy chọn — cài sau nếu cần
```

---

## Bước 2 — Cấp quyền thực thi

```bash
chmod +x setup-k3s.sh
chmod +x setup-registry.sh
```

> **Tại sao cần `chmod +x`?**
> Trên Linux, file mới tạo không có quyền thực thi (execute) mặc định.
> Lệnh `chmod +x` thêm bit `x` để shell cho phép chạy file như một chương trình.

---

## Bước 3 — Chạy setup-k3s.sh

```bash
sudo bash setup-k3s.sh
```

> **Tại sao cần `sudo`?**
> Script cần cài phần mềm hệ thống, tạo file trong `/etc/`, quản lý
> systemd service — tất cả đều yêu cầu quyền root.

Script sẽ tự động thực hiện 8 bước và in log màu cho từng bước.
Tổng thời gian: **3–8 phút** tùy tốc độ Internet.

---

## Bước 4 — Reload shell

```bash
source ~/.bashrc
```

Bước này cần thiết để biến môi trường `KUBECONFIG` có hiệu lực trong session hiện tại.

---

## Bước 5 — Kiểm tra nhanh

```bash
kubectl get nodes
```

Kết quả mong đợi:

```
NAME       STATUS   ROLES                  AGE   VERSION
ubuntu-1   Ready    control-plane,master   2m    v1.31.x+k3s1
```

Nếu thấy `STATUS = Ready` → cài đặt thành công.

---

## Bước tiếp theo (tuỳ nhu cầu)

| Mục tiêu | Hướng dẫn |
|---|---|
| Xem cài đặt hoạt động thế nào | [Giải thích từng bước →](04-k3s-internals.md) |
| Xác minh toàn bộ cluster | [Xác minh cài đặt →](06-verify.md) |
| Dùng `kubectl` để deploy app | [Sử dụng cơ bản →](07-kubectl-usage.md) |
| Expose app ra ngoài qua domain | [Ingress →](08-ingress.md) |
| Kết nối private registry | [Private Registry →](09-private-registry.md) |
