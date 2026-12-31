# Evidence

All records below are host-side results unless explicitly marked device. No elish tablet was connected for these runs; no partition write or `fastboot flash` was performed.

## 2026-12-31 — P0 offline build (host)

### Configuration and patch resolution

- Device repository: `/home/yifeplayte/git/UniXNU-elish` (new history)
- Core: `/home/yifeplayte/git/UniXNU` at `e7bddb9a7eecdcf81f36da9fa38bd9d4d3f155c2` with `patches/unixnu-build-support.patch` applied
- SM8250 feed: `166235ec2480ff0992627b7aafa15c65ce6b4efa`
- Commands:
  - `./unixnu defconfig elish_defconfig -D /home/yifeplayte/git/UniXNU-elish --uefi /home/yifeplayte/git/uefi-elish --edk2 /home/yifeplayte/git/uefi-elish/Mu_Basecore`
  - `./unixnu status --json -D /home/yifeplayte/git/UniXNU-elish`
  - `./unixnu tree -D /home/yifeplayte/git/UniXNU-elish --uefi /home/yifeplayte/git/uefi-elish --edk2 /home/yifeplayte/git/uefi-elish/Mu_Basecore`
  - `./scripts/package.sh --check --no-deps --os ipados-17.7.11-21H461`
- Result: defconfig/status/tree passed; `release --check --no-deps` resolved **64 patches**; `scripts/check-elish.py --static-only` passed.

### UEFI firmware build

- UEFI checkout: `/home/yifeplayte/git/uefi-elish` (base `uefi-sheng@66421cb7` + one commit adding `elishPkg`/`elish.toml` from `crystalWinter666/uefi-elish@1ea56040`); public mirror: `https://github.com/YifePlayte/uefi-elish` commit `34a22a63cb1008de84d8cb36e61d1eeb8e4eb46d`
- Command:
  ```sh
  cd /home/yifeplayte/git/UniXNU
  PATH=/home/yifeplayte/.local/bin:$PATH ./unixnu build firmware \
    -D /home/yifeplayte/git/UniXNU-elish \
    --uefi /home/yifeplayte/git/uefi-elish \
    --edk2 /home/yifeplayte/git/uefi-elish/Mu_Basecore -j 8
  ```
- Result: `exit 0`; `Build/elishPkg/DEBUG_CLANGPDB/FV/SILICIUM_UEFI.fd` built in 10 s
- Size: `3,145,728` bytes
- SHA-256: `00462de95518aa7f33c5c73ec472c3ca9513b76310227e261eac96941022bc86`
- Historical reference FD from the source unit was `f8f662313c0ffee611a2e55f687486b1625c9e80a983d9280f26f46f5dbdbf74`; the difference is expected from host clang/toolchain and is not yet device-qualified.

### Firmware-only boot image

- Input DTB: generated from `dts/elish.dts` with `dtc` as a build-time placeholder (`append_dtb=false`; the hardware DTB is not embedded in the Android v3 image and must be replaced with the real extracted elish DTB before device work)
- Command:
  ```sh
  cd /home/yifeplayte/git/UniXNU
  PATH=/home/yifeplayte/.local/bin:$PATH ./unixnu bootimg \
    -D /home/yifeplayte/git/UniXNU-elish \
    --uefi /home/yifeplayte/git/uefi-elish \
    --fd /home/yifeplayte/git/uefi-elish/Build/elishPkg/DEBUG_CLANGPDB/FV/SILICIUM_UEFI.fd \
    --dtb /home/yifeplayte/git/UniXNU/out/elish/ipados-17.7.11-21H461/elish/device-tree/hardware.dtb \
    --output /home/yifeplayte/git/UniXNU/out/elish/ipados-17.7.11-21H461/elish/boot/elish-uefi-probe.img
  ```
- Output: `elish-uefi-probe.img`, `651,264` bytes, Android header v3, empty ramdisk, `hardware_tested=false`
- SHA-256: `53beb97aace59da6f7096aba6d2782d0c96a8e786c9324fdf63cda46566db3dd`
- Not yet device-tested. This image only carries BootShim + UEFI firmware; it does not carry XNU or an iPadOS payload.

### Trust cache bundle

