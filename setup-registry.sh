#!/usr/bin/env bash
# =============================================================================
# setup-registry.sh — Kết nối K3s với Private Container Registry
# =============================================================================
# Chức năng:
#   1. Cập nhật /etc/rancher/k3s/registries.yaml (containerd level)
#      → Cho phép node kéo image từ private registry, hỗ trợ TLS/insecure
#   2. Tạo Kubernetes imagePullSecret trong các namespace chỉ định
#      → Cho phép Pod dùng secret để pull image trong manifest
#   3. Patch ServiceAccount mặc định (tùy chọn)
#      → Tất cả Pod không khai báo imagePullSecrets vẫn tự dùng được
#   4. Restart K3s để áp dụng cấu hình containerd
#   5. Kiểm tra kết nối bằng crictl pull (nếu có --test-image)
# =============================================================================
set -euo pipefail
IFS=$'\n\t'

# ─────────────────────────────────────────────────────────────────────────────
# Color & Logging
# ─────────────────────────────────────────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

log_info()  { echo -e "${GREEN}[✓ INFO ]${NC}  $*"; }
log_warn()  { echo -e "${YELLOW}[⚠ WARN ]${NC}  $*"; }
log_error() { echo -e "${RED}[✗ ERROR]${NC}  $*" >&2; }
log_step()  {
  echo -e "\n${BOLD}${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
  echo -e "${BOLD}${CYAN}  ▶  $*${NC}"
  echo -e "${BOLD}${BLUE}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
}

# ─────────────────────────────────────────────────────────────────────────────
# Constants
# ─────────────────────────────────────────────────────────────────────────────
K3S_REGISTRIES_FILE="/etc/rancher/k3s/registries.yaml"
K3S_CONFIG_DIR="/etc/rancher/k3s"
K3S_KUBECONFIG="/etc/rancher/k3s/k3s.yaml"
REAL_USER="${SUDO_USER:-${USER}}"

# ─────────────────────────────────────────────────────────────────────────────
# Variables (điền bởi args hoặc interactive prompts)
# ─────────────────────────────────────────────────────────────────────────────
REGISTRY_URL=""
REGISTRY_USERNAME=""
REGISTRY_PASSWORD=""
REGISTRY_ENDPOINT=""
INSECURE_TLS=false
CA_FILE=""
NAMESPACES=()
SECRET_NAME="regcred"
TEST_IMAGE=""
NO_RESTART=false
NO_KUBE_SECRET=false
PATCH_SA=false

