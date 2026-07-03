#!/bin/bash
# vless.sh - 自动解析 vless:// 链接并安装 sing-box SOCKS5 代理
# 用法: bash <(curl -Ls https://raw.githubusercontent.com/你的用户名/proxy/main/vless.sh)

set -e

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

echo -e "${GREEN}==========================================${NC}"
echo -e "${GREEN}  SOCKS5 代理安装脚本 (sing-box)${NC}"
echo -e "${GREEN}  支持自动解析 vless:// 链接${NC}"
echo -e "${GREEN}==========================================${NC}"
echo ""

# ========== 解析 vless 链接 ==========
read -p "请输入 vless:// 链接: " VLESS_URL

if [[ ! "$VLESS_URL" =~ ^vless:// ]]; then
    echo -e "${RED}错误：链接必须以 vless:// 开头${NC}"
    exit 1
fi

# 去掉 vless:// 前缀
URL_BODY="${VLESS_URL#vless://}"

# 提取 UUID（@之前）
UUID=$(echo "$URL_BODY" | grep -oP '^[^@]+' || true)

# 提取地址和端口（@之后 ?之前）
ADDR_PORT=$(echo "$URL_BODY" | grep -oP '(?<=@)[^?]+' || true)
SERVER_IP=$(echo "$ADDR_PORT" | cut -d: -f1)
SERVER_PORT=$(echo "$ADDR_PORT" | cut -d: -f2)

# 提取参数部分
PARAMS=$(echo "$URL_BODY" | grep -oP '(?<=\?).*' || true)

# 解析参数函数
parse_param() {
    local key="$1"
    echo "$PARAMS" | tr '&' '\n' | grep "^${key}=" | cut -d= -f2 | head -1
}

SNI=$(parse_param "sni")
FP=$(parse_param "fp")
PBK=$(parse_param "pbk")
SID=$(parse_param "sid")
FLOW=$(parse_param "flow")

echo ""
echo -e "${YELLOW}=== 解析结果 ===${NC}"
echo "UUID:      $UUID"
echo "服务器IP:  $SERVER_IP"
echo "服务器端口: $SERVER_PORT"
echo "SNI:       $SNI"
echo "指纹:      ${FP:-chrome}"
echo "公钥:      $PBK"
echo "ShortID:   $SID"
echo "Flow:      ${FLOW:-xtls-rprx-vision}"
echo ""

# 验证关键参数
if [[ -z "$UUID" || -z "$SERVER_IP" || -z "$SERVER_PORT" || -z "$PBK" || -z "$SID" ]]; then
    echo -e "${RED}错误：链接解析失败，缺少关键参数${NC}"
    exit 1
fi

# ========== 配置 SOCKS5 ==========
read -p "SOCKS5 端口 [默认 54321]: " SOCKS5_PORT
SOCKS5_PORT=${SOCKS5_PORT:-54321}

read -p "SOCKS5 用户名 [默认 proxyuser]: " SOCKS5_USER
SOCKS5_USER=${SOCKS5_USER:-proxyuser}

read -p "SOCKS5 密码 [默认随机生成]: " SOCKS5_PASS
if [[ -z "$SOCKS5_PASS" ]]; then
    SOCKS5_PASS=$(openssl rand -base64 16 2>/dev/null || tr -dc 'a-zA-Z0-9' < /dev/urandom | head -c 16)
    echo -e "${GREEN}已生成随机密码: $SOCKS5_PASS${NC}"
fi

echo ""
echo -e "${YELLOW}=== 开始安装 sing-box ===${NC}"

# 安装 sing-box
if ! command -v sing-box &> /dev/null; then
    bash <(curl -fsSL https://sing-box.app/deb-install.sh)
else
    echo -e "${GREEN}sing-box 已安装，跳过${NC}"
fi

# 创建配置目录
mkdir -p /etc/sing-box

# 写入配置文件
cat > /etc/sing-box/config.json <<EOF
{
  "log": {
    "level": "info",
    "timestamp": true
  },
  "inbounds": [
    {
      "type": "socks",
      "tag": "socks-in",
      "listen": "0.0.0.0",
      "listen_port": ${SOCKS5_PORT},
      "users": [
        {
          "username": "${SOCKS5_USER}",
          "password": "${SOCKS5_PASS}"
        }
      ]
    }
  ],
  "outbounds": [
    {
      "type": "vless",
      "tag": "proxy",
      "server": "${SERVER_IP}",
      "server_port": ${SERVER_PORT},
      "uuid": "${UUID}",
      "flow": "${FLOW:-xtls-rprx-vision}",
      "tls": {
        "enabled": true,
        "server_name": "${SNI}",
        "reality": {
          "enabled": true,
          "public_key": "${PBK}",
          "short_id": "${SID}"
        },
        "utls": {
          "enabled": true,
          "fingerprint": "${FP:-chrome}"
        }
      }
    }
  ],
  "route": {
    "final": "proxy"
  }
}
EOF

# 启动服务
systemctl enable sing-box
systemctl restart sing-box

# 防火墙配置
echo ""
echo -e "${YELLOW}=== 配置防火墙 ===${NC}"
if command -v ufw &> /dev/null; then
    ufw allow ${SOCKS5_PORT}/tcp 2>/dev/null || true
    echo -e "${GREEN}已放行 ufw 端口 ${SOCKS5_PORT}${NC}"
elif command -v firewall-cmd &> /dev/null; then
    firewall-cmd --permanent --add-port=${SOCKS5_PORT}/tcp 2>/dev/null || true
    firewall-cmd --reload 2>/dev/null || true
    echo -e "${GREEN}已放行 firewalld 端口 ${SOCKS5_PORT}${NC}"
else
    iptables -I INPUT -p tcp --dport ${SOCKS5_PORT} -j ACCEPT 2>/dev/null || true
    echo -e "${GREEN}已放行 iptables 端口 ${SOCKS5_PORT}${NC}"
fi

# 获取公网IP
PUBLIC_IP=$(curl -s ip.sb 2>/dev/null || curl -s ifconfig.me 2>/dev/null || echo "$SERVER_IP")

echo ""
echo -e "${GREEN}==========================================${NC}"
echo -e "${GREEN}           安装完成！${NC}"
echo -e "${GREEN}==========================================${NC}"
echo ""
echo -e "${YELLOW}【指纹浏览器配置】${NC}"
echo "  代理类型: SOCKS5"
echo "  地址:     $PUBLIC_IP"
echo "  端口:     $SOCKS5_PORT"
echo "  用户名:   $SOCKS5_USER"
echo "  密码:     $SOCKS5_PASS"
echo ""
echo -e "${YELLOW}【小火箭配置不变】${NC}"
echo "  继续使用原来的 vless:// 链接直连 $SERVER_IP:$SERVER_PORT"
echo ""
echo -e "${YELLOW}【管理命令】${NC}"
echo "  查看状态: systemctl status sing-box"
echo "  查看日志: journalctl -u sing-box -f"
echo "  重启服务: systemctl restart sing-box"
echo "  配置文件: /etc/sing-box/config.json"
echo ""
echo -e "${GREEN}==========================================${NC}"
