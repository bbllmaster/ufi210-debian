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

## GitHub Actions

`.github/workflows/release.yml`：

- 触发：`workflow_dispatch`（输入版本号）或推送 `v*` tag
- Runner：`self-hosted`，因为构建需要仓库外的私有输入：
  - `resource/backup/zu02-dw01/`
  - `resource/backup/jz04_v21/`
  - 已构建的 `out/mainline/...` 产物
- 步骤：checkout → 对两个 target 跑 `build_release_bundle.sh` → 上传 artifact → tag 构建时创建 Release

公共 CI（`ci.yml`）只做静态检查与单测，不涉及私有输入。

### 注册 self-hosted runner

在仓库 Settings → Actions → Runners 里拿 registration token，然后在构建机上：

```bash
mkdir actions-runner && cd actions-runner
curl -o runner.tar.gz -L https://github.com/actions/runner/releases/latest/download/actions-runner-linux-arm64-<ver>.tar.gz
tar xzf runner.tar.gz
./config.sh --url https://github.com/bbllmaster/ufi210-debian --token <TOKEN> --labels self-hosted,ufi210-builder
sudo ./svc.sh install && sudo ./svc.sh start
```
