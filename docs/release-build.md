# 发布构建

发布产物按 target 生成，每个 target 包含：

```
ufi210-<target>-<version>.zip
    system.img
    cache.img
    userdata.img
    boot.img                    正常内核
    boot-no-gps-no-modem.img    可选：关闭 modem/GPS
    SHA256SUMS
    README.md
deb/
    ufi210-kernel-image_<ver>_armhf.deb
    ufi210-kernel-image-server_<ver>_armhf.deb
    Packages / Packages.gz / Release
```

## 本地构建

```bash
# 先用 build.sh / 单 target 脚本准备好 out/mainline 下的产物
scripts/build_release_bundle.sh --target zu02-dw01 --version v1.3
scripts/build_release_bundle.sh --target jz04_v21  --version v1.3
```

默认输出到 `out/release/<version>/<target>/`，可用 `--out` 指定。

脚本会：

1. 收集 system/cache/userdata/boot/ boot-no-gps-no-modem
2. 生成 SHA256SUMS 与 README
3. 用 `create_deterministic_zip.py` 打稳定 zip
4. 构建 normal/server 两个 deb，生成 apt 索引（有 `UFI210_REPO_GNUPGHOME` 时签名）

## GitHub Actions（托管 runner）

`.github/workflows/release.yml`：

- 触发：`workflow_dispatch`（输入版本号）或推送 `v*` tag
- Runner：`ubuntu-22.04`（公开仓库 4 vCPU / 16 GB / 14 GB 磁盘）
- 构建输入来自仓库内 `resource/public-inputs/<target>/`：
  - `19.boot.img`（原厂 boot，用于 QCDT）
  - `0.modem/image/` 所需固件子集
  - NV 用同尺寸全零占位文件现场生成，公开输入不含 MAC
- 步骤：释放磁盘 → 准备输入 → `build.sh`（内核 + 根卷）→ server 内核 → server boot → 发布包 → 上传 artifact → tag 时创建 Release
- 磁盘实测约 6–7 GB，`BUILD_TMPFS_SIZE=4g`

公共 CI（`ci.yml`）只做静态检查与单测。

### 注册 self-hosted runner

在仓库 Settings → Actions → Runners 里拿 registration token，然后在构建机上：

```bash
mkdir actions-runner && cd actions-runner
curl -o runner.tar.gz -L https://github.com/actions/runner/releases/latest/download/actions-runner-linux-arm64-<ver>.tar.gz
tar xzf runner.tar.gz
./config.sh --url https://github.com/bbllmaster/ufi210-debian --token <TOKEN> --labels self-hosted,ufi210-builder
sudo ./svc.sh install && sudo ./svc.sh start
```
