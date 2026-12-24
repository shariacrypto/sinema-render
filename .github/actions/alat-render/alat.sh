#!/usr/bin/env bash
# alat.sh: pasang alat render ke ~/.cache/alat-render (atau pakai yang sudah tersimpan), lalu buktikan Chromium bisa menggambar WebGL.
# Font sistem ikut disimpan karena simbol yang tidak ada di font film diambil dari sana; semua mesin harus memakai font yang sama.
set -uo pipefail
VERSI=1.48.2; D="$HOME/.cache/alat-render"; mkdir -p "$D/bin" "$D/deb"; lengkap=1; mulai=$SECONDS
export PATH="$D/bin:$PATH" NODE_PATH="$D/node_modules" PLAYWRIGHT_BROWSERS_PATH="$D/pw"
lapor() { echo "· $1 ($((SECONDS - mulai)) dtk)"; }
punya() { dpkg-query -W -f '${Status}' "$1" 2>/dev/null | grep -q "ok installed"; }

# 1. ffmpeg + ffprobe statis: tiap sumber dicoba sekali dengan batas waktu pendek, tidak menunggu situs yang macet
statis() { local t; t=$(mktemp -d); curl -fsSL --connect-timeout 10 --max-time "$2" "$1" -o "$t/f.tar.xz" && { [ -z "${3:-}" ] || echo "$3  $t/f.tar.xz" | sha256sum -c --quiet; } \
  && tar -xJf "$t/f.tar.xz" -C "$t" && find "$t" -type f \( -name ffmpeg -o -name ffprobe \) -exec cp {} "$D/bin/" \; ; rm -rf "$t"; "$D/bin/ffmpeg" -version >/dev/null 2>&1 && "$D/bin/ffprobe" -version >/dev/null 2>&1; }
btbn() { local u=https://github.com/BtbN/FFmpeg-Builds/releases/download/latest b; b=$(curl -fsSL --connect-timeout 10 --max-time 30 "$u/checksums.sha256" | grep -E ' ffmpeg-n[0-9.]+-latest-linux64-gpl-[0-9.]+\.tar\.xz$' | sort -k2V | head -1)
  [ -n "$b" ] && statis "$u/${b##* }" 120 "${b%% *}"; }
if ! { "$D/bin/ffmpeg" -version && "$D/bin/ffprobe" -version; } >/dev/null 2>&1; then
  statis https://johnvansickle.com/ffmpeg/releases/ffmpeg-release-amd64-static.tar.xz 45 || btbn \
    || { lengkap=0; rm -f "$D"/bin/ff*; echo "::warning::ffmpeg statis gagal diunduh; pakai apt"; sudo timeout 200 apt-get update -q >/dev/null; sudo timeout 300 apt-get install -y -q ffmpeg >/dev/null; }
fi
which ffmpeg >/dev/null && which ffprobe >/dev/null || { echo "::error::ffmpeg tidak terpasang"; exit 1; }
lapor "$(ffmpeg -version | head -1 | cut -c1-40)"

# 2. Playwright + Chromium
[ -d "$D/node_modules/playwright" ] || (cd "$D" && npm install -q --no-save --no-package-lock --prefix "$D" "playwright@$VERSI" >/dev/null) || { echo "::error::Playwright gagal dipasang"; exit 1; }
pw() { (cd "$D" && npx playwright "$@"); }
for i in 1 2 3; do pw install chromium >/dev/null 2>&1 && break; [ $i = 3 ] && { echo "::error::Chromium gagal diunduh"; exit 1; }; sleep 5; done
lapor "Chromium"

# 3. font & pustaka sistem: hanya paket yang belum ada di mesin (paket lama tidak ikut dinaikkan versinya)
kurang=(); for p in $(pw install-deps --dry-run chromium 2>/dev/null | grep -oE 'no-install-recommends .*' | sed 's/^no-install-recommends//; s/"//g') poppler-utils; do punya "$p" || kurang+=("$p"); done
if [ ${#kurang[@]} -gt 0 ]; then
  if ! ls "$D"/deb/*.deb >/dev/null 2>&1; then
    mkdir -p "$D/deb/partial"
    sudo timeout 200 apt-get update -q >/dev/null; sudo timeout 600 apt-get install -y -q --no-install-recommends --download-only -o Dir::Cache::archives="$D/deb" -o Acquire::Retries=3 "${kurang[@]}" >/dev/null || lengkap=0
    sudo chown -R "$(id -u):$(id -g)" "$D/deb"; rm -rf "$D/deb/partial" "$D/deb/lock"
  fi
  sudo dpkg -i --skip-same-version --refuse-downgrade "$D"/deb/*.deb >/dev/null 2>/tmp/dpkg.txt || { tail -3 /tmp/dpkg.txt; }
  sisa=(); for p in "${kurang[@]}"; do punya "$p" || sisa+=("$p"); done
  if [ ${#sisa[@]} -gt 0 ]; then echo "::warning::dipasang langsung lewat apt: ${sisa[*]}"; sudo timeout 200 apt-get update -q >/dev/null; sudo timeout 300 apt-get install -y -q --no-install-recommends -f "${sisa[@]}" >/dev/null || lengkap=0; fi
fi
lapor "font & pustaka (${#kurang[@]} paket)"

# 4. bukti: Chromium terbuka dan WebGL2 tergambar
node -e '
const { chromium } = require("playwright"); (async () => { const b = await chromium.launch({ args: ["--use-angle=swiftshader", "--enable-unsafe-swiftshader", "--ignore-gpu-blocklist"] });
const p = await b.newPage(); const ok = await p.evaluate(() => { const g = document.createElement("canvas").getContext("webgl2"); if (!g) return 0; g.clearColor(0, 1, 0, 1); g.clear(g.COLOR_BUFFER_BIT); const a = new Uint8Array(4); g.readPixels(0, 0, 1, 1, g.RGBA, g.UNSIGNED_BYTE, a); return a[1] === 255; });
await b.close(); if (!ok) throw new Error("WebGL2 tidak tersedia"); })().catch(e => { console.error("::error::" + e.message.split("\n")[0]); process.exit(1); });' || exit 1
lapor "siap"
if [ -n "${GITHUB_ENV:-}" ]; then { echo "NODE_PATH=$NODE_PATH"; echo "PLAYWRIGHT_BROWSERS_PATH=$PLAYWRIGHT_BROWSERS_PATH"; } >> "$GITHUB_ENV"; echo "$D/bin" >> "$GITHUB_PATH"; echo "lengkap=$lengkap" >> "$GITHUB_OUTPUT"; fi