- Source members extracted locally from the pinned `21H461` IPSW: `044-76040-038.dmg.trustcache` (2478 entries) and `044-76034-038.dmg.trustcache` (76 entries).
- Command: `python3 /home/yifeplayte/git/UniXNU/scripts/bundle-ipsw-trust.py <out>/trust/original-static-system.bundle <static> <system>`
- Result: 61,356 bytes, SHA-256 `7416ca4f8377146626bb284e2133c76bee6cb4e3ee0af5d648b186235a7323a7` (matches the board allow-list). This is a local build input and is not committed.

### CI artifacts and encryption

- `kernel-build.yml` and `package.yml` do **not** upload raw `kernel.macho`, `payload.img`, `boot.img` or logs containing proprietary Apple code. They pack the outputs into a tarball, encrypt it with `openssl enc -aes-256-cbc -md sha256 -pbkdf2 -iter 200000 -salt` using the repository secret `UNIXNU_ARTIFACT_KEY`, and upload only the `.tar.gz.enc` artifact (1-day retention).
- Local key copy (not in Git): `/home/yifeplayte/.config/unixnu-elish/artifact.key` (mode 600). Decrypt with:
  ```sh
  openssl enc -d -aes-256-cbc -md sha256 -pbkdf2 -iter 200000 \
    -in elish-kernel.tar.gz.enc -out elish-kernel.tar.gz \
    -pass file:/home/yifeplayte/.config/unixnu-elish/artifact.key
  ```
- The running workflow was cancelled and no raw artifact was produced before the encryption change.

### IPSW kernelcache

- `./unixnu ipsw fetch -D /home/yifeplayte/git/UniXNU-elish` extracted `out/ipsw/21H461/kernelcache.decompressed` (46,415,872 bytes), SHA-256 `f18b4df865405f2a287b84977d7aca745e056d656d9fc9df1662970ce2969de7`, matching the profile pin. The same run extracted the `j120ap` DeviceTree and both trust caches.

### Local Linux toolchain and XNU kernel build

- Toolchain built at `/home/yifeplayte/.local/unixnu-linux` with `scripts/linux/setup-toolchain.py` in user mode (no root package installation; shims under the prefix): patched LLVM/clang with `llvm-xnu-builtin-type.patch`, libdispatch, cctools-port `ld`/Mach-O tools, migcom, iig, `xnu-host-cc`, and `lzfse`. Host clang: `/usr/bin/clang` 23.1.5; host packages already present: flex, bison, cmake, ninja, libclang, libbsd, uuid, OpenSSL.
- Because XNU's makefiles hardcode `/usr/bin/xcrun`, `/usr/bin/plutil`, `/usr/bin/codesign` and `SETUP/config/doconf` uses `/bin/csh`, the build ran inside a user+mount namespace (`unshare -rm`) with a private `/usr/bin` overlay providing those shims and `csh` (tcsh). No system files were modified. The local core checkout also has a small uncommitted `kernel.py` fallback for a missing `/usr/bin/xcrun`; the device repository is unchanged.
- Command (inside the namespace, with `UNIXNU_TOOLCHAIN=/home/yifeplayte/.local/unixnu-linux` and `PATH` containing `~/.local/bin` and the toolchain):
  ```sh
  cd /home/yifeplayte/git/UniXNU
  ./unixnu build kernel -D /home/yifeplayte/git/UniXNU-elish \
    --uefi /home/yifeplayte/git/uefi-elish -j 8
  ```
- Result: `out/elish/ipados-17.7.11-21H461/elish/kernel/kernel.macho`, 51,204,096 bytes, SHA-256 `07e014ad455dd5783e705fa67ff0883e18791414bfb9de50c2df10966447a1fe`; native kernel SHA-256 `7a38e99d6d5b61c7594adf5c1dfccda918461af2b9446c60ffec73482daa53e0`; original kernelcache SHA-256 `f18b4df865405f2a287b84977d7aca745e056d656d9fc9df1662970ce2969de7`.
- `kernel.json`: `loadable=false`, `instruction_relocation_complete=false`, `abi_qualified=false`, `register_dataflow_qualified=false`, `runtime_qualified=false`; `prelink.log`: `Experimental candidate: 51204096 bytes; executable bytes unchanged; runtime unqualified`. This is a host-built experimental candidate, not a device-qualified kernel.
- Note: the driver's first bootstrap pass stops at link without the archive inputs (as designed); once compile records and kernel headers exist, it builds the component archives and the full kernel with the selected archives, then prelinks. The full `./unixnu build kernel` invocation exited 0.

