# Tools

> mihomo / Surge 规则集、部署脚本与 Linux 教程合集，规则由 GitHub Actions 定时从上游同步。

> [!WARNING]
>
> **禁止 FORK**

> [!CAUTION]
>
> **禁止任何形式的转载或发布至国内平台**

> [!IMPORTANT]
>
> 任何以任何方式查看此项目的人或直接或间接使用该项目的使用者都应仔细阅读此声明。
>
> 保留随时更改或补充此免责声明的权利。
>
> 一旦使用并复制了该项目的任何文件，则视为您已接受此免责声明.

## 致敬开源精神 净化网络环境

## 目录

- [仓库结构](#仓库结构)
- [快速开始](#快速开始)
- [自动更新](#自动更新)
- [特别说明](#特别说明)
- [特别鸣谢](#特别鸣谢)
- [许可](#许可)

## 仓库结构

| 目录 | 内容 |
| --- | --- |
| `Config/` | mihomo 配置示例（`mihomo.yaml`、`mihomo-win.yaml`、`mihomo_reject.yaml`）与 sing-box 配置 |
| `Docker/` | ddns-go、Gogs、Nginx Proxy Manager、Script-Hub、Sub-Store 的 Compose 文件与部署命令 |
| `Ruleset/` | mihomo 规则（geosite / geoip `.mrs`）与 Surge 规则列表 |
| `Script/` | mihomo 安装与管理脚本（过渡副本，待删除）、Bash 运维脚本与仓库同步脚本 |
| `Service/` | mihomo 的 systemd 与 OpenRC 服务文件（过渡副本） |
| `Tutorial/` | Linux 教程：AdGuardHome、SNMP、Proxmox VE 换源与硬件直通 |
| `icon/` | 客户端图标，分彩色与透明两套，附图标清单 JSON |
| `Picture/` | 图片资源 |

## 快速开始

### mihomo 一键脚本

安装脚本已迁移到 [mihomo_scripts](https://github.com/Abcd789JK/mihomo_scripts)，新版本与新教程以该仓库为准：

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Abcd789JK/mihomo_scripts/main/install.sh)
```

> 本仓库 `Script/mihomo/` 与 `Service/` 是迁移前的过渡副本（`install.sh` 2.5.4），不再更新，后续随迁移删除，请勿再从本仓库安装。PVE / LXC 容器需先直通 TUN，步骤见 [Linux 系统安装 mihomo 教程](Script/README_CN.md)。

### 教程

- [Linux 系统安装 mihomo 教程](Script/README_CN.md)
- [Bash 运维脚本](Script/Bash/README.md)
- [Linux 系统安装 AdGuardHome](Tutorial/Linux%20系统安装%20AdGuardHome%20教程.md)
- [Linux 系统安装 SNMP](Tutorial/Linux%20系统安装%20SNMP%20教程.md)
- [Proxmox VE 系统换源](Tutorial/Proxmox%20VE%20系统换源教程.md)
- [Proxmox VE 系统直通硬件](Tutorial/Proxmox%20VE%20系统直通硬件教程.md)

## 自动更新

`.github/workflows/Fork.yml` 每 12 小时运行一次（UTC 00:15、12:15，北京时间 08:15、20:15），从 [MetaCubeX/meta-rules-dat](https://github.com/MetaCubeX/meta-rules-dat) 拉取 36 个 geosite / geoip 规则文件到 `Ruleset/mihomo/`，有变更时自动提交并推送；也可在 Actions 页面手动触发。`Ruleset/Surge/` 下的规则列表为静态文件，不参与自动同步。

## 特别说明

- 本库中内容均收集于互联网开源项目，在此对原作者表示衷心的感谢。同时，我们谴责将他人内容标注为自己原创的行为。

- 本项目涉及的脚本仅用于资源共享和学习研究，不能保证其合法性，准确性，完整性和有效性，请根据情况自行判断.

- 间接使用该项目的任何用户，包括但不限于建立VPS或在某些行为违反国家/地区法律或相关法规的情况下进行传播, 本项目对于由此引起的任何隐私泄漏或其他后果概不负责.

- 请勿将本项目的任何内容用于商业或非法目的，否则后果自负.

- 如果任何单位或个人认为该项目的脚本可能涉嫌侵犯其权利，则应及时通知并提供身份证明，所有权证明，我将在收到认证文件后删除相关脚本.

- 对任何脚本问题概不负责，包括但不限于由任何脚本错误导致的任何损失或损害.

- 您必须在下载后的24小时内从计算机或手机中完全删除以上内容.

## 特别鸣谢

- [MetaCubeX/mihomo](https://github.com/MetaCubeX/mihomo)：代理内核
- [MetaCubeX/meta-rules-dat](https://github.com/MetaCubeX/meta-rules-dat)：geosite / geoip 规则
- [Orz-3/mini](https://github.com/Orz-3/mini)：图标资源
- [jeessy2/ddns-go](https://github.com/jeessy2/ddns-go)、[gogs/gogs](https://github.com/gogs/gogs)、[jc21/nginx-proxy-manager](https://github.com/jc21/nginx-proxy-manager)、[Sub-Store](https://github.com/sub-store-org/Sub-Store)、[Script-Hub](https://github.com/Script-Hub-Org/Script-Hub)：Docker 部署示例
- [Zephyruso/zashboard](https://github.com/Zephyruso/zashboard)：mihomo 面板

## 许可

原创内容版权归作者所有，仅授权个人学习研究使用；第三方规则与图标版权归各自原作者。完整条款见 [LICENSE](LICENSE)。
