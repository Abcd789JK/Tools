# Linux 系统安装 SNMP 教程

适用于 Alpine、Debian、Ubuntu。SSH 工具推荐 [MobaXterm](https://mobaxterm.mobatek.net/download.html)、[FinalShell](https://www.hostbuf.com/t/988.html)。

升级更新前先换好源，[点这里看 LXC 源](https://github.com/axcsz/Collect/wiki/Proxmox-VE-%E7%B3%BB%E7%BB%9F-%E6%8D%A2%E6%BA%90%E6%95%99%E7%A8%8B)。

## Debian / Ubuntu

更新并安装：

```bash
apt update
apt install snmp snmpd -y
```

改配置，打开 `/etc/snmp/snmpd.conf`，找到这一行：

```bash
nano /etc/snmp/snmpd.conf

agentaddress  127.0.0.1,[::1]
```

改成：

```bash
agentaddress  udp:161,udp6:161
```

重启并查看状态：

```bash
systemctl restart snmpd
systemctl status snmpd
```