# ─────────────────────────────────────────────────────────────────────────────
# Help
# ─────────────────────────────────────────────────────────────────────────────
usage() {
  cat <<EOF

${BOLD}Sử dụng:${NC}  sudo bash setup-registry.sh [TÙY CHỌN]

Cấu hình K3s kết nối đến Private Container Registry.

${BOLD}Tùy chọn bắt buộc:${NC}
  -r, --registry   <URL>    Registry URL (docker.io, ghcr.io, registry.company.com:5000)
  -u, --username   <USER>   Tên đăng nhập registry
  -p, --password   <PASS>   Mật khẩu (không khuyến nghị, dùng --password-stdin)
      --password-stdin       Đọc mật khẩu an toàn từ stdin

${BOLD}Tùy chọn nâng cao:${NC}
  -e, --endpoint   <URL>    Endpoint tùy chỉnh (cho mirror, ví dụ: https://mirror.company.com)
  -n, --namespace  <NS>     Namespace để tạo pull secret (có thể khai báo nhiều lần)
  -s, --secret-name <NAME>  Tên Kubernetes secret (mặc định: regcred)
      --insecure             Bỏ qua kiểm tra TLS (dùng cho self-signed certificate)
      --ca-file    <PATH>    Đường dẫn CA certificate tùy chỉnh
      --patch-sa             Patch ServiceAccount 'default' để tự động dùng secret
      --no-restart           Không restart K3s (cần restart thủ công để áp dụng)
      --no-kube-secret       Chỉ cấu hình containerd, không tạo Kubernetes secret
  -t, --test-image <IMAGE>  Image để kiểm tra kết nối sau khi cấu hình
  -h, --help                 Hiển thị hướng dẫn này

${BOLD}Ví dụ:${NC}
  # Docker Hub — pull private image
  sudo bash setup-registry.sh \\
    -r docker.io -u myuser -p mytoken \\
    -n default -n production

  # GitHub Container Registry (GHCR) — đọc token từ stdin (an toàn)
  echo \$GITHUB_TOKEN | sudo bash setup-registry.sh \\
    -r ghcr.io -u github-username --password-stdin \\
    -n default

  # GitLab Registry
  sudo bash setup-registry.sh \\
    -r registry.gitlab.com -u gitlab-user -p glpat-xxx \\
    -n default

  # Registry nội bộ với self-signed TLS + kiểm tra pull
  sudo bash setup-registry.sh \\
    -r registry.internal:5000 -u admin -p secret \\
    --insecure -n default \\
    -t registry.internal:5000/hello-world:latest

  # Registry nội bộ với CA certificate tùy chỉnh
  sudo bash setup-registry.sh \\
    -r registry.company.com -u user -p pass \\
    --ca-file /path/to/ca.crt \\
    -n default -n staging --patch-sa

  # Chỉ cập nhật containerd config, không tạo Kubernetes secret
  sudo bash setup-registry.sh \\
    -r registry.internal -u admin -p pass \\
    --no-kube-secret --insecure

EOF
  exit 0
}

# ─────────────────────────────────────────────────────────────────────────────
# Parse arguments
# ─────────────────────────────────────────────────────────────────────────────
parse_args() {
  # Không có args + không phải piped stdin → chạy interactive
  if [[ $# -eq 0 ]]; then
    return 0
  fi

  while [[ $# -gt 0 ]]; do
    case "$1" in
      -r|--registry)        REGISTRY_URL="$2";            shift 2 ;;
      -u|--username)        REGISTRY_USERNAME="$2";       shift 2 ;;
      -p|--password)        REGISTRY_PASSWORD="$2";       shift 2 ;;
         --password-stdin)  REGISTRY_PASSWORD="$(cat -)"; shift   ;;
      -e|--endpoint)        REGISTRY_ENDPOINT="$2";       shift 2 ;;
      -n|--namespace)       NAMESPACES+=("$2");            shift 2 ;;
      -s|--secret-name)     SECRET_NAME="$2";              shift 2 ;;
         --insecure)        INSECURE_TLS=true;              shift   ;;
         --ca-file)         CA_FILE="$2";                  shift 2 ;;
         --patch-sa)        PATCH_SA=true;                  shift   ;;
         --no-restart)      NO_RESTART=true;                shift   ;;
         --no-kube-secret)  NO_KUBE_SECRET=true;            shift   ;;
      -t|--test-image)      TEST_IMAGE="$2";               shift 2 ;;
      -h|--help)            usage ;;
      *) log_error "Tham số không hợp lệ: $1"; echo ""; usage ;;
    esac
  done
}

