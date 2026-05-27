# Yêu cầu hệ thống

## Phần cứng tối thiểu

| Tài nguyên | Tối thiểu | Khuyến nghị |
|---|---|---|
| CPU | 1 vCPU | 2 vCPU |
| RAM | 512 MB | 1 GB trở lên |
| Disk | 4 GB | 20 GB trở lên |
| Network | Có kết nối Internet | — |

---

## Phần mềm

- **Hệ điều hành**: Ubuntu 20.04 LTS / 22.04 LTS / 24.04 LTS
- **Quyền**: Tài khoản có quyền `sudo`
- **Kết nối Internet**: Để tải K3s installer và NGINX Ingress manifest

> Script cũng chạy được trên Debian (cùng dùng `apt-get`).
> Trên CentOS/RHEL cần sửa hàm `install_dependencies()` sang dùng `dnf`.

---

## Ports cần mở (nếu có firewall)

| Port | Giao thức | Mục đích |
|---|---|---|
| 6443 | TCP | K3s API server |
| 10250 | TCP | Kubelet metrics |
| 30000–32767 | TCP | NodePort range (NGINX Ingress HTTP/HTTPS) |

```bash
# Mở ports trên Ubuntu (ufw)
sudo ufw allow 6443/tcp
sudo ufw allow 10250/tcp
sudo ufw allow 30000:32767/tcp
```

---

## Kiểm tra trước khi bắt đầu

```bash
# Kiểm tra phiên bản Ubuntu
lsb_release -a

# Kiểm tra RAM còn trống (cần ít nhất 512 MB free)
free -h

# Kiểm tra disk còn trống (cần ít nhất 4 GB)
df -h /

# Kiểm tra kết nối Internet
curl -s https://get.k3s.io | head -5

# Kiểm tra quyền sudo
sudo whoami   # phải in ra: root
```

---

**Tiếp theo:** [Cài đặt nhanh →](03-quickstart.md)
