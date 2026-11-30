#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

G='\033[0;32m'; Y='\033[1;33m'; R='\033[0;31m'; C='\033[0;36m'; N='\033[0m'
info()  { echo -e "${C}──$*──${N}"; }
ok()    { echo -e "${G}✓${N} $*"; }
warn()  { echo -e "${Y}⚠${N} $*"; }
err()   { echo -e "${R}✗${N} $*"; }

RAW="https://raw.githubusercontent.com/Nodewebzsz/oci-pool/master/deploy"
COMPOSE_PULL="docker-compose.pull.yml"
ENV_EXAMPLE=".env.example"
UNINSTALL="uninstall.sh"
RESET_PW="reset-password.sh"

gen_random_alnum() {
  local len="${1:-16}"
  local out=""
  if [ -r /dev/urandom ]; then
    out="$(LC_ALL=C tr -dc 'A-Za-z0-9' < /dev/urandom 2>/dev/null | dd bs=1 count="$len" 2>/dev/null || true)"
  fi
  if [ "${#out}" -lt "$len" ] && command -v openssl >/dev/null 2>&1; then
    out="$(openssl rand -hex "$(( (len + 1) / 2 ))" 2>/dev/null | dd bs=1 count="$len" 2>/dev/null || true)"
  fi
  printf '%s' "$out"
}

find_port_pids() {
  local p="$1"
  if command -v lsof >/dev/null 2>&1; then
    lsof -nP -tiTCP:"$p" -sTCP:LISTEN 2>/dev/null | sort -u || true
  elif command -v ss >/dev/null 2>&1; then
    ss -ltnp "sport = :$p" 2>/dev/null | sed -n 's/.*pid=\([0-9][0-9]*\).*/\1/p' | sort -u
  elif command -v fuser >/dev/null 2>&1; then
    fuser "${p}/tcp" 2>/dev/null | tr -s ' ' '\n' | grep -E '^[0-9]+$' | sort -u || true
  fi
}

container_running() {
  local cname="$1"
  docker ps --format '{{.Names}}' 2>/dev/null | grep -qx "$cname"
}

check_port_conflict() {
  local port="$1"
  local expected_container="$2"
  if container_running "$expected_container"; then
    return 0
  fi
  local pids; pids="$(find_port_pids "$port" || true)"
  if [ -n "$pids" ]; then
    err "端口 $port 已被宿主机其他进程占用（pid: $(echo "$pids" | tr '\n' ' ')），无法启动容器 $expected_container。"
    warn "若此前使用裸机脚本部署，请先停止（./oci-pool.sh stop），或通过 ss -ltnp | grep :$port 排查后重试。"
    exit 1
  fi
}

run_cmd() {
  if [ "$(id -u)" -eq 0 ]; then
    "$@"
  elif command -v sudo >/dev/null 2>&1; then
    sudo "$@"
  else
    err "自动安装依赖需要 root 权限，但未检测到 sudo 命令"
    exit 1
  fi
}

