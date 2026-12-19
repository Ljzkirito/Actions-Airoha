# Actions-Airoha

[![Build ponwrt](https://github.com/Ljzkirito/Actions-Airoha/actions/workflows/Build_ponwrt.yml/badge.svg)](https://github.com/Ljzkirito/Actions-Airoha/actions/workflows/Build_ponwrt.yml)

使用 GitHub Actions 云编译 **PonWrt** 固件，目标设备 **Nokia XG-040G-MF**（Airoha AN7583，Linux 6.18）。一次构建同时产出 `nokia_xg-040g-mf` 与 `nokia_xg-040g-mf-ubi` 两个 profile 的固件，并自动发布到 Releases。

- 源码：[pbs05/ponwrt](https://github.com/pbs05/ponwrt)，分支 `master`。
- PonWrt 基于 [ImmortalWrt](https://github.com/immortalwrt/immortalwrt)，增加对 Airoha AN7581 / AN7583 PON 设备的支持；本仓库仅针对 AN7583 的 Nokia XG-040G-MF。
- 工作流派生自 [P3TERX/Actions-OpenWrt](https://github.com/P3TERX/Actions-OpenWrt)。

## 固件特性

- **单一上游**：固定跟随 `pbs05/ponwrt` 的 `master` 分支。
- **双 profile 单次构建**：同时产出 `nokia_xg-040g-mf` 与 `nokia_xg-040g-mf-ubi`（UBI 布局）固件。
- **可配 LAN IP**：支持 RFC 1918 私有地址的 CIDR 输入，并同步修改首次启动模板中的 LAN 地址与 netmask。
- **可选附加插件集**：`helloworld`、`passwall`、`passwall2`、`nikki`、`all-sbwml`、`honk-kenzok8`、`daede-kenzok8`，以及只编基础固件的 `none`。
- **包源替换**：构建时按脚本替换 SmartDNS、Argon 主题、Rust 工具链等 feeds 包，并按档位克隆附加插件集。
- **SmartDNS 精简版**：主配置启用 `smartdns-lite`（复用系统 OpenSSL 3.5，不打包额外运行时）+ `smartdns-ui` 与 `luci-app-smartdns-lite` 管理页，与 `diy-part2.sh` 中替换后的自定义 SmartDNS 包保持一致。
- **构建加速**：可选 `cachewrtbuild` 缓存 toolchain；跳过 `golang-bootstrap` 的五级自举，直接使用 runner 上的 Go。
- **自动发布**：Release 标签为时间戳，附带构建信息与 `build.config`；自动清理旧 Release 与旧 workflow 运行记录。

## 支持的设备

| SoC | 设备 | Profile | 镜像定义 | 原厂校准/身份数据 |
| --- | --- | --- | --- | --- |
| AN7583 | Nokia XG-040G-MF | `nokia_xg-040g-mf` | `sysupgrade.bin`、`factory-kernel.bin`、`factory-rootfs.bin` | `bosa`、`ri` |
| AN7583 | Nokia XG-040G-MF | `nokia_xg-040g-mf-ubi` | `sysupgrade.itb`、`recovery.itb`，另带 `preloader.bin`、`bl31-uboot.fip` | `bosa`、`ri` |

> **刷机提示**：不同 profile 的镜像与分区布局不同，请勿混刷。刷机前务必通过 [AN758x-Stock2UBI](https://github.com/pbs05/an758x-stock2ubi) 备份原厂固件及 `bosa`、`ri` 等校准/身份数据；启动镜像与 Web 恢复界面由 [AN758x U-Boot](https://github.com/pbs05/uboot-an758x) 提供。刷入后通过 U-Boot Web 或 LuCI 的“网络 → PON → 配置 → PON board data”恢复原厂数据，具体步骤以上游 [PonWrt README](https://github.com/pbs05/ponwrt/blob/master/README_zh.md) 为准。

## 快速开始

1. Fork 本仓库。
2. 在 Fork 后的仓库进入 **Actions** 页，启用 workflows。
3. 选择左侧 **Build ponwrt** → **Run workflow**，按需填写参数后运行。
4. 构建完成后在 **Releases** 下载固件。

工作流**仅支持手动触发**（`workflow_dispatch`）。

## 输入参数

| 参数 | 默认值 | 说明 |
| --- | --- | --- |
| `ADDITIONAL_PACKAGES` | `none` | 附加插件集：`none` / `helloworld` / `passwall` / `passwall2` / `nikki` / `all-sbwml` / `honk-kenzok8` / `daede-kenzok8` |
| `LanIP` | `192.168.1.1/24` | LAN 地址（CIDR）。仅接受 RFC 1918 私有地址（`10.0.0.0/8`、`172.16.0.0/12`、`192.168.0.0/16`），前缀需在网段允许范围内且不超过 `/30`，不能是网络/广播地址；非法输入会告警并回退默认值 |
| `Cache` | `false` | 使用 `HiGarfield/cachewrtbuild` 缓存 toolchain |

## 构建流程

| 步骤 | 内容 | 超时 |
| --- | --- | --- |
| Check Server Performance | 打印 CPU/内存/磁盘信息（`lshw` 缺失时跳过） | - |
| Checkout | 检出本仓库 | - |
| Initialization environment | 删除 runner 上与构建无关的预装 SDK，再由 `scripts/init.sh` 安装依赖：固定 `gcc-15`、现场编译 `padjffs2` 与 `po2lmo`；仅支持 Ubuntu 26.04 (resolute) | 15 min |
| Setup Go toolchain | `actions/setup-go@v7`，`go-version: oldstable` | - |
| Configure golang-bootstrap | `scripts/golang.sh` 把 `CONFIG_GOLANG_EXTERNAL_BOOTSTRAP_ROOT` 与 `CONFIG_GOLANG_BUILD_BOOTSTRAP=n` 写进 `configs/toolchain.config` | - |
| Install LLVM toolchain / Verify | 仅 `all-sbwml` / `daede-kenzok8` 档执行：`sbwml/actions@install-llvm` 把 clang 解到 `/opt/clang`，随后校验 `llc` / `opt` / `llvm-dis` / `llvm-strip` 与 `--target=bpfel` 可用 | - |
| Install latest UPX | `crazy-max/ghaction-upx@v4`（latest） | - |
| Clone source code | `git clone -b master --depth=1` 到 `/workdir/ponwrt`，并软链到工作区 `ponwrt` | - |
| Apply patches | 按文件名顺序对 `patch/*.patch` 执行 `patch -p1 --batch --forward`；目录不存在或没有 `.patch` 时打印提示并跳过（当前仓库未放置补丁） | - |
| Cache Toolchain | 仅 `Cache=true` 时执行 | - |
| Load custom feeds (diy-part1.sh) | 仓库根有 `feeds.conf.default` 时先替换；再执行 `scripts/diy-part1.sh`（当前为占位脚本） | - |
| Update feeds | `./scripts/feeds update -a` | - |
| Install feeds | `./scripts/feeds install -a` | - |
| Load custom configuration (diy-part2.sh) | 替换 SmartDNS、Argon 主题、Rust 工具链，切换 `golang/host` 默认版本，按 `ADDITIONAL_PACKAGES` 克隆插件集并追加配置片段 | - |
| Configure firmware options | `scripts/configure-firmware.sh` 替换源码树 `package/base-files/files/bin/config_generate` 中的默认 LAN IP 与 netmask | - |
| Download package | 把差分 seed 配置移成 `ponwrt/.config`，`make defconfig` 补齐上游默认值，再 `make download -j8`，清理 `dl/` 中小于 1KB 的失败下载 | 90 min |
| Compile the firmware | `make -j$(nproc)`，失败时回退 `make -j1 V=s` | - |
| Check space usage | 打印磁盘占用（取消时也执行） | - |
| Upload bin directory | 仅 `UPLOAD_BIN_DIR=true` 时上传完整 `bin/` | - |
| Organize files | 删除 `bin/.../packages`，定位固件目录 | - |
| Upload firmware directory | 上传固件目录 artifact | - |
| Generate release tag | 标签 `YYYY.MM.DD-HHMM`，生成 `release.txt`（含源码仓库/分支/commit、配置、内核版本与输入参数），并把 `.config` 留作 `build.config` | - |
| Upload firmware to release | 上传 `*sysupgrade*`、`*recovery*`、`*initramfs*`、`*factory*` 与 `build.config` | - |
| Remove old Releases and Workflows | 保留最近 10 个 Release，删除 10 天前的 workflow 运行记录（仅本次编译成功时执行） | - |

## 构建产物

- **Artifact**
  - `ponwrt_firmware_xg-040g-mf_<YYYYMMDDHHMM>`：固件目录（默认）。
  - `ponwrt_bin_xg-040g-mf_<YYYYMMDDHHMM>`：完整 `bin/`，仅当仓库变量 `UPLOAD_BIN_DIR=true` 时上传（默认 `false`）。
- **Release**
  - 标签：`YYYY.MM.DD-HHMM`。
  - 资产：`*sysupgrade*`、`*recovery*`、`*initramfs*`、`*factory*` 以及 `build.config`（本次构建使用的完整配置，便于复现）。`preloader.bin`、`bl31-uboot.fip` 等引导文件随固件目录上传到 artifact。
  - 说明：`release.txt` 包含源码仓库、分支、commit 链接、配置文件、内核版本及本次输入参数。

## 仓库结构

```
.
├── .github/workflows/Build_ponwrt.yml  # 唯一的工作流，手动触发
├── .gitattributes                          # 统一 LF 行尾
├── configs/
│   ├── xg-040g-mf-ubi.config               # 差分构建 seed（make defconfig 补全默认值）
│   ├── toolchain.config                    # 主机侧 BPF/Go 工具链配置
│   └── *.config                            # 各档附加插件集的配置片段
├── scripts/
│   ├── init.sh                             # 构建依赖安装（Ubuntu 26.04、root）
│   ├── diy-part1.sh                        # feeds update 之前执行（当前为占位）
│   ├── diy-part2.sh                        # feeds install 之后执行（换包 + 追加插件集）
│   ├── golang.sh                           # 指定 golang 包的外部 bootstrap 根目录
│   └── configure-firmware.sh               # LAN IP / netmask 配置
├── LICENSE                                 # MIT
└── README.md
```

### configs 说明

`xg-040g-mf-ubi.config` 是**差分配置 seed**：只列出目标/设备选择与需要固化的配置项（含启用 DEVEL、SmartDNS-lite、关闭未启用插件的残留选项等），不再包含整份 `.config` 的 `is not set` 默认项。工作流在 `Download package` 步骤把它移成 `.config`，再由 `make defconfig` 补齐其余上游默认值；可在完整构建树中执行 `./scripts/diffconfig.sh > seed.config` 重新生成同类文件。

其余 `*.config` 是**配置片段**，由 `diy-part2.sh` 追加到主配置尾部，顺序即 `ADDITIONAL_CONFIGS` 里的顺序；`none` 档只追加 `toolchain.config`。

`toolchain.config` 比较特殊：

- `CONFIG_DEVEL=y` 与 `CONFIG_BPF_TOOLCHAIN_HOST=y` / `CONFIG_BPF_TOOLCHAIN_HOST_PATH="/opt/clang"` 是静态行，保证 BPF 包使用工作流安装到 `/opt/clang` 的 clang，而不是自建 `llvm-bpf`；
- `CONFIG_GOLANG_EXTERNAL_BOOTSTRAP_ROOT` 由 `golang.sh` 在构建时追加（GOROOT 只有跑起来才知道），让 `golang-bootstrap` 直接使用 runner 上的 Go，跳过五级自举。

差分 seed 里 `CONFIG_TARGET_DEVICE_airoha_an7583_DEVICE_nokia_xg-040g-mf*` 两项同时开启，因此一次构建会生成两个 profile 的镜像。

### 补丁

工作流会在克隆源码后按文件名顺序应用仓库根目录 `patch/*.patch`，使用 `patch -p1 --batch --forward`；补丁应用失败会因 `set -e` 终止构建。当前仓库未放置补丁，后续需要给上游打补丁时直接放入 `patch/` 即可。

## 自定义指南

### 1. 修改默认配置

直接编辑 `configs/xg-040g-mf-ubi.config`（差分配置 seed）；也可以在本地完整构建树中 `make menuconfig` 后执行 `./scripts/diffconfig.sh > seed.config` 重新生成。还可以修改工作流 `env` 中的 `CONFIG_FILE` 指向 `configs/` 下其他配置文件。

### 2. 换包源 / 增删插件

`scripts/diy-part2.sh` 顶部集中了所有上游地址，改这里即可切换镜像或分支。脚本提供的辅助函数：

- `replace_from_repo <repo> <dest> <pkg>...`：用上游同名包覆盖本地包，可配合 `REPO_REF` 指定分支/标签。
- `remove_feed_duplicates <dir>`：删除 feeds 中与本地克隆重名的包及失效软链。
- `remove_upx_calls <dir>...`：删除 Makefile 中的 `upx` 调用与 `upx/host` 依赖。

### 3. Go / LLVM 工具链

- Go 由 `actions/setup-go` 提供（`go-version: oldstable`），不走 apt；`scripts/golang.sh` 把对应 `GOROOT` 写进 `configs/toolchain.config`，让 `golang-bootstrap` 变成空包（依赖链仍在），`golang1.27/host` 直接用宿主 Go 编译。
- `all-sbwml` / `daede-kenzok8` 档需要 BPF 工具链：工作流用 `sbwml/actions@install-llvm` 解到 `/opt/clang`，`configs/toolchain.config` 中的 `CONFIG_BPF_TOOLCHAIN_HOST_PATH="/opt/clang"` 让 `include/bpf.mk` 使用该前缀下的 `clang` / `llc` / `llvm-dis` / `opt` / `llvm-strip`。
- 脚本也可本地单跑：`bash scripts/golang.sh configs/toolchain.config "$(go env GOROOT)"`，不传 GOROOT 时会自己问 `go env`。

### 4. 自定义 feeds

在仓库根目录放置 `feeds.conf.default`，工作流会在执行 `diy-part1.sh` 前用它替换上游同名文件。

### 5. 切换产物策略

编辑 `.github/workflows/Build_ponwrt.yml` 的 `env`：

- `UPLOAD_BIN_DIR: true`：额外上传完整 `bin/`。
- `UPLOAD_RELEASE: false`：只上传 artifact，不发布 Release。
- `REPO_URL` / `REPO_BRANCH` / `CONFIG_FILE`：上游仓库、上游分支与使用的配置文件名（三者需互相匹配）。

## 注意事项

1. **仅手动触发**：工作流没有 `push` / `schedule` 触发器。
2. **构建时长**：全量编译通常 1.5–2.5 小时，插件越多越慢。
3. **首次登录**：默认 LAN 为 `192.168.1.1`（可在运行工作流时通过 `LanIP` 修改），root 密码为空，请首次登录后立即设置。
4. **固件不通用**：仅适配上表两个 `Nokia XG-040G-MF` profile 及其对应的分区布局与引导方式；跨机型、跨布局刷写可能变砖。
5. **上游漂移**：`ponwrt`、feeds 或插件仓库分支变更可能导致构建失败，需同步更新 `scripts/diy-part2.sh` 中的地址/分支或 `configs/xg-040g-mf-ubi.config`。
6. **Release 清理**：仅保留最近 10 个 Release；更早的固件请自行备份。

## 参考与致谢

- [P3TERX/Actions-OpenWrt](https://github.com/P3TERX/Actions-OpenWrt) 与[中文教程](https://p3terx.com/archives/build-openwrt-with-github-actions.html)
- [pbs05/ponwrt](https://github.com/pbs05/ponwrt)（PonWrt 源码，基于 [ImmortalWrt](https://github.com/immortalwrt/immortalwrt)）
- [sbwml/openwrt_helloworld](https://github.com/sbwml/openwrt_helloworld)、[fw876/helloworld](https://github.com/fw876/helloworld)、[Openwrt-Passwall](https://github.com/Openwrt-Passwall)、[nikkinikki-org/OpenWrt-nikki](https://github.com/nikkinikki-org/OpenWrt-nikki)
- [sbwml/luci-app-mosdns](https://github.com/sbwml/luci-app-mosdns)、[kenzok8/openwrt-honk](https://github.com/kenzok8/openwrt-honk)、[kenzok8/openwrt-daede](https://github.com/kenzok8/openwrt-daede)
- [jerrykuku/luci-theme-argon](https://github.com/jerrykuku/luci-theme-argon)、[Ljzkirito/smartdns-openwrt](https://github.com/Ljzkirito/smartdns-openwrt)
- [HiGarfield/cachewrtbuild](https://github.com/HiGarfield/cachewrtbuild)、[ophub/delete-releases-workflows](https://github.com/ophub/delete-releases-workflows)
- [softprops/action-gh-release](https://github.com/softprops/action-gh-release)、[actions/upload-artifact](https://github.com/actions/upload-artifact)
- [OpenWrt](https://github.com/openwrt/openwrt)、[ImmortalWrt](https://github.com/immortalwrt/immortalwrt)
- 磁盘清理：[klttr/ActionsBuildOpenWRT](https://github.com/klttr/ActionsBuildOpenWRT)

## License

[MIT](LICENSE) © 2023 Ljzkirito；工作流骨架基于 [P3TERX/Actions-OpenWrt](https://github.com/P3TERX/Actions-OpenWrt)（MIT）。
