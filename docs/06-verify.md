# Xác minh cài đặt thành công

Chạy lần lượt các lệnh sau sau khi `source ~/.bashrc`. Tất cả đều **không cần sudo**.

---

## Checklist xác minh

### 1. Node ở trạng thái Ready

```bash
kubectl get nodes
```

Kết quả mong đợi:
```
NAME       STATUS   ROLES                  AGE   VERSION
ubuntu-1   Ready    control-plane,master   5m    v1.31.2+k3s1
```

Cột `STATUS` phải là `Ready`. Nếu là `NotReady`, chờ thêm 1–2 phút.

---

### 2. Pods hệ thống đang chạy

```bash
kubectl get pods -n kube-system
```

Kết quả mong đợi (tất cả `Running` hoặc `Completed`):
```
NAME                                     READY   STATUS      RESTARTS
coredns-7b98449c4-xxxxx                  1/1     Running     0
local-path-provisioner-xxx               1/1     Running     0
metrics-server-xxx                       1/1     Running     0
helm-install-traefik-crd-xxx             0/1     Completed   1
helm-install-traefik-xxx                 0/1     Completed   1
```

> `Completed` là bình thường — đây là các Job cài đặt một lần, đã chạy xong.
> `helm-install-traefik` sẽ vẫn xuất hiện nhưng sẽ fail vì Traefik đã bị disable — đây là hành vi bình thường.

---

### 3. NGINX Ingress Controller chạy

```bash
kubectl get pods -n ingress-nginx
```

Kết quả mong đợi:
```
NAME                                        READY   STATUS    RESTARTS
ingress-nginx-controller-57d66b4598-xkp9l   1/1     Running   0
```

---

### 4. NGINX Ingress Service có NodePort

```bash
kubectl get svc -n ingress-nginx
```

Kết quả mong đợi:
```
NAME                       TYPE       CLUSTER-IP    EXTERNAL-IP   PORT(S)
ingress-nginx-controller   NodePort   10.43.x.x     <none>        80:3xxxx/TCP,443:3xxxx/TCP
```

Ghi lại số `NodePort` (cột PORT(S)) — bạn sẽ cần khi tạo Ingress rule.

---

### 5. IngressClass nginx là default

```bash
kubectl get ingressclass
```

Kết quả mong đợi:
```
NAME    CONTROLLER             PARAMETERS   AGE
nginx   k8s.io/ingress-nginx   <none>       3m
```

Có annotation `ingressclass.kubernetes.io/is-default-class: "true"` là đúng.

---

### 6. Giới hạn log container đang áp dụng

```bash
kubectl describe node | grep -A3 "containerLogMaxSize\|containerLogMaxFiles"
```

Kết quả mong đợi:
```
containerLogMaxFiles:  3
containerLogMaxSize:   50Mi
```

---

### 7. kubectl không cần sudo

```bash
# Chạy với user thường (không phải root, không có sudo)
whoami          # in ra tên user, không phải root
kubectl version # phải thành công, không báo permission denied
```

---

## Lệnh tổng hợp — xem nhanh tất cả

```bash
echo "=== Nodes ===" && kubectl get nodes && \
echo "" && echo "=== kube-system pods ===" && kubectl get pods -n kube-system && \
echo "" && echo "=== ingress-nginx pods ===" && kubectl get pods -n ingress-nginx && \
echo "" && echo "=== ingress-nginx services ===" && kubectl get svc -n ingress-nginx && \
echo "" && echo "=== IngressClass ===" && kubectl get ingressclass && \
echo "" && echo "=== Log limits ===" && kubectl describe node | grep -E "containerLog"
```

---

## Cài đặt chưa ổn — làm gì?

| Triệu chứng | Xem tại |
|---|---|
| Node `NotReady` sau 5 phút | [Troubleshooting → Timeout khi chờ K3s](10-troubleshooting.md#timeout-khi-chờ-k3s) |
| `kubectl` báo "connection refused" | [Troubleshooting → connection refused](10-troubleshooting.md#kubectl-báo-lỗi-connection-refused) |
| Pod `ImagePullBackOff` | [Troubleshooting → ImagePullBackOff](10-troubleshooting.md#pod-bị-trạng-thái-imagepullbackoff) |
| NGINX Ingress không forward | [Troubleshooting → NGINX Ingress](10-troubleshooting.md#nginx-ingress-không-forward-traffic-đúng) |

---

**Tiếp theo:** [Sử dụng kubectl cơ bản →](07-kubectl-usage.md)
