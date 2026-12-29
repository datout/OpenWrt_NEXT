#!/usr/bin/env bash
# Shared config policies. This module is sourced without changing shell options.

set_config_symbol() {
  local symbol="$1" value="$2" config="${3:-${HOME_PATH}/.config}"
  [[ "$symbol" =~ ^CONFIG_[A-Za-z0-9_+-]+$ ]] || return 1
  sed -i -e "/^${symbol}=/d" -e "/^# ${symbol} is not set$/d" "$config" || return 1
  if [[ "$value" == n ]]; then
    printf '# %s is not set\n' "$symbol" >> "$config"
  else
    printf '%s=%s\n' "$symbol" "$value" >> "$config"
  fi
}

resolve_network_mode() {
  if [[ "${SOURCE_CODE:-}" == COOLSNOWWOLF && "${SIDE_ROUTER_IPV6:-false}" =~ ^(true|1)$ ]]; then
    echo lede-side-router
  elif [[ "${Enable_IPV6_function:-0}" == 1 ]]; then
    echo ipv6
  elif [[ "${Create_Ipv6_Lan:-0}" == 1 ]]; then
    echo ipv6-lan
  elif [[ "${Enable_IPV4_function:-0}" == 1 ]]; then
    echo ipv4
  else
    echo auto
  fi
}

apply_network_packages() {
  local mode symbol
  mode="$(resolve_network_mode)" || return 1
  case "$mode" in
    auto) return 0 ;;
    ipv4)
      for symbol in IPV6 PACKAGE_ipv6helper PACKAGE_ip6tables PACKAGE_dnsmasq_full_dhcpv6 \
        PACKAGE_odhcp6c PACKAGE_odhcpd-ipv6only PACKAGE_6rd PACKAGE_6to4; do
        set_config_symbol "CONFIG_${symbol}" n || return 1
      done
      ;;
    *)
      for symbol in IPV6 PACKAGE_luci-proto-ipv6 PACKAGE_ip6tables PACKAGE_dnsmasq_full_dhcpv6 \
        PACKAGE_odhcp6c PACKAGE_odhcpd-ipv6only; do
        set_config_symbol "CONFIG_${symbol}" y || return 1
      done
      ;;
  esac
}

apply_firewall_selection() {
  local mode="${Enable_FW4:-auto}" symbol
  case "$mode" in
    auto|'') echo '保留源码默认防火墙'; return 0 ;;
    1|fw4)
      [[ -f "${HOME_PATH}/package/network/config/firewall4/Makefile" ]] || {
        echo '所选源码不提供 firewall4，请使用 Enable_FW4=auto 或兼容源码' >&2
        return 1
      }
      set_config_symbol CONFIG_PACKAGE_firewall n || return 1
      for symbol in firewall4 nftables rpcd-mod-nft luci-lib-nftables kmod-nft-tproxy kmod-nft-socket; do
        set_config_symbol "CONFIG_PACKAGE_${symbol}" y || return 1
      done
      ;;
    0|fw3)
      [[ -f "${HOME_PATH}/package/network/config/firewall/Makefile" ]] || {
        echo '所选源码不提供 firewall，请使用 Enable_FW4=auto 或兼容源码' >&2
        return 1
      }
      set_config_symbol CONFIG_PACKAGE_firewall4 n || return 1
      set_config_symbol CONFIG_PACKAGE_firewall y || return 1
      ;;
    *) echo "未知防火墙模式：${mode}，允许 auto、fw3/0、fw4/1" >&2; return 1 ;;
  esac
}

apply_password_policy() {
  local shadow="$1" settings="${2:-}"
  if [[ "${Password_free_login:-0}" == 1 ]]; then
    [[ -f "$shadow" ]] || return 1
    sed -i -E 's/^(root|admin):[^:]*:/\1::/' "$shadow" || return 1
    if [[ -f "$settings" ]]; then
      sed -i '/CYXluq4wUazHjmCDBCqXF/d' "$settings" || return 1
    fi
  fi
}
