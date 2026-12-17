#!/bin/bash
#
# 按工作流输入配置固件选项（PonWrt / Nokia XG-040G-MF）。
#
# 由 .github/workflows/Build_ponwrt.yml 的 "Configure firmware options" 步骤调用。
#
# 需要的环境变量：
#   LAN_IP                 CIDR 形式的 LAN IPv4 地址（仅 RFC 1918 私有地址，
#                          如 192.168.6.1/24）；前缀决定
#                          package/base-files/files/bin/config_generate 里的 LAN 掩码
#
# LAN_IP 必须是 RFC 1918 私有地址（10.0.0.0/8、172.16.0.0/12 或 192.168.0.0/16）
# 且带 /N 前缀；config_generate 里的掩码由该前缀推导（例如 /24 → 255.255.255.0）。
# 前缀不能小于该网段的块前缀（/8、/12、/16），否则子网会跨出 RFC 1918；最大 /30。
# 主机位不能全 0（网络地址）或全 1（广播地址），要用子网内可分配的主机地址。
#
# LAN_IP 非法时（格式错、不是 RFC 1918、前缀越界、或取了该子网的网络/广播地址），
# 脚本打印警告并回退到 DEFAULT_LAN_IP（192.168.6.1/24），而不是让构建失败。
#
# 在本仓库根目录运行（GitHub Actions 就是这样）。设了 $GITHUB_WORKSPACE 时以它为根，
# 否则取脚本所在目录的上一级；ponwrt/ 相对它解析。
#
# 只改两层东西：
#   1. configs/<CONFIG_FILE> 里与下面几个选项有关的行（先删旧行再按输入重写，
#      所以输入永远压过配置文件里的默认值）
#   2. 源码树的 package/base-files/files/bin/config_generate —— 首次启动生成
#      /etc/config/network 的模板，LAN IP 与静态接口的默认掩码都在这里
set -euo pipefail

# LAN IP：CIDR 形式（RFC 1918 私有地址 + 前缀），例如 192.168.6.1/24。
DEFAULT_LAN_IP="192.168.1.1/24"
LAN_CIDR_RE='^((25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])\.){3}(25[0-5]|2[0-4][0-9]|1[0-9]{2}|[1-9]?[0-9])/[0-9]{1,2}$'

# 把「私有 IPv4/前缀」解析成 LAN_ADDR、PREFIX、NETMASK。
# 输入非法时打印中文警告并返回 1。
lan_parse() {
  local input=$1 addr prefix ip1 ip2 ip3 ip4 min_prefix mask
  local ip_int host_bits host_mask host_part

  if ! printf '%s\n' "$input" | grep -Eq "$LAN_CIDR_RE"; then
    echo "警告：LanIP '$input' 格式不正确，应为 CIDR 形式（IPv4/前缀，例如 $DEFAULT_LAN_IP）" >&2
    return 1
  fi

  addr="${input%/*}"
  prefix="${input##*/}"

  IFS=. read -r ip1 ip2 ip3 ip4 <<< "$addr"
  case "$ip1.$ip2" in
    10.*)                            min_prefix=8 ;;
    172.1[6-9]|172.2[0-9]|172.3[01]) min_prefix=12 ;;
    192.168)                         min_prefix=16 ;;
    *)
      echo "警告：LanIP '$input' 中的地址 $addr 不是 RFC 1918 私有地址，仅支持 10.0.0.0/8、172.16.0.0/12、192.168.0.0/16" >&2
      return 1
      ;;
  esac

  prefix=$((10#$prefix))
  if [ "$prefix" -lt "$min_prefix" ] || [ "$prefix" -gt 30 ]; then
    echo "警告：LanIP '$input' 的前缀 /$prefix 无效，该网段允许 /$min_prefix 到 /30（前缀过小会超出 RFC 1918 网段，超过 /30 不可用）" >&2
    return 1
  fi

  # 主机位不能全为 0（网络地址）或全为 1（广播地址）。
  host_bits=$((32 - prefix))
  host_mask=$(( (1 << host_bits) - 1 ))
  ip_int=$(( (ip1 << 24) | (ip2 << 16) | (ip3 << 8) | ip4 ))
  host_part=$(( ip_int & host_mask ))
  if [ "$host_part" -eq 0 ]; then
    echo "警告：LanIP '$input' 中的地址 $addr 是该子网的网络地址（主机位全 0），请改用子网内可分配的主机地址" >&2
    return 1
  fi
  if [ "$host_part" -eq "$host_mask" ]; then
    echo "警告：LanIP '$input' 中的地址 $addr 是该子网的广播地址（主机位全 1），请改用子网内可分配的主机地址" >&2
    return 1
  fi

  LAN_ADDR="$addr"
  PREFIX="$prefix"
  mask=$(( (0xFFFFFFFF << (32 - PREFIX)) & 0xFFFFFFFF ))
  NETMASK="$(( (mask >> 24) & 255 )).$(( (mask >> 16) & 255 )).$(( (mask >> 8) & 255 )).$(( mask & 255 ))"
  return 0
}

# 输入非法时回退到默认值，而不是让构建失败。
LAN_INPUT="${LAN_IP:-$DEFAULT_LAN_IP}"
if ! lan_parse "$LAN_INPUT"; then
  echo "警告：LanIP 输入无效，已回退到默认值 $DEFAULT_LAN_IP" >&2
  LAN_INPUT="$DEFAULT_LAN_IP"
  lan_parse "$LAN_INPUT" || { echo "错误：默认值 $LAN_INPUT 无效" >&2; exit 1; }
fi

WORKSPACE="${GITHUB_WORKSPACE:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
CONFIG_GENERATE="$WORKSPACE/ponwrt/package/base-files/files/bin/config_generate"
[ -f "$CONFIG_GENERATE" ] || { echo "错误：找不到 $CONFIG_GENERATE" >&2; exit 1; }
grep -qE '192\.168\.[0-9]{1,3}\.1' "$CONFIG_GENERATE" || {
  echo "错误：$CONFIG_GENERATE 中找不到可替换的 192.168.x.1 默认 LAN IP" >&2
  exit 1
}

# 替换默认 LAN IP 与默认静态接口掩码。
sed -i -E "s/192\.168\.[0-9]{1,3}\.1\b/$LAN_ADDR/g" "$CONFIG_GENERATE"
sed -i -E 's|netm=\$\{netmask:-"255\.255\.255\.0"\}|netm=${netmask:-"'"$NETMASK"'"}|' "$CONFIG_GENERATE"
grep -qF "netm=\${netmask:-\"$NETMASK\"}" "$CONFIG_GENERATE" || {
  echo "错误：未能把 $CONFIG_GENERATE 中的默认掩码改为 $NETMASK" >&2
  exit 1
}

echo "LAN IP 已设置为 $LAN_ADDR/$PREFIX（掩码 $NETMASK）："
grep -nF "$LAN_ADDR" "$CONFIG_GENERATE" || true
grep -nF "netm=\${netmask:-\"$NETMASK\"}" "$CONFIG_GENERATE" || true