ensure_docker() {
  # 若 Docker 与 Docker Compose v2 均已就绪，直接通过
  if command -v docker >/dev/null 2>&1 && docker compose version >/dev/null 2>&1; then
    # 若后台服务未运行，尝试拉起
    if ! docker info >/dev/null 2>&1; then
      warn "Docker 服务未运行，尝试启动..."
      run_cmd systemctl start docker >/dev/null 2>&1 || run_cmd service docker start >/dev/null 2>&1 || true
    fi
    ok "Docker 及 Docker Compose v2 OK"
    return
  fi

  # macOS 环境提示
  if [ "$(uname -s)" = "Darwin" ]; then
    command -v docker >/dev/null 2>&1 || { err "macOS 环境请先安装并启动 Docker Desktop（可运行: brew install --cask docker）"; exit 1; }
    docker compose version >/dev/null 2>&1 || { err "macOS 环境请确保 Docker Desktop 运行中并开启了 Compose 支持"; exit 1; }
    ok "Docker OK"
    return
  fi

  # 检查并安装 curl（用于拉取安装脚本）
  if ! command -v curl >/dev/null 2>&1; then
    warn "未检测到 curl，正在自动安装..."
    if command -v apt-get >/dev/null 2>&1; then
      run_cmd apt-get update -y && run_cmd apt-get install -y curl
    elif command -v dnf >/dev/null 2>&1; then
      run_cmd dnf install -y curl
    elif command -v yum >/dev/null 2>&1; then
      run_cmd yum install -y curl
    elif command -v apk >/dev/null 2>&1; then
      run_cmd apk add curl
    else
      err "缺少 curl 且未能识别包管理器，请先手动安装 curl"
      exit 1
    fi
    ok "curl 已就绪"
  fi

  # 自动安装 Docker 引擎（官方通用脚本默认包含 docker-compose-plugin）
  if ! command -v docker >/dev/null 2>&1; then
    warn "未检测到 Docker，正在通过 Docker 官方脚本自动安装 Docker & Docker Compose v2..."
    curl -fsSL https://get.docker.com | run_cmd sh
    run_cmd systemctl enable --now docker >/dev/null 2>&1 || run_cmd service docker start >/dev/null 2>&1 || true
  fi

  # 确保 Docker 守护进程处于运行状态
  if ! docker info >/dev/null 2>&1; then
    warn "启动 Docker 服务..."
    run_cmd systemctl start docker >/dev/null 2>&1 || run_cmd service docker start >/dev/null 2>&1 || true
  fi

  # 若已有 Docker 但缺失 Docker Compose v2 插件，进行增量补齐
  if ! docker compose version >/dev/null 2>&1; then
    warn "检测到 Docker 已安装但缺少 Docker Compose v2，正在自动安装插件..."
    INSTALLED_PLUGIN=false
    if command -v apt-get >/dev/null 2>&1; then
      run_cmd apt-get update -y >/dev/null 2>&1 || true
      run_cmd apt-get install -y docker-compose-plugin >/dev/null 2>&1 && INSTALLED_PLUGIN=true || true
    elif command -v dnf >/dev/null 2>&1; then
      run_cmd dnf install -y docker-compose-plugin >/dev/null 2>&1 && INSTALLED_PLUGIN=true || true
    elif command -v yum >/dev/null 2>&1; then
      run_cmd yum install -y docker-compose-plugin >/dev/null 2>&1 && INSTALLED_PLUGIN=true || true
    fi

    # 若包管理器未成功安装，下载官方 release standalone binary 到 docker cli-plugins
    if [ "$INSTALLED_PLUGIN" = false ] || ! docker compose version >/dev/null 2>&1; then
      ARCH="$(uname -m)"
      case "$ARCH" in
        x86_64)          CLI_ARCH="x86_64" ;;
        aarch64|arm64)   CLI_ARCH="aarch64" ;;
        armv7l)          CLI_ARCH="armv7" ;;
        *) err "不支持自动补齐 Docker Compose 的系统架构: $ARCH，请手动安装"; exit 1 ;;
      esac
      warn "通过 GitHub Release 官方二进制补齐 Compose 插件 (${CLI_ARCH})..."
      PLUGIN_DIR="/usr/local/lib/docker/cli-plugins"
      run_cmd mkdir -p "$PLUGIN_DIR"
      run_cmd curl -SL --fail "https://github.com/docker/compose/releases/latest/download/docker-compose-linux-${CLI_ARCH}" -o "${PLUGIN_DIR}/docker-compose"
      run_cmd chmod +x "${PLUGIN_DIR}/docker-compose"
    fi
  fi

  # 最终健康验证
  command -v docker >/dev/null 2>&1 || { err "Docker 安装失败，请检查系统网络或手动安装后重试"; exit 1; }
  docker compose version >/dev/null 2>&1 || { err "Docker Compose v2 未就绪，请手动检查"; exit 1; }
  ok "Docker 及 Docker Compose v2 安装并启动成功"
}

info "OCI Pool Manager · Docker installer"
ensure_docker

# 脚本被单独下载到空目录时，自动补齐 compose / env 模板
if [ ! -f "$COMPOSE_PULL" ]; then
  warn "下载 $COMPOSE_PULL ..."
  command -v curl >/dev/null 2>&1 || { err "缺少 curl"; exit 1; }
  curl -L --fail -sS -o "$COMPOSE_PULL" "$RAW/$COMPOSE_PULL"
  ok "已下载 $COMPOSE_PULL"
fi

# 若不存在常规 docker-compose.yml（如 VPS 一键安装目录），自动创建指向 pull 配置的软链接，方便直接使用原生 docker compose 命令
if [ -L "docker-compose.yml" ] || [ ! -f "docker-compose.yml" ]; then
  ln -sf "$COMPOSE_PULL" docker-compose.yml
  ok "已配置 docker-compose.yml 软链接（支持直接使用 docker compose ps/logs/down 原生命令）"
fi
if [ ! -f "$ENV_EXAMPLE" ]; then
  curl -L --fail -sS -o "$ENV_EXAMPLE" "$RAW/$ENV_EXAMPLE" 2>/dev/null || true
fi
if [ ! -f "$UNINSTALL" ]; then
  curl -L --fail -sS -o "$UNINSTALL" "$RAW/$UNINSTALL" 2>/dev/null && chmod +x "$UNINSTALL" || true
fi
if [ ! -f "$RESET_PW" ]; then
  curl -L --fail -sS -o "$RESET_PW" "$RAW/$RESET_PW" 2>/dev/null && chmod +x "$RESET_PW" || true
fi

HAD_EXISTING_DB=0
[ -f "./data/vps_db.mv.db" ] && HAD_EXISTING_DB=1

