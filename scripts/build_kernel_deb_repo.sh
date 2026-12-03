#!/usr/bin/env bash
# 为本地内核 deb 目录生成 apt 索引（flat 仓库）。
# 用法：scripts/build_kernel_deb_repo.sh <deb-dir>
set -euo pipefail
DIR="${1:?用法: $0 <deb-dir>}"
cd "$DIR"
dpkg-scanpackages . /dev/null > Packages
gzip -9c Packages > Packages.gz
apt-ftparchive release . > Release
if [[ -n "${UFI210_REPO_GNUPGHOME:-}" && -d "$UFI210_REPO_GNUPGHOME" ]]; then
    GNUPGHOME="$UFI210_REPO_GNUPGHOME" gpg --batch --yes --armor --detach-sign -o Release.gpg Release
    GNUPGHOME="$UFI210_REPO_GNUPGHOME" gpg --batch --yes --clearsign -o InRelease Release
    echo "已生成签名：Release.gpg / InRelease"
fi
echo "已生成 $DIR/Packages(.gz) 与 Release"
