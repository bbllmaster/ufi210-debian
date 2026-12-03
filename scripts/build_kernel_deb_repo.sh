#!/usr/bin/env bash
# 为本地内核 deb 目录生成 apt 索引（flat 仓库）。
# 用法：scripts/build_kernel_deb_repo.sh <deb-dir>
set -euo pipefail
DIR="${1:?用法: $0 <deb-dir>}"
cd "$DIR"
dpkg-scanpackages . /dev/null > Packages
gzip -9c Packages > Packages.gz
echo "已生成 $DIR/Packages(.gz)"
