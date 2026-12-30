#!/usr/bin/env bash
#
# 운영 서버(EC2)에서 새 jar로 바꾸고, 응답을 확인하고, 실패하면 이전 jar로 되돌린다.
#   bash deploy.sh run <작업 이름> <새 jar의 SHA-256>
# 새 jar는 /home/ubuntu/smash-deploy/<작업 이름>/smash.jar에 미리 올려 둔다. 평소에는 deploy.yml이 부른다.
#
# 실제 일은 SSH 연결과 떨어진 프로세스가 하고, 이 명령은 그 기록을 보여 주며 기다린다.
# 그래서 연결이 도중에 끊겨도 확인과 되돌리기는 끝까지 진행된다.
#
# 저장소와 배포 로그가 공개다. 설정 파일, 서버 로그, systemctl의 출력은 이 스크립트에서 출력하지 않는다.

set -u

APP_HOME=${SMASH_HOME:-/home/ubuntu}
SERVICE=smash
HEALTH_URL=${SMASH_HEALTH_URL:-http://localhost:8080/privacy.html}
START_LIMIT=${SMASH_START_LIMIT:-180} # 켜져서 첫 200이 나올 때까지 기다리는 시간(초)
WATCH_TIME=${SMASH_WATCH_TIME:-60}    # 첫 200 뒤에 더 지켜보는 시간(초)
LOCK_WAIT=${SMASH_LOCK_WAIT:-900}     # 먼저 시작한 배포를 기다리는 시간(초)

CURRENT=$APP_HOME/smash-0.0.1-SNAPSHOT.jar # systemd가 실행하는 파일
PREVIOUS=$APP_HOME/smash-previous.jar      # 되돌릴 이전 버전. 하나만 둔다
WORK=$APP_HOME/smash-deploy                # 올린 파일, 잠금, 기록
MARKER=$WORK/unverified                    # 있으면 지금 jar는 아직 확인되지 않았다

say() { printf '%s %s\n' "$(date '+%H:%M:%S')" "$*"; }

# ---------------------------------------------------------------- 서비스 확인

responds() {
    [ "$(curl -s -o /dev/null -m 5 -w '%{http_code}' "$HEALTH_URL" 2>/dev/null)" = 200 ]
}

# 실행 상태와 프로세스 번호, 자동 재시작 횟수. 켠 뒤에 이 값이 바뀌면 죽었던 것이다
service_state() {
    systemctl show "$SERVICE" -p ActiveState -p MainPID -p NRestarts 2>/dev/null | sort | tr '\n' ' '
}

DOWN_SINCE= # 처음 재시작한 때. 되돌릴 때는 실패한 버전을 기다린 시간까지 센다

# 재시작하고, 응답이 나온 뒤에도 WATCH_TIME 동안 그대로인지 본다
restart_and_check() {
    local began=$SECONDS state misses=0 next_note=15 answered
    [ -n "$DOWN_SINCE" ] || DOWN_SINCE=$began
    sudo -n systemctl reset-failed "$SERVICE" >/dev/null 2>&1 9>&-
    if ! sudo -n systemctl restart "$SERVICE" >/dev/null 2>&1 9>&-; then
        say "재시작 명령이 실패했습니다."
        return 1
    fi
    state=$(service_state)
    case $state in
        *ActiveState=active*MainPID=[1-9]*) ;;
        *) say "켜지자마자 죽었습니다."; return 1 ;;
    esac

    until responds; do
        if [ "$(service_state)" != "$state" ]; then
            say "켜지는 도중에 죽었습니다 ($((SECONDS - began))초)."
            return 1
        fi
        if [ $((SECONDS - began)) -ge "$START_LIMIT" ]; then
            say "${START_LIMIT}초 안에 응답하지 않았습니다."
            return 1
        fi
        if [ $((SECONDS - began)) -ge "$next_note" ]; then
            say "응답을 기다리는 중 ($((SECONDS - began))초)"
            next_note=$((next_note + 15))
        fi
        sleep 1
    done
    answered=$SECONDS
    say "응답이 왔습니다. 서비스가 멈춘 시간: 길어도 약 $((answered - DOWN_SINCE))초. ${WATCH_TIME}초 더 지켜봅니다."

    while [ $((SECONDS - answered)) -lt "$WATCH_TIME" ] || [ "$misses" -gt 0 ]; do
        sleep 2
        if [ "$(service_state)" != "$state" ]; then
            say "응답한 뒤에 죽었습니다 ($((SECONDS - began))초)."
            return 1
        fi
        if responds; then
            misses=0
        else
            misses=$((misses + 1))
            if [ "$misses" -ge 3 ]; then
                say "응답하다가 멈췄습니다 ($((SECONDS - began))초)."
                return 1
            fi
        fi
    done
    # 마지막 응답과 겹쳐 죽었을 수도 있다
    [ "$(service_state)" = "$state" ] || { say "응답한 뒤에 죽었습니다."; return 1; }
}

