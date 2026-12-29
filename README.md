# OpenWrt_NEXT

用于持续优化的 OpenWrt 云编译项目。基于 `datout/Openwrt-Auto` 的提交 `c8e974567970e572569cff5de9c56ff0f4748bed` 导入，保留上游 Git 历史、作者信息和 GPL-3.0 许可证。

支持 LEDE、ImmortalWrt、OpenWrt Official、Lienol、X-Wrt 和 MT798x。第一阶段准备源码、按需打开 Cloudflare Web 终端、保存最终 seed；第二阶段使用对应的精确提交编译、校验和上传固件。

## 开始使用

1. 在仓库 **Settings → Secrets and variables → Actions** 添加 `REPO_TOKEN`。使用仓库所有者的 GitHub PAT；原有工作流需要读取/写入仓库、触发工作流及发布 Release。经典 PAT 通常需要 `repo`，使用“创建文件夹”或同步工作流文件时还需要 `workflow`。只给准备使用的仓库授权，并设置有效期。
2. 需要通知时，按需添加 `TELEGRAM_BOT_TOKEN`、`TELEGRAM_CHAT_ID` 或 `PUSH_PLUS_TOKEN`。关闭通知时不需要它们。
3. 在 **Actions** 选择源码，例如 **Immortalwrt-源码**，选择源码分支和 seed。先使用默认的 Artifact 输出完成一次测试。
4. 开启 `SSH_ACTION` 后，只提供 **Cloudflare Web 终端**。打开日志或任务摘要里的 Web2 地址，运行 `cd openwrt && make menuconfig`。保存并退出 menuconfig 后再执行 `exit`，继续保存 seed 和触发第二阶段。
5. 构建完成后，从任务 Artifacts 或指定 Release 下载固件。核对 `sha256sums` 和设备型号，再刷写。

本机 Git Bash 的登录凭据不会自动成为新仓库的 Actions Secret。此项目不包含个人 PAT 或通知密钥，也不会复制其他仓库的 Secrets。

## 这次修复

- 修复可能改写固件二进制内容的整理逻辑；上传前检查产物、压缩包和完整 SHA256。
- 修复 DIY、补丁和配置处理的错误传播，关键失败会阻断发布。
- 非 `main` 分支强制保存固件 Artifact，并禁止普通 Release、在线更新和独立打包的正式发布。
- AutoUpdate 按源码仓库和源码分支使用独立 Release 通道，避免不同分支互相选择或清理固件。
- 修复防火墙默认值、IPv4/IPv6 优先级、Docker 命令行选择、MIPS 资产映射和优先 feed 缺包回退。
- AdGuardHome / GeoData 下载要求完整 SHA256，校验成功才安装。
- Web SSH 继续固定调用原 debugger-action 提交，并设置 `DISABLE_TMATE=1`；不再启动 tmate。
- ESXi VMDK 改为可选；同步上游改用普通 Git 合并，保留 NEXT 框架修改。

完整说明见 [REVIEW_FIXES.md](REVIEW_FIXES.md)，实编清单见 [NEXT_TEST.md](NEXT_TEST.md)。本次已经完成本地语法、静态和模拟回归，尚未完成真实固件编译或设备刷写。

## 配置位置与默认值

各源码的用户配置在 `build/<源码>/`：

- `settings.ini`：构建参数。
- `diy-part.sh`：网络、插件和自定义修改。
- `seed/`：最小 Kconfig 配置。
- `diy/`、`files/`、`patches/`：源码覆盖、固件覆盖和补丁。

`Password_free_login=0` 表示保留上游密码策略，不再主动清空 root/admin 字段；它不保证上游本身已经设置强密码。首次启动必须检查管理密码。

`Enable_FW4=auto` 保留源码选择；`fw3` / `0` 或 `fw4` / `1` 为显式切换，缺少对应源码包会停止构建。LEDE 和 ImmortalWrt 保留原有显式 fw4 配置。

需要额外生成 ESXi 镜像时，在对应 `diy-part.sh` 中设置 `export GENERATE_ESXI_VMDK=true`，并选择一个 squashfs EFI combined 镜像。默认 `false`，Legacy-only 或多个根文件系统格式不会再被强制转换阻断。

已删除未实现的 `KEEP_WORKFLOWS` / `KEEP_RELEASES` 选项；原项目并没有根据这些数字自动保留任务或 Release。

## AutoUpdate 迁移

新固件使用 `AutoUpdate-<源码分支>-<源码仓库及分支摘要>` 通道。同源码不同分支互不覆盖。旧的 `AutoUpdate` Release 不删除、不覆盖。

**旧设备需要手动刷写一次本项目的新固件，才能进入新仓库和新通道。** 仅创建新仓库不会改变设备里已有的升级地址。跨源码/跨大版本迁移前备份配置，并按设备支持方式升级。

## 同步上游

入口是 **Actions → Sync upstream**。工作流使用本仓库的 `.github/scripts/merge-upstream.sh`，对 `datout/Openwrt-Auto:main` 做普通 Git 合并。框架修改和用户配置都参与合并；冲突时任务失败且不推送，需要手动解决。不会再下载上游同步器覆盖 NEXT 的实现。

编译前的上游状态检查仅提示，不阻断编译。仓库仍保留历史 `common/sync-upstream.sh` 工具用于兼容性回归；它会按上游重建框架，不是 NEXT 推荐的同步入口，请勿直接运行来同步 NEXT。

## 后续优化

真实构建矩阵、源码/feeds 提交锁定、调试终端认证、AdGuardHome 默认配置和凭据权限收敛仍需继续处理，详见 [REVIEW_FIXES.md](REVIEW_FIXES.md)。Cloudflare 调试地址可操作 Runner，当前继承的 Action 没有登录认证；公开日志会暴露地址，启用前应明确这一点，不要在不可信环境或含敏感数据的任务中开启。

历史版本说明见 [上游 README 存档](docs/UPSTREAM_README.md)。