### Payload

- Command:
  ```sh
  cd /home/yifeplayte/git/UniXNU
  ./unixnu build payload -D /home/yifeplayte/git/UniXNU-elish \
    --uefi /home/yifeplayte/git/uefi-elish \
    --trust-cache /home/yifeplayte/git/UniXNU/out/elish/ipados-17.7.11-21H461/elish/trust/original-static-system.bundle \
    --unique-chip-id "$(cat /home/yifeplayte/.config/unixnu-elish/unique-chip-id)" -j 8
  ```
- The platform seed is generated locally (8 hex digits, mode 600) at `/home/yifeplayte/.config/unixnu-elish/unique-chip-id`; it is not committed.
- Output: `out/elish/ipados-17.7.11-21H461/elish/payload/payload.img`, 67,108,864 bytes, SHA-256 `a45d476f59cbfdee8e20a8749e6bf5ec28a5fe79806649078373583208c83c10`; payload kernel SHA-256 `ff684e5b301e6dc00a5fb927046543881efe68043417a8724ac392d10484a415` (panic-screen entry probe patched into a copy); ADT SHA-256 `bf7391d993e205ca9eaecb0e47b1a1d33129d8df4fd0befedbd692a737f40cbf`; trust cache SHA-256 `7416ca4f8377146626bb284e2133c76bee6cb4e3ee0af5d648b186235a7323a7`.
- Payload contains `EFI/UniXNU/Payloads/{kernel.macho,kernel.macho.adt,kernel.macho.trustcache}` and `EFI/UniXNU/unixnu.toml`; `fsck.fat -vn` reported 8 files, no errors; no Data ramdisk is included (`data_ramdisk_sha256=null`).

### XNU boot image

- Command:
  ```sh
  cd /home/yifeplayte/git/UniXNU
  ./unixnu bootimg -D /home/yifeplayte/git/UniXNU-elish \
    --uefi /home/yifeplayte/git/uefi-elish \
    --fd /home/yifeplayte/git/uefi-elish/Build/elishPkg/DEBUG_CLANGPDB/FV/SILICIUM_UEFI.fd \
    --output /home/yifeplayte/git/UniXNU/out/elish/ipados-17.7.11-21H461/elish/boot/boot.img
  ```
- Output: `boot.img`, 67,760,128 bytes, SHA-256 `610b809ecdc38a157b89745cb07c1f89cc0dfcd1d2de10522d2afd76b726642d`; Android header v3, gzip kernel (BootShim + UEFI FD), 64 MiB payload ramdisk, `dtb_appended=false`, `hardware_tested=false`.
- `boot.json`: firmware FD SHA-256 `00462de95518aa7f33c5c73ec472c3ca9513b76310227e261eac96941022bc86`; DTB SHA-256 `c1479901a76f6fc8c6f6cb39d0a5b57f0ce39598880dcbfe34956145ec368ce8` (generated from `dts/elish.dts`, a minimal board DTS matching the reference 8 GiB layout; the boot image does not embed it because `dtb_appended=false`). The live `/sys/firmware/fdt` will be captured at first device connection to confirm CPU/memory ranges; if the target is a 6 GiB unit (or differs), update `dts/elish.dts`/`board.toml` and rebuild the payload before XNU boot.
- The boot image was rebuilt deterministically to the same SHA-256. No partition was written and no device boot was attempted.

### CI kernel workflow status

- The iDroid macOS guest failed twice before running the build command: `ikernel exited unexpectedly after 4s`, `reboot(0xc00) from pid 1: restart`, `pid 1 (/sbin/launchd) exits, status 0x5200`. No artifact was produced. The encrypted-artifact steps remain in place for when the guest works; the local Linux build above produced the kernel.

### Offline root image and root-policy digest bundle

