#!/usr/bin/env bash
#
# deploy.sh를 가짜 systemctl과 작은 가짜 서버로 실제로 돌려 본다. 진짜 서비스와 8080은 건드리지 않는다.
#   bash test-deploy.sh            모두 (약 1분)
#   bash test-deploy.sh 이름...    고른 것만
# 가짜 jar는 글자 파일이다: "이름 켜지는시간 죽는시간 방식" (죽는시간 -는 안 죽음, 방식은 ok나 mute)

# shellcheck disable=SC2329 # 상황 함수는 이름으로 부른다
set -u
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

if [ "${1:-}" != --one ]; then
    ALL="normal first_deploy first_deploy_bad dies_at_once dies_while_starting dies_after_answer no_answer stops_answering
         broken_upload missing_upload rollback_fails disconnected_good disconnected_bad killed_worker overlap
         interrupted_before unhealthy_before no_sudo leftovers restart_command_fails drill
         deploy_after_rollback deploy_after_two_rollbacks swap_fails swap_fails_after_rollback killed_before_swap"
    [ $# -gt 0 ] && ALL=$*
    ROOT=$(mktemp -d); trap 'rm -rf "$ROOT"' EXIT
    port=${TEST_PORT:-20800}; pids=()
    for name in $ALL; do
        port=$((port + 1)); mkdir "$ROOT/$name"
        "$BASH" "$0" --one "$name" "$ROOT/$name" "$port" > "$ROOT/$name.out" 2>&1 &
        pids+=("$!:$name")
    done
    failed=0
    for p in "${pids[@]}"; do
        if wait "${p%%:*}"; then echo "통과 ${p#*:}"; else echo "실패 ${p#*:}"; cat "$ROOT/${p#*:}.out"; failed=1; fi
        [ -z "${VERBOSE:-}" ] || cat "$ROOT/${p#*:}.out"
    done
    exit $failed
fi

NAME=$2 DIR=$3 PORT=$4
H=$DIR/home BIN=$DIR/bin S=$DIR/systemd
mkdir -p "$H/smash-deploy" "$BIN" "$S"
CURRENT=$H/smash-0.0.1-SNAPSHOT.jar PREVIOUS=$H/smash-previous.jar WORK=$H/smash-deploy
export SMASH_HOME=$H SMASH_HEALTH_URL=http://127.0.0.1:$PORT/privacy.html
export SMASH_START_LIMIT=${SMASH_START_LIMIT:-20} SMASH_WATCH_TIME=${SMASH_WATCH_TIME:-5}
export PATH=$BIN:$PATH FAKE=$S FAKE_PORT=$PORT FAKE_JAR=$CURRENT FAKE_RESTART_SEC=${FAKE_RESTART_SEC:-1}

# ---------------------------------------------------------------- 가짜 도구

cat > "$DIR/server.py" <<'PY'
import http.server, os, sys, threading, time
print("SECRET-IN-SERVER-LOG", flush=True)
try:
    name, boot, die, mode = open(sys.argv[1]).read().split()
except Exception:
    sys.exit(1)
if os.path.exists(os.environ["FAKE"] + "/broken-machine"):
    sys.exit(1)
if die != "-":
    threading.Timer(float(die), lambda: os._exit(1)).start()
time.sleep(float(boot))
began = time.time()
class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        if mode == "mute" or (mode == "fades" and time.time() - began > 2):
            time.sleep(60)
        self.send_response(200); self.end_headers(); self.wfile.write(name.encode())
    def log_message(self, *a): pass
http.server.ThreadingHTTPServer(("127.0.0.1", int(sys.argv[2])), Handler).serve_forever()
PY

# Restart=on-failure인 서비스 하나. 상태는 파일에 둔다
cat > "$DIR/supervise.sh" <<'SH'
n=0
state() { printf 'ActiveState=%s\nMainPID=%s\nNRestarts=%s\n' "$1" "$2" "$n" > "$FAKE/state.tmp"; mv "$FAKE/state.tmp" "$FAKE/state"; }
while :; do
    python3 "$FAKE/../server.py" "$FAKE_JAR" "$FAKE_PORT" >> "$FAKE/server.log" 2>&1 &
    pid=$!; state active "$pid"; wait "$pid"; rc=$?
    if [ "$rc" = 0 ]; then state inactive 0; exit; fi
    state activating 0; sleep "$FAKE_RESTART_SEC"; n=$((n + 1))
done
SH
cat > "$BIN/systemctl" <<'SH'
#!/usr/bin/env bash
stop() {
    [ -f "$FAKE/supervisor" ] || return 0
    local group; group=$(cat "$FAKE/supervisor")
    kill -9 -- "-$group" 2>/dev/null
    while kill -0 -- "-$group" 2>/dev/null; do sleep 0.05; done
}
echo "SECRET-FROM-SYSTEMCTL"; echo "$*" >> "$FAKE/calls"
case $1 in
    show) grep -v SECRET "$FAKE/state" ;;
    stop) stop ;;
    reset-failed) ;;
    restart)
        [ ! -e "$FAKE/refuse" ] || exit 1
        stop; rm -f "$FAKE/state"
        setsid bash "$FAKE/../supervise.sh" </dev/null >/dev/null 2>&1 3>&- 9>&- &
        echo $! > "$FAKE/supervisor"
        until [ -f "$FAKE/state" ]; do sleep 0.05; done ;;
