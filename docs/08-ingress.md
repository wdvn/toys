# Expose ứng dụng qua Ingress

Ingress cho phép định tuyến HTTP/HTTPS traffic từ ngoài vào đúng Service bên trong cluster, dựa trên hostname và path.

---

## Ingress hoạt động thế nào?

```
Trước khi có Ingress:
  Client → NodeIP:NodePort → Service → Pod
  (mỗi app cần 1 NodePort riêng, khó nhớ, khó manage)

Sau khi có Ingress:
  Client → NodeIP:NGINX-NodePort → NGINX Ingress Controller
                                        │ đọc Ingress rules
                                        ├── app-a.example.com → Service A
                                        ├── app-b.example.com → Service B
                                        └── example.com/api   → Service C
  (1 NodePort duy nhất cho HTTP, 1 cho HTTPS, route bằng Host header)
```

---

## Bước 1 — Lấy NodePort và IP của node

```bash
# Lấy NodePort
kubectl get svc -n ingress-nginx ingress-nginx-controller
```

Output mẫu:
```
NAME                       TYPE       CLUSTER-IP   PORT(S)
ingress-nginx-controller   NodePort   10.43.x.x    80:31080/TCP,443:31443/TCP
                                                       ↑             ↑
                                                   HTTP port     HTTPS port
```

Ghi lại: HTTP NodePort = `31080`, HTTPS NodePort = `31443` (số của bạn có thể khác).

```bash
# Lấy IP của node
kubectl get nodes -o wide
# Cột INTERNAL-IP, ví dụ: 192.168.1.100
```

---

## Bước 2 — Đảm bảo có Deployment + Service

Ingress chỉ hoạt động khi có Service backend. Nếu chưa có, deploy app mẫu:

```bash
kubectl apply -f - <<'EOF'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: hello
spec:
  replicas: 1
  selector:
    matchLabels:
      app: hello
  template:
    metadata:
      labels:
        app: hello
    spec:
      containers:
      - name: hello
        image: nginxdemos/hello:plain-text
        ports:
        - containerPort: 80
---
apiVersion: v1
kind: Service
metadata:
  name: hello-svc
spec:
  selector:
    app: hello
  ports:
  - port: 80
    targetPort: 80
EOF
```

---

## Bước 3 — Tạo Ingress resource

```yaml
# ingress-hello.yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: hello-ingress
  namespace: default
  # Không cần khai báo ingressClassName vì nginx đã là default class
spec:
  rules:
  - host: hello.example.com       # ← Thay bằng domain thực của bạn
    http:
      paths:
      - path: /
        pathType: Prefix
        backend:
          service:
            name: hello-svc       # ← Tên Service đã tạo ở Bước 2
            port:
              number: 80
```

```bash
kubectl apply -f ingress-hello.yaml

# Kiểm tra đã tạo thành công
kubectl get ingress
kubectl describe ingress hello-ingress
```

---

## Bước 4 — Test

### Môi trường dev/local (không có DNS thật)

Thêm vào `/etc/hosts` trên máy **client** (không phải server K3s):

```bash
# Thêm dòng này vào /etc/hosts
echo "192.168.1.100   hello.example.com" | sudo tee -a /etc/hosts
```

Test:
```bash
# Dùng NodePort (port mà NGINX đang lắng nghe)
curl http://hello.example.com:31080

# Hoặc dùng curl với Host header (không cần sửa /etc/hosts)
curl -H "Host: hello.example.com" http://192.168.1.100:31080
```

### Môi trường production (có DNS thật)

1. Tạo DNS A record: `hello.example.com → 192.168.1.100` (IP server)
2. Nếu muốn dùng port 80/443 tiêu chuẩn thay vì NodePort, xem [FAQ → Dùng port 80/443](12-faq.md#làm-sao-để-dùng-port-80443-tiêu-chuẩn-thay-vì-nodeport)

```bash
curl http://hello.example.com:31080
```

---

## Ví dụ nâng cao

### Nhiều host trên cùng Ingress

```yaml
spec:
  rules:
  - host: app-a.example.com
    http:
      paths:
      - path: /
        pathType: Prefix
        backend:
          service:
            name: service-a
            port:
              number: 80
  - host: app-b.example.com
    http:
      paths:
      - path: /
        pathType: Prefix
        backend:
          service:
            name: service-b
            port:
              number: 80
```

### Path-based routing (1 domain, nhiều service)

```yaml
spec:
  rules:
  - host: example.com
    http:
      paths:
      - path: /api
        pathType: Prefix
        backend:
          service:
            name: api-service
            port:
              number: 8080
      - path: /
        pathType: Prefix
        backend:
          service:
            name: frontend-service
            port:
              number: 3000
```

### TLS/HTTPS với cert-manager

> Yêu cầu cài thêm [cert-manager](https://cert-manager.io). Đây là bước nâng cao.

```yaml
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: secure-ingress
  annotations:
    cert-manager.io/cluster-issuer: "letsencrypt-prod"
spec:
  tls:
  - hosts:
    - app.example.com
    secretName: app-tls-cert         # cert-manager tự tạo secret này
  rules:
  - host: app.example.com
    http:
      paths:
      - path: /
        pathType: Prefix
        backend:
          service:
            name: my-service
            port:
              number: 80
```

### Redirect HTTP → HTTPS

```yaml
metadata:
  annotations:
    nginx.ingress.kubernetes.io/ssl-redirect: "true"
    nginx.ingress.kubernetes.io/force-ssl-redirect: "true"
```

### Rate limiting

```yaml
metadata:
  annotations:
    nginx.ingress.kubernetes.io/limit-rps: "10"         # 10 request/giây/IP
    nginx.ingress.kubernetes.io/limit-connections: "5"   # 5 kết nối đồng thời/IP
```

---

## Debug Ingress

```bash
# Ingress có được nhận diện không?
kubectl get ingress -A
kubectl describe ingress <tên-ingress> -n <namespace>

# NGINX có log lỗi không?
kubectl logs -n ingress-nginx deployment/ingress-nginx-controller --tail=50

# Service backend có tồn tại và có endpoints không?
kubectl get svc <tên-service>
kubectl get endpoints <tên-service>
# Nếu ENDPOINTS = <none> → Pod không running hoặc selector sai

# Test kết nối từ trong cluster
kubectl run curl-test --image=curlimages/curl --rm -it --restart=Never -- \
  curl -H "Host: hello.example.com" http://<cluster-ip-của-ingress-service>
```

---

**Tiếp theo:** [Kết nối Private Container Registry →](09-private-registry.md)
