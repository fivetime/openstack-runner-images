#!/usr/bin/env bash
# 给刚构建出的镜像打上 RaaS 需要的属性。
#
# **必须跑,而且必须由脚本跑。** packer 的 openstack builder(v1.1.4)设不了
# 镜像属性 —— image_metadata / image_properties 这两个名字它都不认,只接受
# image_tags,而 Glance 的 tag 不是 property。所以属性只能在构建之后打。
#
# 靠人记得的后果已经发生过:2026-08-23 构建的 ubuntu-26.04 镜像没有 raas_os,
# 于是它对目录**完全不可见** —— 没有报错、没有告警,只是那个 OS 永远开不出
# 机器。同一批的 24.04 有,因为那次记得了。
#
# 两个属性各自的作用:
#   raas_os          目录用它把镜像匹配到 flavor 的 raas:os。缺了=镜像不存在。
#   hypervisor_type  缺了会被调度到 Incus 节点,报 "Bad image format"。
set -euo pipefail

usage() { echo "用法: $0 <镜像名或ID> <raas_os,如 ubuntu-24.04>" >&2; exit 2; }
[ $# -eq 2 ] || usage
IMAGE=$1
RAAS_OS=$2

openstack image set \
    --property raas_os="${RAAS_OS}" \
    --property hypervisor_type=qemu \
    --property hw_disk_bus=virtio \
    "${IMAGE}"

# 磁盘总线必须是 virtio-blk,固件用 BIOS(2026-12-05)。
#
# 从 Nova 构建(openstack source)出的镜像是快照,会继承底图的 hw_* 属性。Glance 里
# 26.04 的底图带着 hw_disk_bus=scsi、hw_scsi_model=virtio-scsi、hw_firmware_type=uefi,
# 照搬过来的话机器能起、runner 也能跑,但 BuildKit/podman 线的 agent 只在
# /dev/disk/by-id/virtio-<卷前缀>* 下找 Cinder 缓存卷 —— virtio-scsi 下卷叫
# scsi-0QEMU_...,agent 永远找不到卷,每个租户的构建都失败。一律对齐现行镜像。
for prop in hw_scsi_model hw_firmware_type; do
    if openstack image show "${IMAGE}" -f json \
        | python3 -c 'import sys,json;sys.exit(0 if sys.argv[1] in json.load(sys.stdin)["properties"] else 1)' "${prop}"; then
        openstack image unset --property "${prop}" "${IMAGE}"
    fi
done

# 核实,而不是相信 set 的退出码:属性名打错时它照样成功,
# 只是打上了一个没人读的属性。
got=$(openstack image show "${IMAGE}" -f json \
      | python3 -c 'import sys,json;p=json.load(sys.stdin)["properties"];print(p.get("raas_os",""),p.get("hw_disk_bus",""),p.get("hw_scsi_model","-"),p.get("hw_firmware_type","-"))')
if [ "${got}" != "${RAAS_OS} virtio - -" ]; then
    echo "属性没有落对:读回来是 '${got}',期望 '${RAAS_OS} virtio - -'(raas_os hw_disk_bus hw_scsi_model hw_firmware_type)" >&2
    exit 1
fi
echo "ok: ${IMAGE} raas_os=${RAAS_OS} hypervisor_type=qemu hw_disk_bus=virtio (no scsi model, BIOS)"
