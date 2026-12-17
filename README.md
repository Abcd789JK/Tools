# Tools

自用的杂项仓库：Surge 规则、Bash 脚本、几篇 Linux 教程。内容大多收集自互联网开源项目，我只做整理。

> [!IMPORTANT]
> mihomo 安装和管理脚本已经搬到 [mihomo_scripts](https://github.com/Abcd789JK/mihomo_scripts)，以后在那边维护。装 mihomo 去那边，这个仓库不再提供安装脚本。

## 仓库里有什么

- `Ruleset/Surge/`：4 个静态规则列表，手动维护，不自动更新。
- `Script/Bash/`：5 个运维脚本，仓库同步、模块转换下载、证书申请。用法见 [Bash 脚本说明](Script/Bash/README.md)。
- `Script/README_CN.md`：Linux 装 mihomo 的图文教程，PVE/LXC 直通 TUN 的步骤在里面。
- `Tutorial/`：AdGuardHome、SNMP、Proxmox VE 换源和硬件直通，4 篇。
- `Picture/`：图片，没什么用处说明，就是放着。

## 用法

装 mihomo（root 执行）：

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Abcd789JK/mihomo_scripts/main/install.sh)
```

PVE / LXC 容器要先直通 TUN，不然 TUN 模式起不来，步骤在 [Linux 系统安装 mihomo 教程](Script/README_CN.md)。

Surge 规则从 `Ruleset/Surge/` 拿文件自己导入。静态文件，不会跟着上游更新，介意这点的别用。

教程直接看文件：

- [Linux 系统安装 mihomo 教程](Script/README_CN.md)
- [Linux 系统安装 AdGuardHome](Tutorial/Linux%20%E7%B3%BB%E7%BB%9F%E5%AE%89%E8%A3%85%20AdGuardHome%20%E6%95%99%E7%A8%8B.md)
- [Linux 系统安装 SNMP](Tutorial/Linux%20%E7%B3%BB%E7%BB%9F%E5%AE%89%E8%A3%85%20SNMP%20%E6%95%99%E7%A8%8B.md)
- [Proxmox VE 系统换源](Tutorial/Proxmox%20VE%20%E7%B3%BB%E7%BB%9F%E6%8D%A2%E6%BA%90%E6%95%99%E7%A8%8B.md)
- [Proxmox VE 系统直通硬件](Tutorial/Proxmox%20VE%20%E7%B3%BB%E7%BB%9F%E7%9B%B4%E9%80%9A%E7%A1%AC%E4%BB%B6%E6%95%99%E7%A8%8B.md)

更新不定期，想起来就改。改了什么看提交记录。

## Fork 后自己跑

`Fork.yml` 定时拉 mihomo 的 `.mrs` 规则。Fork 后不会自己更新，要手动开一次：

1. 在 fork 的 Actions 页把 workflow Enable。公开仓库 fork 后定时任务默认禁用，不开就不跑。
2. Settings → Actions → General → Workflow permissions 选 Read and write permissions，不然跑完推不回去。
3. 规则来源在 `.github/ruleset-sources.conf`，加删改那一个文件就行，格式看文件头注释，不用动 yml。
4. Telegram 通知可选。不配 secret 自动跳过；要通知就加 `TELEGRAM_TOKEN` 和 `TELEGRAM_CHAT_ID` 两个 secret。

## 常见问题

**mihomo 从哪装？**

[mihomo_scripts](https://github.com/Abcd789JK/mihomo_scripts)。这个仓库里的旧脚本别再用了。

**PVE / LXC 里装不上或跑不起来？**

多半是 TUN 没直通。按[教程](Script/README_CN.md)先把 `/dev/net/tun` 直通进容器。

**Surge 规则为什么不自动更新？**

静态文件，本来就不自动更新。需要自动更新的规则集去看我的另一个仓库。

**有问题去哪反馈？**

提 Issue，写清用的哪个文件、系统和客户端版本、操作步骤和报错。信息不全我没法定位。

## 版权与授权

我自己写的 README、脚本和教程，版权归我，保留所有权利，见 [LICENSE](LICENSE)。

`Ruleset/` 里的规则来自互联网开源项目，版权归各原作者，按他们原始的许可证用。我不重新授权，也不改变许可条件。

## 免责声明

内容按现状提供，仅供学习研究，不保证合法性、准确性、完整性和有效性。用不用、怎么用自己判断，出了问题自己承担。第三方资源同时受其原始授权约束。

## 特别说明

- 禁止转载或发布到国内平台。
- 不要用于商业或非法目的，后果自负。
- 下载后 24 小时内从计算机或手机中完全删除。
- 以上针对本仓库和原创内容；第三方资源以原作者要求为准，我不替他们设定或扩大限制。
- 保留随时更改或补充本声明的权利。复制了本仓库任何文件，即视为接受本声明。

## 鸣谢

- 内核：[mihomo](https://github.com/MetaCubeX/mihomo)
