#!/usr/bin/env bash
# shellcheck shell=bash
# final system/profile definition helper; sourced by common.sh.
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/options.sh"

function _side_router_uses_uci_defaults() {
  [[ "${SOURCE_CODE:-}" == "IMMORTALWRT" && "${side_router_modern:-0}" == "1" ]]
}

function _lede_side_router_ipv6_enabled() {
  [[ "${SOURCE_CODE:-}" == "COOLSNOWWOLF" ]] && \
    [[ "${SIDE_ROUTER_IPV6:-false}" == "true" || "${SIDE_ROUTER_IPV6:-0}" == "1" ]]
}

function _write_lede_side_router_ipv6_defaults() {
  cat >> "${DEFAULT_PATH}" <<'EOF'

# Openwrt-Auto: LEDE iKuai + OpenWrt IPv6 side-router mode.
# Upstream iKuai supplies DHCPv6-PD; OpenWrt requests a delegated prefix on lan6,
# assigns /64 to LAN, and advertises OpenWrt as the preferred IPv6 router.
uci -q delete network.lan6
uci set network.lan6='interface'
uci set network.lan6.proto='dhcpv6'
uci set network.lan6.device='@lan'
uci set network.lan6.reqaddress='try'
uci set network.lan6.reqprefix='auto'
uci set network.lan6.norelease='1'
uci set network.lan6.multipath='off'
uci set network.lan.delegate='0'
uci set network.lan.ip6assign='64'
uci -q delete network.lan.ip6class
uci add_list network.lan.ip6class='lan6'
uci set network.lan.multipath='off'
uci commit network

uci set dhcp.lan.ra='server'
uci set dhcp.lan.ra_preference='high'
uci set dhcp.lan.dhcpv6='server'
uci set dhcp.@dnsmasq[0].filter_aaaa='0'
uci commit dhcp
EOF
}

function _write_side_router_uci_defaults() {
  local gateway="${1:-}"
  local dns="${2:-}"
  local broadcast="${3:-}"
  local disable_dhcp="${4:-0}"

  if [[ -z "${gateway}${dns}${broadcast}" && "${disable_dhcp}" != "1" ]]; then
    return 0
  fi

  cat >> "${DEFAULT_PATH}" <<'EOF'

# Openwrt-Auto: modern ImmortalWrt side-router defaults.
# uci-defaults also runs after sysupgrade.  If an existing side-router
# setting is detected, preserve it instead of overwriting retained config.
_auto_sr_marker="$(uci -q get system.@system[0].openwrt_auto_side_router_defaults)"
if [ "${_auto_sr_marker}" != "1" ]; then
  _auto_sr_existing="$(
    {
      uci -q get network.lan.gateway
      uci -q get network.lan.dns
      uci -q get network.lan.broadcast
      [ "$(uci -q get dhcp.lan.ignore)" = "1" ] && echo '1'
    } 2>/dev/null | tr -d '\n'
  )"
  if [ -z "${_auto_sr_existing}" ]; then
EOF

  [[ -n "${gateway}" ]] && printf "    uci set network.lan.gateway='%s'\n" "${gateway}" >> "${DEFAULT_PATH}"
  [[ -n "${dns}" ]] && printf "    uci set network.lan.dns='%s'\n" "${dns}" >> "${DEFAULT_PATH}"
  [[ -n "${broadcast}" ]] && printf "    uci set network.lan.broadcast='%s'\n" "${broadcast}" >> "${DEFAULT_PATH}"
  [[ "${disable_dhcp}" == "1" ]] && printf "    uci set dhcp.lan.ignore='1'\n" >> "${DEFAULT_PATH}"

  cat >> "${DEFAULT_PATH}" <<'EOF'
    uci commit network
    uci commit dhcp
    logger -t openwrt-auto "已应用编译时旁路由默认配置" 2>/dev/null || true
  else
    logger -t openwrt-auto "检测到已有旁路由配置，保留现有设置" 2>/dev/null || true
  fi
  uci set system.@system[0].openwrt_auto_side_router_defaults='1'
  uci commit system
