# Tools

汇总 mihomo 与 Surge 的规则集、配置示例、部署脚本和 Linux 教程，内容多收集自互联网开源项目。

| 内容 | 数量 / 版本 |
| --- | --- |
| mihomo 规则 | 36 个 geosite / geoip 的 mrs 规则 |
| Surge 规则 | 4 个静态规则列表 |
| 配置示例 | mihomo 通用、Windows、去广告，以及 sing-box 1.12.x |
| Docker 部署 | ddns-go、Gogs、Nginx Proxy Manager、Script-Hub、Sub-Store |

> [!IMPORTANT]
> **mihomo 脚本已迁移。** mihomo 安装与管理脚本的后续维护已转入 [mihomo_scripts](https://github.com/Abcd789JK/mihomo_scripts)，请以该仓库说明为准。本仓库 `Script/mihomo/` 与 `Service/` 是迁移前的过渡副本（`install.sh` 2.5.4），不再更新，后续随迁移删除，请勿再从本仓库安装。

## 目录

- [Tools](#tools)
  - [目录](#目录)
  - [快速上手](#快速上手)
  - [项目简介](#项目简介)
  - [目录结构](#目录结构)
  - [使用说明](#使用说明)
    - [mihomo](#mihomo)
    - [Surge](#surge)
    - [Docker](#docker)
    - [脚本](#脚本)
    - [教程](#教程)
  - [更新说明](#更新说明)
  - [常见问题](#常见问题)
  - [版权与授权](#版权与授权)
  - [免责声明](#免责声明)
  - [特别说明](#特别说明)
  - [特别鸣谢](#特别鸣谢)

## 快速上手

先按你的需求选一条路径，具体说明见[使用说明](#使用说明)。

| 你想做什么 | 从哪里开始 |
| --- | --- |
| 安装 mihomo | 去 [mihomo_scripts](https://github.com/Abcd789JK/mihomo_scripts)，不要从本仓库安装 |
| 使用 mihomo 规则或配置 | 看 `Ruleset/mihomo/` 和 `Config/` |
| 使用 Surge 规则 | 取用 `Ruleset/Surge/` 中的规则列表，自行导入 |
| 部署 Docker 服务 | 进入 `Docker/` 对应子目录，按其中的文件部署 |
| 查 Linux 教程 | 看 `Tutorial/`，或下方教程列表 |

安装 mihomo（以新仓库为准）：

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Abcd789JK/mihomo_scripts/main/install.sh)
```

## 项目简介

本项目汇总 mihomo 与 Surge 的规则集、配置示例、部署脚本和 Linux 教程，内容多收集自互联网开源项目。

- 规则：`Ruleset/mihomo/` 收录 36 个 geosite / geoip 的 mrs 规则；`Ruleset/Surge/` 收录 4 个静态规则列表。

- 配置：`Config/` 提供 mihomo 通用配置、Windows 配置、去广告配置与 sing-box 1.12.x 配置示例，均基于 MetaCubeX 官方示例调整。

- 脚本：`Script/Bash/` 为服务器运维与仓库同步脚本；`Script/mihomo/` 为 mihomo 安装与管理脚本的过渡副本。

- 部署：`Docker/` 收录 ddns-go、Gogs、Nginx Proxy Manager、Script-Hub、Sub-Store 的 Compose 文件与部署命令。

- 教程：`Tutorial/` 收录 AdGuardHome、SNMP、Proxmox VE 换源与硬件直通教程。

- 资源：`icon/` 提供 `Color` 彩色与 `Alpha` 灰度两套图标及 `sp/` 清单 JSON；`Picture/` 为图片资源。

维护方向：规则随上游自动更新，配置与教程按需手工维护，mihomo 脚本的后续维护已转入 [mihomo_scripts](https://github.com/Abcd789JK/mihomo_scripts)。

## 目录结构

| 目录 | 内容 |
| --- | --- |
| [`Config/`](https://github.com/Abcd789JK/Tools/blob/main/Config) | mihomo 配置示例（通用、Windows、去广告）与 sing-box 1.12.x 配置 |
| [`Docker/`](https://github.com/Abcd789JK/Tools/blob/main/Docker) | ddns-go、Gogs、Nginx Proxy Manager、Script-Hub、Sub-Store 的 Compose 文件与部署命令 |
| [`Ruleset/`](https://github.com/Abcd789JK/Tools/blob/main/Ruleset) | mihomo 的 geosite / geoip 规则与 Surge 规则列表 |
| [`Script/`](https://github.com/Abcd789JK/Tools/blob/main/Script) | mihomo 脚本过渡副本、Bash 运维与仓库同步脚本 |
| [`Service/`](https://github.com/Abcd789JK/Tools/blob/main/Service) | mihomo 的 systemd 与 OpenRC 服务文件（过渡副本） |
| [`Tutorial/`](https://github.com/Abcd789JK/Tools/blob/main/Tutorial) | Linux 相关教程 |
| [`icon/`](https://github.com/Abcd789JK/Tools/blob/main/icon) | 客户端图标（彩色、灰度）与清单 JSON |
| [`Picture/`](https://github.com/Abcd789JK/Tools/blob/main/Picture) | 图片资源 |

## 使用说明

### mihomo

安装脚本已迁移至 [mihomo_scripts](https://github.com/Abcd789JK/mihomo_scripts)，以该仓库说明为准：

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Abcd789JK/mihomo_scripts/main/install.sh)
```

本仓库 `Script/mihomo/` 与 `Service/` 是迁移前的过渡副本（`install.sh` 2.5.4），不再更新，后续随迁移删除，请勿再从本仓库安装。

PVE / LXC 容器需先直通 TUN，步骤见 [Linux 系统安装 mihomo 教程](https://github.com/Abcd789JK/Tools/blob/main/Script/README_CN.md)。

规则与配置从 `Ruleset/mihomo/` 和 `Config/` 取用；配置示例基于 MetaCubeX 官方示例调整，sing-box 配置对应 1.12.x。

### Surge

从 `Ruleset/Surge/` 取用规则列表，为静态文件，需自行维护与导入。

### Docker

进入对应子目录，按其中的 `docker-compose.yml` 与 `Docker 命令.txt` 部署，镜像版本以文件内标注为准。

### 脚本

`Script/Bash/` 下各脚本的用途、参数与配置方式见 [Bash 运维脚本](https://github.com/Abcd789JK/Tools/blob/main/Script/Bash/README.md)。

### 教程

- [Linux 系统安装 mihomo 教程](https://github.com/Abcd789JK/Tools/blob/main/Script/README_CN.md)
- [Linux 系统安装 AdGuardHome](https://github.com/Abcd789JK/Tools/blob/main/Tutorial/Linux%20%E7%B3%BB%E7%BB%9F%E5%AE%89%E8%A3%85%20AdGuardHome%20%E6%95%99%E7%A8%8B.md)
- [Linux 系统安装 SNMP](https://github.com/Abcd789JK/Tools/blob/main/Tutorial/Linux%20%E7%B3%BB%E7%BB%9F%E5%AE%89%E8%A3%85%20SNMP%20%E6%95%99%E7%A8%8B.md)
- [Proxmox VE 系统换源](https://github.com/Abcd789JK/Tools/blob/main/Tutorial/Proxmox%20VE%20%E7%B3%BB%E7%BB%9F%E6%8D%A2%E6%BA%90%E6%95%99%E7%A8%8B.md)
- [Proxmox VE 系统直通硬件](https://github.com/Abcd789JK/Tools/blob/main/Tutorial/Proxmox%20VE%20%E7%B3%BB%E7%BB%9F%E7%9B%B4%E9%80%9A%E7%A1%AC%E4%BB%B6%E6%95%99%E7%A8%8B.md)

## 更新说明

- 规则：随上游自动更新。
- 配置与教程：按需手工维护。
- mihomo 脚本：已迁移至 [mihomo_scripts](https://github.com/Abcd789JK/mihomo_scripts)，本仓库的过渡副本不再更新。

具体的更新时间和内容以仓库的提交记录为准。

## 常见问题

**mihomo 脚本应该从哪里安装？**

从 [mihomo_scripts](https://github.com/Abcd789JK/mihomo_scripts) 安装。本仓库 `Script/mihomo/` 与 `Service/` 是过渡副本（`install.sh` 2.5.4），不再更新，请勿再从本仓库安装。

**在 PVE / LXC 容器里装不上或跑不起来怎么办？**

PVE / LXC 容器需先直通 TUN，步骤见 [Linux 系统安装 mihomo 教程](https://github.com/Abcd789JK/Tools/blob/main/Script/README_CN.md)。

**Surge 规则为什么没有自动更新？**

`Ruleset/Surge/` 中的规则列表为静态文件，需自行维护与导入，不随上游自动更新。

**Docker 服务部署失败怎么办？**

先核对对应子目录中的 `docker-compose.yml` 与 `Docker 命令.txt`，镜像版本以文件内标注为准；仍无法解决时，按下方方式反馈。

**发现问题或教程看不懂，去哪里反馈？**

请在本仓库的 Issues 页面反馈，并尽量写清：用的是哪个目录或文件、你的系统与客户端版本、完整的操作步骤和报错信息。信息越完整，越容易定位问题。

## 版权与授权

- 原创内容：本仓库自行编写的 README、Bash 脚本、配置整理与教程文字，版权归作者所有，保留所有权利，授权范围见 [LICENSE](https://github.com/Abcd789JK/Tools/blob/main/LICENSE)。

- 过渡副本：`Script/mihomo/` 与 `Service/` 下的脚本是 `mihomo_scripts` 的过渡副本，按 MIT 许可证使用，版权归 Abcd789JK，许可原文见 [Script/mihomo/LICENSE](https://github.com/Abcd789JK/Tools/blob/main/Script/mihomo/LICENSE)。

- 第三方资源：`Ruleset/`、`icon/`、`Docker/` 中的规则、图标、镜像与示例来自互联网开源项目，版权归各自原作者所有，按其原始许可证及授权范围使用。本仓库不对其重新授权，也不改变其许可条件，不主张其归本仓库所有。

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

- 内核与规则：[mihomo](https://github.com/MetaCubeX/mihomo)、[meta-rules-dat](https://github.com/MetaCubeX/meta-rules-dat)
- 图标：[Orz-3/mini](https://github.com/Orz-3/mini)
- Docker 部署示例：[jeessy2/ddns-go](https://github.com/jeessy2/ddns-go)、[gogs/gogs](https://github.com/gogs/gogs)、[jc21/nginx-proxy-manager](https://github.com/jc21/nginx-proxy-manager)、[Sub-Store](https://github.com/sub-store-org/Sub-Store)、[Script-Hub](https://github.com/Script-Hub-Org/Script-Hub)
- 面板：[Zephyruso/zashboard](https://github.com/Zephyruso/zashboard)
