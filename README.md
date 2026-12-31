# UniXNU-elish

小米平板 5 Pro Wi-Fi（`elish`，M2105K81AC，SM8250-AC）的 UniXNU 适配仓库。

**当前阶段：P0 离线构建已推进到 XNU 内核、payload 与 `boot.img`（host 构建，`hardware_tested=false`）。** 已在本地 Linux 主机构建出 `SILICIUM_UEFI.fd`、固件-only `elish-uefi-probe.img`、`kernel.macho`、`payload.img` 与 `boot.img`；真机验证前仍需替换真实硬件 DTB 并连接 elish。

- 调研与干净适配方案：[`docs/ELISH_RESEARCH_AND_PLAN.md`](docs/ELISH_RESEARCH_AND_PLAN.md)
- Bootloader 安全与误锁恢复：[`docs/BOOTLOADER_SAFETY.md`](docs/BOOTLOADER_SAFETY.md)
- 真机首次连接清单：[`docs/DEVICE_DAY_CHECKLIST.md`](docs/DEVICE_DAY_CHECKLIST.md)
- 来源与许可证记录：[`docs/PROVENANCE.md`](docs/PROVENANCE.md)
- 构建证据：[`docs/EVIDENCE.md`](docs/EVIDENCE.md)
- 目标系统（第一阶段）：iPadOS 17.7.11（`21H461`，arm64，4 KiB）
- 后续独立实验轨道：macOS 27.3（`26C5035r`，arm64e + 社区 SW-PAC，非官方支持）

## 固定上游

| 组件 | 仓库 | Commit |
|---|---|---|
| UniXNU 核心 | `https://github.com/UniXNU/UniXNU` | `e7bddb9a7eecdcf81f36da9fa38bd9d4d3f155c2` + `patches/unixnu-build-support.patch` |
| SM8250 common | `https://github.com/FFT-infra/UniXNU-sm8250-common` | `166235ec2480ff0992627b7aafa15c65ce6b4efa` |
| UEFI 基座 | `https://github.com/UniXNU/uefi-sheng` | `66421cb7bb5694843aec8de1ca3d1de4c20cca38` |
| UEFI elish overlay | `https://github.com/YifePlayte/uefi-elish`（源自 `crystalWinter666/uefi-elish@1ea56040`） | `34a22a63cb1008de84d8cb36e61d1eeb8e4eb46d` |

## 本地构建（Linux）

需要同级目录 `../UniXNU`、`../UniXNU-sm8250-common`、`../uefi-elish`，以及 `dtc`、`mtools`、`dosfstools`、`fdtget`、`fdtput`。

```sh
cd /home/yifeplayte/git/UniXNU
./unixnu defconfig elish_defconfig -D /home/yifeplayte/git/UniXNU-elish \
  --uefi /home/yifeplayte/git/uefi-elish --edk2 /home/yifeplayte/git/uefi-elish/Mu_Basecore
./unixnu tree -D /home/yifeplayte/git/UniXNU-elish
./unixnu build firmware -D /home/yifeplayte/git/UniXNU-elish \
  --uefi /home/yifeplayte/git/uefi-elish --edk2 /home/yifeplayte/git/uefi-elish/Mu_Basecore -j 8
```

构建证据与哈希见 [`docs/EVIDENCE.md`](docs/EVIDENCE.md)（含 XNU 内核、payload 与 `boot.img` 的本地构建命令）。设备启动与任何分区写入都尚未进行；开始设备工作前请先阅读方案中的证据规则与红线。

## CI 与加密产物

- `.github/workflows/kernel-build.yml` 使用 `ubuntu-24.04-arm` + `owngoal-dev/xcodebuild-linux-action-arm64` 在无头 macOS 客体内构建 XNU，避免占用稀缺的 `macos-26` runner。
- 含 Apple 预链接内核/镜像的产物**不会明文上传**：工作流使用仓库 secret `UNIXNU_ARTIFACT_KEY` 做 AES-256-CBC/PBKDF2 加密，只上传 `.tar.gz.enc`（保留 1 天）。本地密钥副本：`/home/yifeplayte/.config/unixnu-elish/artifact.key`（不入库）。
- 解密示例见 `docs/EVIDENCE.md`。
