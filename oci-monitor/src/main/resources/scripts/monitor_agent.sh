#!/bin/bash

export LC_ALL=C
CONFIG_DIR=/etc/vps-agent
CONFIG_FILE="$CONFIG_DIR/monitor.conf"
AGENT_FILE=/usr/local/bin/vps-agent.sh
UNIT_FILE=/etc/systemd/system/vps-agent.service

load_config() {
    local file=$1
    [[ -f "$file" && ! -L "$file" && -O "$file" && $(stat -c %a -- "$file") == 600 ]] || {
        echo "Resource probe configuration must be owned by the service account with mode 0600." >&2
        return 1
    }
    source "$file"
    [[ ${SERVER_URL:-} =~ ^https?:// && -n "${INSTANCE_ID:-}" &&
        ${REPORT_CREDENTIAL:-} =~ ^[A-Za-z0-9_-]{43}$ &&
        ${INTERVAL:-} =~ ^[0-9]+$ ]] || {
        echo "Resource probe configuration is incomplete. Reinstall the probe from the panel." >&2
        return 1
    }
}

install_monitor() (
    set -eu
    umask 077
    [[ $(id -u) == 0 ]] && command -v curl >/dev/null && command -v systemctl >/dev/null &&
        [[ -d /run/systemd/system && ! -L "$CONFIG_DIR" ]] || {
        echo "The resource probe requires root, curl, systemd and a regular configuration directory." >&2
        exit 1
    }
    load_config "$1"

    local backup was_enabled=0 was_active=0
    backup=$(mktemp -d /tmp/vps-agent-backup.XXXXXX)
    for file in "$AGENT_FILE" "$UNIT_FILE" "$CONFIG_FILE"; do
        if [[ -e "$file" || -L "$file" ]]; then
            cp -a -- "$file" "$backup/"
        fi
    done
    if systemctl is-enabled --quiet vps-agent.service; then was_enabled=1; fi
    if systemctl is-active --quiet vps-agent.service; then was_active=1; fi
    rollback_install() {
        local status=$?
        set +e
        if (( status != 0 )); then
            systemctl disable --now vps-agent.service >/dev/null 2>&1
            for file in "$AGENT_FILE" "$UNIT_FILE" "$CONFIG_FILE"; do
                rm -f -- "$file"
                if [[ -e "$backup/${file##*/}" || -L "$backup/${file##*/}" ]]; then
                    cp -a -- "$backup/${file##*/}" "$file"
                fi
            done
            systemctl daemon-reload
            if (( was_enabled )); then systemctl enable vps-agent.service; fi
            if (( was_active )); then systemctl start vps-agent.service; fi
        fi
        rm -rf -- "$backup"
        exit "$status"
    }
    trap rollback_install EXIT

    install -d -m 700 -- "$CONFIG_DIR"
    chown 0:0 "$CONFIG_DIR"
    install -m 600 -- "$1" "$CONFIG_FILE"
    install -m 700 -- "$0" "$AGENT_FILE"
    cat > "$UNIT_FILE" <<'VPS_RESOURCE_UNIT'
[Unit]
Description=VPS Monitor Agent
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=/usr/local/bin/vps-agent.sh
Restart=always
RestartSec=5s
UMask=0077
User=root

[Install]
WantedBy=multi-user.target
VPS_RESOURCE_UNIT
    chmod 644 "$UNIT_FILE"
    systemctl daemon-reload
    systemctl enable vps-agent.service
    systemctl restart vps-agent.service
    systemctl is-active --quiet vps-agent.service
    printf '%s\n' 'Resource probe service started.'
)

case ${1:-} in
    install)
        install_monitor "${2:?Missing resource probe configuration}"
        exit $?
        ;;
    uninstall)
        set -e
        systemctl disable --now vps-agent.service
        rm -f -- "$UNIT_FILE" "$AGENT_FILE" "$CONFIG_FILE"
        rmdir -- "$CONFIG_DIR" 2>/dev/null || true
        systemctl daemon-reload
        exit 0
        ;;
esac

load_config "$CONFIG_FILE" || exit 1

