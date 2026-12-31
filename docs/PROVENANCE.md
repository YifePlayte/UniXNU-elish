# Provenance

This repository is a clean, new-history device repository for Xiaomi Pad 5 Pro Wi-Fi (`elish`). It is assembled from pinned public sources; no Apple IPSW, vendor firmware binary, platform seed, Data seed, or build output is committed.

## Pinned upstreams

| Component | Source | Pin | Use |
|---|---|---|---|
| UniXNU core | `https://github.com/UniXNU/UniXNU` | `e7bddb9a7eecdcf81f36da9fa38bd9d4d3f155c2` | build driver, OS profile, components |
| SM8250 common | `https://github.com/FFT-infra/UniXNU-sm8250-common` | `166235ec2480ff0992627b7aafa15c65ce6b4efa` | SoC DTSI, SMP patches, A650 GMU kit |
| UEFI base | `https://github.com/UniXNU/uefi-sheng` | `66421cb7bb5694843aec8de1ca3d1de4c20cca38` | Mu-Silicium base for `uefi-elish` |
| UEFI elish overlay | `https://github.com/crystalWinter666/uefi-elish` | `1ea5604005d1a13930404b1270eaafb197218929` | `Platforms/Xiaomi/elishPkg` and `Resources/Configs/elish.toml` only |

The public overlay repository is `https://github.com/YifePlayte/uefi-elish` at commit `34a22a63cb1008de84d8cb36e61d1eeb8e4eb46d` (single clean commit).

The UEFI repository `/home/yifeplayte/git/uefi-elish` is a branch of `uefi-sheng@66421cb7` with a single local commit adding the `elishPkg` overlay. It was diffed against the base: no other base files were changed. Its git submodules are pinned by the base tree; `Project-Silicium/Device-Binaries` is public and only `Binaries/pipa/QcomPkg/Drivers/EnvDxe` and `SmemDxe` are referenced by `elish.dsc`/`elish.fdf`.

## Imported device files

The build-relevant files in this repository were imported from `crystalWinter666/UniXNU-elish` at commit `244061c315de95bf7c3bb795de4d4f29a0832260` (`format2-device`), which is the public source of the Run85 result:

- `board.toml`, `feeds.toml`, `unixnu.lock`, `configs/elish_defconfig`, `dts/elish.dts`
- `package/`, `patches/`, `scripts/`, `proprietary-files.txt`, `local.toml.example`, `.gitignore`, `.github/`

These files carry their original file headers (mostly `BSD-2-Clause-Patent`); the upstream repository has no top-level LICENSE file. They are retained with this provenance notice; a per-file SPDX audit is still required before a public release. The repository history here is new; no upstream Git history was imported.

The following were written for this repository rather than copied:

- `README.md`, `AGENTS.md` (generic official device guide), `porting.toml`, `docs/ELISH_RESEARCH_AND_PLAN.md`, `docs/PROVENANCE.md`, `docs/EVIDENCE.md`

## External inputs (not committed)

- Apple iPadOS 17.7.11 (`21H461`) restore IPSW and extracted members
- Xiaomi stock firmware package (`OS1.0.2.0.TKYCNXM`) for extracting touch firmware and the hardware DTB
- Platform identity seed (`UNIXNU_UNIQUE_CHIP_ID`, 8 hex digits)
- Trust cache / verified-root policy bundles and Data seed created locally
- `SILICIUM_UEFI.fd`, `kernel.macho`, payloads, boot images, logs, photos

## Host build environment

- Host: Linux x86_64 (WSL2 kernel 6.18.58.1), 32 logical CPUs, Python 3.14.10, clang/LLD 23.1.5, GNU make, cmake, ninja, gcc, flex, bison, autoconf
- Locally built tools: dtc 1.8.1 (with libfdt), GNU mtools 4.0.48, dosfstools 4.2, coloredlogs 15.0.2
- Firmware build: Mu_Basecore `cfb93724a06ff86ff5ba971413368a7809ee42a5`, Device-Binaries `a1501e0c2e642d6ac0d8f52c85af2a67b75a7799`, Silicium-ACPI `2d465ad77c25de908f0ec7bdfcb57f865b61233c`, OpenSSL `67b5686b4419b4cb8caa502711c41815f5279751`