# ---------------------------------------------------------------- 파일 바꾸기

# $1을 $2 자리에 하나 더 둔다. $2는 언제나 옛 파일이거나 온전한 새 파일이다 (132MB를 복사하지 않고 이름만 하나 더 붙인다)
place() {
    # 되돌린 뒤에는 두 이름이 같은 파일이다. 이때 이름을 또 붙여 옮기면 Ubuntu의 mv는 "are the same file"로 실패한다 (macOS는 성공)
    [ ! "$1" -ef "$2" ] || return 0
    rm -f "$2.tmp"
    { ln "$1" "$2.tmp" 2>/dev/null || cp -p "$1" "$2.tmp"; } && mv -f "$2.tmp" "$2"
    local result=$?
    rm -f "$2.tmp"
    return $result
}

roll_back() {
    if [ ! -f "$PREVIOUS" ]; then
        say "되돌릴 이전 버전이 없습니다."
        ask_for_help
        return
    fi
    say "이전 버전으로 되돌립니다."
    if place "$PREVIOUS" "$CURRENT" && restart_and_check; then
        rm -f "$MARKER"
        say "되돌렸습니다. 지금은 이전 버전이 돌고 있습니다. 이 배포는 실패입니다."
        say "원인은 EC2의 server.log를 보세요."
    else
        say "되돌리기도 실패했습니다."
        ask_for_help
    fi
}

ask_for_help() {
    say "=================================================================="
    say "서비스가 멈춰 있을 수 있습니다. 사람이 직접 확인해야 합니다."
    say "1. EC2에 접속해서 상태를 봅니다: systemctl status $SERVICE"
    say "2. 원인은 EC2의 server.log를 보세요. (디스크: df -h, 메모리: free -m)"
    say "3. 고친 뒤 다시 켭니다: sudo systemctl restart $SERVICE"
    say "4. 확인합니다: curl -s -o /dev/null -w '%{http_code}\\n' $HEALTH_URL   (200이면 정상)"
    say "=================================================================="
}

# ---------------------------------------------------------------- 배포 (연결과 떨어져서 돈다)

SWAPPED=no # 새 jar로 바꿨고 아직 결론이 나지 않았으면 yes

# shellcheck disable=SC2329 # trap이 부른다
on_exit() {
    trap - EXIT
    trap '' HUP INT TERM
    if [ "$SWAPPED" = yes ]; then
        SWAPPED=no
        say "배포가 도중에 멈췄습니다."
        roll_back
    fi
    rm -rf "${WORK:?}/${JOB:?}"
    say "끝"
}

