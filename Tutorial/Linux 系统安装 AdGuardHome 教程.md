# Linux 系统安装 AdGuardHome 教程

适用于 Alpine、Debian、Ubuntu，以 root 执行。SSH 工具推荐 [MobaXterm](https://mobaxterm.mobatek.net/download.html)、[FinalShell](https://www.hostbuf.com/t/988.html)。

## Debian / Ubuntu

装依赖：

```bash
apt update && apt install -y curl
```

一键安装：

```bash
curl -s -S -L https://raw.githubusercontent.com/AdguardTeam/AdGuardHome/master/scripts/install.sh | sh -s -- -v
```

国内直连 `raw.githubusercontent.com` 不通的话，先让机器走代理再装。脚本是直接执行的，别用网上找的加速镜像。

Ubuntu 的 `systemd-resolved` 占着 53 端口，AdGuardHome 的 DNS 起不来，装完处理一下。Debian 一般没这个问题，先 `ss -tulpn | grep :53` 看有没有输出，没有就跳过：

```bash
mkdir -p /etc/systemd/resolved.conf.d
cat > /etc/systemd/resolved.conf.d/adguardhome.conf <<'EOF'
[Resolve]
DNS=127.0.0.1
DNSStubListener=no
EOF
ln -sf /run/systemd/resolve/resolv.conf /etc/resolv.conf
systemctl restart systemd-resolved
systemctl restart AdGuardHome
```

## Alpine

```bash
apk update && apk add curl
curl -s -S -L https://raw.githubusercontent.com/AdguardTeam/AdGuardHome/master/scripts/install.sh | sh -s -- -v
```

脚本会自动注册 OpenRC 服务。

## 装完初始化

浏览器打开 `http://机器IP:3000`，按向导设管理员帐号、DNS 监听 53 端口、管理页面端口。设完把路由器 DHCP 下发的 DNS 改成这台机器的 IP。

看服务状态：Debian / Ubuntu 用 `systemctl status AdGuardHome`，Alpine 用 `rc-service AdGuardHome status`。
