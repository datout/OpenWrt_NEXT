# OpenWrt_NEXT 实编验收清单

本地检查已通过；下列 GitHub Runner 构建和设备验证仍需实际执行，不能由 Shell 语法检查替代。

## 首次运行

- [ ] 设置本仓库的 REPO_TOKEN；按需设置通知密钥。
- [ ] 项目自检成功，包含行为回归、同步合并和 Actionlint。
- [ ] LEDE x86_64 与 ImmortalWrt 24.10 x86_64 默认参数构建成功。
- [ ] 再测试 ImmortalWrt 25.12、一个 MT798x 设备和 armsr。

## Cloudflare Web 终端

- [ ] SSH_ACTION=false 时不启动调试。
- [ ] SSH_ACTION=true 时只有 Web2/Cloudflare 地址，不安装或启动 tmate。
- [ ] `cd openwrt && make menuconfig` 可用，保存配置后执行 exit 能继续。
- [ ] 离线超时能继续；退出后 ttyd/cloudflared 被清理，第一阶段正常结束。
- [ ] 通知仅发 Cloudflare 地址，未配置通知时不影响构建。

## 两阶段与失败处理

- [ ] 最终 seed 能回放，第二阶段检出精确 SEED_COMMIT，标题带 HANDOFF_ID。
- [ ] 故意让 DIY 返回非零，任务失败且不发布。
- [ ] 下载、补丁、defconfig 或固件校验失败都不发布。
- [ ] x86_64 seed 最终仍是 x86/64，Legacy/EFI 选择未被覆盖。

## 发布与升级

- [ ] `next` / `refactor/*` 分支始终保存 Artifact，不发布正式 Release/在线更新。
- [ ] 独立 packaging 遵循同样的分支限制。
- [ ] 产物非空、压缩包可校验，sha256sums 完整且下载后匹配。
- [ ] 同源码不同分支生成不同 AutoUpdate tag；清理只影响本通道、本机型、已上传替代资产的启动模式。
- [ ] x86 UEFI/Legacy 的镜像选择和最终刷写保护在设备上通过。
- [ ] 老设备手动刷入一次新固件后，再测试新仓库通道的保留配置升级。
- [ ] 默认不生成 ESXi；显式启用时只转换 squashfs EFI combined。

## 配置与同步

- [ ] 首次启动设置管理密码，并检查 AdGuardHome 用户、上游 DNS 和监听地址。
- [ ] IPv4-only、IPv6、旁路由 IPv6 与 firewall auto/fw3/fw4 在所用源码组合下生效。
- [ ] Sync upstream 保留 NEXT 的 common/工作流修改；发生冲突时不推送。