deploy() {
    local expected=$1 new=$WORK/$JOB/smash.jar tool
    trap on_exit EXIT
    trap '' HUP
    trap 'exit 1' INT TERM

    exec 9>"$WORK/lock"
    if ! flock -n 9; then
        say "먼저 시작한 배포가 끝나기를 기다립니다."
        flock -w "$LOCK_WAIT" 9 || { say "먼저 시작한 배포가 끝나지 않아 그만둡니다. 바뀐 것은 없습니다."; return 1; }
    fi
    # 끊긴 배포가 남긴 것. 한 시간이 안 된 것은 지금 올리는 중일 수 있어 두고, 다음 배포가 지운다
    find "$WORK" -mindepth 1 -maxdepth 1 \( -type d -o -name 'log-*' -o -name 'result-*' \) \
        ! -name "$JOB" ! -name "*-$JOB" -mmin +60 -exec rm -rf {} +
    find "$APP_HOME" -maxdepth 1 -type f -name 'smash-upload-*.tar.gz' -mmin +60 -exec rm -f {} +

    # 1. 아무것도 바꾸기 전에 확인
    for tool in curl flock sha256sum systemctl; do
        command -v "$tool" >/dev/null || { say "서버에 $tool 명령이 없습니다. 바뀐 것은 없습니다."; return 1; }
    done
    sudo -n -l systemctl restart "$SERVICE" >/dev/null 2>&1 || { say "비밀번호 없이 sudo를 쓸 수 없습니다. 바뀐 것은 없습니다."; return 1; }
    if [ ! -f "$new" ] || [ "$(sha256sum "$new" | cut -d' ' -f1)" != "$expected" ]; then
        say "올린 파일이 온전하지 않습니다 (체크섬이 다릅니다). 바뀐 것은 없습니다."
        return 1
    fi
    say "올린 파일이 온전합니다."
    sync # 이름을 바꾸기 전에 내용을 디스크에 모두 쓴다

    # 2. 지금 jar 보관. 확인되지 않은 jar로 멀쩡한 이전 버전을 덮지 않는다
    if [ ! -f "$CURRENT" ]; then
        say "지금 jar가 없습니다. 첫 배포로 봅니다."
    elif [ -f "$PREVIOUS" ] && { [ -e "$MARKER" ] || ! responds; }; then
        say "지금 jar는 정상인지 확인되지 않아, 전에 보관한 이전 버전을 그대로 둡니다."
    elif place "$CURRENT" "$PREVIOUS"; then
        say "지금 jar를 이전 버전으로 보관했습니다."
    else
        say "지금 jar를 보관하지 못했습니다. 바뀐 것은 없습니다."
        return 1
    fi

    # 3. 교체. 같은 디스크 안의 이름 바꾸기라 중간 상태가 없다. 돌고 있는 서버는 재시작할 때까지 옛 파일을 쓴다
    : > "$MARKER" || { say "기록을 남기지 못했습니다. 바뀐 것은 없습니다."; return 1; }
    SWAPPED=yes
    if mv -f "$new" "$CURRENT"; then
        say "새 버전으로 바꾸고 재시작합니다."
        if restart_and_check; then
            SWAPPED=no
            rm -f "$MARKER"
            [ "$0" -ef "$WORK/deploy.sh" ] || cp "$0" "$WORK/deploy.sh"
            say "배포했습니다."
            echo ok > "$WORK/result-$JOB"
            return 0
        fi
    else
        say "파일을 바꾸지 못했습니다."
    fi
    say "새 버전 배포에 실패했습니다."
    SWAPPED=no
    roll_back
    return 1
}

# ---------------------------------------------------------------- 명령

usage() {
    echo "사용법: bash deploy.sh run <작업 이름> <새 jar의 SHA-256>" >&2
    exit 2
}

show_new_lines() {
    local line
    while IFS= read -r line <&3; do printf '%s\n' "$line"; done
}

main() {
    [ $# -eq 3 ] && [[ $2 =~ ^[A-Za-z0-9][A-Za-z0-9_-]*$ ]] && [[ $3 =~ ^[0-9a-f]{64}$ ]] || usage
    JOB=$2
    local log=$WORK/log-$JOB worker
    case $1 in
        worker)
            deploy "$3"
            ;;
        run)
            mkdir -p "$WORK/$JOB" && chmod 700 "$WORK" && : > "$log" || exit 1
            rm -f "$WORK/result-$JOB"
            setsid "$BASH" "$0" worker "$JOB" "$3" </dev/null >>"$log" 2>&1 &
            worker=$!
            exec 3<"$log"
            while kill -0 "$worker" 2>/dev/null; do
                show_new_lines
                sleep 1
            done
            show_new_lines
            # 성공했다는 기록이 있을 때만 성공이다
            [ "$(cat "$WORK/result-$JOB" 2>/dev/null)" = ok ] || exit 1
            rm -f "$WORK/result-$JOB"
            ;;
        *) usage ;;
    esac
}

# 도는 동안 이 파일이 지워지므로, 다 읽은 뒤에 시작하고 바로 끝낸다
main "$@"; exit $?
