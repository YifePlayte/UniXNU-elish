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

### Not done yet

- XNU kernel/payload build: requires iPadOS 17.7.11 `21H461` IPSW/kernelcache, platform seed and trust cache; not present on this host at the time of this record.
- Device boot: no elish connected; G0 (UniXNU menu → DarwinBoot EBS → XNU entry) and G1 (home screen/touch) require real-device verification.
