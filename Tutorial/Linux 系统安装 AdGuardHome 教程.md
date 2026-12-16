# Linux 系统安装 AdGuardHome 教程

适用于 Alpine、Debian、Ubuntu。SSH 工具推荐 [MobaXterm](https://mobaxterm.mobatek.net/download.html)、[FinalShell](https://www.hostbuf.com/t/988.html)。

升级更新前先换好源，[点这里看 LXC 源](https://github.com/axcsz/Collect/wiki/Proxmox-VE-%E7%B3%BB%E7%BB%9F-%E6%8D%A2%E6%BA%90%E6%95%99%E7%A8%8B)。用第三方工具登录的，先开启允许登录，[点这里看怎么开](https://github.com/axcsz/Collect/wiki/Linux-%E7%B3%BB%E7%BB%9F-ROOT-%E8%BF%9C%E7%A8%8B%E7%99%BB%E9%99%86%E5%BC%80%E5%90%AF%E6%95%99%E7%A8%8B)。

## Debian / Ubuntu

更新系统：

```bash
apt update && apt dist-upgrade -y
```

装依赖：

```bash
apt install -y curl git wget nano
```

一键安装：

```bash
curl -s -S -L https://raw.githubusercontent.com/AdguardTeam/AdGuardHome/master/scripts/install.sh | sh -s -- -v
```

国内加速地址：

```bash
curl -s -S -L https://mirror.ghproxy.com/https://raw.githubusercontent.com/AdguardTeam/AdGuardHome/master/scripts/install.sh | sh -s -- -v
```

## Alpine

更新系统：

```bash
apk update && apk upgrade
```

装依赖：

```bash
apk add curl
```

一键安装：

```bash
curl -s -S -L https://raw.githubusercontent.com/AdguardTeam/AdGuardHome/master/scripts/install.sh | sh -s -- -v
```
