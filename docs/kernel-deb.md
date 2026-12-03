# 内核 deb 包

把已构建的 boot 镜像打成 Debian 包，安装/升级时自动写入 boot 分区。

## 构建

```bash
# server 变体（no-GPS/no-modem）
scripts/build_kernel_deb.sh \
  --boot out/mainline/kernel-jz04/boot-jz04dts.img \
  --variant server --target jz04_v21 \
  --version 7.0.0-msm8909-1 --output out/deb

# 正常变体
scripts/build_kernel_deb.sh \
  --boot out/mainline/trixie/jz04_v21/debian-large-rootfs/boot.img \
  --variant normal --target jz04_v21 \
  --version 7.0.0-msm8909-1 --output out/deb
```

产物：

```
ufi210-kernel-image_<ver>_armhf.deb
ufi210-kernel-image-server_<ver>_armhf.deb
```

## 包内容

```
/usr/lib/ufi210/boot/boot.img     预组装的 Android boot 镜像
/etc/ufi210/kernel-target         target/variant/version/boot_sha256
DEBIAN/postinst                   写 /dev/mmcblk0p20，旧镜像备份到 /boot/ufi210/boot.img.prev
```

设备上没有 python，所以 boot 镜像在构建机预组装，设备端只做 dd。

## 本地 apt 源

```bash
scripts/build_kernel_deb_repo.sh out/deb
python3 -m http.server 8018 --bind 10.10.10.123
```

设备：

```bash
echo 'deb [trusted=yes] http://10.10.10.123:8018 ./' > /etc/apt/sources.list.d/ufi210.list
apt-get update
apt-get install ufi210-kernel-image-server
```

## 已验证

- `dpkg -i` 安装触发 postinst，写 boot 并生成备份
- 版本升级（-1 → -2）走 `apt-get install` 成功
- 写入后 `head -c <size> /dev/mmcblk0p20 | sha256sum` 与包内镜像一致
- 写入失败时可用 `/boot/ufi210/boot.img.prev` 回滚

## 待办

- 仓库签名（当前用 `[trusted=yes]`）
- 内核模块独立打包（目前模块编译进内核）
