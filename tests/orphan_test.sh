#!/bin/bash
# orphan_test.sh — Kafinaat yetim-süreç testleri (sahip: Argon).
# Yalnızca CONTRACTS.md'ye göre yazıldı. ProcHarness'i FIFO üzerinden sürer.
# Her senaryo için PASS/FAIL yazar; herhangi FAIL'de çıkış kodu 1.
#
# GÜVENLİK: Yalnızca bu betiğin başlattığı harness'lerin PID'ine bağlı caffeinate
# çocuklarına bakılır/dokunulur ("caffeinate -d -w <harnessPID>"). Kullanıcının
# başka caffeinate süreçlerine hiç dokunulmaz.
#
# Ortam: HARNESS=<yol> (varsayılan .build/release veya .build/debug ProcHarness)

set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

HARNESS="${HARNESS:-}"
if [ -z "$HARNESS" ]; then
  for c in "$ROOT/.build/release/ProcHarness" "$ROOT/.build/debug/ProcHarness"; do
    if [ -x "$c" ]; then HARNESS="$c"; break; fi
  done
fi
if [ -z "$HARNESS" ] || [ ! -x "$HARNESS" ]; then
  echo "ProcHarness bulunamadı. Önce 'swift build' çalıştırın (ya da HARNESS=<yol> verin)."
  exit 2
fi

TMP="$(mktemp -d "${TMPDIR:-/tmp}/kafinaat-orphan.XXXXXX")"
SEQ=0
FAILS=0
ALL_PIDS=""
H_PID=""
H_DIR=""
H_RESP=0
LAST=""
SC_ERR=""
CHILDREN_SEEN=""

export SWIFT_BACKTRACE="enable=no"   # çökme testinde geri-iz süresi 2 sn ölçümünü bozmasın

# ---------------------------------------------------------------- yardımcılar

alive() { # $1=pid; canlı ve zombi değil
  local s
  s="$(ps -o stat= -p "$1" 2>/dev/null | tr -d ' ')"
  [ -n "$s" ] && [ "${s#Z}" = "$s" ]
}

note_fail() { SC_ERR="$SC_ERR; $1"; }

# Bu harness'in caffeinate çocukları (regex: PID tam eşleşmeli, 1234 ≠ 12345)
caf_pids() { pgrep -f "caffeinate -d -w $H_PID( |\$)" 2>/dev/null; }
caf_count() { caf_pids | wc -l | tr -d ' '; }
# Harness'in her türlü doğrudan çocuğu (zombi dahil) — I4
kid_count() { pgrep -P "$H_PID" 2>/dev/null | wc -l | tr -d ' '; }

snap_children() {
  local c
  for c in $(caf_pids); do CHILDREN_SEEN="$CHILDREN_SEEN $c"; done
}

assertion_present() {
  local out c
  out="$(pmset -g assertions 2>/dev/null)" || return 1
  if echo "$out" | grep -Eq "Created for PID: $H_PID([^0-9]|\$)"; then return 0; fi
  for c in $CHILDREN_SEEN; do
    if echo "$out" | grep -Eq "pid $c\(caffeinate\)"; then return 0; fi
  done
  return 1
}

wait_out() { # $1=regex $2=desisaniye
  local i=0
  while [ "$i" -lt "$2" ]; do
    if grep -Eq "$1" "$H_DIR/out" 2>/dev/null; then return 0; fi
    sleep 0.1
    i=$((i + 1))
  done
  return 1
}

resp_count() { grep -Ec '^(OK|ERR)' "$H_DIR/out" 2>/dev/null; }

h_start() {
  SEQ=$((SEQ + 1))
  H_DIR="$TMP/h$SEQ"
  mkdir -p "$H_DIR"
  mkfifo "$H_DIR/in"
  exec 3<>"$H_DIR/in"
  "$HARNESS" <"$H_DIR/in" >"$H_DIR/out" 2>"$H_DIR/err" 3>&- &
  H_PID=$!
  ALL_PIDS="$ALL_PIDS $H_PID"
  H_RESP=0
  CHILDREN_SEEN=""
  if ! wait_out '^READY' 100; then
    note_fail "harness 10 sn içinde READY vermedi"
    return 1
  fi
  return 0
}