esac
SH
cat > "$BIN/sudo" <<'SH'
#!/usr/bin/env bash
[ "$1" = -n ] && shift
[ ! -e "$FAKE/no-sudo" ] || { echo "sudo: a password is required" >&2; exit 1; }
[ "$1" != -l ] || exit 0
exec "$@"
SH
# 맥에는 없는 명령
command -v setsid >/dev/null || printf '%s\n' '#!/usr/bin/perl' 'use POSIX; POSIX::setsid(); exec @ARGV;' > "$BIN/setsid"
command -v flock >/dev/null || cat > "$BIN/flock" <<'PL'
#!/usr/bin/perl
use Fcntl ':flock';
my $wait = $ARGV[0] eq '-w' ? $ARGV[1] : 0; open(my $f, ">&=", $ARGV[-1]) or die;
for (0 .. $wait * 10) { exit 0 if flock($f, LOCK_EX | LOCK_NB); select(undef, undef, undef, 0.1) if $wait; }
exit 1;
PL
# 진짜 mv를 쓰되, 새 jar로 바꾸는 순간에 실패하거나 종료 신호를 받게 할 수 있다.
# 맥의 mv는 같은 파일끼리 옮겨도 성공하므로, 운영(Ubuntu)의 mv처럼 거절하게 한다
REAL_MV=$(command -v mv); export REAL_MV
REFUSE_SAME=yes; mv --version 2>/dev/null | grep -q GNU && REFUSE_SAME=no; export REFUSE_SAME
cat > "$BIN/mv" <<'SH'
#!/usr/bin/env bash
from=${*: -2:1} to=${*: -1}
if [ "$to" = "$FAKE_JAR" ] && [ "${from##*/}" = smash.jar ]; then
    [ ! -e "$FAKE/swap-fails" ] || exit 1
    [ ! -e "$FAKE/killed-at-swap" ] || { kill -TERM "$PPID"; exit 1; }
fi
if [ "$REFUSE_SAME" = yes ] && [ "$from" -ef "$to" ]; then
    echo "mv: '$from' and '$to' are the same file" >&2; exit 1
