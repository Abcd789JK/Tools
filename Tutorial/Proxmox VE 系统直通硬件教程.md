# Proxmox VE 直通硬件教程

按 PVE 9 写，在节点 Shell 里以 root 执行。SSH 工具推荐 [MobaXterm](https://mobaxterm.mobatek.net/download.html)、[FinalShell](https://www.hostbuf.com/t/988.html)。

## BIOS 先开虚拟化

Intel 开 VT-d，AMD 开 IOMMU / AMD-Vi。PVE 9 的内核默认已开启 IOMMU，不用再加 `intel_iommu=on` / `amd_iommu=on`。

可选加 `iommu=pt`，直通设备少一层地址转换。ext4 / LVM 安装是 GRUB，改 `/etc/default/grub` 里那行，保存后执行 `update-grub`：

```bash
GRUB_CMDLINE_LINUX_DEFAULT="quiet iommu=pt"
```

ZFS + UEFI 安装是 systemd-boot，往 `/etc/kernel/cmdline` 那一行末尾加 `iommu=pt`，然后执行：

```bash
proxmox-boot-tool refresh
```

## 加载 VFIO 模块

```bash
cat > /etc/modules-load.d/vfio.conf <<'EOF'
vfio
vfio_iommu_type1
vfio_pci
EOF
update-initramfs -u -k all
reboot
```

`vfio_virqfd` 不用写，内核 6.2 起已并入 `vfio`。

## 验证 IOMMU

重启后看 IOMMU 开没开：

```bash
dmesg | grep -i iommu
```

再看分组，要直通的设备最好单独一组，同组的其他设备会被一起占用：

```bash
for d in /sys/kernel/iommu_groups/*/devices/*; do
  n=${d#*/iommu_groups/}; n=${n%%/*}
  printf 'Group %s: ' "$n"
  lspci -nns "${d##*/}"
done | sort -V
```

## 显卡直通黑名单

宿主机不需要显示输出时才设，按需。Intel 核显：

```bash
cat > /etc/modprobe.d/pve-blacklist.conf <<'EOF'
blacklist i915
blacklist snd_hda_intel
EOF
update-initramfs -u -k all
reboot
```

AMD 显卡把 `i915` 换成 `amdgpu`，NVIDIA 换成 `nouveau`。

## 把设备加进虚拟机

虚拟机机型选 q35，硬件 → 添加 → PCI 设备，选要直通的设备，勾上 All Functions 和 PCI-Express。直通的设备宿主机就不能用了，也不能在线迁移。

## 导入 IMG 镜像

把 IMG 上传到 local-ISO 后，在 PVE 的 Shell 里执行。`100` 换成你的实际 ID，`替换文件名` 换成实际文件名：

```bash
qm disk import 100 /var/lib/vz/template/iso/替换文件名.img local-lvm
```

导入后在虚拟机硬件里把未使用的磁盘挂载上。