- Command: `./unixnu build userdata -D /home/yifeplayte/git/UniXNU-elish --os ipados-17.7.11-21H461` (Linux, no hdiutil; IPSW members read over HTTP range requests and decoded by `udif.py`).
- Output: `out/elish/ipados-17.7.11-21H461/elish/userdata/userdata-root.img`, 9,382,658,048 bytes, SHA-256 `fd43ee7035ce185ce4215ac93fdc006fd784a54b3b7442e21457c226cbe03093` (byte-identical to the reference build), SHNGROOT manifest SHA-256 `bc908a6cf66491055077798550660f40128bfe6dce2fdc0db56e6af96511208d`.
  - OS window: offset `0x100000`, 6,077,580,800 bytes, SHA-256 `e5634d04a8ac35f024845f583394e0a35deb26a04cb0c00286a8674e25a9a4f2`.
  - SystemOS window: offset `0x16a600000`, 3,303,014,400 bytes, SHA-256 `b4908cde41d23e6bc05e6af51a2c9eeb00cf0f863a6a18b1600c96a3fd70414f`.
- The `elish-root-digests.bin` bundle (VROOTB01, 9,160,832 bytes, SHA-256 `d33ea5be6ec15c3acb1c88940687f8d21859b1903f2d9705e956be164b460066`) was computed from those windows and matches the reference run55 bundle; a copy is at `out/elish/ipados-17.7.11-21H461/elish/root/root-digests.bin`. It is a derived local input and is not committed.
- A verified-root variant was built with `UNIXNU_ELISH_ROOT_IMAGE` set to `userdata-root.img` and `build-elish-ufs.py` regenerated the identical `elish-root-digests.bin` (`d33ea5be...`). Artifacts are kept separately under `out/elish/ipados-17.7.11-21H461/elish/root-build/`, leaving the stage-1 canonical `kernel/`, `payload/` and `boot/` artifacts unchanged:
  - `kernel.macho`: 51,253,248 bytes, SHA-256 `0b9df2924cbe3333cf73ab734154ebb43c35e9673fdfc8ee2a3822e49985ea20` (`loadable=false`, `runtime_qualified=false`).
  - `payload.img`: 67,108,864 bytes, SHA-256 `21a4f03d3e0d64e943519b2fc0f7b7ba1db6858f19d33b99efb4c5f9dcfb79a0`; payload kernel SHA-256 `a5dcf11dd9886a97824c1748437118d1f26daed02b3659bf05513d0ba0545013`; ADT SHA-256 `e6b72ab68767da0f96b6f36fc7520f2600c74ed500a95ae0230bb17ec4ad06f7`; contains `kernel.macho.vroot` (9,160,832 bytes) and `kernel.macho.trustcache`; `fsck.fat -vn` clean.
  - `boot.img`: 67,760,128 bytes, SHA-256 `906f0a1ab71d3e4a8417b6f5b2da70a0c374c86dce14b95687eb82e3db177fad`; kernel args `elish-ufs-root=1 elish-ram-only=75 elish-warm-reset=1 elish-launchd-checkpoint=1` plus board args; `dtb_appended=false`, `hardware_tested=false`. No Data seed is included.
- Stock fastboot ROM (`elish_images_OS1.0.2.0.TKYCNXM_20240507.0000.00_13.0_cn_f8476ce7cc.tgz`, expected 5,382,244,459 bytes, MD5 `f8476ce7cc2f9a87276bb62398903b2f`) is downloading to `/tmp/opencode/stock/` for offline boot/vendor_boot/dtbo/touch-firmware extraction when complete; it is not in Git.

### Device-session offline preparation

- Added `scripts/probe-elish-device.sh` (read-only ADB probe: props, live `/sys/firmware/fdt`, GPT primary/backup, `/proc/iomem`, memory/UFS geometry; no device writes) and `scripts/boot-elish-safe.sh` (RAM-only `fastboot boot` wrapper that refuses flash/erase/lock and checks product/unlock state where the bootloader supports it).
- Documented bootloader unlock/re-lock recovery and safety rules in `docs/BOOTLOADER_SAFETY.md`, and the first-session checklist in `docs/DEVICE_DAY_CHECKLIST.md`. Key facts: elish fastboot does not implement `getvar unlocked`/`secure`; only `fastboot boot` is allowed; accidental re-lock recovery is account/Mi Unlock-gated (or authorized EDL/service), not a free fastboot path.

### Not done yet

- Device boot: no physical elish connected (ADB shows only local emulators); real hardware DTB, Data seed, verified-root kernel/payload rebuild, and runtime qualification are still pending. G0 (UniXNU menu → DarwinBoot EBS → XNU entry) and G1 (home screen/touch) require real-device verification.