fi
exec "$REAL_MV" "$@"
SH
chmod +x "$BIN"/*

# ---------------------------------------------------------------- 도우미

fail() { echo "  !! $*"; FAILED=1; }
FAILED=0
trap 'systemctl stop smash >/dev/null 2>&1' EXIT

GOOD="1 - ok"
jar() { echo "$*"; }
running() { curl -s -m 3 "$SMASH_HEALTH_URL"; }
upload() { mkdir -p "$WORK/$1"; echo "$2" > "$WORK/$1/smash.jar"; cp "$HERE/deploy.sh" "$WORK/$1/"; }
sum() { sha256sum "$WORK/$1/smash.jar" | cut -d' ' -f1; }
run() { "$BASH" "$WORK/$1/deploy.sh" run "$1" "${2:-$(sum "$1")}"; }
start_with() { jar "$1" > "$CURRENT"; systemctl restart smash >/dev/null; until [ -n "$(running)" ]; do sleep 0.1; done; }
wait_for() { for _ in $(seq 600); do grep -q "$2" "$1" 2>/dev/null && return; sleep 0.1; done; fail "기다린 문구가 없음: $2"; }

# expect <종료 코드 0|1> <지금 도는 버전> <보관된 버전> <기록에 있어야 할 문구>
expect() {
    local now kept
    [ "$1" = "$RC" ] || fail "종료 코드 $RC (기대 $1)"
    now=$(running); [ "$now" = "$2" ] || fail "도는 버전 '$now' (기대 '$2')"
    kept=$(cut -d' ' -f1 "$PREVIOUS" 2>/dev/null); [ "$kept" = "$3" ] || fail "보관된 버전 '$kept' (기대 '$3')"
    grep -q "$4" "$DIR/out" || fail "기록에 없음: $4"
    tidy
}
tidy() {
    ! grep -q SECRET "$DIR/out" || fail "비밀 값이나 서버 로그가 배포 로그에 나옴"
    [ -z "$(find "$WORK" -mindepth 1 -type d)" ] || fail "올린 폴더가 남음"
    [ -z "$(find "$H" -name '*.tmp')" ] || fail "임시 파일이 남음"
    [ "$(find "$H" -maxdepth 1 -name '*.jar' | wc -l)" -le 2 ] || fail "jar가 셋 이상"
}
deploy() { upload new "$1"; run new > "$DIR/out" 2>&1; RC=$?; }

# ---------------------------------------------------------------- 상황

normal() {
    start_with "v1 $GOOD"
    deploy "v2 $GOOD"; expect 0 v2 v1 "배포했습니다"
    [ ! -e "$WORK/unverified" ] || fail "확인 표시가 남음"
    deploy "v3 $GOOD"; expect 0 v3 v2 "배포했습니다" # 이전 버전은 하나만
}
first_deploy() { deploy "v1 $GOOD"; expect 0 v1 "" "첫 배포"; }
first_deploy_bad() { deploy "v1 0 0 ok"; expect 1 "" "" "사람이 직접 확인"; }
dies_at_once() { start_with "v1 $GOOD"; deploy "v2 0 0 ok"; expect 1 v1 v1 "죽었습니다"; grep -q "되돌렸습니다" "$DIR/out" || fail "되돌림 없음"; }
dies_while_starting() { start_with "v1 $GOOD"; deploy "v2 99 ${DIE:-4} ok"; expect 1 v1 v1 "켜지는 도중에 죽었습니다"; }
dies_after_answer() { start_with "v1 $GOOD"; deploy "v2 1 ${DIE:-4} ok"; expect 1 v1 v1 "응답한 뒤에 죽었습니다"; }
no_answer() { start_with "v1 $GOOD"; deploy "v2 0 - mute"; expect 1 v1 v1 "안에 응답하지 않았습니다"; }
stops_answering() { start_with "v1 $GOOD"; deploy "v2 0 - fades"; expect 1 v1 v1 "응답하다가 멈췄습니다"; }

untouched() { [ "$(grep -c restart "$S/calls")" = 1 ] || fail "재시작했음"; }
broken_upload() {
    start_with "v1 $GOOD"; upload new "v2 $GOOD"; local good; good=$(sum new)
    printf 'v2' > "$WORK/new/smash.jar" # 앞부분만 도착
    run new "$good" > "$DIR/out" 2>&1; RC=$?; expect 1 v1 "" "온전하지 않습니다"; untouched
}
missing_upload() {
    start_with "v1 $GOOD"; upload new "v2 $GOOD"; local good; good=$(sum new); rm "$WORK/new/smash.jar"
    run new "$good" > "$DIR/out" 2>&1; RC=$?; expect 1 v1 "" "온전하지 않습니다"; untouched
}
no_sudo() { start_with "v1 $GOOD"; : > "$S/no-sudo"; deploy "v2 $GOOD"; expect 1 v1 "" "바뀐 것은 없습니다"; untouched; }
rollback_fails() {
    start_with "v1 $GOOD"; : > "$S/broken-machine" # 이제 어떤 버전도 켜지지 않는다
    deploy "v2 $GOOD"; expect 1 "" v1 "되돌리기도 실패"; grep -q "sudo systemctl restart smash" "$DIR/out" || fail "할 일 안내 없음"
    grep -q '^v1' "$CURRENT" || fail "이전 jar가 제자리에 없음"
    # 서버를 고친 뒤의 다음 배포는 그대로 된다
    rm "$S/broken-machine"; deploy "v3 $GOOD"; expect 0 v3 v1 "배포했습니다"
}
restart_command_fails() {
    start_with "v1 $GOOD"; : > "$S/refuse"; deploy "v2 $GOOD"; expect 1 v1 v1 "재시작 명령이 실패"
    grep -q '^v1' "$CURRENT" || fail "이전 jar가 제자리에 없음"
}

# SSH가 끊기면 보여 주던 쪽만 사라진다
disconnect() {
    upload new "$1"; run new > "$DIR/ssh" 2>&1 & local ssh=$!
    wait_for "$DIR/ssh" "재시작합니다"; kill -9 "$ssh"; wait "$ssh" 2>/dev/null
    wait_for "$WORK/log-new" "끝$"; cp "$WORK/log-new" "$DIR/out"
}
disconnected_good() { start_with "v1 $GOOD"; disconnect "v2 $GOOD"; RC=0; expect 0 v2 v1 "배포했습니다"; }
disconnected_bad() { start_with "v1 $GOOD"; disconnect "v2 99 3 ok"; RC=1; expect 1 v1 v1 "되돌렸습니다"; }
# 배포하던 프로세스가 종료 신호를 받으면 되돌리고 끝난다
killed_worker() {
    start_with "v1 $GOOD"; upload new "v2 5 - ok"; run new > "$DIR/out" 2>&1 & local ssh=$!
    wait_for "$DIR/out" "재시작합니다"; pkill -TERM -f "$WORK/new/deploy.sh worker"
    wait "$ssh"; RC=$?; expect 1 v1 v1 "도중에 멈췄습니다"
}
overlap() {
    start_with "v1 $GOOD"; upload one "v2 $GOOD"; upload two "v3 $GOOD"
    run one > "$DIR/one" 2>&1 & local one=$!
    wait_for "$DIR/one" "재시작합니다"
    run two > "$DIR/out" 2>&1; RC=$?; wait "$one" || fail "첫 배포 실패"
    expect 0 v3 v2 "먼저 시작한 배포가 끝나기를"
}
# 확인이 끝나기 전에 서버가 꺼졌던 경우: 확인되지 않은 v2로 멀쩡한 v1을 덮지 않는다
interrupted_before() {
    start_with "v2 $GOOD"; jar "v1 $GOOD" > "$PREVIOUS"; : > "$WORK/unverified"
    deploy "v3 0 0 ok"; expect 1 v1 v1 "그대로 둡니다"
}
unhealthy_before() {
    jar "v2 0 0 ok" > "$CURRENT"; systemctl restart smash >/dev/null; jar "v1 $GOOD" > "$PREVIOUS"
    deploy "v3 0 0 ok"; expect 1 v1 v1 "그대로 둡니다"
}
leftovers() {
    start_with "v1 $GOOD"; mkdir "$WORK/old" "$WORK/uploading"; : > "$H/smash-upload-abc.tar.gz"; : > "$WORK/log-old"; : > "$H/keep.tar.gz"
    touch -t 202001010000 "$WORK/old" "$H/smash-upload-abc.tar.gz" "$WORK/log-old" "$H/keep.tar.gz"
    upload new "v2 $GOOD"; run new > "$DIR/out" 2>&1; RC=$?
    [ ! -e "$WORK/old" ] && [ ! -e "$H/smash-upload-abc.tar.gz" ] && [ ! -e "$WORK/log-old" ] || fail "오래된 임시 파일이 남음"
    [ -d "$WORK/uploading" ] && [ -e "$H/keep.tar.gz" ] || fail "지우면 안 되는 것을 지움"
    rm -r "$WORK/uploading"; expect 0 v2 v1 "배포했습니다"
}

# docs/06-배포.md의 되돌리기 연습: 서버에 남은 스크립트로 일부러 깨진 jar를 배포한다
drill() {
    start_with "v1 $GOOD"; deploy "v2 $GOOD"; expect 0 v2 v1 "배포했습니다"
    drill_once; expect 1 v2 v2 "되돌렸습니다"
}
drill_once() {
    mkdir "$WORK/drill"; echo broken > "$WORK/drill/smash.jar"
    "$BASH" "$WORK/deploy.sh" run drill "$(sum drill)" > "$DIR/out" 2>&1; RC=$?
}

# 되돌린 뒤에는 지금 jar와 보관한 jar가 같은 파일이다. 그 상태에서도 배포와 되돌리기가 된다
rolled_back() {
    start_with "v1 $GOOD"; deploy "v2 0 0 ok"; expect 1 v1 v1 "되돌렸습니다"
    [ "$CURRENT" -ef "$PREVIOUS" ] || fail "두 jar가 같은 파일이 아님 (이 상황을 만들지 못함)"
}
deploy_after_rollback() {
    rolled_back; deploy "v3 $GOOD"; expect 0 v3 v1 "배포했습니다"
    deploy "v4 $GOOD"; expect 0 v4 v3 "배포했습니다"
}
deploy_after_two_rollbacks() {
    rolled_back; deploy "v3 0 0 ok"; expect 1 v1 v1 "되돌렸습니다"
    deploy "v4 $GOOD"; expect 0 v4 v1 "배포했습니다"
}
# 보관한 직후, 새 jar로 바꾸기 전에 멈춘 경우: 이때도 두 jar가 같은 파일이다
swap_fails() {
    start_with "v1 $GOOD"; : > "$S/swap-fails"; deploy "v2 $GOOD"; expect 1 v1 v1 "파일을 바꾸지 못했습니다"
    settled; rm "$S/swap-fails"; deploy "v3 $GOOD"; expect 0 v3 v1 "배포했습니다"
}
swap_fails_after_rollback() { rolled_back; : > "$S/swap-fails"; deploy "v3 $GOOD"; expect 1 v1 v1 "파일을 바꾸지 못했습니다"; settled; }
killed_before_swap() {
    start_with "v1 $GOOD"; : > "$S/killed-at-swap"; deploy "v2 $GOOD"; expect 1 v1 v1 "도중에 멈췄습니다"
    settled; rm "$S/killed-at-swap"; deploy "v3 $GOOD"; expect 0 v3 v1 "배포했습니다"
}
settled() {
    grep -q "되돌렸습니다" "$DIR/out" || fail "되돌리지 못함"
    ! grep -q "사람이 직접 확인" "$DIR/out" || fail "멀쩡한데 사람을 부름"
    [ ! -e "$WORK/unverified" ] || fail "확인 표시가 남음"
}

"$NAME"
echo "--- 배포 로그 ($NAME)"; cat "$DIR/out"
exit $FAILED
