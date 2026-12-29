# OpenWrt_NEXT 修复记录

基线为原始 ZIP 对应的 `c8e974567970e572569cff5de9c56ff0f4748bed`。保留原始 Git 历史、许可证和作者信息。以下是已实现的行为，不代表已完成全部源码/设备组合的真实编译。

## 已完成

1. AutoUpdate 按源码仓库及源码分支隔离 Release 通道；客户端查询、下载地址和发布 tag 一致。保留旧 AutoUpdate 通道，清理时保留本次没有替代产物的启动模式。
2. 普通编译与独立 packaging 共用分支策略；只有 main branch 可发布正式 Release/在线更新，测试分支强制保留 Artifact。
3. 固件整理只重命名，不修改镜像字节；命名冲突报错。上传前检查非空、镜像存在及压缩包完整性，生成完整 SHA256。
4. DIY、feeds、patch、配置复制和 defconfig 的失败向上传递；关键整理/发布步骤不再忽略错误。
5. ESXi 默认关闭，显式启用时只选择 squashfs EFI combined；普通 Legacy 或多格式构建可直接上传。
6. 自检的独立反向断言改为明确失败，取消限定旧仓库名称的跳过条件，删除停用的 build-entry composite。
7. 历史同步器修复已提交/未提交删除的保留，避免误删上游新增文件。NEXT 的 Actions 同步进一步改为普通 Git merge，保留 common/工作流改进，冲突时不推送。
8. 防火墙采用 auto/fw3/fw4 三态，未配置时保留上游，显式请求缺失的包会失败。
9. 统一网络模式优先级，修复 25.12 IPv4-only 反而启用 IPv6；LEDE 旁路由 IPv6 优先。
10. 不再根据是否选择 Docker LuCI 界面来清除 CLI Docker 后端。
11. AdGuardHome 使用明确架构映射，修复 MIPS 小端及 MIPS64 名称；校验 ELF 成员，不任意解压归档。
12. AdGuardHome/GeoData 要求发行版元数据中的完整 SHA256，临时下载、校验后安装，记录版本和摘要。GeoData 两个文件全部验证后才安装。
13. 默认 Password_free_login=0，只有显式免密时才清空 root/admin 字段。
14. 优先 feed 缺少有效 Makefile 时保留上游包。
15. 修复 gitsvn 稀疏检出路径/错误返回、UPX 复制目录、首启 ssed 拼写和终端菜单 autoupdate 命令。
16. x86_64 最终架构校验扩展至所有源码，LEDE seed 增加明确 target；兼容原生 savedefconfig 可省略默认符号。
17. 修复编译摘要的 Markdown 反引号被作为 Shell 命令替换；SEED_COMMIT 用环境变量传递并验证。
18. 删除未实现的 KEEP_WORKFLOWS / KEEP_RELEASES UI 和传递字段。
19. 六入口固定使用原 debugger-action SHA，设置 DISABLE_TMATE=1；清理 cloudflared/ttyd，不启动 tmate。
20. 更新文档和实编清单；保留 COMPILATION_INFORMATION 传递；无数字版本的 master/SNAPSHOT 可生成 AutoUpdate 版本。
21. 修复 Actionlint 内嵌 Shell 坐标归一化与实际输出格式不匹配的问题；回归直接调用生产脚本，确认坐标变化被忽略但诊断内容变化仍可检测。

## 验证范围

- 全量 Shell/Python/YAML 和工作流内嵌 Shell 语法。
- ShellCheck 严格清单与 Actionlint 工作流语义。
- 原有 Argon 迁移、AutoUpdate 补丁门禁、x86 启动模式、运行时 DIY 权限回归。
- 新增配置、密码保留、缺包回退、镜像字节保持、ESXi 可选、分支保护、通道隔离、下载摘要、错误页和同步删除行为回归。
- 新增 Git 合并模拟：保留 NEXT 框架修改、用户删除和上游新增；冲突时远端提交不变。
- 对读取到的真实上游 autoupdate 执行补丁与 bash -n，核对通道 URL；未运行设备升级。

Windows Git Bash 的 Legacy 样例只模拟 /sys/firmware/efi 的 readlink，避免主机平台差异；实际 UEFI/Legacy 检测仍需实机回归。

## 后续事项与限制

- 未执行完整 OpenWrt 编译或刷机。先完成 NEXT_TEST.md 的 LEDE/ImmortalWrt x86_64，再扩展 MT798x、armsr 和其他分支。
- 两阶段仍各自拉取源码和 feeds 分支，未以第一阶段源码/feeds SHA 强制锁定第二阶段。构建清单记录实际版本，不代表完全可重复构建。
- 调试沿用指定的第三方 Action；Cloudflare Quick Tunnel 没有登录认证，公开日志可见地址，仍需认证或受控访问后再用于含敏感数据的任务。
- 未复制/写入个人 PAT、通知密钥或其他仓库 Secrets。新仓库需要自己的 REPO_TOKEN。部分旧流程仍把 PAT 放在整个作业环境；后续应收敛到步骤，减少 URL 携带 token 和动态第三方代码权限。
- 保留原有 AdGuardHome 配置，包括固定 admin 密码哈希、DNS 和监听地址。没有破解或明文显示密码。公开发行前应改成设备独立凭据或经过验证的首次设置流程。Password_free_login=0 不会自动修复全部上游/插件默认密码。
- 尚未重写“创建文件夹”输入处理、启动服务重启、历史 Share/C 工具或全部浮动第三方依赖。
- common/sync-upstream.sh 是保留的显式框架替换工具；NEXT 同步应使用 Sync upstream 的普通合并入口，直接运行旧工具会丢弃 NEXT 框架改动。

## 迁移

旧设备需要手动刷入一次新仓库构建的固件，才能切换到新的 GitHub 仓库和 AutoUpdate 通道。旧库、旧 Release 和设备不会因上传本项目而改变。