# Komut gönder, yanıtı bekle; yanıt satırı $LAST'ta
cmd() {
  local want=$((H_RESP + 1)) i=0
  echo "$1" >&3
  H_RESP=$want
  while [ "$i" -lt 100 ]; do
    if [ "$(resp_count)" -ge "$want" ]; then break; fi
    sleep 0.05
    i=$((i + 1))
  done
  LAST="$(grep -E '^(OK|ERR)' "$H_DIR/out" | sed -n "${want}p")"
  [ -n "$LAST" ]
}

child_of_last() { echo "$LAST" | sed -n 's/.*CHILD \([0-9a-z]*\).*/\1/p'; }

# $1 = beklenen (idle|running); durum + çocuk PID'i kontrol eder. $CPID'e çocuk PID'i yazar.
check_status() {
  CPID=""
  if ! cmd "status"; then note_fail "status yanıt vermedi"; return 1; fi
  CPID="$(child_of_last)"
  case "$1" in
    idle)
      echo "$LAST" | grep -q 'STATE idle' || note_fail "durum idle olmalıydı: $LAST"
      [ "$CPID" = "none" ] || note_fail "idle iken childPID dolu: $LAST"
      ;;
    running)
      echo "$LAST" | grep -q 'STATE running' || note_fail "durum running olmalıydı: $LAST"
      case "$CPID" in ''|none) note_fail "running iken childPID yok: $LAST" ;; esac
      ;;
  esac
}

# caffeinate çocuğu en geç ~2 sn (+0,5 sn betik payı) içinde kalmamalı
wait_no_caf() {
  local i=0
  while [ "$i" -lt 25 ]; do
    [ "$(caf_count)" = "0" ] && return 0
    sleep 0.1
    i=$((i + 1))
  done
  return 1
}

# Senaryo sonu: harness'in caffeinate çocuğu kalmamalı + pmset'te assertion kalmamalı
final_clean() {
  if ! wait_no_caf; then
    note_fail "caffeinate çocuğu kaldı (PID: $(caf_pids | tr '\n' ' '))"
    # Yalnızca bu harness'e bağlı sızıntıyı temizle
    caf_pids | while read -r p; do [ -n "$p" ] && kill "$p" 2>/dev/null; done
  fi
  local i=0
  while [ "$i" -lt 25 ]; do
    assertion_present || return 0
    sleep 0.1
    i=$((i + 1))
  done
  note_fail "pmset -g assertions içinde bizim assertion kaldı"
}

h_cleanup() {
  exec 3>&- 2>/dev/null
  if [ -n "$H_PID" ] && alive "$H_PID"; then
    kill -KILL "$H_PID" 2>/dev/null
  fi
  if [ -n "$H_PID" ]; then { wait "$H_PID"; } 2>/dev/null; fi
  # Harness öldüyse -w çocuğunun gitmesini bekle (yalnızca bu harness'in PID'i)
  if [ -n "$H_PID" ]; then wait_no_caf || caf_pids | while read -r p; do [ -n "$p" ] && kill "$p" 2>/dev/null; done; fi
}

# harness ölene kadar bekle (deciseconds); sonra çıkış kodunu $RC'ye yazar
wait_harness_exit() {
  local i=0
  while [ "$i" -lt "$1" ]; do
    alive "$H_PID" || break
    sleep 0.1
    i=$((i + 1))
  done
  if alive "$H_PID"; then return 1; fi
  { wait "$H_PID"; } 2>/dev/null
  RC=$?
  return 0
}

run_scenario() { # $1=ad $2=fonksiyon
  SC_ERR=""
  H_PID=""
  echo "--- $1"
  if h_start; then
    "$2"
  fi
  h_cleanup
  if [ -z "$SC_ERR" ]; then
    echo "PASS  $1"
  else
    echo "FAIL  $1${SC_ERR}"
    FAILS=$((FAILS + 1))
  fi
}

cleanup_all() {
  exec 3>&- 2>/dev/null
  local p
  for p in $ALL_PIDS; do
    if alive "$p"; then kill -KILL "$p" 2>/dev/null; fi
  done
  rm -rf "$TMP"
}
trap cleanup_all EXIT