fi
unset _auto_sr_marker _auto_sr_existing
EOF
}

function Diy_definition() {
cd ${HOME_PATH}
source "${DIY_PT2_SH}" || return 1
network_mode="$(resolve_network_mode)"
# 获取源码文件的IP
lan="/set network.\$1.netmask/a"
side_lan="$lan"
side_router_modern="0"
side_router_uci_gateway=""
side_router_uci_dns=""
side_router_uci_broadcast=""
side_router_uci_disable_dhcp="0"
if ! grep -qF 'set network.$1.netmask' "${GENE_PATH}"; then
  side_router_modern="1"
  side_lan="/set network.\$1.proto='static'/a"
fi
ipadd="$(grep "ipaddr:-" "${GENE_PATH}" |grep -v 'addr_offset' |grep -Eo "[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+")"
netmas="$(grep "netmask:-" "${GENE_PATH}" |grep -Eo "[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+")"
opname="$(grep "hostname=" "${GENE_PATH}" |grep -v '\$hostname' |cut -d "'" -f2)"
if [[ -n "$(grep "set network.\${1}6.device" "${GENE_PATH}")" ]]; then
  ifnamee="uci set network.ipv6.device='@lan'"
  set_add="uci add_list firewall.@zone[0].network='ipv6'"
else
  ifnamee="uci set network.ipv6.ifname='@lan'"
  set_add="uci set firewall.@zone[0].network='lan ipv6'"
fi

if [[ "${SOURCE_CODE}" == "OFFICIAL" ]] && [[ "${REPO_BRANCH}" == "openwrt-19.07" ]]; then
  devicee="uci set network.ipv6.device='@lan'"
fi

if [[ "${Ipv4_ipaddr}" == "0" ]] || [[ -z "${Ipv4_ipaddr}" ]]; then
  echo "不进行,修改后台IP"
elif [[ -n "${Ipv4_ipaddr}" ]]; then
  Kernel_Pat="$(echo ${Ipv4_ipaddr} |grep -Eo "[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+")"
  ipadd_Pat="$(echo ${ipadd} |grep -Eo "[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+")"
  if [[ -n "${Kernel_Pat}" ]] && [[ -n "${ipadd_Pat}" ]]; then
     sed -i "s/${ipadd}/${Ipv4_ipaddr}/g" "${GENE_PATH}"
     echo "openwrt后台IP[${Ipv4_ipaddr}]修改完成"
   else
     TIME r "因IP获取有错误，后台IP更换不成功，请检查IP是否填写正确，如果填写正确，那就是获取不了源码内的IP了"
   fi
fi

if [[ "${Netmask_netm}" == "0" ]] || [[ -z "${Netmask_netm}" ]]; then
  echo "不进行,子网掩码修改"
elif [[ -n "${Netmask_netm}" ]]; then
  Kernel_netm="$(echo ${Netmask_netm} |grep -Eo "[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+")"
  ipadd_mas="$(echo ${netmas} |grep -Eo "[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+")"
  if [[ -n "${Kernel_netm}" ]] && [[ -n "${ipadd_mas}" ]]; then
     sed -i "s/${netmas}/${Netmask_netm}/g" "${GENE_PATH}"
     echo "子网掩码[${Netmask_netm}]修改完成"
   else
     TIME r "因子网掩码获取有错误，子网掩码设置失败，请检查IP是否填写正确，如果填写正确，那就是获取不了源码内的IP了"
  fi
fi

if [[ ! "${Default_theme}" == "0" ]] && [[ -n "${Default_theme}" ]]; then
  if [[ `grep -c "${Default_theme}=y" ${HOME_PATH}/.config` -eq '0' ]]; then
    TIME r "没有${Default_theme}此主题存在，默认主题设置失败"
  else
    echo "uci set luci.main.mediaurlbase='/luci-static/${Default_theme}'" >> "${DEFAULT_PATH}"
    echo "uci commit luci" >> "${DEFAULT_PATH}"
    echo "默认主题[${Default_theme}]设置完成"
  fi
else
  echo "不进行,默认主题设置"
fi

if [[ ! "${Mandatory_theme}" == "0" ]] && [[ -n "${Mandatory_theme}" ]]; then
  if [[ `grep -c "${Mandatory_theme}=y" ${HOME_PATH}/.config` -eq '1' ]]; then
    [[ -f "$HOME_PATH/feeds/luci/collections/luci/Makefile" ]] && sed -i -E "s/(\+luci-theme-)[^ \\]*/\1${Mandatory_theme}/g" "$HOME_PATH/feeds/luci/collections/luci/Makefile"
    [[ -f "$HOME_PATH/feeds/luci/collections/luci-light/Makefile" ]] && sed -i -E "s/(\+luci-theme-)[^ \\]*/\1${Mandatory_theme}/g" "$HOME_PATH/feeds/luci/collections/luci-light/Makefile"
    echo "替换系统默认主题完成,您现在的系统默认主题为：luci-theme-${Mandatory_theme}"
  else
    [[ -f "$HOME_PATH/feeds/luci/collections/luci/Makefile" ]] && sed -i -E "s/(\+luci-theme-)[^ \\]*/\1bootstrap/g" "$HOME_PATH/feeds/luci/collections/luci/Makefile"
    [[ -f "$HOME_PATH/feeds/luci/collections/luci-light/Makefile" ]] && sed -i -E "s/(\+luci-theme-)[^ \\]*/\1bootstrap/g" "$HOME_PATH/feeds/luci/collections/luci-light/Makefile"
    echo "CONFIG_PACKAGE_luci-theme-bootstrap=y" >>.config
    TIME r "没有${Mandatory_theme}此主题存在，替换失败，继续使用原默认主题"
  fi
else
  echo "不进行,系统默认主题替换"
fi

if [[ "${Customized_Information}" == "0" ]] || [[ -z "${Customized_Information}" ]]; then
  echo "不进行,个性签名设置"
elif [[ -n "${Customized_Information}" ]]; then
  echo "[ -f '/usr/lib/os-release' ] && sed -i \"s?RELEASE=.*?RELEASE=\\\"${Customized_Information} @ OpenWrt\\\"?g\" '/usr/lib/os-release'" >> "${DEFAULT_PATH}"
  echo "sed -i '/DISTRIB_DESCRIPTION/d' /etc/openwrt_release" >> "${DEFAULT_PATH}"
  echo "echo \"DISTRIB_DESCRIPTION='${Customized_Information} @ OpenWrt '\" >> /etc/openwrt_release" >> "${DEFAULT_PATH}"
  echo "个性签名[${Customized_Information}]增加完成"
fi

if [[ -n "${Kernel_partition_size}" ]] && [[ "${Kernel_partition_size}" != "0" ]]; then
  Kernel_partition_size=$(echo "${Kernel_partition_size}" | tr -d '[:space:]' | grep -o -E '[0-9]+')
  echo "CONFIG_TARGET_KERNEL_PARTSIZE=${Kernel_partition_size}" >> ${HOME_PATH}/.config
  echo "内核分区设置完成，大小为：${Kernel_partition_size}MB"
else
  echo "不进行,内核分区大小设置"
fi

if [[ -n "${Rootfs_partition_size}" ]] && [[ "${Rootfs_partition_size}" != "0" ]]; then
  Rootfs_partition_size=$(echo "${Rootfs_partition_size}" | tr -d '[:space:]' | grep -o -E '[0-9]+')
  echo "CONFIG_TARGET_ROOTFS_PARTSIZE=${Rootfs_partition_size}" >> ${HOME_PATH}/.config
  echo "系统分区设置完成，大小为：${Rootfs_partition_size}MB"
else
  echo "不进行,系统分区大小设置"
fi

if [[ "${Op_name}" == "0" ]] || [[ -z "${Op_name}" ]]; then
  echo "不进行,修改主机名称"
elif [[ -n "${Op_name}" ]] && [[ -n "${opname}" ]]; then
  sed -i "s/${opname}/${Op_name}/g" "${GENE_PATH}"
  echo "主机名[${Op_name}]修改完成"
fi

if [[ "${Gateway_Settings}" == "0" ]] || [[ -z "${Gateway_Settings}" ]]; then
  echo "不进行,网关设置"
elif [[ -n "${Gateway_Settings}" ]]; then
  Router_gat="$(echo ${Gateway_Settings} |grep -Eo "[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+")"
  if [[ -n "${Router_gat}" ]]; then
    if _side_router_uses_uci_defaults; then
      side_router_uci_gateway="${Gateway_Settings}"
      echo "网关[${Gateway_Settings}]将通过首启 UCI 默认配置应用"
    else
      sed -i "$side_lan\set network.lan.gateway='${Gateway_Settings}'" "${GENE_PATH}"
      echo "网关[${Gateway_Settings}]修改完成"
    fi
  else
    TIME r "因子网关IP获取有错误，网关IP设置失败，请检查IP是否填写正确，如果填写正确，那就是获取不了源码内的IP了"
  fi
fi

if [[ "${DNS_Settings}" == "0" ]] || [[ -z "${DNS_Settings}" ]]; then
  echo "不进行,DNS设置"
elif [[ -n "${DNS_Settings}" ]]; then
  ipa_dns="$(echo ${DNS_Settings} |grep -Eo "[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+")"
  if [[ -n "${ipa_dns}" ]]; then
     if _side_router_uses_uci_defaults; then
       side_router_uci_dns="${DNS_Settings}"
       echo "DNS[${DNS_Settings}]将通过首启 UCI 默认配置应用"
     else
       sed -i "$side_lan\set network.lan.dns='${DNS_Settings}'" "${GENE_PATH}"
       echo "DNS[${DNS_Settings}]设置完成"
     fi
  else
    TIME r "因DNS获取有错误，DNS设置失败，请检查DNS是否填写正确"
  fi
fi

if [[ "${Broadcast_Ipv4}" == "0" ]] || [[ -z "${Broadcast_Ipv4}" ]]; then
  echo "不进行,广播IP设置"
elif [[ -n "${Broadcast_Ipv4}" ]]; then
  IPv4_Bro="$(echo ${Broadcast_Ipv4} |grep -Eo "[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+")"
  if [[ -n "${IPv4_Bro}" ]]; then
    if _side_router_uses_uci_defaults; then
      side_router_uci_broadcast="${Broadcast_Ipv4}"
      echo "广播IP[${Broadcast_Ipv4}]将通过首启 UCI 默认配置应用"
    else
      sed -i "$side_lan\set network.lan.broadcast='${Broadcast_Ipv4}'" "${GENE_PATH}"
      echo "广播IP[${Broadcast_Ipv4}]设置完成"
    fi
  else
    TIME r "因IPv4 广播IP获取有错误，IPv4广播IP设置失败，请检查IPv4广播IP是否填写正确"
  fi
fi

if [[ "${Disable_DHCP}" == "1" ]]; then
   if _side_router_uses_uci_defaults; then
      side_router_uci_disable_dhcp="1"
      echo "关闭DHCP将通过首启 UCI 默认配置应用"
   else
      sed -i "$side_lan\set dhcp.lan.ignore='1'" "${GENE_PATH}"
      echo "关闭DHCP设置完成"
   fi
else
   echo "不进行,关闭DHCP设置"
fi

if _side_router_uses_uci_defaults; then
  _write_side_router_uci_defaults \
    "${side_router_uci_gateway}" \
    "${side_router_uci_dns}" \
    "${side_router_uci_broadcast}" \
    "${side_router_uci_disable_dhcp}"
fi

# 去桥接暂时保留 config_generate 兼容路径。现代源码需要使用运行时 ports
# 信息选出真实 LAN 物理口，待单独完成跨源码回归后再迁移到 uci-defaults。
if [[ "${Disable_Bridge}" == "1" ]]; then
   sed -i "$side_lan\delete network.lan.type" "${GENE_PATH}"
   if [[ "${side_router_modern}" == "1" ]]; then
      sed -i "$side_lan\set network.lan.device='\${ports%% *}'" "${GENE_PATH}"
   fi
   echo "去掉桥接设置完成"
else
   echo "不进行,去掉桥接设"
fi

if [[ "${Ttyd_account_free_login}" == "1" ]]; then
   sed -i "$lan\set ttyd.@ttyd[0].command='/bin/login -f root'" "${GENE_PATH}"
   echo "TTYD免账户登录完成"
else
   echo "不进行,TTYD免账户登录"
fi

apply_password_policy "${FILES_PATH}" "${ZZZ_PATH}" || return 1

if [[ "${Disable_53_redirection}" == "1" ]]; then
   sed -i '/to-ports 53/d' "${ZZZ_PATH}"
   echo "删除DNS重定向53端口完成"
else
   echo "不进行,删除DNS重定向53端"
fi

if [[ "${Cancel_running}" == "1" ]]; then
   echo "sed -i '/coremark/d' /etc/crontabs/root" >> "${DEFAULT_PATH}"
   echo "删除每天跑分任务完成"
else
   echo "不进行,删除每天跑分任务"
fi

if [[ "${OpenClash_branch}" =~ (1|2) ]]; then
  CLASH_BRANCH=$(grep -Po '^src-git(?:-full)?\s+OpenClash\s+[^;\s]+;\K[^\s]+' "${HOME_PATH}/feeds.conf.default" || echo "")
  echo -e "\nCONFIG_PACKAGE_luci-app-openclash=y" >> ${HOME_PATH}/.config
  echo "增加luci-app-openclash(${CLASH_BRANCH})完成"
else
  echo -e "\n# CONFIG_PACKAGE_luci-app-openclash is not set" >> ${HOME_PATH}/.config
  echo "去除luci-app-openclash完成"
fi


if [[ "${Disable_autosamba}" == "1" ]]; then
sed -i '/samba/d;/SAMBA/d' "${HOME_PATH}/.config"
echo '
# CONFIG_PACKAGE_autosamba is not set
# CONFIG_PACKAGE_luci-app-samba is not set
# CONFIG_PACKAGE_luci-app-samba4 is not set
# CONFIG_PACKAGE_samba36-server is not set
# CONFIG_PACKAGE_samba4-libs is not set
# CONFIG_PACKAGE_samba4-server is not set
' >> ${HOME_PATH}/.config
   echo "去掉samba完成"
else
   echo "不进行,去掉samba"
fi

if [[ "${Automatic_Mount_Settings}" == "1" ]]; then
echo '
CONFIG_PACKAGE_block-mount=y
CONFIG_PACKAGE_fdisk=y
CONFIG_PACKAGE_usbutils=y
CONFIG_PACKAGE_badblocks=y
CONFIG_PACKAGE_ntfs-3g=y
CONFIG_PACKAGE_kmod-scsi-core=y
CONFIG_PACKAGE_kmod-usb-core=y
CONFIG_PACKAGE_kmod-usb-ohci=y
CONFIG_PACKAGE_kmod-usb-uhci=y
CONFIG_PACKAGE_kmod-usb-storage=y
CONFIG_PACKAGE_kmod-usb-storage-extras=y
CONFIG_PACKAGE_kmod-usb2=y
CONFIG_PACKAGE_kmod-usb3=y
CONFIG_PACKAGE_kmod-fs-ext4=y
CONFIG_PACKAGE_kmod-fs-vfat=y
CONFIG_PACKAGE_kmod-fuse=y
# CONFIG_PACKAGE_kmod-fs-ntfs is not set
' >> ${HOME_PATH}/.config
[[ ! -d "${HOME_PATH}/files/etc/hotplug.d/block" ]] && mkdir -p "${HOME_PATH}/files/etc/hotplug.d/block"
cp -Rf "$LINSHI_COMMON/Share/block/10-mount" "${HOME_PATH}/files/etc/hotplug.d/block/10-mount"
fi

if [[ "$network_mode" == lede-side-router ]]; then
  echo "启用 LEDE 旁路由 IPv6（iKuai + OpenWrt）"
  _write_lede_side_router_ipv6_defaults
elif [[ "$network_mode" == ipv6 ]]; then
  echo "编译IPV6固件"
  echo "
    uci set network.lan.ip6assign='64'
    uci commit network
    uci set dhcp.lan.ra='server'
    uci set dhcp.lan.dhcpv6='server'
    uci set dhcp.lan.ra_management='1'
    uci set dhcp.lan.ra_default='1'
    uci set dhcp.@dnsmasq[0].localservice=0
    uci set dhcp.@dnsmasq[0].nonwildcard=0
    uci set dhcp.@dnsmasq[0].filter_aaaa='0'
    uci commit dhcp
  " >> "${DEFAULT_PATH}"
elif [[ "$network_mode" == ipv6-lan ]]; then
  echo "爱快+OP双系统时,爱快接管IPV6,在OP创建IPV6的lan口接收IPV6信息"
  echo "
    uci delete network.lan.ip6assign
    uci set network.lan.delegate='0'
    uci commit network
    uci delete dhcp.lan.ra
    uci delete dhcp.lan.ra_management
    uci delete dhcp.lan.ra_default
    uci delete dhcp.lan.dhcpv6
    uci delete dhcp.lan.ndp
    uci set dhcp.@dnsmasq[0].filter_aaaa='0'
    uci commit dhcp
    uci set network.ipv6=interface
    uci set network.ipv6.proto='dhcpv6'
    ${devicee}
    ${ifnamee}
    uci set network.ipv6.reqaddress='try'
    uci set network.ipv6.reqprefix='auto'
    uci commit network
    ${set_add}
    uci commit firewall
  " >> "${DEFAULT_PATH}"
elif [[ "$network_mode" == ipv4 ]]; then
  echo "编译IPV4固件"
  echo "
    uci delete network.globals.ula_prefix
    uci delete network.lan.ip6assign
    uci delete network.wan6
    uci set network.lan.delegate='0' 
    uci commit network
    uci delete dhcp.lan.ra
    uci delete dhcp.lan.ra_management
    uci delete dhcp.lan.ra_default
    uci delete dhcp.lan.dhcpv6
    uci delete dhcp.lan.ndp
    uci set dhcp.@dnsmasq[0].filter_aaaa='1'
    uci commit dhcp
  " >> "${DEFAULT_PATH}"
fi

apply_network_packages || return 1


if [[ "${Delete_unnecessary_items}" == "1" ]]; then
  echo "删除其他机型的固件,只保留当前主机型固件完成"
  sed -i "s|^TARGET_|# TARGET_|g; s|# TARGET_DEVICES += ${TARGET_PROFILE}|TARGET_DEVICES += ${TARGET_PROFILE}|" ${HOME_PATH}/target/linux/${TARGET_BOARD}/image/Makefile
fi

variable patchverl="$(grep "KERNEL_PATCHVER" "${HOME_PATH}/target/linux/${TARGET_BOARD}/Makefile" |grep -Eo "[0-9]+\.[0-9]+")"
if [[ "${TARGET_BOARD}" == "armvirt" ]]; then
  variable KERNEL_patc="config-${Replace_Kernel}"
else
  variable KERNEL_patc="patches-${Replace_Kernel}"
fi
if [[ "${Replace_Kernel}" == "0" ]]; then
  echo "不进行,内核更换"
elif [[ -n "${Replace_Kernel}" ]] && [[ -n "${patchverl}" ]]; then
  if [[ `ls -1 "${HOME_PATH}/target/linux/${TARGET_BOARD}" |grep -c "${KERNEL_patc}"` -eq '1' ]]; then
    sed -i "s/${patchverl}/${Replace_Kernel}/g" ${HOME_PATH}/target/linux/${TARGET_BOARD}/Makefile
    echo "内核[${Replace_Kernel}]更换完成"
  else
    TIME r "${TARGET_PROFILE}机型源码没发现[ ${Replace_Kernel} ]内核存在，替换内核操作失败，保持默认内核[${patchverl}]继续编译"
  fi
fi

cat >> "${HOME_PATH}/.config" <<-EOF
CONFIG_PACKAGE_luci=y
CONFIG_PACKAGE_luci-base=y
CONFIG_PACKAGE_luci-compat=y
CONFIG_PACKAGE_luci-i18n-base-zh-cn=y
CONFIG_PACKAGE_luci-lib-ipkg=y
CONFIG_PACKAGE_default-settings=y
CONFIG_PACKAGE_default-settings-chn=y
EOF

# 晶晨CPU机型自定义机型,内核,分区
[[ -n "${amlogic_model}" ]] && echo "amlogic_model=${amlogic_model}" >> ${GITHUB_ENV}
[[ -n "${amlogic_kernel}" ]] && echo "amlogic_kernel=${amlogic_kernel}" >> ${GITHUB_ENV}
[[ -n "${auto_kernel}" ]] && echo "auto_kernel=${auto_kernel}" >> ${GITHUB_ENV}
[[ -n "${rootfs_size}" ]] && echo "openwrt_size=${rootfs_size}" >> ${GITHUB_ENV}
[[ -n "${amlogic_model}" ]] && echo "kernel_repo=ophub/kernel" >> ${GITHUB_ENV}
[[ -n "${kernel_usage}" ]] && echo "kernel_usage=${kernel_usage}" >> ${GITHUB_ENV}
[[ -n "${amlogic_model}" ]] && echo "builder_name=ophub" >> ${GITHUB_ENV}

# Optional assets are downloaded to temporary files and checked before install.
if [[ "${AdGuardHome_Core:-0}" == 1 ]]; then
  python3 "${LINSHI_COMMON}/custom/download_assets.py" adguard --home "${HOME_PATH}" \
    --cache "${LINSHI_COMMON}/language/AdGuardHome.api" || return 1
  set_config_symbol CONFIG_PACKAGE_luci-app-adguardhome y || return 1
fi
if [[ "${Preload_GeoData:-0}" == 1 ]]; then
  python3 "${LINSHI_COMMON}/custom/download_assets.py" geodata --home "${HOME_PATH}" || return 1
fi

# auto preserves the native firewall. Explicit changes require source support.
apply_firewall_selection || return 1

# 源码内核版本号
KERNEL_PATCH="$(awk -F'[:=]' '/KERNEL_PATCHVER/{print $NF; exit}' "${HOME_PATH}/target/linux/${TARGET_BOARD}/Makefile")"
KERNEL_VERSINO="kernel-${KERNEL_PATCH}"
if [[ -f "${HOME_PATH}/include/${KERNEL_VERSINO}" ]]; then
  variable LINUX_KERNEL="$(grep -oP "LINUX_KERNEL_HASH-\K${KERNEL_PATCH}\.[0-9]+" "${HOME_PATH}/include/${KERNEL_VERSINO}")"
  if [[ -z ${LINUX_KERNEL} ]]; then variable LINUX_KERNEL="$KERNEL_PATCH"; fi
else
  variable LINUX_KERNEL="$(grep -oP "LINUX_KERNEL_HASH-\K${KERNEL_PATCH}\.[0-9]+" "${HOME_PATH}/include/kernel-version.mk")"
  if [[ -z ${LINUX_KERNEL} ]]; then variable LINUX_KERNEL="$KERNEL_PATCH"; fi
fi
}