# ─────────────────────────────────────────────────────────────────────────────
# Interactive prompts (khi thiếu thông tin bắt buộc)
# ─────────────────────────────────────────────────────────────────────────────
prompt_interactive() {
  log_step "Nhập thông tin Registry (chế độ tương tác)"

  if [[ -z "$REGISTRY_URL" ]]; then
    echo ""
    echo -e "${BOLD}Chọn loại registry:${NC}"
    echo "  [1] docker.io              — Docker Hub"
    echo "  [2] ghcr.io                — GitHub Container Registry"
    echo "  [3] registry.gitlab.com    — GitLab Container Registry"
    echo "  [4] <URL tùy chỉnh>        — Registry nội bộ / self-hosted"
    echo ""
    read -r -p "Lựa chọn [1-4] hoặc nhập URL trực tiếp: " choice
    case "$choice" in
      1) REGISTRY_URL="docker.io" ;;
      2) REGISTRY_URL="ghcr.io" ;;
      3) REGISTRY_URL="registry.gitlab.com" ;;
      *)
        if [[ "$choice" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+ ]] || [[ "$choice" =~ \. ]] || [[ "$choice" =~ : ]]; then
          REGISTRY_URL="$choice"
        else
          log_error "URL không hợp lệ: $choice"
          exit 1
        fi
        ;;
    esac
  fi

  # Normalize URL: bỏ scheme prefix nếu có
  REGISTRY_URL="${REGISTRY_URL#https://}"
  REGISTRY_URL="${REGISTRY_URL#http://}"
  REGISTRY_URL="${REGISTRY_URL%/}"

  echo -e "  Registry: ${BOLD}${REGISTRY_URL}${NC}"
  echo ""

  if [[ -z "$REGISTRY_USERNAME" ]]; then
    read -r -p "Username: " REGISTRY_USERNAME
  fi

  if [[ -z "$REGISTRY_PASSWORD" ]]; then
    read -r -s -p "Password (ẩn khi nhập): " REGISTRY_PASSWORD
    echo ""
  fi

  if [[ "${INSECURE_TLS}" == false && -z "$CA_FILE" ]]; then
    echo ""
    read -r -p "Registry dùng self-signed TLS? [y/N]: " tls_choice
    if [[ "$tls_choice" =~ ^[Yy]$ ]]; then
      echo "  [1] Bỏ qua xác thực TLS (--insecure)"
      echo "  [2] Cung cấp CA certificate file"
      read -r -p "Lựa chọn [1/2]: " tls_opt
      if [[ "$tls_opt" == "1" ]]; then
        INSECURE_TLS=true
      elif [[ "$tls_opt" == "2" ]]; then
        read -r -p "Đường dẫn CA file: " CA_FILE
      fi
    fi
  fi

  if [[ ${#NAMESPACES[@]} -eq 0 ]] && [[ "$NO_KUBE_SECRET" == false ]]; then
    echo ""
    echo -e "${CYAN}Namespace để tạo imagePullSecret?${NC}"
    echo "(Nhập nhiều namespace cách nhau bởi dấu cách, mặc định: default)"
    read -r -p "Namespaces: " ns_input
    if [[ -n "$ns_input" ]]; then
      IFS=' ' read -ra NAMESPACES <<< "$ns_input"
    else
      NAMESPACES=("default")
    fi
  fi
}

# ─────────────────────────────────────────────────────────────────────────────
# Checks
# ─────────────────────────────────────────────────────────────────────────────
check_root() {
  log_step "Kiểm tra môi trường"
  if [[ "${EUID}" -ne 0 ]]; then
    log_error "Phải chạy với quyền root: sudo bash $0"
    exit 1
  fi
  log_info "Quyền root: OK"
}

check_k3s() {
  if ! command -v k3s &>/dev/null; then
    log_error "K3s chưa cài đặt. Hãy chạy setup-k3s.sh trước."
    exit 1
  fi
  if ! systemctl is-active --quiet k3s 2>/dev/null; then
    log_error "k3s.service không chạy. Khởi động: sudo systemctl start k3s"
    exit 1
  fi
  log_info "K3s: $(k3s --version 2>/dev/null | awk 'NR==1{print $3}') — Active"
}

validate_inputs() {
  [[ -z "$REGISTRY_URL" ]]      && { log_error "Thiếu --registry";  exit 1; }
  [[ -z "$REGISTRY_USERNAME" ]] && { log_error "Thiếu --username";  exit 1; }
  [[ -z "$REGISTRY_PASSWORD" ]] && { log_error "Thiếu --password";  exit 1; }

  # Normalize URL một lần nữa sau prompts
  REGISTRY_URL="${REGISTRY_URL#https://}"
  REGISTRY_URL="${REGISTRY_URL#http://}"
  REGISTRY_URL="${REGISTRY_URL%/}"

  if [[ -n "$CA_FILE" && ! -f "$CA_FILE" ]]; then
    log_error "CA file không tồn tại: ${CA_FILE}"
    exit 1
  fi

  if [[ ${#NAMESPACES[@]} -eq 0 ]] && [[ "$NO_KUBE_SECRET" == false ]]; then
    NAMESPACES=("default")
  fi

  local masked_pw
  masked_pw="$(printf '%s' "${REGISTRY_PASSWORD}" | sed 's/./*/g')"

  log_info "Registry URL  : ${REGISTRY_URL}"
  log_info "Username      : ${REGISTRY_USERNAME}"
  log_info "Password      : ${masked_pw}"
  log_info "Insecure TLS  : ${INSECURE_TLS}"
  [[ -n "$CA_FILE" ]] && log_info "CA file       : ${CA_FILE}"
  [[ "$NO_KUBE_SECRET" == false ]] && log_info "Namespaces    : ${NAMESPACES[*]:-—}"
  log_info "Secret name   : ${SECRET_NAME}"
  log_info "Patch SA      : ${PATCH_SA}"
}

# ─────────────────────────────────────────────────────────────────────────────
# Ensure python3-yaml
# ─────────────────────────────────────────────────────────────────────────────
ensure_python_yaml() {
  if ! python3 -c "import yaml" 2>/dev/null; then
    log_warn "python3-yaml chưa cài. Đang cài..."
    apt-get install -y -qq python3-yaml
  fi
}

# ─────────────────────────────────────────────────────────────────────────────
# Bước 1: Cập nhật /etc/rancher/k3s/registries.yaml
#
# File này được K3s đọc khi khởi động để cấu hình containerd.
# Hỗ trợ merge với các registry đã cấu hình trước — không xóa config cũ.
# ─────────────────────────────────────────────────────────────────────────────
update_registries_yaml() {
  log_step "Bước 1/5 — Cập nhật ${K3S_REGISTRIES_FILE}"

  ensure_python_yaml
  mkdir -p "${K3S_CONFIG_DIR}"

  # Backup file hiện tại
  if [[ -f "$K3S_REGISTRIES_FILE" ]]; then
    local bak="${K3S_REGISTRIES_FILE}.bak.$(date +%s)"
    cp "$K3S_REGISTRIES_FILE" "$bak"
    log_info "Backup: ${bak}"
  fi

  # Copy CA cert vào thư mục K3s để containerd có thể đọc
  local ca_dest=""
  if [[ -n "$CA_FILE" ]]; then
    ca_dest="${K3S_CONFIG_DIR}/$(basename "$CA_FILE")"
    cp "$CA_FILE" "$ca_dest"
    chmod 644 "$ca_dest"
    log_info "CA cert: ${CA_FILE} → ${ca_dest}"
  fi

  # Dùng Python để merge YAML — tránh lỗi parse thủ công
  # Password truyền qua env var, không xuất hiện trong process list (ps aux)
  REG_URL="$REGISTRY_URL" \
  REG_USER="$REGISTRY_USERNAME" \
  REG_PASS="$REGISTRY_PASSWORD" \
  REG_ENDPOINT="$REGISTRY_ENDPOINT" \
  REG_INSECURE="$INSECURE_TLS" \
  REG_CA_FILE="$ca_dest" \
  REG_CONFIG_FILE="$K3S_REGISTRIES_FILE" \
  python3 <<'PYTHON'
import yaml, os, sys

config_file = os.environ['REG_CONFIG_FILE']
registry    = os.environ['REG_URL']
username    = os.environ['REG_USER']
password    = os.environ['REG_PASS']
endpoint    = os.environ.get('REG_ENDPOINT', '').strip()
insecure    = os.environ.get('REG_INSECURE', 'false').lower() == 'true'
ca_file     = os.environ.get('REG_CA_FILE', '').strip()

# Load config hiện tại hoặc tạo mới
config = {}
if os.path.exists(config_file):
    with open(config_file, 'r') as f:
        loaded = yaml.safe_load(f)
        if loaded and isinstance(loaded, dict):
            config = loaded

config.setdefault('mirrors', {})
config.setdefault('configs', {})

# ── Tính toán endpoint ──────────────────────────────────────────────────────
# Docker Hub: containerd cần endpoint registry-1.docker.io, không phải docker.io
SPECIAL_ENDPOINTS = {
    'docker.io': 'https://registry-1.docker.io',
}

if endpoint:
    final_endpoint = endpoint
elif registry in SPECIAL_ENDPOINTS:
    final_endpoint = SPECIAL_ENDPOINTS[registry]
else:
    host = registry.split('/')[0]
    # localhost hoặc IP:port → dùng HTTP (thường là dev registry không có TLS)
    is_local = (
        'localhost' in host
        or '127.0.0.1' in host
        or (host.count('.') == 0 and ':' in host)   # bare hostname:port
    )
    final_endpoint = f"http://{registry}" if is_local else f"https://{registry}"

# ── mirrors section ─────────────────────────────────────────────────────────
config['mirrors'][registry] = {'endpoint': [final_endpoint]}

# ── configs section ─────────────────────────────────────────────────────────
reg_cfg = {}

if username and password:
    reg_cfg['auth'] = {'username': username, 'password': password}

tls_cfg = {}
if insecure:
    tls_cfg['insecure_skip_verify'] = True
if ca_file:
    tls_cfg['ca_file'] = ca_file
if tls_cfg:
    reg_cfg['tls'] = tls_cfg

config['configs'][registry] = reg_cfg

with open(config_file, 'w') as f:
    yaml.dump(config, f, default_flow_style=False, allow_unicode=True)

print(f"  ✓ mirrors[{registry}].endpoint = {final_endpoint}")
print(f"  ✓ configs[{registry}].auth     = username=*** password=***")
if tls_cfg:
    print(f"  ✓ configs[{registry}].tls      = {tls_cfg}")
PYTHON

  chmod 600 "$K3S_REGISTRIES_FILE"
  log_info "Đã ghi ${K3S_REGISTRIES_FILE} (mode 600)"

  # Hiển thị nội dung file nhưng che password
  echo ""
  echo -e "${CYAN}  Nội dung ${K3S_REGISTRIES_FILE} (password đã ẩn):${NC}"
  python3 - "$K3S_REGISTRIES_FILE" <<'PYTHON'
import yaml, sys, re
path = sys.argv[1]
with open(path) as f:
    content = f.read()
# Che password trong output
masked = re.sub(
    r"(password:\s+)['\"]?[^\s'\"\n]+['\"]?",
    r"\1'***HIDDEN***'",
    content
)
# Indent để phân biệt với log messages
for line in masked.splitlines():
    print(f"    {line}")
PYTHON
  echo ""
}

# ─────────────────────────────────────────────────────────────────────────────
# Bước 2: Tạo Kubernetes docker-registry Secret
#
# Mục đích: Pod có thể khai báo imagePullSecrets trong spec để pull image.
# Lưu ý: Khác với registries.yaml (node-level), secret này là namespace-level.
# ─────────────────────────────────────────────────────────────────────────────
create_pull_secrets() {
  log_step "Bước 2/5 — Tạo Kubernetes imagePullSecret"
  export KUBECONFIG="$K3S_KUBECONFIG"

  if [[ "$NO_KUBE_SECRET" == true ]]; then
    log_warn "Bỏ qua (--no-kube-secret). Chỉ cấu hình ở tầng containerd."
    return 0
  fi

  for ns in "${NAMESPACES[@]}"; do
    # Tạo namespace nếu chưa có
    if ! kubectl get namespace "$ns" &>/dev/null 2>&1; then
      kubectl create namespace "$ns"
      log_info "  Đã tạo namespace: ${ns}"
    fi

    # Idempotent: xóa secret cũ trùng tên trước khi tạo mới
    if kubectl get secret "$SECRET_NAME" -n "$ns" &>/dev/null 2>&1; then
      kubectl delete secret "$SECRET_NAME" -n "$ns" --ignore-not-found=true
      log_warn "  Xóa secret cũ '${SECRET_NAME}' trong namespace '${ns}'"
    fi

    kubectl create secret docker-registry "$SECRET_NAME" \
      --docker-server="${REGISTRY_URL}" \
      --docker-username="${REGISTRY_USERNAME}" \
      --docker-password="${REGISTRY_PASSWORD}" \
      --namespace="${ns}"

    log_info "  ✓ Secret '${SECRET_NAME}' → namespace '${ns}'"
  done
}

# ─────────────────────────────────────────────────────────────────────────────
# Bước 3: Patch ServiceAccount default (tùy chọn)
#
# Khi patch ServiceAccount, mọi Pod trong namespace tự động dùng secret
# mà KHÔNG cần khai báo imagePullSecrets trong từng Deployment/Pod.
# ─────────────────────────────────────────────────────────────────────────────
patch_service_accounts() {
  log_step "Bước 3/5 — Patch ServiceAccount"
  export KUBECONFIG="$K3S_KUBECONFIG"

  if [[ "$PATCH_SA" == false ]]; then
    log_warn "Bỏ qua patch ServiceAccount (chưa có --patch-sa)."
    log_info "Mẹo: Thêm --patch-sa để mọi Pod tự động dùng secret."
    return 0
  fi

  if [[ "$NO_KUBE_SECRET" == true ]]; then
    log_warn "Bỏ qua (--no-kube-secret được chỉ định)."
    return 0
  fi

  for ns in "${NAMESPACES[@]}"; do
    # Kiểm tra xem secret đã có trong imagePullSecrets của SA chưa
    local current_secrets
    current_secrets=$(kubectl get sa default -n "$ns" \
      -o jsonpath='{.imagePullSecrets[*].name}' 2>/dev/null || echo "")

    if echo "$current_secrets" | grep -qw "$SECRET_NAME" 2>/dev/null; then
      log_info "  ServiceAccount 'default' (${ns}) đã có '${SECRET_NAME}'. Bỏ qua."
      continue
    fi

    # Merge imagePullSecrets — không xóa các secret đã có trước
    kubectl patch serviceaccount default \
      -n "$ns" \
      --type=json \
      -p="[{\"op\":\"add\",\"path\":\"/imagePullSecrets/-\",\"value\":{\"name\":\"${SECRET_NAME}\"}}]" \
      2>/dev/null || \
    kubectl patch serviceaccount default \
      -n "$ns" \
      -p "{\"imagePullSecrets\":[{\"name\":\"${SECRET_NAME}\"}]}"

    log_info "  ✓ Patched SA 'default' (${ns}) → imagePullSecrets: [${SECRET_NAME}]"
  done
}

# ─────────────────────────────────────────────────────────────────────────────
# Bước 4: Restart K3s
#
# Bắt buộc để K3s tái tạo cấu hình containerd từ registries.yaml mới.
# Chỉ bỏ qua khi --no-restart được chỉ định (cần restart thủ công sau đó).
# ─────────────────────────────────────────────────────────────────────────────
restart_k3s() {
  log_step "Bước 4/5 — Restart K3s để áp dụng cấu hình registry"

  if [[ "$NO_RESTART" == true ]]; then
    log_warn "Bỏ qua restart (--no-restart)."
    log_warn "Cấu hình containerd chưa có hiệu lực! Chạy thủ công:"
    log_warn "  sudo systemctl restart k3s"
    return 0
  fi

  log_info "Đang restart k3s.service..."
  systemctl restart k3s

  log_info "Chờ K3s API server phản hồi trở lại..."
  local elapsed=0
  until KUBECONFIG="$K3S_KUBECONFIG" kubectl get nodes &>/dev/null 2>&1; do
    if [[ $elapsed -ge 120 ]]; then
      log_error "Timeout 120s. Kiểm tra: journalctl -u k3s --no-pager -n 50"
      exit 1
    fi
    printf '.'
    sleep 3
    elapsed=$((elapsed + 3))
  done
  echo ""

  KUBECONFIG="$K3S_KUBECONFIG" kubectl wait node \
    --all --for=condition=Ready --timeout=90s

  log_info "K3s restart thành công."
}

# ─────────────────────────────────────────────────────────────────────────────
# Bước 5: Kiểm tra kết nối bằng crictl pull
#
# crictl là CLI của containerd — dùng để kiểm tra ở tầng node,
# độc lập với Kubernetes, phản ánh chính xác cấu hình registries.yaml.
# ─────────────────────────────────────────────────────────────────────────────
test_registry_connection() {
  log_step "Bước 5/5 — Kiểm tra kết nối registry"

  if [[ -z "$TEST_IMAGE" ]]; then
    log_info "Không có --test-image. Bỏ qua kiểm tra pull."
    log_info "Để kiểm tra: sudo crictl pull ${REGISTRY_URL}/<image>:<tag>"
    return 0
  fi

  log_info "Pull test image: ${TEST_IMAGE}"
  log_info "Dùng crictl (containerd CLI, tương đương docker pull nhưng trực tiếp)..."

  if crictl pull "${TEST_IMAGE}" 2>&1; then
    log_info "✓ Pull thành công: ${TEST_IMAGE}"
    log_info "Dọn dẹp test image khỏi node..."
    crictl rmi "${TEST_IMAGE}" 2>/dev/null || true
    log_info "✓ Đã xóa test image."
  else
    log_error "Pull thất bại: ${TEST_IMAGE}"
    log_error "Kiểm tra lại:"
    log_error "  1. Username/password có đúng không?"
    log_error "  2. Image name có tồn tại trên registry không?"
    log_error "  3. Registry có reachable từ server không? (curl -v https://${REGISTRY_URL}/v2/)"
    log_error "  4. Nếu TLS lỗi: thêm --insecure hoặc --ca-file"
    return 1
  fi
}

# ─────────────────────────────────────────────────────────────────────────────
# Summary
# ─────────────────────────────────────────────────────────────────────────────
print_summary() {
  export KUBECONFIG="$K3S_KUBECONFIG"

  echo ""
  if [[ "$NO_KUBE_SECRET" == false ]] && [[ ${#NAMESPACES[@]} -gt 0 ]]; then
    echo -e "${BOLD}${CYAN}┌─ Kubernetes Secrets đã tạo ───────────────────────┐${NC}"
    for ns in "${NAMESPACES[@]}"; do
      kubectl get secret "$SECRET_NAME" -n "$ns" \
        -o custom-columns='  NAMESPACE:.metadata.namespace,NAME:.metadata.name,TYPE:.type' \
        2>/dev/null || true
    done
    echo ""
  fi

  echo -e "${BOLD}${GREEN}╔═══════════════════════════════════════════════════╗${NC}"
  echo -e "${BOLD}${GREEN}║      ✓  CẤU HÌNH REGISTRY HOÀN TẤT               ║${NC}"
  echo -e "${BOLD}${GREEN}╚═══════════════════════════════════════════════════╝${NC}"
  echo ""
  echo -e "  ${BOLD}Registry      :${NC}  ${REGISTRY_URL}"
  echo -e "  ${BOLD}Secret        :${NC}  ${SECRET_NAME}"
  echo -e "  ${BOLD}Namespaces    :${NC}  ${NAMESPACES[*]:-—}"
  echo -e "  ${BOLD}Insecure TLS  :${NC}  ${INSECURE_TLS}"
  echo -e "  ${BOLD}Config file   :${NC}  ${K3S_REGISTRIES_FILE}"
  echo ""

  if [[ "$NO_KUBE_SECRET" == false ]]; then
    echo -e "  ${BOLD}${CYAN}Cách 1 — Khai báo imagePullSecrets trong Deployment:${NC}"
    cat <<EOF

    spec:
      imagePullSecrets:
        - name: ${SECRET_NAME}        # ← thêm dòng này
      containers:
        - name: app
          image: ${REGISTRY_URL}/your-image:tag

EOF
  fi

  if [[ "$PATCH_SA" == true ]]; then
    echo -e "  ${BOLD}${CYAN}Cách 2 — ServiceAccount đã được patch:${NC}"
    echo -e "  Mọi Pod trong namespace ${NAMESPACES[*]} tự pull được mà không cần khai báo thêm."
    echo ""
  else
    echo -e "  ${BOLD}${CYAN}Cách 2 — Patch ServiceAccount (tự động cho mọi Pod):${NC}"
    for ns in "${NAMESPACES[@]:-default}"; do
      echo -e "  ${CYAN}kubectl patch sa default -n ${ns} -p '{\"imagePullSecrets\":[{\"name\":\"${SECRET_NAME}\"}]}'${NC}"
    done
    echo ""
  fi

  echo -e "  ${BOLD}${CYAN}Kiểm tra manual bằng crictl:${NC}"
  echo -e "  ${CYAN}sudo crictl pull ${REGISTRY_URL}/<image>:<tag>${NC}"
  echo ""
  echo -e "  ${BOLD}${CYAN}Kiểm tra registry từ trong cluster:${NC}"
  echo -e "  ${CYAN}kubectl run test --image=${REGISTRY_URL}/<image>:<tag> --restart=Never${NC}"
  echo -e "  ${CYAN}kubectl get pod test${NC}"
  echo -e "  ${CYAN}kubectl delete pod test${NC}"
  echo ""
}

# ─────────────────────────────────────────────────────────────────────────────
# MAIN
# ─────────────────────────────────────────────────────────────────────────────
main() {
  echo ""
  echo -e "${BOLD}${BLUE}╔═══════════════════════════════════════════════════╗${NC}"
  echo -e "${BOLD}${BLUE}║   K3s Private Registry Configuration v1.0         ║${NC}"
  echo -e "${BOLD}${BLUE}║   registries.yaml + imagePullSecret + SA patch     ║${NC}"
  echo -e "${BOLD}${BLUE}╚═══════════════════════════════════════════════════╝${NC}"
  echo ""

  check_root
  parse_args "$@"

  # Nếu thiếu thông tin bắt buộc → hỏi interactive
  if [[ -z "$REGISTRY_URL" || -z "$REGISTRY_USERNAME" || -z "$REGISTRY_PASSWORD" ]]; then
    prompt_interactive
  fi

  check_k3s
  validate_inputs
  update_registries_yaml
  create_pull_secrets
  patch_service_accounts
  restart_k3s
  test_registry_connection
  print_summary
}

main "$@"