# ---------------------------------------------------------------- senaryolar

sc_start_stop() {
  local cp argv
  cmd "start 5" || note_fail "start yanıt vermedi"
  echo "$LAST" | grep -q '^OK' || note_fail "start başarısız: $LAST"
  check_status running
  cp="$CPID"
  [ "$(caf_count)" = "1" ] || note_fail "tam 1 caffeinate bekleniyordu, bulunan: $(caf_count)"
  snap_children
  argv="$(ps -o command= -p "$cp" 2>/dev/null)"
  case "$argv" in
    *"caffeinate -d -w $H_PID -t 300") ;;
    *) note_fail "argv beklenen biçimde değil (I2/§6): '$argv'" ;;
  esac
  if assertion_present; then echo "  bilgi: pmset'te assertion görüldü"; else echo "  bilgi: pmset'te assertion görülmedi (yalnızca bilgi)"; fi

  cmd "stop" || note_fail "stop yanıt vermedi"
  check_status idle
  wait_no_caf || note_fail "stop sonrası caffeinate kaldı"
  [ "$(kid_count)" = "0" ] || note_fail "stop sonrası çocuk/zombi kaldı (I4)"
  alive "$cp" && note_fail "eski çocuk $cp hâlâ canlı"

  # süresiz: -t olmamalı
  cmd "start inf" || note_fail "start inf yanıt vermedi"
  check_status running
  cp="$CPID"
  snap_children
  argv="$(ps -o command= -p "$cp" 2>/dev/null)"
  case "$argv" in
    *"caffeinate -d -w $H_PID") ;;
    *) note_fail "süresiz argv hatalı: '$argv'" ;;
  esac
  cmd "stop" || note_fail "stop yanıt vermedi"
  check_status idle
  wait_no_caf || note_fail "ikinci stop sonrası caffeinate kaldı"
  [ "$(kid_count)" = "0" ] || note_fail "ikinci stop sonrası çocuk/zombi kaldı"

  # geçersiz süreler: hata, süreç yok
  cmd "start 0" || note_fail "start 0 yanıt vermedi"
  echo "$LAST" | grep -q '^ERR' || note_fail "start 0 hata vermeliydi: $LAST"
  cmd "start 1441" || note_fail "start 1441 yanıt vermedi"
  echo "$LAST" | grep -q '^ERR' || note_fail "start 1441 hata vermeliydi: $LAST"
  check_status idle
  [ "$(caf_count)" = "0" ] || note_fail "geçersiz süre sonrası caffeinate başladı"

  # idle iken stop: bildirim üretmemeli
  local before after
  before="$(grep -c '^EVENT' "$H_DIR/out")"
  cmd "stop" || note_fail "idle stop yanıt vermedi"
  sleep 0.2
  after="$(grep -c '^EVENT' "$H_DIR/out")"
  [ "$before" = "$after" ] || note_fail "idle iken stop onChange çağırdı"

  final_clean
}

sc_switch() {
  local c1 c2 c3 step
  cmd "start 5" || note_fail "start yanıt vermedi"
  check_status running; c1="$CPID"; snap_children
  [ "$(caf_count)" = "1" ] || note_fail "adım1: 1 süreç bekleniyordu, bulunan $(caf_count)"

  cmd "start inf" || note_fail "start inf yanıt vermedi"
  check_status running; c2="$CPID"; snap_children
  [ "$c1" != "$c2" ] || note_fail "kapsül değişince PID değişmedi"
  [ "$(caf_count)" = "1" ] || note_fail "adım2: çift süreç! bulunan $(caf_count) (I1)"
  [ "$(kid_count)" = "1" ] || note_fail "adım2: eski süreç toplanmadı/zombi (I4), çocuk sayısı $(kid_count)"
  alive "$c1" && note_fail "eski çocuk $c1 hâlâ canlı"

  cmd "start 10" || note_fail "start 10 yanıt vermedi"
  check_status running; c3="$CPID"; snap_children
  [ "$c2" != "$c3" ] || note_fail "ikinci geçişte PID değişmedi"
  [ "$(caf_count)" = "1" ] || note_fail "adım3: çift süreç! bulunan $(caf_count)"
  [ "$(kid_count)" = "1" ] || note_fail "adım3: zombi/artık çocuk, sayı $(kid_count)"
  alive "$c2" && note_fail "eski çocuk $c2 hâlâ canlı"

  # Geçişlerde ara .idle bildirimi olmamalı (§4 start/2)
  local idles
  idles="$(grep -c '^EVENT idle' "$H_DIR/out")"
  [ "$idles" = "0" ] || note_fail "kapsül değişiminde ara EVENT idle geldi ($idles)"

  # Geçersiz değer çalışan oturumu durdurmamalı
  cmd "start 0" || note_fail "start 0 yanıt vermedi"
  echo "$LAST" | grep -q '^ERR' || note_fail "start 0 hata vermeliydi"
  check_status running
  [ "$CPID" = "$c3" ] || note_fail "geçersiz start eski oturumu bozdu"

  cmd "stop" || note_fail "stop yanıt vermedi"
  check_status idle
  final_clean
}

