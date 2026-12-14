# Building runner images on OpenStack

Upstream `actions/runner-images` only ships an `azure-arm` Packer source.
This fork adds an `openstack` source alongside it, so the same provisioner
pipeline (and therefore the same installed toolset) can produce Glance images.

The Azure path is untouched — both sources live in the same `build` block and
are selected with `packer build -only=...`.

## What was added

| File | Purpose |
|---|---|
| `images/ubuntu/templates/source.openstack.pkr.hcl` | The `openstack` source + `required_plugins` |
| `images/ubuntu/templates/variable.openstack.pkr.hcl` | `os_*` variables (flavor, network, floating IP, …) |
| `images/ubuntu/templates/locals.openstack.pkr.hcl` | Maps `image_os` → base Glance image name |

Upstream files carrying a patch:

- `images/ubuntu/templates/build.ubuntu-{24,26}_04.pkr.hcl`
  — added `source.openstack.image` and `source.qemu.image` to the non-AWS
  branch of `sources` (upstream picks the list with `var.cloud_provider`;
  ours are selected with `-only`, `cloud_provider` stays at its default),
  kept them out of the `waagent` deprovision step with
  `except = ["openstack.image", "qemu.image"]`, and added the RaaS steps and
  our own cleanup step, all gated with `only = ["openstack.image", "qemu.image"]`.
- `images/ubuntu/scripts/build/configure-environment.sh`
  — no longer patched: upstream added the same `/etc/waagent.conf`
  file-exists check (taken as-is in the 2026-12-05 merge).
- `images/ubuntu/templates/variable.ubuntu.pkr.hcl`
  — the `raas_*` variables are appended after upstream's own.

Everything else is upstream, unmodified. Keeping the diff to new files plus
three small hunks is deliberate: `gh repo sync` / `git merge upstream/main`
stays cheap.

## Prerequisites

**Base images in Glance.** Upload the stock Ubuntu cloud images:

```bash
for rel in noble:24.04 resolute:26.04; do
  code=${rel%%:*}; ver=${rel##*:}
  curl -sSO "https://cloud-images.ubuntu.com/${code}/current/${code}-server-cloudimg-amd64.img"
  # verify against https://cloud-images.ubuntu.com/${code}/current/SHA256SUMS
  openstack image create --disk-format qcow2 --container-format bare \
    --file "${code}-server-cloudimg-amd64.img" \
    --property os_distro=ubuntu --property os_version="${ver}" \
    --property architecture=x86_64 --public \
    "ubuntu-${ver}-server-cloudimg-amd64"
done
```

The names must match `locals.openstack.pkr.hcl`, or pass
`-var os_source_image_name=...`.

> Note: 26.04's codename is `resolute`.

**A flavor with enough disk.** The Azure path uses `os_disk_size_gb = 75`
(`locals.ubuntu.pkr.hcl`). Either use a flavor whose disk is >= 75 GiB, or set
`-var os_volume_size=75` to boot the build VM from a Cinder volume instead.
The build also wants >= 8 GiB RAM and several vCPUs — the toolset install is
long and largely CPU bound.

**Network reachability.** Packer SSHes into the build VM. Either run Packer on
a host that can route to `os_network` directly, or set
`os_floating_ip_network` so Packer allocates a floating IP. The security group
must allow inbound TCP/22 from the Packer host.

**Packer plugins.**

```bash
cd images/ubuntu/templates
packer init .
```

## Build

Authentication uses the standard OpenStack environment — source your openrc or
export `OS_CLOUD`. No credentials are declared in the templates.

```bash
cd images/ubuntu/templates

packer build \
  -only='ubuntu-24_04.openstack.image' \
  -var 'image_os=ubuntu24' \
  -var "image_version=$(date -u +%Y%m%d).1" \
  -var 'os_flavor=<flavor>' \
  -var 'os_network=<neutron-network-uuid>' \
  -var 'os_floating_ip_network=<external-network>' \
  -var 'os_volume_size=0' \
  -var 'raas_bkagent_image=harbor.tue.jp/fivetime/raas-bkagent:<version>' \
  -var 'raas_tls_redirect_deb=<local path of the deb>' \
  .
```

