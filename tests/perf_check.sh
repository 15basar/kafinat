#!/bin/bash
# perf_check.sh — Boşta CPU/RSS ölçümü (sahip: Argon).
# Uygulamayı başlatır (ya da KAFINAAT_PID ile verilen çalışan süreci kullanır),
# 60 sn boşta bırakır, ps ile ölçer. CPU < 0.5% ve RSS < 40 MB değilse FAIL (çıkış 1).
#
# Ortam:
#   APP_BIN=<yol>        varsayılan build.noindex/Kafinat.app/Contents/MacOS/Kafinat
#   KAFINAAT_PID=<pid>   zaten çalışan bir örneği ölç (başlatma/kapatma yapılmaz)
#   IDLE_SECONDS=60      ölçüm süresi
#   SAMPLE_INTERVAL=5    örnekleme aralığı (sn)

set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_BIN="${APP_BIN:-$ROOT/build.noindex/Kafinat.app/Contents/MacOS/Kafinat}"
IDLE_SECONDS="${IDLE_SECONDS:-60}"
SAMPLE_INTERVAL="${SAMPLE_INTERVAL:-5}"
CPU_LIMIT="0.5"          # yüzde
RSS_LIMIT_KB=$((40 * 1024))

STARTED_BY_US=0
PID="${KAFINAAT_PID:-}"

cleanup() {
  # Yalnızca kendi başlattığımız süreci kapat (SIGTERM → uygulama temizlik yapar)
  if [ "$STARTED_BY_US" = "1" ] && [ -n "$PID" ] && kill -0 "$PID" 2>/dev/null; then
    kill -TERM "$PID" 2>/dev/null
    local i=0
    while [ "$i" -lt 30 ] && kill -0 "$PID" 2>/dev/null; do sleep 0.1; i=$((i + 1)); done
    kill -0 "$PID" 2>/dev/null && kill -KILL "$PID" 2>/dev/null
    { wait "$PID"; } 2>/dev/null
  fi
}
trap cleanup EXIT

if [ -z "$PID" ]; then
  if [ ! -x "$APP_BIN" ]; then
    echo "Uygulama bulunamadı: $APP_BIN (önce ./scripts/build.sh çalıştırın)"
    exit 2
  fi
  "$APP_BIN" >/dev/null 2>&1 &
  PID=$!
  STARTED_BY_US=1
  echo "Uygulama başlatıldı, PID=$PID"
else
  echo "Mevcut süreç ölçülüyor, PID=$PID"
fi

# Açılış gürültüsünün sönmesi için kısa bekleme
sleep 5
if ! kill -0 "$PID" 2>/dev/null; then
  echo "FAIL  uygulama açılışta çıktı (PID=$PID)"
  exit 1
fi

# ps time= ("M:SS.cc" ya da "H:MM:SS.cc") → saniye
cpu_seconds() {
  ps -o time= -p "$PID" 2>/dev/null | awk '{
    n = split($1, a, ":"); s = 0
    for (i = 1; i <= n; i++) s = s * 60 + a[i]
    printf "%.3f", s
  }'
}
# Gerçek fiziksel bellek (footprint, KB). ps RSS paylaşılan sistem kütüphanesi sayfalarını da sayar, yanıltıcıdır.
rss_kb() {
  footprint "$PID" 2>/dev/null | awk '/Footprint:/ {for(i=1;i<=NF;i++) if($i=="Footprint:"){v=$(i+1); u=$(i+2)}; if (u=="KB") k=v; else if (u=="MB") k=v*1024; else if (u=="GB") k=v*1024*1024; else k=v/1024; printf "%d", k; exit}'
}
ps_rss_kb() { ps -o rss= -p "$PID" 2>/dev/null | tr -d ' '; }

cpu0="$(cpu_seconds)"
t0=$SECONDS
max_rss=0
samples=0
echo "Boşta ölçüm: ${IDLE_SECONDS} sn ..."
while [ $((SECONDS - t0)) -lt "$IDLE_SECONDS" ]; do
  sleep "$SAMPLE_INTERVAL"
  if ! kill -0 "$PID" 2>/dev/null; then
    echo "FAIL  ölçüm sırasında uygulama çıktı"
    exit 1
  fi
  r="$(rss_kb)"
  if [ -n "$r" ]; then
    samples=$((samples + 1))
    [ "$r" -gt "$max_rss" ] && max_rss="$r"
    echo "  örnek $samples: footprint=${r} KB (ps RSS=$(ps_rss_kb) KB)  %cpu(ps)=$(ps -o %cpu= -p "$PID" | tr -d ' ')"
  fi
done
elapsed=$((SECONDS - t0))
cpu1="$(cpu_seconds)"
[ "$elapsed" -gt 0 ] || elapsed=1

# CPU% = (harcanan cpu saniyesi / geçen gerçek saniye) * 100
cpu_pct="$(awk -v a="$cpu0" -v b="$cpu1" -v e="$elapsed" 'BEGIN { printf "%.3f", (b - a) / e * 100 }')"
rss_mb="$(awk -v k="$max_rss" 'BEGIN { printf "%.1f", k / 1024 }')"

echo "Sonuç: CPU=${cpu_pct}% (limit < ${CPU_LIMIT}%), azami footprint=${rss_mb} MB (limit < 40 MB), süre=${elapsed} sn"

rc=0
if awk -v c="$cpu_pct" -v l="$CPU_LIMIT" 'BEGIN { exit !(c < l) }'; then
  echo "PASS  CPU"
else
  echo "FAIL  CPU ${cpu_pct}% >= ${CPU_LIMIT}%"
  rc=1
fi
if [ "$max_rss" -lt "$RSS_LIMIT_KB" ] && [ "$max_rss" -gt 0 ]; then
  echo "PASS  footprint"
else
  echo "FAIL  footprint ${rss_mb} MB (limit < 40 MB)"
  rc=1
fi

# Boştayken bu uygulamaya bağlı caffeinate çocuğu olmamalı (yalnızca bu PID'e bağlı olanlar)
if pgrep -f "caffeinate -d -w $PID( |\$)" >/dev/null 2>&1; then
  echo "FAIL  boştayken uygulamanın caffeinate çocuğu var"
  rc=1
else
  echo "PASS  boşta caffeinate çocuğu yok"
fi

exit "$rc"