sc_rapid() {
  local i=0 max=0 n
  {
    while [ "$i" -lt 50 ]; do
      if [ $((i % 2)) -eq 0 ]; then echo "start inf"; else echo "start 5"; fi
      echo "stop"
      i=$((i + 1))
    done
  } >&3
  H_RESP=$((H_RESP + 100))
  i=0
  while [ "$i" -lt 600 ]; do
    n="$(caf_count)"
    [ "$n" -gt "$max" ] && max="$n"
    [ "$(resp_count)" -ge "$H_RESP" ] && break
    sleep 0.05
    i=$((i + 1))
  done
  [ "$(resp_count)" -ge "$H_RESP" ] || note_fail "100 komutun yanıtı 30 sn içinde gelmedi"
  [ "$max" -le 1 ] || note_fail "hızlı aç/kapa sırasında aynı anda $max caffeinate görüldü (I1)"
  [ "$(grep -c '^ERR' "$H_DIR/out")" = "0" ] || note_fail "hızlı aç/kapa sırasında ERR yanıtı geldi"
  check_status idle
  wait_no_caf || note_fail "50 aç/kapa sonrası caffeinate kaldı"
  [ "$(kid_count)" = "0" ] || note_fail "50 aç/kapa sonrası zombi/çocuk kaldı (I4): $(kid_count)"
  # Son durum açık olarak bırakılıp sonra kapatılırsa da temiz olmalı
  cmd "start 5" || note_fail "start yanıt vermedi"
  cmd "stop" || note_fail "stop yanıt vermedi"
  final_clean
}

sc_timeout() { # 1 dk özel süre
  local t0 elapsed cp
  t0=$SECONDS
  cmd "start 1" || note_fail "start 1 yanıt vermedi"
  check_status running; cp="$CPID"; snap_children
  echo "$LAST" | grep -q 'endsAt=[0-9]' || note_fail "süreli oturumda endsAt dolu olmalıydı: $LAST"
  echo "  bilgi: -t 60 dolması bekleniyor (~60 sn)..."
  if ! wait_out '^EVENT idle' 800; then
    note_fail "80 sn içinde EVENT idle gelmedi (I6)"
  else
    elapsed=$((SECONDS - t0))
    [ "$elapsed" -ge 55 ] || note_fail "oturum çok erken bitti (${elapsed} sn)"
    [ "$elapsed" -le 70 ] || note_fail "oturum çok geç bitti (${elapsed} sn)"
  fi
  check_status idle
  alive "$cp" && note_fail "-t dolduktan sonra çocuk $cp hâlâ canlı"
  wait_no_caf || note_fail "-t dolduktan sonra caffeinate kaldı"
  [ "$(kid_count)" = "0" ] || note_fail "-t sonrası zombi kaldı (I4)"
  alive "$H_PID" || note_fail "harness -t sonrası ölmemeliydi"
  # Yeniden başlatılabilmeli
  cmd "start 5" || note_fail "-t sonrası yeniden start yanıt vermedi"
  check_status running
  cmd "stop" || note_fail "stop yanıt vermedi"
  final_clean
}

