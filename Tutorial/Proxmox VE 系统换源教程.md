# Proxmox VE 换源教程

按 PVE 9（Debian 13 trixie）写，在节点 Shell 里以 root 执行。PVE 8 已于 2026 年 8 月停止支持，还在 8 的先升级，下面的命令不要直接套。SSH 工具推荐 [MobaXterm](https://mobaxterm.mobatek.net/download.html)、[FinalShell](https://www.hostbuf.com/t/988.html)。

源用清华。想用中科大，把命令里的 `mirrors.tuna.tsinghua.edu.cn` 换成 `mirrors.ustc.edu.cn`，路径一样。

## Debian 源

PVE 9 的源是 deb822 格式，文件在 `/etc/apt/sources.list.d/debian.sources`，整份覆盖：

```bash
cat > /etc/apt/sources.list.d/debian.sources <<'EOF'
Types: deb
URIs: https://mirrors.tuna.tsinghua.edu.cn/debian
Suites: trixie trixie-updates trixie-backports
Components: main contrib non-free non-free-firmware
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg

Types: deb
URIs: https://mirrors.tuna.tsinghua.edu.cn/debian-security
Suites: trixie-security
Components: main contrib non-free non-free-firmware
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg
EOF
```

LXC 里的 Debian 13 同样适用。Debian 12 把 `trixie` 换成 `bookworm`。

## PVE 无订阅源

先禁用企业源，不然 `apt update` 报 401：

```bash
echo 'Enabled: no' >> /etc/apt/sources.list.d/pve-enterprise.sources
```

再加无订阅源：

```bash
cat > /etc/apt/sources.list.d/proxmox.sources <<'EOF'
Types: deb
URIs: https://mirrors.tuna.tsinghua.edu.cn/proxmox/debian/pve
Suites: trixie
Components: pve-no-subscription
Signed-By: /usr/share/keyrings/proxmox-archive-keyring.gpg
EOF
```

## Ceph 源

不用 Ceph 可以跳过换源，但企业 Ceph 源不处理一样报 401，二选一。

直接禁用：

```bash
echo 'Enabled: no' >> /etc/apt/sources.list.d/ceph.sources
```

或换成无订阅源。先看原来是 `ceph-squid` 还是 `ceph-tentacle`，保持不变，只换镜像和 Components：

```bash
grep URIs /etc/apt/sources.list.d/ceph.sources

cat > /etc/apt/sources.list.d/ceph.sources <<'EOF'
Types: deb
URIs: https://mirrors.tuna.tsinghua.edu.cn/proxmox/debian/ceph-tentacle
Suites: trixie
Components: no-subscription
Signed-By: /usr/share/keyrings/proxmox-archive-keyring.gpg
EOF
```

上面按 `ceph-tentacle` 写。9.0 / 9.1 装的是 `ceph-squid`，把 `tentacle` 换成 `squid`。

## LXC 模板源

```bash
echo 'aplinfo_url: https://mirrors.tuna.tsinghua.edu.cn/proxmox/images/aplinfo-pve-9.dat' >> /etc/pve/datacenter.cfg
```

`datacenter.cfg` 里已有 `aplinfo_url` 的改那一行，不要重复加。

## 删除订阅弹窗

```bash
sed -i.bak "s/checked_command: function (orig_cmd) {/checked_command: function (orig_cmd) { orig_cmd(); return;/" /usr/share/javascript/proxmox-widget-toolkit/proxmoxlib.js && systemctl restart pveproxy.service
grep -c 'orig_cmd(); return;' /usr/share/javascript/proxmox-widget-toolkit/proxmoxlib.js
```

`grep` 输出 `1` 才算改上，输出 `0` 说明版本变了、命令没匹配上。执行完浏览器强制刷新（Ctrl + Shift + R）。`proxmox-widget-toolkit` 更新后弹窗会回来，重新执行一遍。

## 更新系统

```bash
apt update && apt dist-upgrade -y
```

`apt update` 不报 401、404，换源就成了。
