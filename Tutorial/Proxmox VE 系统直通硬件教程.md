# Proxmox VE 直通硬件教程

在 PVE 节点的 Shell 里操作。SSH 工具推荐 [MobaXterm](https://mobaxterm.mobatek.net/download.html)、[FinalShell](https://www.hostbuf.com/t/988.html)。

## 开启 IOMMU

编辑 grub 配置：

```bash
nano /etc/default/grub
```

找到这一行：

```bash
GRUB_CMDLINE_LINUX_DEFAULT="quiet"
```

Intel CPU 改成下面这样，保存退出（Ctrl + X，再按 Y，回车）：

```bash
PVE 8.X
GRUB_CMDLINE_LINUX_DEFAULT="quiet intel_iommu=on"
PVE 7.X
GRUB_CMDLINE_LINUX_DEFAULT="quiet intel_iommu=on video=efifb:off,vesafb:off pcie_acs_override=downstream,multifunction"
```

AMD CPU 改成下面这样，保存退出（Ctrl + X，再按 Y，回车）：

```bash
PVE 8.X
GRUB_CMDLINE_LINUX_DEFAULT="quiet amd_iommu=on"
PVE 7.X
GRUB_CMDLINE_LINUX_DEFAULT="quiet amd_iommu=on video=efifb:off,vesafb:off pcie_acs_override=downstream,multifunction"
```

## 加载直通模块

PVE 7.X 需要。编辑 `/etc/modules`：

```bash
nano /etc/modules
```

把下面内容全部粘贴进去，保存退出（Ctrl + X，再按 Y，回车）：

```bash
vfio
vfio_iommu_type1
vfio_pci
vfio_virqfd
coretemp
it87 
```

## HDMI 输出黑名单

不需要的可以不设。编辑黑名单文件：

```bash
nano /etc/modprobe.d/pve-blacklist.conf
```

把下面内容全部粘贴进去，保存退出（Ctrl + X，再按 Y，回车）：

```bash
blacklist i915
blacklist snd_hda_intel
```

## 更新配置并重启

一行一行复制执行：

```bash
update-grub
update-initramfs -u -k all
reboot
```

重启后更新系统：

```bash
apt update && apt dist-upgrade -y
```

## 导入 IMG 镜像

把 IMG 上传到 local-ISO 后，在 PVE 的 Shell 里执行。`100` 换成你的实际 ID，`替换文件名` 换成实际文件名。

```bash
qm importdisk 100 /var/lib/vz/template/iso/替换文件名.img local-lvm
```