json_string() {
    local value=$1
    value=${value//\\/\\\\}
    value=${value//\"/\\\"}
    value=${value//$'\n'/\\n}
    value=${value//$'\r'/\\r}
    value=${value//$'\t'/\\t}
    printf '"%s"' "$value"
}

# 获取主网卡名称 (自动识别流量最大的网卡或默认路由网卡)
MAIN_INTERFACE=$(ip route | grep default | awk '{print $5}' | head -n1)
if [ -z "$MAIN_INTERFACE" ]; then
    MAIN_INTERFACE=$(cat /proc/net/dev | grep -v lo | head -n 2 | tail -n 1 | awk -F: '{print $1}' | sed 's/ //g')
fi

# 初始化变量 (用于计算速率)
PREV_CPU_TOTAL=0
PREV_CPU_IDLE=0
PREV_RX_BYTES=0
PREV_TX_BYTES=0

# 定义主逻辑函数
run_monitor() {
    echo "🔍 监控 Agent 已启动..."
    echo "📡 监听网卡: $MAIN_INTERFACE"
    echo "⏱ 上报间隔: ${INTERVAL}s"
    echo "🚀 上报地址: $SERVER_URL"
    echo "---------------------------------------------"

    while true; do
        # 1. === 系统信息 ===
        HOSTNAME=$(hostname)
        # 获取操作系统名称
        if [ -f /etc/os-release ]; then
            . /etc/os-release
            OS_NAME=$PRETTY_NAME
        else
            OS_NAME=$(uname -s)
        fi
        KERNEL=$(uname -r)
        UPTIME=$(awk '{print int($1)}' /proc/uptime)

        # 2. === CPU 使用率计算 ===
        CPU_INFO=$(grep '^cpu ' /proc/stat)
        CPU_USER=$(echo $CPU_INFO | awk '{print $2}')
        CPU_NICE=$(echo $CPU_INFO | awk '{print $3}')
        CPU_SYS=$(echo $CPU_INFO | awk '{print $4}')
        CPU_IDLE=$(echo $CPU_INFO | awk '{print $5}')
        CPU_IOWAIT=$(echo $CPU_INFO | awk '{print $6}')
        CPU_IRQ=$(echo $CPU_INFO | awk '{print $7}')
        CPU_SOFTIRQ=$(echo $CPU_INFO | awk '{print $8}')

        CPU_TOTAL=$((CPU_USER + CPU_NICE + CPU_SYS + CPU_IDLE + CPU_IOWAIT + CPU_IRQ + CPU_SOFTIRQ))

        DIFF_TOTAL=$((CPU_TOTAL - PREV_CPU_TOTAL))
        DIFF_IDLE=$((CPU_IDLE - PREV_CPU_IDLE))

        if [ $DIFF_TOTAL -eq 0 ]; then
            CPU_USAGE=0
        else
            CPU_USAGE=$(awk -v total=$DIFF_TOTAL -v idle=$DIFF_IDLE 'BEGIN {printf "%.1f", (1 - idle/total)*100}')
        fi

        PREV_CPU_TOTAL=$CPU_TOTAL
        PREV_CPU_IDLE=$CPU_IDLE

        CPU_CORES=$(grep -c ^processor /proc/cpuinfo)
        CPU_MODEL=$(grep "model name" /proc/cpuinfo | head -n 1 | awk -F': ' '{print $2}')
        LOAD_AVG=$(awk '{print $1", "$2", "$3}' /proc/loadavg)

        # 3. === 内存信息 ===
        MEM_TOTAL=$(grep MemTotal /proc/meminfo | awk '{printf "%d", $2/1024}')
        MEM_AVAIL=$(grep MemAvailable /proc/meminfo | awk '{printf "%d", $2/1024}')
        MEM_USED=$((MEM_TOTAL - MEM_AVAIL))
        SWAP_TOTAL=$(grep SwapTotal /proc/meminfo | awk '{printf "%d", $2/1024}')
        SWAP_FREE=$(grep SwapFree /proc/meminfo | awk '{printf "%d", $2/1024}')
        SWAP_USED=$((SWAP_TOTAL - SWAP_FREE))

        # 4. === 硬盘信息 ===
        DISK_INFO=$(df -m / | tail -n 1)
        DISK_TOTAL=$(echo $DISK_INFO | awk '{print $2}')
        DISK_USED=$(echo $DISK_INFO | awk '{print $3}')

        # 5. === 网络流量计算 ===
        NET_INFO=$(grep "$MAIN_INTERFACE:" /proc/net/dev)
        RX_BYTES=$(echo $NET_INFO | awk '{print $2}')
        TX_BYTES=$(echo $NET_INFO | awk '{print $10}')
        RX_BYTES=${RX_BYTES:-0}
        TX_BYTES=${TX_BYTES:-0}

        if [ $PREV_RX_BYTES -eq 0 ]; then
            RX_RATE=0
            TX_RATE=0
        else
            RX_RATE=$((RX_BYTES - PREV_RX_BYTES))
            TX_RATE=$((TX_BYTES - PREV_TX_BYTES))
            if [ $RX_RATE -lt 0 ]; then RX_RATE=0; fi
            if [ $TX_RATE -lt 0 ]; then TX_RATE=0; fi
        fi

        PREV_RX_BYTES=$RX_BYTES
        PREV_TX_BYTES=$TX_BYTES

        # 6. === 组装 JSON ===
        JSON_DATA=$(cat <<EOF
{
  "token": $(json_string "$INSTANCE_ID"),
  "host": {
    "name": $(json_string "$HOSTNAME"),
    "os": $(json_string "$OS_NAME"),
    "kernel": $(json_string "$KERNEL"),
    "uptime": $UPTIME
  },
  "cpu": {
    "cores": $CPU_CORES,
    "usage": $CPU_USAGE,
    "model": $(json_string "$CPU_MODEL"),
    "load": [$LOAD_AVG]
  },
  "memory": {
    "total": $MEM_TOTAL,
    "used": $MEM_USED,
    "swap_used": $SWAP_USED
  },
  "disk": {
    "total": $DISK_TOTAL,
    "used": $DISK_USED
  },
  "network": {
    "interface": $(json_string "$MAIN_INTERFACE"),
    "rx_rate": $RX_RATE,
    "tx_rate": $TX_RATE,
    "rx_total": $RX_BYTES,
    "tx_total": $TX_BYTES
  }
}
EOF
)

        # 7. === 发送 ===
        printf 'header = "Authorization: Bearer %s"\n' "$REPORT_CREDENTIAL" |
            curl -q --config - --silent --show-error --fail --connect-timeout 5 --max-time 5 \
                -H 'Content-Type: application/json' --data-binary "$JSON_DATA" "$SERVER_URL" >/dev/null

        sleep $INTERVAL
    done
}

run_monitor
