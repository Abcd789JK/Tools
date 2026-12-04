# Tools

## 项目简介

本项目汇总 mihomo 与 Surge 的规则集、配置示例、部署脚本和 Linux 教程，内容多收集自互联网开源项目，供个人学习研究使用。

- 规则：`Ruleset/mihomo` 收录 36 个 geosite / geoip 的 mrs 规则，由 GitHub Actions 定时从上游同步；`Ruleset/Surge` 收录 4 个静态规则列表。
- 配置：`Config` 提供 mihomo 通用配置、Windows 配置、去广告配置与 sing-box 1.12.x 配置示例，均基于 MetaCubeX 官方示例调整。
- 脚本：`Script/Bash` 为服务器运维与仓库同步脚本；`Script/mihomo` 为 mihomo 安装与管理脚本的过渡副本，已迁移至 [mihomo_scripts](https://github.com/Abcd789JK/mihomo_scripts)，后续删除。
- 部署：`Docker` 收录 ddns-go、Gogs、Nginx Proxy Manager、Script-Hub、Sub-Store 的 Compose 文件与部署命令。
- 教程：`Tutorial` 收录 AdGuardHome、SNMP、Proxmox VE 换源与硬件直通教程。
- 资源：`icon` 为客户端图标，分彩色与透明两套并附清单 JSON；`Picture` 为图片资源。

维护方向：规则随上游自动更新，配置与教程按需手工维护，mihomo 脚本的后续维护已转入 `mihomo_scripts`。

## 使用说明

| 目录 | 内容 |
| --- | --- |
| [`Config/`](Config/) | mihomo 配置示例（通用、Windows、去广告）与 sing-box 1.12.x 配置 |
| [`Docker/`](Docker/) | ddns-go、Gogs、Nginx Proxy Manager、Script-Hub、Sub-Store 的 Compose 文件与部署命令 |
| [`Ruleset/`](Ruleset/) | mihomo 的 geosite / geoip 规则与 Surge 规则列表 |
| [`Script/`](Script/) | mihomo 脚本过渡副本、Bash 运维与仓库同步脚本 |
| [`Service/`](Service/) | mihomo 的 systemd 与 OpenRC 服务文件（过渡副本） |
| [`Tutorial/`](Tutorial/) | Linux 相关教程 |
| [`icon/`](icon/) | 客户端图标与清单 JSON |
| [`Picture/`](Picture/) | 图片资源 |

- mihomo：安装脚本已迁移至 [mihomo_scripts](https://github.com/Abcd789JK/mihomo_scripts)，以该仓库说明为准，安装命令为 `bash <(curl -fsSL https://raw.githubusercontent.com/Abcd789JK/mihomo_scripts/main/install.sh)`。本仓库 `Script/mihomo/` 与 `Service/` 是迁移前的过渡副本（`install.sh` 2.5.4），不再更新，后续随迁移删除，请勿再从本仓库安装。PVE / LXC 容器需先直通 TUN，步骤见 [Linux 系统安装 mihomo 教程](Script/README_CN.md)。
- Surge：从 `Ruleset/Surge/` 取用规则列表，为静态文件，需自行维护与导入。
- Docker：进入对应子目录，按其中的 `docker-compose.yml` 与 `Docker 命令.txt` 部署，镜像版本以文件内标注为准。
- 脚本：`Script/Bash/` 下各脚本的用途、参数与配置方式见 [Bash 运维脚本](Script/Bash/README.md)。
- 教程：[Linux 系统安装 mihomo 教程](Script/README_CN.md)、[Linux 系统安装 AdGuardHome](Tutorial/Linux%20系统安装%20AdGuardHome%20教程.md)、[Linux 系统安装 SNMP](Tutorial/Linux%20系统安装%20SNMP%20教程.md)、[Proxmox VE 系统换源](Tutorial/Proxmox%20VE%20系统换源教程.md)、[Proxmox VE 系统直通硬件](Tutorial/Proxmox%20VE%20系统直通硬件教程.md)。

自动更新：`.github/workflows/Fork.yml` 每 12 小时运行一次（UTC 00:15、12:15，北京时间 08:15、20:15），从 [MetaCubeX/meta-rules-dat](https://github.com/MetaCubeX/meta-rules-dat) 拉取 36 个 geosite / geoip 规则文件到 `Ruleset/mihomo/`，有变更时自动提交并推送，也可在 Actions 页面手动触发。`Ruleset/Surge/` 的规则列表不参与同步。

## 版权与授权

- 原创内容：本仓库自行编写的 README、Bash 脚本、配置整理与教程文字，版权归作者所有，保留所有权利，授权范围见 [LICENSE](LICENSE)。
- 过渡副本：`Script/mihomo/` 与 `Service/` 下的脚本是 `mihomo_scripts` 的过渡副本，按 MIT 许可证使用，版权归 Abcd789JK，许可原文见 [Script/mihomo/LICENSE](Script/mihomo/LICENSE)。
- 第三方资源：`Ruleset`、`icon`、`Docker` 中的规则、图标、镜像与示例来自互联网开源项目，版权归各自原作者所有，按其原始许可证及授权范围使用。本仓库不对其重新授权，也不改变其许可条件，不主张其归本仓库所有。

## 免责声明

本仓库内容仅供学习与研究使用，按“现状”提供，不保证其合法性、准确性、完整性和有效性。使用者应自行判断内容的适用性与合法性，并自行承担使用所产生的任何损失、隐私泄漏或其他后果。第三方资源的使用同时受其原始授权协议约束。

## 特别说明

- 禁止 FORK。
- 禁止任何形式的转载或发布至国内平台。
- 请勿将本仓库内容用于商业或非法目的，否则后果自负。
- 请在下载后 24 小时内从计算机或手机中完全删除相关内容。
- 以上要求针对本仓库及其原创内容；第三方资源以各自原作者的要求为准，本仓库不代其设定或扩大限制。
- 保留随时更改或补充上述声明的权利；一旦使用并复制本仓库的任何文件，即视为已接受本声明。

## 特别鸣谢

内核与规则：MetaCubeX 的 [mihomo](https://github.com/MetaCubeX/mihomo) 与 [meta-rules-dat](https://github.com/MetaCubeX/meta-rules-dat)。

图标：[Orz-3/mini](https://github.com/Orz-3/mini)。

Docker 部署示例：[jeessy2/ddns-go](https://github.com/jeessy2/ddns-go)、[gogs/gogs](https://github.com/gogs/gogs)、[jc21/nginx-proxy-manager](https://github.com/jc21/nginx-proxy-manager)、[Sub-Store](https://github.com/sub-store-org/Sub-Store)、[Script-Hub](https://github.com/Script-Hub-Org/Script-Hub)。

面板：[Zephyruso/zashboard](https://github.com/Zephyruso/zashboard)。
