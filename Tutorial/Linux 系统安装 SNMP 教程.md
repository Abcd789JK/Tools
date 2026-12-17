# Linux 系统安装 SNMP 教程

适用于 Alpine、Debian、Ubuntu，以 root 执行。SSH 工具推荐 [MobaXterm](https://mobaxterm.mobatek.net/download.html)、[FinalShell](https://www.hostbuf.com/t/988.html)。

community 相当于密码，不要用 `public`，161 端口不要对公网开，只允许局域网。

## 安装

Debian / Ubuntu：

```bash
apt update && apt install -y snmpd snmp
```

Alpine：

```bash
apk update && apk add net-snmp net-snmp-tools
```

## 配置

三个系统一样。备份原配置，写入最小配置，`改成你自己的community` 和局域网段换成自己的：

```bash
cp /etc/snmp/snmpd.conf /etc/snmp/snmpd.conf.bak
cat > /etc/snmp/snmpd.conf <<'EOF'
agentaddress udp:161,udp6:161
rocommunity 改成你自己的community 10.0.0.0/24
rocommunity 改成你自己的community 127.0.0.1
EOF
```

## 启动

Debian / Ubuntu：

```bash
systemctl enable --now snmpd
systemctl status snmpd
```

Alpine：

```bash
rc-update add snmpd default
rc-service snmpd restart
```

改完配置重启服务才生效，Debian / Ubuntu 用 `systemctl restart snmpd`。

## 验证

```bash
snmpget -v2c -c 改成你自己的community 127.0.0.1 1.3.6.1.2.1.1.1.0
```

有返回就通了。
