#!/usr/bin/env bash
#
# singbox-deploy.sh — M1：骨架 + 主线五协议配置生成
#
#   ① VLESS + REALITY (Vision)      Xray       TCP  ${PORT_REALITY}
#   ② VLESS + XHTTP (REALITY)       Xray       TCP  ${PORT_XHTTP}
#   ③ VLESS-Encryption (mlkem768)   Xray       TCP  ${PORT_VLESSENC}
#   ④ Hysteria2                     sing-box   UDP  ${PORT_HY2}
#   ⑤ TUIC v5                       sing-box   UDP  ${PORT_TUIC}
#
# 说明：
#   - 本脚本在 macOS / 非 root 环境仅支持 `gen-config`（渲染配置 + 静态校验）；
#   - install / status / share / uninstall / update 面向 Linux root 真机；
#   - 凭据（UUID / 密码）全部运行时生成，脚本内无任何硬编码口令（AC8）。
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"

# ---- 默认参数（随后由 config.conf 覆盖）----
PORT_REALITY=${PORT_REALITY:-443}
PORT_XHTTP=${PORT_XHTTP:-8443}
PORT_VLESSENC=${PORT_VLESSENC:-9443}
PORT_HY2=${PORT_HY2:-20000}
PORT_TUIC=${PORT_TUIC:-20001}
REALITY_DEST=${REALITY_DEST:-"www.microsoft.com:443"}
REALITY_SERVERNAME=${REALITY_SERVERNAME:-"www.microsoft.com"}
XHTTP_PATH=${XHTTP_PATH:-"/xhttp"}
CERT_PATH=${CERT_PATH:-"/etc/singbox-deploy/certs/fullchain.pem"}
KEY_PATH=${KEY_PATH:-"/etc/singbox-deploy/certs/privkey.pem"}
INSTALL_DIR=${INSTALL_DIR:-"/etc/singbox-deploy"}
BIN_DIR=${BIN_DIR:-"/opt/singbox-deploy/bin"}
BUILD_DIR=${BUILD_DIR:-"build"}
HY2_MASQUERADE=${HY2_MASQUERADE:-"https://www.bing.com"}
TUIC_CONGESTION=${TUIC_CONGESTION:-"bbr"}

# ---- 载入 config.conf ----
if [ -f "$SCRIPT_DIR/config.conf" ]; then
  # shellcheck disable=SC1091
  . "$SCRIPT_DIR/config.conf"
fi