# $1=sinyal adı, $2=beklenen çıkış kodu ("" = serbest, 0 olmamalı)
signal_harness() {
  local sig="$1" want="$2"
  cmd "start inf" || note_fail "start yanıt vermedi"
  check_status running
  snap_children
  [ "$(caf_count)" = "1" ] || note_fail "sinyalden önce 1 caffeinate bekleniyordu"
  kill "-$sig" "$H_PID" 2>/dev/null
  if ! wait_harness_exit 30; then
    note_fail "harness SIG$sig sonrası 3 sn içinde ölmedi"
    return
  fi
  if [ -n "$want" ] && [ "$RC" != "$want" ]; then
    note_fail "SIG$sig çıkış kodu $RC, beklenen $want"
  fi
  final_clean
}

sc_sigterm() { signal_harness TERM 143; }   # I9: exit(128+15)
sc_sigint()  { signal_harness INT 130; }    # I9: exit(128+2)
sc_sigkill() { signal_harness KILL 137; }   # -w kapsar

sc_crash() {
  cmd "start inf" || note_fail "start yanıt vermedi"
  check_status running
  snap_children
  echo "crash" >&3
  # Çökme sonrası geri-iz vb. için süreç ölümünü 30 sn'ye kadar bekle; 2 sn kuralı ölümden itibaren işler
  if ! wait_harness_exit 300; then
    note_fail "harness crash komutundan sonra ölmedi"
    return
  fi
  [ "$RC" != "0" ] || note_fail "fatalError sonrası çıkış kodu 0 olmamalıydı"
  final_clean
}

sc_quit() { # normal çıkış
  cmd "start inf" || note_fail "start yanıt vermedi"
  check_status running
  snap_children
  echo "quit" >&3
  if ! wait_harness_exit 30; then
    note_fail "harness quit sonrası ölmedi"
    return
  fi
  [ "$RC" = "0" ] || note_fail "normal çıkış kodu 0 olmalıydı, $RC"
  final_clean
}

sc_external_kill() { # I6: çocuk dışarıdan ölürse durum idle'a dönmeli (yalnızca harness'in kendi çocuğu)
  local cp ppid
  cmd "start inf" || note_fail "start yanıt vermedi"
  check_status running; cp="$CPID"; snap_children
  ppid="$(ps -o ppid= -p "$cp" 2>/dev/null | tr -d ' ')"
  if [ "$ppid" != "$H_PID" ]; then
    note_fail "raporlanan çocuk $cp bu harness'in çocuğu değil (ppid=$ppid); dokunulmadı"
    return
  fi
  kill -TERM "$cp" 2>/dev/null
  if ! wait_out '^EVENT idle' 30; then
    note_fail "çocuk dışarıdan öldürüldü ama 3 sn içinde EVENT idle gelmedi (I6)"
  fi
  check_status idle
  [ "$(kid_count)" = "0" ] || note_fail "dışarıdan öldürülen çocuk toplanmadı/zombi (I4)"
  # Yeniden başlatılabilmeli
  cmd "start 5" || note_fail "yeniden start yanıt vermedi"
  check_status running
  cmd "stop" || note_fail "stop yanıt vermedi"
  final_clean
}

# ---------------------------------------------------------------- çalıştır

echo "Harness: $HARNESS"
run_scenario "1. başlat/durdur"                           sc_start_stop
run_scenario "2. kapsül değiştir (çift süreç yok)"        sc_switch
run_scenario "3. 50 kez hızlı aç/kapa"                    sc_rapid
run_scenario "4. -t süresinin dolması (1 dk özel süre)"   sc_timeout
run_scenario "5. harness'e SIGTERM"                       sc_sigterm
run_scenario "5b. harness'e SIGINT"                       sc_sigint
run_scenario "6. harness'e SIGKILL"                       sc_sigkill
run_scenario "7. harness içinde fatalError çökmesi"       sc_crash
run_scenario "8. normal çıkış (quit)"                     sc_quit
run_scenario "9. çocuk dışarıdan öldürülürse (I6)"        sc_external_kill

echo "==="
if [ "$FAILS" -gt 0 ]; then
  echo "SONUÇ: $FAILS senaryo FAIL"
  exit 1
fi
echo "SONUÇ: tüm senaryolar PASS"
exit 0
