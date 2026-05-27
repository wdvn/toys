# Sử dụng kubectl cơ bản

`kubectl` là công cụ dòng lệnh để tương tác với Kubernetes cluster. Trang này là cheatsheet nhanh và ví dụ deploy app đầu tiên.

---

## Cheatsheet kubectl

### Xem trạng thái

```bash
# Xem tất cả nodes
kubectl get nodes

# Xem tất cả pods trong mọi namespace
kubectl get pods --all-namespaces
# Viết tắt:
kubectl get pods -A

# Xem pods trong namespace cụ thể
kubectl get pods -n kube-system
kubectl get pods -n ingress-nginx

# Xem chi tiết một pod: IP, node, trạng thái, events
kubectl describe pod <tên-pod> -n <namespace>

# Xem log của pod
kubectl logs <tên-pod> -n <namespace>

# Xem log realtime (follow)
kubectl logs -f <tên-pod> -n <namespace>

# Xem log 100 dòng gần nhất
kubectl logs --tail=100 <tên-pod> -n <namespace>
```

### Triển khai ứng dụng

```bash
# Apply một file YAML (tạo mới hoặc cập nhật)
kubectl apply -f myapp.yaml

# Apply toàn bộ file trong thư mục
kubectl apply -f ./manifests/

# Xóa resource từ file YAML
kubectl delete -f myapp.yaml

# Scale số lượng pod của Deployment
kubectl scale deployment <tên-deployment> --replicas=3 -n <namespace>

# Xem lịch sử rollout
kubectl rollout history deployment/<tên-deployment> -n <namespace>

# Rollback về phiên bản trước
kubectl rollout undo deployment/<tên-deployment> -n <namespace>
```

### Debug

```bash
# Truy cập shell bên trong pod đang chạy
kubectl exec -it <tên-pod> -n <namespace> -- /bin/sh
# Nếu container dùng bash:
kubectl exec -it <tên-pod> -n <namespace> -- /bin/bash

# Port-forward để test nhanh (không qua Ingress)
kubectl port-forward svc/<tên-service> 8080:80 -n <namespace>
# Sau đó mở: curl http://localhost:8080

# Xem events sắp xếp theo thời gian (hữu ích khi debug lỗi deploy)
kubectl get events -n <namespace> --sort-by='.lastTimestamp'

# Copy file từ pod ra ngoài
kubectl cp <namespace>/<tên-pod>:/path/to/file ./local-file
```

### Quản lý namespace

```bash
# Xem danh sách namespace
kubectl get namespaces

# Tạo namespace mới
kubectl create namespace my-app

# Đặt namespace mặc định cho các lệnh tiếp theo
kubectl config set-context --current --namespace=my-app
# Sau đó không cần -n my-app nữa

# Xem namespace hiện tại
kubectl config view --minify | grep namespace
```

### Xem tài nguyên ngắn gọn

```bash
# Xem tất cả resource types
kubectl api-resources

# Xem tất cả resources trong namespace (pods, svc, deploy, ingress...)
kubectl get all -n <namespace>

# Xem chi tiết dạng YAML
kubectl get pod <tên-pod> -n <namespace> -o yaml
kubectl get deployment <tên-deploy> -n <namespace> -o yaml

# Xem chỉ một field cụ thể
kubectl get pod <tên-pod> -n <namespace> -o jsonpath='{.status.podIP}'
```

---

## Deploy ứng dụng đầu tiên

Ví dụ này deploy một web app Nginx đơn giản và kiểm tra bằng `port-forward`.

### Tạo file `hello.yaml`

```bash
cat <<'EOF' > hello.yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: hello
  namespace: default
spec:
  replicas: 2                    # Chạy 2 pods để có redundancy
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
        resources:
          requests:
            cpu: "50m"           # Yêu cầu tối thiểu
            memory: "32Mi"
          limits:
            cpu: "100m"          # Giới hạn tối đa
            memory: "64Mi"
---
apiVersion: v1
kind: Service
metadata:
  name: hello-svc
  namespace: default
spec:
  selector:
    app: hello                   # Phải match với labels của Pod
  ports:
  - port: 80
    targetPort: 80
EOF
```

### Deploy và kiểm tra

```bash
# Deploy
kubectl apply -f hello.yaml

# Chờ pods sẵn sàng
kubectl wait deployment hello --for=condition=Available --timeout=60s

# Kiểm tra trạng thái
kubectl get pods -l app=hello
kubectl get svc hello-svc

# Test bằng port-forward
kubectl port-forward svc/hello-svc 8080:80
```

Mở terminal khác:
```bash
curl http://localhost:8080
# Kết quả: Server address: 10.x.x.x:80 (IP của pod)
```

Nhấn `Ctrl+C` để dừng port-forward.

### Dọn dẹp

```bash
kubectl delete -f hello.yaml
```

---

## Hiểu cấu trúc YAML cơ bản

```yaml
apiVersion: apps/v1          # API group và version
kind: Deployment             # Loại resource
metadata:
  name: my-app               # Tên resource (phải unique trong namespace)
  namespace: default         # Namespace chứa resource
  labels:                    # Labels dùng để select/filter
    app: my-app
    env: production
spec:                        # Đặc tả mong muốn (desired state)
  replicas: 3
  selector:
    matchLabels:
      app: my-app            # Phải khớp với labels của Pod template
  template:                  # Template để tạo Pods
    metadata:
      labels:
        app: my-app
    spec:
      containers:
      - name: app
        image: my-image:v1
        ports:
        - containerPort: 8080
```

---

**Tiếp theo:** [Expose ứng dụng qua Ingress →](08-ingress.md)