`raas_tls_redirect_deb` is a file on the machine that runs packer: the tls-redirect
repository is private, so the build VM cannot download it. Get it with
`gh release download v0.2.1 -R fivetime/tls-redirect -p '*amd64.deb'`; its checksum is
pinned in `raas_tls_redirect_sha256`. The package alone does nothing: the orchestrator
delivers its configuration at boot.

`raas_bkagent_image` has no default on purpose. openstack-raas CI
(`.github/workflows/agent-image.yml`) pushes the agent to
`harbor.tue.jp/fivetime/raas-bkagent` whenever the agent source changes on
`main`, tagged with `git describe`; use the newest tag. `raas_runner_version`
defaults to the runner baked into the image — check it has no
`runtime_deprecates_at` before building (see the variable's comment).

> **`os_volume_size=0` 不是笔误。** 大于 0 时 packer 从 Cinder 卷启动,出镜像走
> `volume upload-to-image`,而那条路用 chunked 编码上传 —— Glance 跑在 uWSGI 下
> 默认收不了,构建会在最后一步失败,报
> `Error waiting for image: Resource not found`(Glance 返回 500,调用方随即把
> 镜像删掉,packer 轮询只剩 404)。修法见 OpenStack-Helm-Deploy.md 里
> `${OVERRIDES_DIR}/glance/conf.yaml` 的 `glance_api_uwsgi` 段。
>
> 取 0 则改用 flavor 自带的本地盘,出镜像走 Nova 的 createImage,不经 Cinder。
> 前提是 **flavor 的 disk 必须 ≥ 镜像所需**(本集群 `ci-build-8` 是 100 GiB,
> 镜像 75 GiB)。

For 26.04 use `-only='ubuntu-26_04.openstack.image' -var 'image_os=ubuntu26'`.

The resulting Glance image is named `raas-runner-<os>-<image_version>`
(e.g. `raas-runner-ubuntu-24.04-20260824.1`) unless `-var managed_image_name=...`
is given. 前缀跟产品走而不跟平台走:这个镜像**两条产品线共用** —— GitHub 的
agent 不在镜像里(开机时下载),镜像装的是工具链。

## 构建之后必须跑的一步

```bash
./finalize-openstack-image.sh raas-runner-ubuntu-24.04-$(date -u +%Y%m%d).1 ubuntu-24.04
```

**不能省,也不要手工敲。** packer 的 openstack builder(v1.1.4)设不了镜像属性
——`image_metadata` / `image_properties` 两个名字它都不认,只接受 `image_tags`,
而 Glance 的 tag 不是 property。所以属性只能在构建后打。

靠人记得的后果已经发生过:2026-08-23 构建的 ubuntu-26.04 镜像没有 `raas_os`,
于是它对 RaaS 的目录**完全不可见** —— 没有报错、没有告警,只是那个 OS 永远
开不出机器。同一批的 24.04 有,因为那次记得了。

## Validating without building

```bash
packer validate -only='ubuntu-24_04.openstack.image' \
  -var 'image_os=ubuntu24' -var 'image_version=test' \
  -var 'os_flavor=x' -var 'os_network=x' .
```

## Building locally with QEMU instead

If the OpenStack network cannot reach the internet (or Packer cannot reach the
build VM), the same pipeline can run on any host with KVM and outbound
connectivity, producing a qcow2 you upload to Glance afterwards.

Added for this: `source.qemu.pkr.hcl`, `variable.qemu.pkr.hcl`,
`locals.qemu.pkr.hcl`. The qemu source uses the default user-mode networking,
so the guest gets outbound NAT through the build host and no lab network needs
to be reachable. The cloud-init NoCloud seed (`cd_label = "cidata"`) injects
the SSH key Packer connects with.

```bash
ssh-keygen -t ed25519 -N '' -f ./packer-build

cd images/ubuntu/templates
packer init .
packer build \
  -only='ubuntu-24_04.qemu.image' \
  -var 'image_os=ubuntu24' \
  -var "image_version=$(date -u +%Y%m%d).1" \
  -var "qemu_ssh_private_key_file=$PWD/../../../packer-build" \
  -var "qemu_ssh_public_key=$(cat ../../../packer-build.pub)" \
  -var 'qemu_cpus=16' -var 'qemu_memory=32768' \
  -var 'qemu_output_dir=/data/packer-out/ubuntu24' \
  .
```

The base cloud image is fetched automatically from
`cloud-images.ubuntu.com/<codename>/current/` based on `image_os`
(22.04 = jammy, 24.04 = noble, 26.04 = resolute). Override with
`qemu_source_image_url` / `qemu_source_image_checksum`.

Upload the result:

```bash
openstack image create --disk-format qcow2 --container-format bare \
  --file /data/packer-out/ubuntu24/packer-ubuntu24-<version>.qcow2 \
  --property hypervisor_type=qemu \
  --property os_distro=ubuntu --property os_version=24.04 \
  packer-ubuntu24-<version>
```

> `hypervisor_type=qemu` matters if the cloud also has non-libvirt compute
> nodes (e.g. Incus/LXD). Without it the scheduler may place the instance on a
> host that cannot read a qcow2 VM image and the build aborts with
> `Image ... is unacceptable: Bad image format`.

## Known gaps

- **arm64 is not wired up.** `build.ubuntu-*-arm64.pkr.hcl` still only has the
  Azure source.
- **Swap.** On Azure the image relies on waagent to build a swap file from the
  resource disk. That does not exist on OpenStack; configure swap in the
  runner's cloud-init instead.
- **The software report step runs `pwsh`** and downloads
  `Ubuntu2404-Readme.md` / `software-report.json` back into the repo. That is
  upstream behaviour and applies to both platforms.

## Ubuntu 26.04 的三个坑(2026-09-11,raas-runner-ubuntu-26.04-20260911.1)

**1. `qemu-user-static` 在 26.04 上只是虚拟包。** 26.04 的 qemu-user 是静态编译的(`static-pie`),binfmt
注册由 `qemu-user-binfmt` 完成(标志 `OPF`,带 F);`qemu-user-static` 只是它 `Provides` 的名字,apt 不替你挑,
报 `has no installation candidate` 退出码 100。`install-raas-buildkit.sh` 现在按"是不是实体包"选:24.04 装
`qemu-user-static`,26.04 装 `qemu-user-binfmt`。这一步排在构建末尾,当天第一次失败发生在跑了 1 小时 46 分之后。

**2. 底图用 `current/` 且 checksum 为 `none` 时,packer 会悄悄复用缓存里的旧底图。** 缓存按 URL 键,`current/`
这个 URL 永远不变。要么钉带日期的版本目录并给 SHA256:

```bash
-var "qemu_source_image_url=https://cloud-images.ubuntu.com/resolute/20260823/resolute-server-cloudimg-amd64.img" \
-var "qemu_source_image_checksum=sha256:<该目录 SHA256SUMS 里的值>"
```

要么构建前删掉 `~/.cache/packer` 里对应的文件。

**3. 模板里新加的 RaaS 脚本,先在目标 OS 的一次性 VM 上单独跑一遍。** RaaS 的几步都在工具链装完之后,完整构建
要近两小时才跑到。用上一版同 OS 的镜像起一台 VM(`--config-drive true`,不依赖元数据服务),把脚本拉进去单独执行,
十几分钟就能暴露包名、路径这类问题。

## 收尾:镜像里不能留任何登录密钥(2026-09-08)

最后一个 provisioner 是我们自己的 `images/ubuntu/scripts/build/cleanup-openstack-image.sh`:清 cloud-init
状态、host key、machine-id、shell 历史,以及 **`/home/*/.ssh/authorized_keys` 与 root 的**。packer 是经
`ubuntu` 用户的 authorized_keys 登进构建 VM 的,那份文件否则会原样带进镜像 —— 2026-09-08 的 RaaS
Jenkins spike 就是靠它登进一台池镜像 VM 的。上游 Azure 线由 `waagent -deprovision+user` 兜住,
qemu/openstack 线得自己做。RaaS 的池 cloud-init 开机还会再删一次,作为第二道保险。

## 在 Nova 上构建(openstack source)与 2026-12-05 那次上游合并

2026-12-05 第一次用 `openstack` source 完整打出镜像(此前都在构建机上用 qemu,那台机器现在不通)。
参数:`os_flavor=ci-build-8`、`os_network`=tenant1、`os_floating_ip_network=public`、
`os_security_groups=["raas-imgbuild-ssh"]`(临时组,只放行打镜像那台机器的 22 端口,用完删)、`os_volume_size=0`。
24.04 / 26.04 可以并行,各约一小时。踩到的事:

**1. 快照继承底图的 `hw_*` 属性。** Glance 里 26.04 底图带着 `hw_disk_bus=scsi`、`hw_scsi_model=virtio-scsi`、
`hw_firmware_type=uefi`,构建出的镜像原样继承。机器起得来、runner 也跑得通,但 BuildKit/podman 线的 agent
只在 `/dev/disk/by-id/virtio-<卷前缀>*` 下找缓存卷,virtio-scsi 下卷叫 `scsi-0QEMU_...`,永远找不到。
`finalize-openstack-image.sh` 现在强制 `hw_disk_bus=virtio`、去掉 scsi 型号和 uefi,并读回核对。
镜像在 UEFI 下构建、改成 BIOS 启动,实测能起(Ubuntu 云镜像两种都带)。

**2. 匿名 GitHub API 限额是整个云共用的。** 构建 VM 经共享出口 IP 访问 GitHub,匿名每小时 60 次,两个构建
加上别的机器很快用完。上游有四个脚本直接 `curl -f` 调 API、遇到 403 就让整个构建失败;改成走
`get_github_api_json`,而它在 403/429 时按 `Retry-After` / `X-RateLimit-Reset` 等到限额恢复(最多一小时)。
所以构建日志里出现 `Waiting 1800 seconds` 是正常的,不是卡死。

**3. 合并时别用 `git checkout --theirs` 解冲突。** 它取的是对方的**整个文件**,我们同一文件里不冲突的改动
也一起丢了(那次丢的是 readahead 规则里的 `vd*`,26.04 的测试轮因此失败)。合并后逐行核对:

```bash
pre=<合并提交>^1; mb=$(git merge-base $pre upstream/main)
for p in $(git diff --name-only --diff-filter=M $mb $pre); do
  git diff $mb $pre -- $p | grep '^+' | grep -v '^+++' | sed 's/^+//' | grep -v '^\s*$' |
    while IFS= read -r l; do grep -qF -- "$l" $p || echo "$p MISSING: $l"; done
done
```

列出来的每一行要么是有意替换,要么就是丢了。

**4. 上游脚本跟着第三方发布漂移。** 那次 Kotlin 2.5.0 多出一个 graalvm 的 zip,资产过滤匹配到两个,26.04
构建停在 `install-kotlin.sh`(上游 PR actions/runner-images#15451 修,当时未合并,我们先搬了过滤那一行)。
上游合并以后,先在 `install-*.sh` 里留意有没有与我们重复的修复。

**5. 打属性要等 Glance 算完哈希。** Nova 快照往 Glance 加 location 后,Glance 在后台算 `os_hash_value`
(`location_import.py` 的 `_CalculateHash`):开始时读出镜像对象,100 GiB 算十几分钟,算完拿**开始时那份对象**
整体 save,中间打的属性全被覆盖。本环境 2026-12-06 起 Glance 用 fork `fivetime/openstack-glance` 2026.2-fivetime
`d5f2bb64`(算完重新读镜像、只写哈希字段)修掉了,上游修复在提交中;别的 Glance 仍可能有这个问题,所以等待保留。那次两张镜像的 `raas_*` 都被删,26.04 的 `hw_*`
回到底图的 virtio-scsi/uefi,切过去后池机器没网络、到不了 ready,只好回滚。覆盖发生在打完属性、探测通过**之后**,
所以探测也拦不住。`finalize-openstack-image.sh` 现在先等 `os_hash_value` 出现再打。排查时 Glance API 日志里
找不到这次写入(它是 glance-api 进程内的后台任务),要看 `glance.image_properties` 的 `deleted_at`,
同一时刻还会有一条被删掉的 `os_glance_hash_op_host`。

**6. agent 版本**:`raas_bkagent_image` 用 openstack-raas CI 推到 `harbor.tue.jp/fivetime/raas-bkagent` 的最新 tag。
镜像打好后在 Glance 上记 `raas_agent=<tag>`,并用探测机核对 `raas-bkagent -version`。