# 首次安装自动生成 .env（默认值即可运行；已有 .env 则绝不动用户配置）
if [ ! -f .env ] && [ -f "$ENV_EXAMPLE" ]; then
  (umask 077; cp "$ENV_EXAMPLE" .env)
  # 若为全新部署（不存在已有数据库），自动生成 24 位高强度字母数字密码，保护 H2 数据库
  if [ ! -f "./data/vps_db.mv.db" ]; then
    RAND_PASS="$(gen_random_alnum 24)"
    if [ -n "$RAND_PASS" ]; then
      sed -i.bak "s|^DB_PASSWORD=.*|DB_PASSWORD=${RAND_PASS}|" .env 2>/dev/null && rm -f .env.bak || true
      ok "已自动生成 24 位 H2 连接密码并存入 .env"
    fi
    # 自动生成 16 位高强度初始管理员密码，杜绝公网抢注
    ADMIN_PASS="$(gen_random_alnum 16)"
    if [ -n "$ADMIN_PASS" ]; then
      sed -i.bak "s|^ADMIN_PASSWORD=.*|ADMIN_PASSWORD=${ADMIN_PASS}|" .env 2>/dev/null && rm -f .env.bak || true
      ok "已自动生成初始管理员随机密码并存入 .env（0 秒公网抢注窗口）"
    fi
  else
    warn "检测到已有数据库 ./data/vps_db.mv.db 但缺少 .env：请在 .env 中恢复原有 DB_PASSWORD 后再启动"
  fi
  warn "已从模板生成 .env（如需修改 OCI_PORT/OCI_WEB_PORT 等配置，可编辑 .env 后重跑本脚本）"
fi

# 读取 .env 里的 OCI_WEB_PORT，供健康检查使用（web 反代为统一入口）
if [ -f .env ]; then set -a; . ./.env; set +a; fi

WEB_HEALTH_HOST="${OCI_WEB_PORT_BIND:-127.0.0.1}"
case "$WEB_HEALTH_HOST" in
  0.0.0.0) WEB_HEALTH_HOST=127.0.0.1 ;;
  ::|'[::]') WEB_HEALTH_HOST='[::1]' ;;
  '['*']') ;;
  *:*) WEB_HEALTH_HOST="[$WEB_HEALTH_HOST]" ;;
esac
WEB_LOCAL_URL="http://$WEB_HEALTH_HOST:${OCI_WEB_PORT:-9857}"

check_port_conflict "${OCI_PORT:-9856}" "oci-pool-modern"
check_port_conflict "${OCI_WEB_PORT:-9857}" "oci-pool-web"

warn "拉取 zszken/oci-pool 最新镜像..."
docker compose -f "$COMPOSE_PULL" pull
docker compose -f "$COMPOSE_PULL" up -d

warn "等待健康检查（最多 90s）..."
for i in $(seq 1 30); do
  if ! container_running "oci-pool-modern"; then
    err "容器 oci-pool-modern 已退出，请查看日志：docker compose -f $COMPOSE_PULL logs app"
    exit 1
  fi
  curl -sf "$WEB_LOCAL_URL/actuator/health" >/dev/null 2>&1 && { ok "healthy"; break; }
  sleep 3
  [[ $i -eq 30 ]] && { err "timeout · docker compose -f $COMPOSE_PULL logs app"; exit 1; }
done

ok "running"

if [ -f .env ]; then set -a; . ./.env; set +a; fi

echo ""
echo -e "${G}===================================================================${N}"
echo -e "${G}🎉 OCI-Pool 部署完成！请妥善保存您的初始管理凭据：${N}"
echo -e "${G}===================================================================${N}"
echo -e "  管理入口:   ${C}$WEB_LOCAL_URL/${N}"
echo -e "  管理员账号: ${Y}${ADMIN_USERNAME:-admin}${N}"
if [ -n "${ADMIN_PASSWORD:-}" ] && [ "$HAD_EXISTING_DB" -eq 0 ]; then
  echo -e "  初始强密码: ${Y}${ADMIN_PASSWORD}${N}"
  echo -e "  ${Y}⚠️  安全提示: 初始密码已加密存入数据库，登录后请前往「系统设置」及时修改密码！${N}"
elif [ -n "${ADMIN_PASSWORD:-}" ] && [ "$HAD_EXISTING_DB" -eq 1 ]; then
  echo -e "  当前记录密码: ${Y}${ADMIN_PASSWORD}${N} ${C}(若已在网页端修改过密码，请以修改后为准)${N}"
  echo -e "  ${Y}💡 如忘记密码: 直接执行 ${C}./reset-password.sh${Y} 即可一键重置${N}"
elif [ -f "./data/vps_db.mv.db" ]; then
  echo -e "  初始密码:   [已保留数据库中原密码]"
  echo -e "  ${Y}💡 如忘记密码: 执行 ${C}./reset-password.sh${Y} 一键重置，或在登录页点「忘记密码」后查看日志：${N}"
  echo -e "  ${C}   ./reset-password.sh --logs${N}"
else
  echo -e "  初始密码:   [未设置 ADMIN_PASSWORD，请访问页面 /register 注册首个管理员]"
fi
echo -e "${G}===================================================================${N}"
echo -e "  健康检查:   $WEB_LOCAL_URL/actuator/health"
echo ""