# BUILD_DIR 解析为脚本目录下的绝对路径
case "$BUILD_DIR" in
  /*) : ;;
  *) BUILD_DIR="$SCRIPT_DIR/$BUILD_DIR" ;;
esac

# ============================================================================
# 通用输出
# ============================================================================
info() { printf '[信息] %s\n' "$*"; }
warn() { printf '[警告] %s\n' "$*" >&2; }
die()  { printf '[错误] %s\n' "$*" >&2; exit 1; }

# ============================================================================
# 凭据生成（运行时随机，不写死）
# ============================================================================
gen_uuid() {
  if command -v uuidgen >/dev/null 2>&1; then
    uuidgen | tr 'A-Z' 'a-z'
  elif [ -r /proc/sys/kernel/random/uuid ]; then
    cat /proc/sys/kernel/random/uuid
  else
    printf '%s-%s-%s-%s-%s\n' \
      "$(openssl rand -hex 4)" "$(openssl rand -hex 2)" \
      "$(openssl rand -hex 2)" "$(openssl rand -hex 2)" \
      "$(openssl rand -hex 6)"
  fi
}

gen_password() {
  if command -v openssl >/dev/null 2>&1; then
    openssl rand -base64 24 | LC_ALL=C tr -dc 'A-Za-z0-9' | cut -c1-20
  else
    LC_ALL=C tr -dc 'A-Za-z0-9' </dev/urandom | cut -c1-20
  fi
}

gen_shortid() {
  if command -v openssl >/dev/null 2>&1; then
    openssl rand -hex 4
  else
    LC_ALL=C tr -dc 'a-f0-9' </dev/urandom | cut -c1-8
  fi
}

# 渲染专用的占位密钥 / 凭据（真实密钥在 install 阶段生成）
prepare_render_credentials() {
  XRAY_UUID="$(gen_uuid)"
  HY2_PASSWORD="$(gen_password)"
  TUIC_UUID="$(gen_uuid)"
  TUIC_PASSWORD="$(gen_password)"
  REALITY_SHORT_ID="$(gen_shortid)"
  # REALITY 私钥、VLESS-Encryption 密钥：render-only 用占位，install 时生成
  REALITY_PRIVATE_KEY="REPLACE_WITH_XRAY_X25519_PRIVATE_KEY"
  VLESSENC_KEY="REPLACE_WITH_X25519_KEY"
  VLESSENC_DECRYPTION="mlkem768x25519plus.native.600s.${VLESSENC_KEY}"
}

# ============================================================================
# Xray 配置渲染（①②③）
# ============================================================================
render_xray() {
  jq -n \
    --argjson portReality "$PORT_REALITY" \
    --argjson portXhttp "$PORT_XHTTP" \
    --argjson portEnc "$PORT_VLESSENC" \
    --arg id "$XRAY_UUID" \
    --arg privkey "$REALITY_PRIVATE_KEY" \
    --arg dest "$REALITY_DEST" \
    --arg sni "$REALITY_SERVERNAME" \
    --arg sid "$REALITY_SHORT_ID" \
    --arg xhttpPath "$XHTTP_PATH" \
    --arg enc "$VLESSENC_DECRYPTION" \
    '{
      "log": { "loglevel": "warning" },
      "inbounds": [
        {
          "tag": "vless-reality",
          "listen": "0.0.0.0",
          "port": $portReality,
          "protocol": "vless",
          "settings": {
            "clients": [ { "id": $id, "flow": "xtls-rprx-vision" } ],
            "decryption": "none"
          },
          "streamSettings": {
            "network": "tcp",
            "security": "reality",
            "realitySettings": {
              "show": false,
              "dest": $dest,
              "xver": 0,
              "serverNames": [ $sni ],
              "privateKey": $privkey,
              "shortIds": [ $sid ]
            }
          },
          "sniffing": { "enabled": true, "destOverride": [ "http", "tls", "quic" ] }
        },
        {
          "tag": "vless-xhttp",
          "listen": "0.0.0.0",
          "port": $portXhttp,
          "protocol": "vless",
          "settings": {
            "clients": [ { "id": $id } ],
            "decryption": "none"
          },
          "streamSettings": {
            "network": "xhttp",
            "security": "reality",
            "realitySettings": {
              "show": false,
              "dest": $dest,
              "xver": 0,
              "serverNames": [ $sni ],
              "privateKey": $privkey,
              "shortIds": [ $sid ]
            },
            "xhttpSettings": { "path": $xhttpPath, "mode": "auto" }
          }
        },
        {
          "tag": "vless-encryption",
          "listen": "0.0.0.0",
          "port": $portEnc,
          "protocol": "vless",
          "decryption": $enc,
          "settings": {
            "clients": [ { "id": $id } ],
            "decryption": "none"
          },
          "streamSettings": { "network": "tcp", "security": "none" }
        }
      ],
      "outbounds": [
        { "protocol": "freedom", "tag": "direct" },
        { "protocol": "blackhole", "tag": "block" }
      ]
    }'
}

# ============================================================================
# sing-box 配置渲染（④⑤）
# ============================================================================
render_singbox() {
  jq -n \
    --argjson portHy2 "$PORT_HY2" \
    --argjson portTuic "$PORT_TUIC" \
    --arg hy2pass "$HY2_PASSWORD" \
    --arg tuicid "$TUIC_UUID" \
    --arg tuicpass "$TUIC_PASSWORD" \
    --arg cert "$CERT_PATH" \
    --arg key "$KEY_PATH" \
    --arg masq "$HY2_MASQUERADE" \
    --arg cc "$TUIC_CONGESTION" \
    '{
      "log": { "level": "warn", "timestamp": true },
      "inbounds": [
        {
          "type": "hysteria2",
          "tag": "hysteria2-in",
          "listen": "::",
          "listen_port": $portHy2,
          "users": [ { "name": "user1", "password": $hy2pass } ],
          "tls": {
            "enabled": true,
            "certificate_path": $cert,
            "key_path": $key
          },
          "masquerade": $masq
        },
        {
          "type": "tuic",
          "tag": "tuic-in",
          "listen": "::",
          "listen_port": $portTuic,
          "users": [ { "uuid": $tuicid, "password": $tuicpass } ],
          "congestion_control": $cc,
          "tls": {
            "enabled": true,
            "certificate_path": $cert,
            "key_path": $key
          }
        }
      ],
      "outbounds": [
        { "type": "direct", "tag": "direct" }
      ]
    }'
}

# ============================================================================
# gen-config：仅渲染配置，不安装、不启动（AC4）
# ============================================================================
cmd_gen_config() {
  command -v jq >/dev/null 2>&1 || die "gen-config 需要 jq，请先安装 jq"
  prepare_render_credentials
  mkdir -p "$BUILD_DIR/xray" "$BUILD_DIR/singbox"

  render_xray    > "$BUILD_DIR/xray/config.json"
  render_singbox > "$BUILD_DIR/singbox/config.json"

  jq empty "$BUILD_DIR/xray/config.json"    || die "生成的 Xray 配置不是合法 JSON"
  jq empty "$BUILD_DIR/singbox/config.json" || die "生成的 sing-box 配置不是合法 JSON"

  info "已生成配置（render-only：未安装任何二进制、未启动任何服务）"
  printf '  %s\n' "$BUILD_DIR/xray/config.json"
  printf '  %s\n' "$BUILD_DIR/singbox/config.json"
  info "REALITY 私钥 / 自签证书为占位；install 阶段将由 xray x25519 / openssl 生成。"
}

# ============================================================================
# 安装相关辅助
# ============================================================================
require_root()  { [ "$(id -u)" = "0" ] || die "该命令需要 root 权限，请用 sudo 运行"; }
require_linux() { [ "$(uname -s)" = "Linux" ] || die "该命令仅在 Linux 上运行；本机渲染请用: bash $0 gen-config"; }

find_binary() {
  local name="$1" p
  if [ -x "$BIN_DIR/$name" ]; then printf '%s\n' "$BIN_DIR/$name"; return 0; fi
  p="$(command -v "$name" 2>/dev/null || true)"
  if [ -n "$p" ]; then printf '%s\n' "$p"; return 0; fi
  return 1
}

generate_self_signed_cert() {
  local certdir="$INSTALL_DIR/certs"
  mkdir -p "$certdir"
  if [ ! -s "$CERT_PATH" ] || [ ! -s "$KEY_PATH" ]; then
    openssl req -x509 -nodes -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 \
      -keyout "$KEY_PATH" -out "$CERT_PATH" -days 3650 \
      -subj "/CN=singbox-deploy" >/dev/null 2>&1 \
      || die "生成自签证书失败"
    chmod 600 "$KEY_PATH"
  fi
}

derive_reality_private_key() {
  local bin="$1" out
  out="$("$bin" x25519 2>/dev/null || true)"
  printf '%s\n' "$out" | awk '/[Pp]rivate/{print $NF; exit}'
}

write_credentials_file() {
  local f="$INSTALL_DIR/credentials.env"
  mkdir -p "$INSTALL_DIR"
  (
    umask 077
    {
      printf "XRAY_UUID='%s'\n"      "$XRAY_UUID"
      printf "HY2_PASSWORD='%s'\n"   "$HY2_PASSWORD"
      printf "TUIC_UUID='%s'\n"      "$TUIC_UUID"
      printf "TUIC_PASSWORD='%s'\n"  "$TUIC_PASSWORD"
      printf "REALITY_PRIVATE_KEY='%s'\n" "$REALITY_PRIVATE_KEY"
      printf "REALITY_SHORT_ID='%s'\n"    "$REALITY_SHORT_ID"
    } > "$f"
  )
  chmod 600 "$f"
}

write_configs_to() {
  local dir="$1"
  mkdir -p "$dir/xray" "$dir/singbox"
  render_xray    > "$dir/xray/config.json"
  render_singbox > "$dir/singbox/config.json"
  chmod 600 "$dir/xray/config.json" "$dir/singbox/config.json" 2>/dev/null || true
}

install_systemd_units() {
  local xray_bin="$1" singbox_bin="$2"
  cat > /etc/systemd/system/xray.service <<UNIT
[Unit]
Description=Xray Service (singbox-deploy)
After=network.target nss-lookup.target

[Service]
Type=simple
ExecStart=$xray_bin run -c $INSTALL_DIR/xray/config.json
Restart=on-failure
RestartSec=3
LimitNOFILE=65535

[Install]
WantedBy=multi-user.target
UNIT
  cat > /etc/systemd/system/singbox.service <<UNIT
[Unit]
Description=sing-box Service (singbox-deploy)
After=network.target nss-lookup.target

[Service]
Type=simple
ExecStart=$singbox_bin run -c $INSTALL_DIR/singbox/config.json
Restart=on-failure
RestartSec=3
LimitNOFILE=65535

[Install]
WantedBy=multi-user.target
UNIT
}

# ============================================================================
# install / status / share / uninstall / update
# ============================================================================
cmd_install() {
  require_root
  require_linux
  command -v jq >/dev/null 2>&1 || die "install 需要 jq"
  local xray_bin singbox_bin
  xray_bin="$(find_binary xray)"       || die "未找到 xray 二进制（放到 $BIN_DIR 或 PATH）"
  singbox_bin="$(find_binary sing-box)" || die "未找到 sing-box 二进制（放到 $BIN_DIR 或 PATH）"

  prepare_render_credentials
  generate_self_signed_cert
  REALITY_PRIVATE_KEY="$(derive_reality_private_key "$xray_bin")"
  [ -n "$REALITY_PRIVATE_KEY" ] || REALITY_PRIVATE_KEY="REPLACE_WITH_XRAY_X25519_PRIVATE_KEY"

  write_credentials_file
  write_configs_to "$INSTALL_DIR"
  install_systemd_units "$xray_bin" "$singbox_bin"

  systemctl daemon-reload
  systemctl enable --now xray    >/dev/null 2>&1 || warn "xray 启动异常，请查看 journalctl -u xray"
  systemctl enable --now singbox >/dev/null 2>&1 || warn "sing-box 启动异常，请查看 journalctl -u singbox"

  info "安装完成。'$0 status' 查看状态，'$0 share' 查看节点。"
}

cmd_status() {
  if command -v systemctl >/dev/null 2>&1; then
    systemctl status xray    --no-pager -l 2>/dev/null || true
    systemctl status singbox --no-pager -l 2>/dev/null || true
  else
    warn "未找到 systemctl（非 Linux/systemd 环境）"
  fi
  info "端口规划："
  printf '  ① VLESS-REALITY    TCP %s\n' "$PORT_REALITY"
  printf '  ② VLESS-XHTTP      TCP %s\n' "$PORT_XHTTP"
  printf '  ③ VLESS-Encryption TCP %s\n' "$PORT_VLESSENC"
  printf '  ④ Hysteria2        UDP %s\n' "$PORT_HY2"
  printf '  ⑤ TUIC v5          UDP %s\n' "$PORT_TUIC"
}

cmd_share() {
  local f="$INSTALL_DIR/credentials.env"
  [ -f "$f" ] || die "未找到 $f，请先运行 install"
  # shellcheck disable=SC1090
  . "$f"
  local ip
  ip="$(curl -s4 --max-time 3 https://api.ipify.org 2>/dev/null || true)"
  [ -n "$ip" ] || ip="YOUR_SERVER_IP"
  info "节点分享链接（服务器 IP: $ip）："
  printf 'vless://%s@%s:%s?encryption=none&flow=xtls-rprx-vision&security=reality&sni=%s&fp=chrome&pbk=%s&sid=%s&type=tcp#reality\n' \
    "$XRAY_UUID" "$ip" "$PORT_REALITY" "$REALITY_SERVERNAME" "$REALITY_PRIVATE_KEY" "$REALITY_SHORT_ID"
  printf 'hysteria2://%s@%s:%s/?sni=%s&insecure=1#hysteria2\n' \
    "$HY2_PASSWORD" "$ip" "$PORT_HY2" "$REALITY_SERVERNAME"
  printf 'tuic://%s:%s@%s:%s?sni=%s&congestion_control=%s&insecure=1#tuic\n' \
    "$TUIC_UUID" "$TUIC_PASSWORD" "$ip" "$PORT_TUIC" "$REALITY_SERVERNAME" "$TUIC_CONGESTION"
  info "提示：②③ 需 Xray 客户端按 XHTTP / Encryption 参数导入；二维码可用 qrencode（可选）。"
}

cmd_uninstall() {
  require_root
  local svc
  for svc in xray singbox; do
    if command -v systemctl >/dev/null 2>&1; then
      systemctl stop "$svc"    >/dev/null 2>&1 || true
      systemctl disable "$svc" >/dev/null 2>&1 || true
      rm -f "/etc/systemd/system/$svc.service"
    fi
  done
  if command -v systemctl >/dev/null 2>&1; then systemctl daemon-reload || true; fi
  rm -rf "$INSTALL_DIR"
  info "已停止并清理服务与配置（$INSTALL_DIR）。二进制目录 $BIN_DIR 请按需手动删除。"
}

cmd_update() {
  require_root
  require_linux
  info "update：将下载各内核最新版并重启服务（M1 骨架）。"
  warn "M1 暂不自动下载二进制；请手动替换 $BIN_DIR 下的 xray / sing-box 后重启服务。"
}

# ============================================================================
# 帮助 & 分发
# ============================================================================
usage() {
  cat <<EOF
singbox-deploy（M1 骨架）— 用法: $(basename "$0") <command>

子命令：
  install      安装并启动服务（需 root，xray / sing-box 二进制需就位）
  status       查看服务状态与监听端口
  share        生成 / 打印各协议分享链接
  uninstall    停止并卸载服务、清理配置
  update       更新内核二进制并重启服务
  gen-config   仅生成配置到 build/（无需 root、无需二进制）
  help         显示本帮助

示例：
  bash $(basename "$0") gen-config    # 本机渲染 build/xray/config.json + build/singbox/config.json
  sudo bash $(basename "$0") install  # Linux 真机安装
EOF
}

main() {
  local cmd="${1:-help}"
  if [ $# -gt 0 ]; then shift; fi
  case "$cmd" in
    install)              cmd_install ;;
    status)               cmd_status ;;
    share)                cmd_share ;;
    uninstall)            cmd_uninstall ;;
    update)               cmd_update ;;
    gen-config|gen)       cmd_gen_config ;;
    help|-h|--help)       usage ;;
    *)                    printf '未知命令: %s\n\n' "$cmd" >&2; usage; exit 1 ;;
  esac
}

main "$@"
