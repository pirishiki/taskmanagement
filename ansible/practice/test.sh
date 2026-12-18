#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2029
# ↑ わざと：この台本は、箱の中で展開させる命令を単一引用符で送る（SC2016）・ssh の引数を手元で組み立てて送る（SC2029）
# ============================================================================
# Ansible 手順書の確かめの台本（練習用の箱向け）
#   元：docs/Ansible の設計書.md の 7 章（T-01〜T-105）。設計書だけを読んで作った（テスト先行）。
#   あとで作る側（deploy.sh・deploy.yml・在庫表・練習用の箱）が、この台本に合わせる。
#
# 使い方（WSL の Ubuntu から。ansible-core 2.20 が入っていること）
#   ./test.sh                     … 全部流す
#   ./test.sh T-20 T-21           … 番号を選んで流す
#   ./test.sh --host 172.31.240.1 --port 2222 --key ~/.ssh/id_practice T-01
#   住所は引数（--host / --port）か環境変数（PRACTICE_HOST / PRACTICE_PORT）で渡す。在庫表には書かない（T-04）
#   終わりの数字：全部合格なら 0、1 つでも不合格なら 1（つなげない・前準備ができないときは 2）
#
# ----------------------------------------------------------------------------
# この台本が前提にしていること（設計書に書いてあることは、章の番号で指すだけ）
# ----------------------------------------------------------------------------
# [流し方]
#  1. 手順書は必ず入口の台本 ansible/deploy.sh を通す（設計書 3.7・決めたこと 14）。
#     呼び方：bash ansible/deploy.sh practice --key <鍵> [ansible-playbook の引数…]（リポジトリの一番上から）。
#     --key は入口の台本が受け取る（3.7 の 3）。それ以外の引数は ansible-playbook にそのまま渡る。
#     ANSIBLE_CONFIG はこの台本では指さない（台本が持っている値は外す）。指されることは T-101 が確かめる。
#  2. 住所と番号は在庫表に書かず、-e ansible_host=… -e ansible_port=… で渡す（3.3・T-04）。
#  3. 値の差しかえは -e（設計書 3.8 の表の名前）。db_host・db_secret_arn は在庫表に入っているが、
#     台本は中身を知らないので、いつも -e で渡す（後ろの -e が勝つ）。
#     T-50 は「渡さない」を在庫表の値に対しては作れないので、2 つとも空にして渡す（設計書の穴。報告に書いた）。
#  4. 材料（src_jar_dir・src_dist_dir・src_nginx_template・src_unit・src_start_sh）は、台本が作る作業場の
#     絶対パスを -e で渡す（設計書は「リポジトリの一番上からの場所」と書くが、絶対パスも通る前提）。
#  5. 手順書の終わりに recap（「practice : ok=… changed=… unreachable=… failed=…」）が出る。相手の名前は practice。
#     終わりの数字：成功 0、失敗・止まったとき 0 以外。--check・--tags restart・-v・--diff・--version が通る。
# [相手（練習用の箱）]
#  6. 設計書 3.3 のとおり：目印 /etc/taskmanagement-practice、偽の aws（/etc/taskmanagement-practice-fake-aws-fail で失敗）、
#     偽の cloud-init（/etc/taskmanagement-practice-userdata-running がある間は待つ）。/run・/run/lock は tmpfs。
#  7. 練習用の DB は 2 つの住所で同じ DB に届く：PRACTICE_DB_HOST_A（既定 practice-db:5432）と
#     PRACTICE_DB_HOST_B（既定 practice-db.:5432）。DB の値が変わる場面（T-61・T-74）で使う。
#  8. 箱の再起動は docker restart $PRACTICE_CONTAINER（既定 practice-app）。WSL で docker が使えなければ docker.exe。
#  9. 箱の中で tmpfs のマウント・sshd の再起動・コマンドの退避（mv）ができる（systemd を動かす箱なので持つ）。
# [手順書の動き]
# 10. 札 /run/lock/taskmanagement-deploy、仕上げ済みの印 /var/lib/taskmanagement-deploy/done（4 章）。
#     持ち主・権限は設計書 3.9 の表のとおり。
# 11. 札の扱い：2〜3 段目と restart の印の確かめで止まったときは札が外れている（決めたこと 12）。
#     4 段目より後で止まったとき・SSH 切れ・Ctrl+C は札が残り、札の場所と消し方（rm …）が出る。--check は札を作らず、あれば止まる（決めたこと 13）。
# 12. 止まったときの文言のキーワード（大文字小文字を区別しない。設計書が文言を決めている所は設計書のまま）：
#       札      … 「/run/lock/taskmanagement-deploy」と「rm 」
#       目印    … 「target_kind」か「/etc/taskmanagement-practice」
#       前提    … Java は「Java.*21」、Nginx は「nginx」、Python は「Python」、ディスクは「ディスク|空き」
#       値      … 「db_host」「db_secret_arn」「jar」「dist」「index.html」
#       待ち    … 「journalctl」（UP にならない・古いアプリのとき）
#       印なし  … 「途中で止まっています」と「--tags」（4 章の文言）
#       資格    … 「資格|credential|sts」
#       鍵      … 入口の台本が「ssh-add」を出し、手順書（PLAY）は始まらない（3.7）
# 13. 手順書が /etc/nginx/conf.d/default.conf に置く中身は、ひな形の ${BACKEND_ORIGIN} を
#     http://127.0.0.1:8080 に置きかえたもの（そのまま）。unit・start.sh・jar・dist は中身をそのまま置く。
# 14. 新しい jar（B）は、本物の jar に印のファイルを足して作る（zip か python3。PRACTICE_JAR_B で直接渡してもよい）。
#
# ----------------------------------------------------------------------------
# 本物の EC2 でしか確かめられない（関数にしない。本物で手で確かめる）
#   T-33  swap がないと止まる。理由：コンテナには swap を作れない（設計書 3.2。練習用の箱は swap の確かめだけ飛ばす）
#   （本物の EC2 では T-01・T-03・T-83 を 1 回ずつ手で流し、片づける。設計書 7 章の末尾）
# 練習用で代わりの方法を使っているもの（本物とは近似）
#   T-30（偽の cloud-init の印）、T-35（空きは tmpfs で作る）、T-41（ホスト鍵を作り直して箱の作り直しの代わり）、
#   T-43（資格切れ＝credential_check_cmd=false）、T-61〜T-65（途中で止まった状態は直接作る。T-21・T-66 は本当に止める）
# ============================================================================
set -u

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPO=$(cd "$SCRIPT_DIR/../.." && pwd)
ANS_DIR=$REPO/ansible
DOC=$REPO/docs/Ansible\ の設計書.md

HOST=${PRACTICE_HOST:-172.31.240.1}
PORT=${PRACTICE_PORT:-2222}
KEY=${PRACTICE_SSH_KEY:-$HOME/.ssh/id_practice}
DB_A=${PRACTICE_DB_HOST_A:-practice-db:5432}
DB_B=${PRACTICE_DB_HOST_B:-practice-db.:5432}
CONTAINER=${PRACTICE_CONTAINER:-practice-app}
BIG_MB=${PRACTICE_BIG_MB:-300}
# 偽の値（練習用）。! を含むので必ず引用符で囲む
ARN='arn:aws:secretsmanager:ap-southeast-2:123456789012:secret:rds!db-practice-AbCdEf'

LOCK=/run/lock/taskmanagement-deploy
DONE=/var/lib/taskmanagement-deploy/done
USERDATA_MARK=/etc/taskmanagement-practice-userdata-running
FAKE_FAIL=/etc/taskmanagement-practice-fake-aws-fail
PRACTICE_MARK=/etc/taskmanagement-practice

WORK=""
BG_PID=""
BG_LOG=""
S3_VALID=0
S3_SNAP=""
JAVA_BIN=""
NGINX_BIN=""
PB_N=0
PB_RC=0
PB_OUT=""
PB_SECS=0
PB_NOVALUES=0
PB_NOADDR=0
PB_NOTTY=0
PB_KEY=""
PB_ENV=()
PB_BASE=()
T_NG=0
TOTAL_OK=0
TOTAL_NG=0

# ---------------------------------------------------------------- 表示と判定
pass() { echo "    ok: $*"; }
fail() { echo "    NG: $*"; T_NG=$((T_NG + 1)); }
# check 説明 コマンド…：コマンドが成功すれば合格
check() {
  local d=$1
  shift
  if "$@"; then pass "$d"; else fail "$d"; fi
}
# eq 説明 期待 実際（値に合いカギは渡さないこと）
eq() {
  if [ "$2" = "$3" ]; then pass "$1"; else fail "$1（期待=[$2] 実際=[$3]）"; fi
}
# 最後に流した手順書の記録に、正規表現が出る／出ない（-i）
out_has() { if grep -Eqi -- "$2" "$PB_OUT"; then pass "$1"; else fail "$1（記録に「$2」が出ていない）"; fi; }
out_lacks() { if grep -Eqi -- "$2" "$PB_OUT"; then fail "$1（記録に出てはいけないものが出ている）"; else pass "$1"; fi; }

# ---------------------------------------------------------------- 箱へのつなぎ
mk_ssh_opts() {
  SSH_OPTS=(-p "$PORT" -i "$KEY" -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=no
    -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=10)
}
mk_ssh_opts
# 台本のための道具のつなぎ（確かめる対象の手順書のつなぎとは別。ここは身分証を問わない）
rssh() { ssh "${SSH_OPTS[@]}" ec2-user@"$HOST" "$@"; }
# 箱の中で root として 1 つの台本を流す（台本は標準入力で渡す）
rsh() { printf '%s\n' "$1" | rssh sudo bash -s; }
rsh_args() {
  local s=$1
  shift
  printf '%s\n' "$s" | rssh sudo bash -s -- "$@"
}

# JSON の -e 用（空白・空・特殊な値を渡すため）
jv() { printf '{"%s":"%s"}' "$1" "$2"; }

# ---------------------------------------------------------------- 手順書を流す（入口の台本 deploy.sh を通す）
pb_base() {
  PB_BASE=(practice --key "${PB_KEY:-$KEY}"
    -e "src_jar_dir=$WORK/jarA" -e "src_dist_dir=$WORK/distA"
    -e "src_nginx_template=$WORK/nginx/default.conf.template"
    -e "src_unit=$WORK/deploy/taskmanagement.service" -e "src_start_sh=$WORK/deploy/start.sh")
  if [ "$PB_NOADDR" != 1 ]; then
    PB_BASE+=(-e "ansible_host=$HOST" -e "ansible_port=$PORT")
  fi
  if [ "$PB_NOVALUES" = 1 ]; then
    PB_BASE+=(-e "$(jv db_host '')" -e "$(jv db_secret_arn '')")
  else
    PB_BASE+=(-e "db_host=$DB_A" -e "db_secret_arn=$ARN")
  fi
}

# run_pb [追加の引数…]：後ろの -e が前の -e に勝つ。結果は PB_RC・PB_OUT・PB_SECS に入る
run_pb() {
  PB_N=$((PB_N + 1))
  PB_OUT=$WORK/pb-$PB_N.log
  pb_base
  local start=$SECONDS prefix=()
  [ "$PB_NOTTY" = 1 ] && prefix=(setsid -w)
  (
    cd "$REPO" || exit 99
    env -u ANSIBLE_CONFIG "${PB_ENV[@]}" ANSIBLE_NOCOLOR=1 ANSIBLE_FORCE_COLOR=0 \
      "${prefix[@]}" bash "$ANS_DIR/deploy.sh" "${PB_BASE[@]}" "$@"
  ) >"$PB_OUT" 2>&1 </dev/null
  PB_RC=$?
  PB_SECS=$((SECONDS - start))
  PB_NOVALUES=0
  PB_NOADDR=0
  PB_NOTTY=0
  PB_KEY=""
}

# pb_bg 記録の置き場所 [追加の引数…]：後ろで流す（途中で止める・待つ場面用）。BG_PID・BG_LOG に入る。
#   setsid で自分の組にして、まとめて止められるようにする
#   1 つ目は記録の置き場所（手順書には渡さない。渡すと ansible-playbook が 2 つ目の手順書として読もうとして、すぐ失敗する）
pb_bg() {
  PB_N=$((PB_N + 1))
  BG_LOG=$1
  shift
  pb_base
  (
    cd "$REPO" || exit 99
    unset ANSIBLE_CONFIG
    export ANSIBLE_NOCOLOR=1 ANSIBLE_FORCE_COLOR=0
    exec setsid bash "$ANS_DIR/deploy.sh" "${PB_BASE[@]}" "$@"
  ) >"$BG_LOG" 2>&1 </dev/null &
  BG_PID=$!
  PB_NOVALUES=0
  PB_NOADDR=0
  PB_KEY=""
}
# Ctrl+C・SSH 切れの代わりに、組ごと止める
kill_bg() {
  [ -n "$BG_PID" ] || return 0
  kill -TERM -- "-$BG_PID" 2>/dev/null
  kill -TERM "$BG_PID" 2>/dev/null
  wait "$BG_PID" 2>/dev/null
  sleep 1
}
# 後ろの手順書が終わるのを待つ（上限の秒数つき）。終わったら PB_RC・PB_OUT に入れる
wait_bg() {
  local limit=$1 i=0
  while kill -0 "$BG_PID" 2>/dev/null; do
    sleep 3
    i=$((i + 3))
    if [ "$i" -ge "$limit" ]; then
      kill_bg
      PB_RC=124
      PB_OUT=$BG_LOG
      return 1
    fi
  done
  wait "$BG_PID"
  PB_RC=$?
  PB_OUT=$BG_LOG
  return 0
}
# 箱の中の条件が成り立つまで待つ
wait_remote() {
  local cond=$1 limit=$2 i=0
  while ! rsh "$cond" >/dev/null 2>&1; do
    sleep 1
    i=$((i + 1))
    [ "$i" -ge "$limit" ] && return 1
  done
  return 0
}

# recap から数を取る（なければ -1）
recap() {
  local v
  v=$(grep -E '^practice +:' "$PB_OUT" | tail -1 | grep -oE "$1=[0-9]+" | head -1 | cut -d= -f2)
  echo "${v:--1}"
}

# ---------------------------------------------------------------- 箱の状態を見る
app_start() { rsh 'systemctl show -p ActiveEnterTimestampMonotonic --value taskmanagement'; }
nginx_workers() { rsh "pgrep -f 'nginx: worker' | sort -n | tr '\n' ' '"; }
health_up() { rsh 'curl -fs http://127.0.0.1/api/health' 2>/dev/null | grep -q UP; }
wait_health() { wait_remote 'curl -fs http://127.0.0.1/api/health | grep -q UP' "$1"; }
clear_lock() { rsh "rm -f $LOCK"; }
lock_absent() { rsh "[ ! -e $LOCK ]"; }
# 札が残っていないことを確かめてから、あとの試験に響かないよう（もし残っていれば）消す
assert_lock_gone() {
  check "$1：札が残っていない（外れている）" lock_absent
  clear_lock
}
lsha() { sha256sum "$1" | cut -d' ' -f1; }
rsha() { rsh "sha256sum '$1' | cut -d' ' -f1"; }
# 動いているアプリの環境変数（DB_HOST などの印。合いカギは見ない）
proc_env() { rsh "tr '\\0' '\\n' < /proc/\$(systemctl show -p MainPID --value taskmanagement)/environ | grep -E '^$1=' | cut -d= -f2-"; }
# 箱の中のファイルの中身を、そのまま（base64）で出し入れする
file_get() { rsh "base64 -w0 '$1'"; }
file_put() { rsh "echo '$2' | base64 -d > '$1'"; }
tree_local() { (cd "$1" && find . -type f -exec sha256sum {} + | sort -k2); }
tree_remote() { rsh "cd '$1' && find . -type f -exec sha256sum {} + | sort -k2"; }
dirty() { S3_VALID=0; }
# 箱の systemd が動いているか（running か degraded）
box_systemd_ok() {
  local s
  s=$(rsh 'systemctl is-system-running 2>&1' | tr -d '\r\n')
  case "$s" in
    running | degraded) return 0 ;;
  esac
  echo "    systemctl is-system-running=[$s]"
  return 1
}

# 「何も変えていない」を比べるための写し（札は入れない。起動時刻・ファイルの中身と更新時刻・権限・印・Nginx の働き手）
snap() {
  rsh '
for f in /opt/taskmanagement/app.jar /opt/taskmanagement/start.sh /etc/taskmanagement/app.env \
         /etc/systemd/system/taskmanagement.service /etc/nginx/conf.d/default.conf; do
  if [ -e "$f" ]; then stat -c "%n %a %U:%G %Y" "$f"; sha256sum "$f" | cut -d" " -f1; else echo "$f -"; fi
done
stat -c "%n %a %U:%G" /opt/taskmanagement /etc/taskmanagement /usr/share/nginx/html 2>/dev/null
(cd /usr/share/nginx/html 2>/dev/null && find . -type f -exec stat -c "%n %a %Y" {} + | sort)
(cd /usr/share/nginx/html 2>/dev/null && find . -type f -exec sha256sum {} + | sort -k2)
getent passwd taskmanagement || echo no-user
if [ -e /var/lib/taskmanagement-deploy/done ]; then echo done-yes; else echo done-no; fi
systemctl show -p ActiveEnterTimestampMonotonic -p MainPID taskmanagement 2>&1
systemctl is-enabled taskmanagement 2>&1
echo "workers: $(pgrep -f "nginx: worker" | sort -n | tr "\n" " ")"
'
}
# 起動時刻・Nginx の働き手を除いた写し（ファイルだけ）
snap_files() { snap | grep -vE '^(ActiveEnterTimestampMonotonic|MainPID|workers:)'; }

# ---------------------------------------------------------------- 箱を決まった状態にする
# S1：user_data 済み・アプリなし
reset_s1() {
  rsh '
systemctl stop taskmanagement 2>/dev/null
systemctl disable taskmanagement 2>/dev/null
rm -f /etc/systemd/system/taskmanagement.service
systemctl daemon-reload
systemctl reset-failed taskmanagement 2>/dev/null
rm -rf /opt/taskmanagement /etc/taskmanagement /var/lib/taskmanagement /var/lib/taskmanagement-deploy
rm -f /run/lock/taskmanagement-deploy /etc/taskmanagement-practice-userdata-running /etc/taskmanagement-practice-fake-aws-fail
find /usr/share/nginx/html -mindepth 1 -delete
rm -f /etc/nginx/conf.d/default.conf
userdel taskmanagement 2>/dev/null
systemctl start nginx 2>/dev/null
systemctl reload nginx 2>/dev/null
exit 0
' >/dev/null 2>&1
  dirty
}

# S3：Ansible で入れて動いている（材料 A・DB の住所 A）。すでに同じ形ならそのまま使う
to_s3() {
  if [ "$S3_VALID" = 1 ] && health_up && [ "$(snap_files)" = "$S3_SNAP" ] \
    && rsh "[ -e $DONE ] && [ ! -e $LOCK ]" >/dev/null 2>&1; then
    return 0
  fi
  reset_s1
  run_pb
  if [ "$PB_RC" != 0 ] || ! wait_health 60; then
    fail "前準備（S3 を作る）に失敗した。記録：$PB_OUT"
    return 1
  fi
  S3_SNAP=$(snap_files)
  S3_VALID=1
  return 0
}

# S2：古い install.sh（53 行目の空白だけ直したもの）の手順。install.sh は消えるので、台本の中に持つ（決めたこと 10）
old_install_script() {
  cat <<'OLDEOF'
set -euo pipefail
DB_HOST="$1"
DB_SECRET_ARN="$2"
SRC=/home/ec2-user
id taskmanagement >/dev/null 2>&1 || useradd --system --no-create-home --shell /sbin/nologin taskmanagement
install -d -m 755 /opt/taskmanagement
jar=""
for f in "$SRC"/backend-*.jar; do
  case "$f" in
    *-plain.jar) ;;
    *) jar="$f" ;;
  esac
done
[ -f "$jar" ] || { echo "jar なし" >&2; exit 1; }
install -m 644 "$jar" /opt/taskmanagement/app.jar
install -m 755 "$SRC/deploy/start.sh" /opt/taskmanagement/start.sh
install -d -m 750 -g taskmanagement /etc/taskmanagement
cat > /etc/taskmanagement/app.env <<ENV
DB_HOST=${DB_HOST}
DB_SECRET_ARN=${DB_SECRET_ARN}
ENV
chown root:taskmanagement /etc/taskmanagement/app.env
chmod 640 /etc/taskmanagement/app.env
rm -rf /usr/share/nginx/html/*
cp -r "$SRC"/dist/. /usr/share/nginx/html/
chmod -R a+rX /usr/share/nginx/html
sed 's|${BACKEND_ORIGIN}|http://127.0.0.1:8080|g' "$SRC/nginx/default.conf.template" > /etc/nginx/conf.d/default.conf
nginx -t
systemctl reload nginx
install -m 644 "$SRC/deploy/taskmanagement.service" /etc/systemd/system/taskmanagement.service
systemctl daemon-reload
systemctl enable taskmanagement
systemctl restart taskmanagement
for _ in $(seq 1 24); do
  if curl -fs http://127.0.0.1/api/health; then exit 0; fi
  sleep 5
done
exit 1
OLDEOF
}
build_s2() {
  reset_s1
  rsh 'rm -rf /home/ec2-user/dist /home/ec2-user/deploy /home/ec2-user/nginx /home/ec2-user/backend-*.jar' >/dev/null
  rm -rf "$WORK/oldsrc"
  mkdir -p "$WORK/oldsrc/nginx" "$WORK/oldsrc/deploy"
  cp -r "$WORK/distA" "$WORK/oldsrc/dist"
  cp "$WORK"/jarA/*.jar "$WORK/oldsrc/"
  cp "$WORK/deploy/start.sh" "$WORK/deploy/taskmanagement.service" "$WORK/oldsrc/deploy/"
  cp "$WORK/nginx/default.conf.template" "$WORK/oldsrc/nginx/"
  tar -C "$WORK/oldsrc" -cf - . | ssh "${SSH_OPTS[@]}" ec2-user@"$HOST" 'tar -C /home/ec2-user -xf -'
  rsh_args "$(old_install_script)" "$DB_A" "$ARN" >/dev/null 2>&1 || { fail "S2 を作れなかった（古い手順）"; return 1; }
  return 0
}

# 箱（コンテナ）の再起動と、つながるまで待つ
restart_box() {
  # WSL に Docker Desktop の連携がないと、docker は「この WSL では使えない」と答えるだけの代わりの物になる。
  # そのときは Windows の docker.exe を使う（PATH に Docker Desktop のフォルダーが入っている）
  local d dk=""
  for d in docker docker.exe; do
    if command -v "$d" >/dev/null 2>&1 && "$d" version >/dev/null 2>&1; then dk=$d; break; fi
  done
  [ -n "$dk" ] || { fail "docker も docker.exe も使えない（箱の再起動ができない）"; return 1; }
  "$dk" restart "$CONTAINER" >/dev/null 2>&1 || { fail "$dk restart $CONTAINER に失敗"; return 1; }
  local i=0
  until rssh true </dev/null >/dev/null 2>&1; do
    sleep 3
    i=$((i + 3))
    [ "$i" -ge 180 ] && { fail "箱の再起動のあと、180 秒たってもつながらない"; return 1; }
  done
  return 0
}

# 退避：箱の中のコマンド・目印をわざと見えなくする（cleanup が必ず戻す）
hide() { rsh "[ -e '$1' ] || [ -L '$1' ] && mv '$1' '$1.hidden'" >/dev/null 2>&1; }
unhide() { rsh "[ -e '$1.hidden' ] || [ -L '$1.hidden' ] && mv '$1.hidden' '$1'" >/dev/null 2>&1; }

# 値・材料の誤りで「何も変えずに止まる（札も残らない）」ことを確かめる共通の形：expect_stop 説明 キーワード 追加の引数…
expect_stop() {
  local d=$1 kw=$2 before after
  shift 2
  before=$(snap)
  run_pb "$@"
  after=$(snap)
  check "$d：終わりの数字が 0 以外（止まった）" test "$PB_RC" != 0
  out_has "$d：理由に「$kw」が出る" "$kw"
  check "$d：何も変えていない（ファイル・起動時刻・印）" test "$before" = "$after"
  assert_lock_gone "$d"
}

# ---------------------------------------------------------------- 材料づくり（台本の作業場）
make_materials() {
  WORK=$(mktemp -d /tmp/tm-practice-test.XXXXXX)
  local jar=${PRACTICE_JAR:-}
  if [ -z "$jar" ]; then
    jar=$(find "$REPO"/backend/build/libs -maxdepth 1 -name 'backend-*.jar' ! -name '*-plain.jar' 2>/dev/null | head -1)
  fi
  [ -f "$jar" ] || { echo "本物の jar が見つかりません（./gradlew bootJar するか PRACTICE_JAR を指定）" >&2; return 1; }
  mkdir -p "$WORK"/{jarA,jarB,jarBig,jar2,jar0plain,jar0empty,nginx,deploy,distA,distB,distNoIndex,distEmpty}
  cp "$jar" "$WORK/jarA/backend-1.0.0.jar"
  echo dummy >"$WORK/jarA/backend-1.0.0-plain.jar"
  # jar B：A に印のファイルを足した別物（別の中身・別の更新）
  if [ -n "${PRACTICE_JAR_B:-}" ]; then
    cp "$PRACTICE_JAR_B" "$WORK/jarB/backend-1.0.1.jar"
  else
    cp "$jar" "$WORK/jarB/backend-1.0.1.jar"
    echo "practice B" >"$WORK/practice-marker.txt"
    if command -v zip >/dev/null 2>&1; then
      (cd "$WORK" && zip -q -0 jarB/backend-1.0.1.jar practice-marker.txt)
    elif command -v python3 >/dev/null 2>&1; then
      python3 -c 'import sys, zipfile; z = zipfile.ZipFile(sys.argv[1], "a"); z.write(sys.argv[2], "practice-marker.txt"); z.close()' \
        "$WORK/jarB/backend-1.0.1.jar" "$WORK/practice-marker.txt"
    else
      echo "zip も python3 もないので jar B を作れません（PRACTICE_JAR_B を指定）" >&2
      return 1
    fi
  fi
  echo dummy >"$WORK/jarB/backend-1.0.1-plain.jar"
  # jar が 2 個・0 個の材料
  cp "$WORK/jarA/backend-1.0.0.jar" "$WORK/jarB/backend-1.0.1.jar" "$WORK/jar2/"
  echo dummy >"$WORK/jar2/backend-1.0.1-plain.jar"
  echo dummy >"$WORK/jar0plain/backend-1.0.0-plain.jar"
  # 画面のファイル A（古い印の assets/old.txt つき）と B
  mkdir -p "$WORK/distA/assets" "$WORK/distA/sub/deep" "$WORK/distB/assets" "$WORK/distNoIndex/assets"
  echo '<html><body>practice dist A</body></html>' >"$WORK/distA/index.html"
  echo 'a' >"$WORK/distA/assets/a.js"
  echo 'old' >"$WORK/distA/assets/old.txt"
  echo 'x' >"$WORK/distA/sub/deep/x.txt"
  echo '<html><body>practice dist B</body></html>' >"$WORK/distB/index.html"
  echo 'b' >"$WORK/distB/assets/b.js"
  echo 'b' >"$WORK/distNoIndex/assets/b.js"
  # ひな形・unit・start.sh（CRLF の取りこみ違いを避けるため、ここでは LF にそろえて渡す。LF の確かめは T-99）
  tr -d '\r' <"$REPO/nginx/default.conf.template" >"$WORK/nginx/default.conf.template"
  tr -d '\r' <"$REPO/deploy/taskmanagement.service" >"$WORK/deploy/taskmanagement.service"
  tr -d '\r' <"$REPO/deploy/start.sh" >"$WORK/deploy/start.sh"
  # ひな形 v2（目印の場所を足す。reload されたかを curl で見分ける）、ひな形 bad（文法まちがい）
  sed 's|^    index index.html;$|&\n    location = /practice-marker { return 200 "v2"; }|' \
    "$WORK/nginx/default.conf.template" >"$WORK/nginx/v2.template"
  sed 's|^    index index.html;$|&\n    practice_invalid_directive on;|' \
    "$WORK/nginx/default.conf.template" >"$WORK/nginx/bad.template"
  # unit v2（環境変数の印を足す。daemon-reload・再起動されたかを見分ける）
  sed 's|^StateDirectory=taskmanagement$|&\nEnvironment=PRACTICE_MARK=v2|' \
    "$WORK/deploy/taskmanagement.service" >"$WORK/deploy/v2.service"
  # 台本が前提にしているひな形の形（これが崩れると v2・bad の細工が効かない）
  grep -q 'practice-marker' "$WORK/nginx/v2.template" || { echo "ひな形に index index.html; の行がない（細工できない）" >&2; return 1; }
  grep -q 'PRACTICE_MARK' "$WORK/deploy/v2.service" || { echo "unit に StateDirectory= の行がない（細工できない）" >&2; return 1; }
  JAVA_BIN=$(rsh 'command -v java' 2>/dev/null)
  NGINX_BIN=$(rsh 'command -v nginx' 2>/dev/null)
  return 0
}

# 台本が箱に仕掛けたものを必ず元に戻す
cleanup() {
  trap - EXIT INT TERM
  kill_bg
  for p in "$JAVA_BIN" "$NGINX_BIN" "$PRACTICE_MARK"; do
    [ -n "$p" ] && unhide "$p"
  done
  rsh "umount /mnt/diskcheck 2>/dev/null; rm -f $USERDATA_MARK $FAKE_FAIL" >/dev/null 2>&1
  [ -n "$WORK" ] && rm -rf "$WORK"
}

# ============================================================================
# 7 章のテスト
# ============================================================================

# T-01 S1 に流すと全部入り、/api/health が UP。権限が 3.9 の表のとおり
t_01() {
  reset_s1
  run_pb
  eq "終わりの数字" 0 "$PB_RC"
  eq "failed=0" 0 "$(recap failed)"
  check "changed が 1 以上（初めてなので変わる）" test "$(recap changed)" -ge 1
  check "/api/health が UP（Nginx 経由）" wait_health 60
  check "利用者 taskmanagement がいる（system・nologin・ホームなし）" rsh '
u=$(getent passwd taskmanagement) || exit 1
shell=$(echo "$u" | cut -d: -f7); home=$(echo "$u" | cut -d: -f6); uid=$(echo "$u" | cut -d: -f3)
case "$shell" in *nologin) ;; *) exit 1 ;; esac
[ "$uid" -lt 1000 ] && [ ! -d "$home" ]'
  # 3.9 の表
  eq "/opt/taskmanagement は 755 root:root" "755 root:root" "$(rsh 'stat -c "%a %U:%G" /opt/taskmanagement')"
  eq "app.jar は 644 root:root" "644 root:root" "$(rsh 'stat -c "%a %U:%G" /opt/taskmanagement/app.jar')"
  eq "start.sh は 755 root:root" "755 root:root" "$(rsh 'stat -c "%a %U:%G" /opt/taskmanagement/start.sh')"
  eq "/etc/taskmanagement は 750 root:taskmanagement" "750 root:taskmanagement" "$(rsh 'stat -c "%a %U:%G" /etc/taskmanagement')"
  eq "app.env は 640 root:taskmanagement" "640 root:taskmanagement" "$(rsh 'stat -c "%a %U:%G" /etc/taskmanagement/app.env')"
  eq "unit は 644 root:root" "644 root:root" "$(rsh 'stat -c "%a %U:%G" /etc/systemd/system/taskmanagement.service')"
  eq "default.conf は 644 root:root" "644 root:root" "$(rsh 'stat -c "%a %U:%G" /etc/nginx/conf.d/default.conf')"
  eq "/var/lib/taskmanagement-deploy は 755 root:root" "755 root:root" "$(rsh 'stat -c "%a %U:%G" /var/lib/taskmanagement-deploy')"
  eq "仕上げ済みの印は 644 root:root" "644 root:root" "$(rsh "stat -c '%a %U:%G' $DONE")"
  eq "app.jar は -plain.jar でないほうの jar" "$(lsha "$WORK/jarA/backend-1.0.0.jar")" "$(rsha /opt/taskmanagement/app.jar)"
  check "app.env に DB_HOST と DB_SECRET_ARN がある" rsh "grep -qxF 'DB_HOST=$DB_A' /etc/taskmanagement/app.env && grep -qxF 'DB_SECRET_ARN=$ARN' /etc/taskmanagement/app.env"
  check "enable 済みで起動している" rsh 'systemctl is-enabled taskmanagement >/dev/null && systemctl is-active taskmanagement >/dev/null'
  eq "画面のファイルが dist/ と同じ" "$(tree_local "$WORK/distA")" "$(tree_remote /usr/share/nginx/html)"
  eq "html のディレクトリは全部 755・root:root（外れ 0 件）" "" "$(rsh 'find /usr/share/nginx/html \( -type d ! -perm 755 \) -o \( -type d ! -user root \) -o \( -type d ! -group root \)')"
  eq "html のファイルは全部 644・root:root（外れ 0 件）" "" "$(rsh 'find /usr/share/nginx/html \( -type f ! -perm 644 \) -o \( -type f ! -user root \) -o \( -type f ! -group root \)')"
  check "default.conf は空でなく、BACKEND_ORIGIN が埋まっている" rsh \
    "grep -q 'proxy_pass http://127.0.0.1:8080;' /etc/nginx/conf.d/default.conf && ! grep -q 'BACKEND_ORIGIN' /etc/nginx/conf.d/default.conf && nginx -t >/dev/null 2>&1"
  check "仕上げ済みの印がある・札は外れている" rsh "[ -e $DONE ] && [ ! -e $LOCK ]"
  dirty
}

# T-02 S2（test.sh の中の古い手順で入れた箱）に流すと、1 回目は再起動あり、2 回目は changed=0
t_02() {
  build_s2 || return
  # 壊れていた版の症状：default.conf が空になっている
  rsh ': > /etc/nginx/conf.d/default.conf' >/dev/null
  local s0 s1 s2
  s0=$(app_start)
  run_pb
  eq "1 回目の終わりの数字" 0 "$PB_RC"
  check "1 回目は changed が 1 以上" test "$(recap changed)" -ge 1
  s1=$(app_start)
  check "1 回目は再起動した（起動時刻が変わった。印がないため）" test "$s0" != "$s1"
  check "空だった default.conf が作られた" rsh "grep -q 'proxy_pass http://127.0.0.1:8080;' /etc/nginx/conf.d/default.conf"
  check "/api/health が UP" wait_health 60
  run_pb
  eq "2 回目の終わりの数字" 0 "$PB_RC"
  eq "2 回目は changed=0" 0 "$(recap changed)"
  s2=$(app_start)
  eq "2 回目は再起動しない" "$s1" "$s2"
  dirty
}

# T-03 S3 に同じ材料で流すと changed=0 で、アプリの起動時刻が変わらない
t_03() {
  to_s3 || return
  local s0 w0
  s0=$(app_start)
  w0=$(nginx_workers)
  run_pb
  eq "終わりの数字" 0 "$PB_RC"
  eq "changed=0（起きるのを待つ段も changed にしない）" 0 "$(recap changed)"
  eq "アプリの起動時刻が変わらない" "$s0" "$(app_start)"
  eq "Nginx も reload されない" "$w0" "$(nginx_workers)"
}

# T-04 練習用の箱の住所を流すときに渡せる（在庫表に住所がない）
t_04() {
  to_s3 || return
  check "在庫表に IP アドレスが書かれていない" test -z "$(grep -E '[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}' "$ANS_DIR/inventory/practice.yml")"
  check "在庫表に ansible_host が書かれていない" test -z "$(grep -E '^[[:space:]]*ansible_host:' "$ANS_DIR/inventory/practice.yml")"
  run_pb --check
  eq "住所を渡すとつながる（--check）" 0 "$PB_RC"
  check "--check は札を作らない" lock_absent
  PB_NOADDR=1
  run_pb --check
  check "住所を渡さないと、つながらず止まる" test "$PB_RC" != 0
  assert_lock_gone "住所なし"
}

# T-10 練習用の在庫表で目印のない相手を指すと、何も変えずに止まる。その逆も
t_10() {
  to_s3 || return
  local before after
  before=$(snap)
  hide "$PRACTICE_MARK"
  run_pb
  unhide "$PRACTICE_MARK"
  after=$(snap)
  check "目印がない相手：終わりの数字が 0 以外" test "$PB_RC" != 0
  out_has "目印がない相手：理由に target_kind か目印が出る" 'target_kind|/etc/taskmanagement-practice'
  eq "目印がない相手：何も変えていない" "$before" "$after"
  assert_lock_gone "目印がない相手（0 段目で止まる＝札を取っていない）"
  # 逆：目印のある箱を、本物（ec2）として指す
  run_pb -e target_kind=ec2
  after=$(snap)
  check "目印がある相手を ec2 と指す：終わりの数字が 0 以外" test "$PB_RC" != 0
  out_has "目印がある相手を ec2 と指す：理由に target_kind か目印が出る" 'target_kind|/etc/taskmanagement-practice'
  eq "目印がある相手を ec2 と指す：何も変えていない" "$before" "$after"
  assert_lock_gone "ec2 と指す"
}

# T-20 札があると 2 本目は何も変えずに止まり、札の消し方が出る（置いた札と、本当の同時 2 本の両方）
t_20() {
  to_s3 || return
  local before after content
  rsh "echo 'practice-test-holder' > $LOCK" >/dev/null
  content=$(rsh "cat $LOCK")
  before=$(snap)
  run_pb
  after=$(snap)
  check "札がある：終わりの数字が 0 以外" test "$PB_RC" != 0
  out_has "札がある：札の場所が出る" '/run/lock/taskmanagement-deploy'
  out_has "札がある：消し方（rm）が出る" 'rm '
  eq "札がある：何も変えていない" "$before" "$after"
  eq "札がある：札の中身は書きかえられない（ほかの回の札は外さない）" "$content" "$(rsh "cat $LOCK")"
  clear_lock
  # 本当の同時 2 本：1 本目（新しい jar で時間がかかる）の最中に 2 本目を流す
  dirty
  pb_bg "$WORK/t20-first.log" -e "src_jar_dir=$WORK/jarB"
  if wait_remote "[ -s $LOCK ]" 90; then
    pass "1 本目が札を取った"
    check "札の中に「いつ」（年）が書かれている" rsh "grep -Eq '[0-9]{4}' $LOCK"
    eq "札は 644 root:root（3.9）" "644 root:root" "$(rsh "stat -c '%a %U:%G' $LOCK")"
    run_pb -e "src_jar_dir=$WORK/jarB"
    check "2 本目：終わりの数字が 0 以外" test "$PB_RC" != 0
    out_has "2 本目：札の場所が出る" '/run/lock/taskmanagement-deploy'
    out_has "2 本目：消し方が出る" 'rm '
    check "2 本目が止まっても 1 本目の札は残っている" rsh "[ -s $LOCK ]"
  else
    fail "1 本目が札を取らなかった"
  fi
  wait_bg 600
  eq "1 本目は最後まで成功する" 0 "$PB_RC"
  eq "jar が混ざらず B になっている" "$(lsha "$WORK/jarB/backend-1.0.1.jar")" "$(rsha /opt/taskmanagement/app.jar)"
  check "終わったら札が外れている" rsh "[ ! -e $LOCK ]"
}

# T-21 途中で止めたあと札が残り、消し方のとおりに消すと流せる
t_21() {
  to_s3 || return
  dirty
  local before_restart
  pb_bg "$WORK/t21.log" -e "src_jar_dir=$WORK/jarB"
  # 札があり、仕上げ済みの印が消えた（4 段目を過ぎた）ところで止める（再起動と待ちの途中）
  if wait_remote "[ -s $LOCK ] && [ ! -e $DONE ]" 90; then
    kill_bg
    pass "途中（札あり・印なし）で止めた"
  else
    kill_bg
    fail "止めどきが来なかった（札あり・印なしにならない）"
    return
  fi
  check "止めたあと札が残っている（SSH 切れ・Ctrl+C は外せない）" rsh "[ -s $LOCK ]"
  check "止めたあと仕上げ済みの印がない" rsh "[ ! -e $DONE ]"
  run_pb -e "src_jar_dir=$WORK/jarB"
  check "札が残ったまま流すと止まる" test "$PB_RC" != 0
  out_has "札の場所が出る" '/run/lock/taskmanagement-deploy'
  out_has "消し方が出る" 'rm '
  # 出てきた消し方のとおり（札のファイルを rm）に消す
  rsh "rm -f $LOCK" >/dev/null
  before_restart=$(app_start)
  run_pb -e "src_jar_dir=$WORK/jarB"
  eq "札を消して流すと成功する" 0 "$PB_RC"
  check "4 段目の決まりで再起動される（起動時刻が変わった）" test "$(app_start)" != "$before_restart"
  check "仕上げ済みの印が書かれ、札が外れている" rsh "[ -e $DONE ] && [ ! -e $LOCK ]"
  check "/api/health が UP" wait_health 60
}

# T-22 箱を再起動すると札が消えている
t_22() {
  to_s3 || return
  rsh "echo 'practice-test-holder' > $LOCK" >/dev/null
  check "再起動の前は札がある" rsh "[ -e $LOCK ]"
  restart_box || return
  check "再起動したら札が消えている（/run は再起動で消える）" rsh "[ ! -e $LOCK ]"
  wait_health 180
  run_pb
  eq "札がないので流せる（終わりの数字）" 0 "$PB_RC"
  dirty
}

# T-23 2 段目・3 段目・restart の印の確かめで止まったあと、札が残っていない。ほかの回の札は外さない
t_23() {
  to_s3 || return
  # (a) 2 段目で止まる（Java がない）
  hide "$JAVA_BIN"
  run_pb
  unhide "$JAVA_BIN"
  check "2 段目：終わりの数字が 0 以外" test "$PB_RC" != 0
  assert_lock_gone "2 段目で止まった"
  # (b) 3 段目で止まる（db_host が空）
  run_pb -e "$(jv db_host '')"
  check "3 段目：終わりの数字が 0 以外" test "$PB_RC" != 0
  assert_lock_gone "3 段目で止まった"
  # (c) restart の印の確かめで止まる（仕上げ済みの印がない）
  dirty
  rsh "rm -f $DONE" >/dev/null
  run_pb --tags restart
  check "restart の印の確かめ：終わりの数字が 0 以外" test "$PB_RC" != 0
  out_has "restart の印の確かめ：「途中で止まっています」が出る" '途中で止まっています'
  assert_lock_gone "restart の印の確かめで止まった"
  # 次の回は、止まった原因を直せばそのまま流せる（札の消し方を聞かれない）
  run_pb
  eq "札を消さずにそのまま流せる" 0 "$PB_RC"
  # (d) ほかの回の札は外さない：1 本目が user_data を待って札を持っている間に、2 本目（3 段目の誤り）を流す
  to_s3 || return
  rsh "touch $USERDATA_MARK" >/dev/null
  pb_bg "$WORK/t23-first.log"
  if wait_remote "[ -s $LOCK ]" 60; then
    local content
    content=$(rsh "cat $LOCK")
    run_pb -e "$(jv db_host '')"
    check "ほかの回が札を持っている：2 本目の終わりの数字が 0 以外" test "$PB_RC" != 0
    eq "ほかの回の札は外されず、中身もそのまま" "$content" "$(rsh "cat $LOCK")"
  else
    fail "1 本目が札を取らなかった"
  fi
  rsh "rm -f $USERDATA_MARK" >/dev/null
  wait_bg 300
  eq "1 本目は最後まで成功する" 0 "$PB_RC"
  check "1 本目が終わったら札が外れている" lock_absent
}

# T-30 user_data の途中（偽の cloud-init の印）だと、終わるまで待つ。S0 に流すと、終わったあと全部入る
t_30() {
  reset_s1
  rsh "touch $USERDATA_MARK" >/dev/null
  pb_bg "$WORK/t30.log"
  sleep 25
  check "印がある間は、手順書が待っている（終わっていない）" kill -0 "$BG_PID"
  check "待っている間は、何も入れていない" rsh '[ ! -e /opt/taskmanagement/app.jar ] && [ ! -e /etc/systemd/system/taskmanagement.service ] && ! id taskmanagement >/dev/null 2>&1'
  rsh "rm -f $USERDATA_MARK" >/dev/null
  if wait_bg 600; then
    eq "印が消えたあと、最後まで成功する" 0 "$PB_RC"
    check "/api/health が UP" wait_health 60
  else
    fail "印が消えても手順書が終わらなかった"
  fi
}

# T-31 Java がないと、「Java 21」と名前を出して止まる（何も変えていない）
t_31() {
  to_s3 || return
  local before after
  before=$(snap)
  hide "$JAVA_BIN"
  run_pb
  unhide "$JAVA_BIN"
  after=$(snap)
  check "終わりの数字が 0 以外" test "$PB_RC" != 0
  out_has "理由に Java 21 が出る" 'Java.*21|21.*Java'
  eq "何も変えていない" "$before" "$after"
  assert_lock_gone "Java なし"
  # Java はあるが 21 でない場合（要求を 99 にして代わりにする）
  run_pb -e java_required_major=99
  check "Java が 21 でないとき：終わりの数字が 0 以外" test "$PB_RC" != 0
  out_has "Java が 21 でないとき：Java の名前が出る" 'Java'
  eq "Java が 21 でないとき：何も変えていない" "$before" "$(snap)"
  assert_lock_gone "Java が 21 でない"
  # S6 の restart でも前提の検査は動く（決めたこと 11）
  hide "$JAVA_BIN"
  run_pb --tags restart
  unhide "$JAVA_BIN"
  check "restart でも Java なしで止まる（終わりの数字が 0 以外）" test "$PB_RC" != 0
  out_has "restart でも理由に Java 21 が出る" 'Java.*21|21.*Java'
  eq "restart でも何も変えていない" "$before" "$(snap)"
  assert_lock_gone "restart で Java なし"
}

# T-32 Nginx がない（または 1.30 でない）と、名前を出して止まる（何も変えていない）
t_32() {
  to_s3 || return
  local before after
  before=$(snap)
  hide "$NGINX_BIN"
  run_pb
  unhide "$NGINX_BIN"
  after=$(snap)
  check "Nginx なし：終わりの数字が 0 以外" test "$PB_RC" != 0
  out_has "Nginx なし：理由に nginx が出る" 'nginx'
  eq "Nginx なし：何も変えていない" "$before" "$after"
  assert_lock_gone "Nginx なし"
  run_pb -e nginx_required_version=1.99
  check "1.30 でない：終わりの数字が 0 以外" test "$PB_RC" != 0
  out_has "1.30 でない：理由に nginx と版が出る" 'nginx.*1\.99|1\.99.*nginx'
  eq "1.30 でない：何も変えていない" "$before" "$(snap)"
  assert_lock_gone "1.30 でない"
}

# T-34 相手の Python が対応の範囲の外だと、最初で止まる
t_34() {
  to_s3 || return
  expect_stop "Python が範囲の外（python_supported_min を 3.99 にして代わりにする）" 'Python' -e python_supported_min=3.99
}

# T-35 ディスクの空きが足りないと止まる。ちょうど 2 倍なら通る（空きは tmpfs で作る）
t_35() {
  to_s3 || return
  local pad=$WORK/jarpad J size need ok short before after
  mkdir -p "$pad"
  cp "$WORK/jarA/backend-1.0.0.jar" "$pad/"
  J=$(stat -c %s "$pad/backend-1.0.0.jar")
  # jar の大きさを 2048 の倍数にそろえる。2 倍が 4096（ページ）の倍数になり、tmpfs の空きが「ちょうど 2 倍」にできる
  size=$(((J + 2047) / 2048 * 2048))
  truncate -s "$size" "$pad/backend-1.0.0.jar"
  need=$((size * 2))
  ok=$need
  short=$((need - 4096))
  rsh "mkdir -p /mnt/diskcheck; umount /mnt/diskcheck 2>/dev/null; mount -t tmpfs -o size=$ok tmpfs /mnt/diskcheck" >/dev/null 2>&1 \
    || { fail "箱の中で tmpfs を作れない（前提 9）"; return; }
  eq "空きがちょうど jar の 2 倍になっている" "$ok" "$(rsh 'df -B1 --output=avail /mnt/diskcheck | tail -1 | tr -d " "')"
  run_pb --check -e "src_jar_dir=$pad" -e disk_check_path=/mnt/diskcheck
  eq "ちょうど 2 倍なら通る（--check の終わりの数字）" 0 "$PB_RC"
  check "--check は札を作らない" lock_absent
  rsh "umount /mnt/diskcheck; mount -t tmpfs -o size=$short tmpfs /mnt/diskcheck" >/dev/null 2>&1
  before=$(snap)
  run_pb -e "src_jar_dir=$pad" -e disk_check_path=/mnt/diskcheck
  after=$(snap)
  check "2 倍に 1 ページ足りないと止まる（終わりの数字が 0 以外）" test "$PB_RC" != 0
  out_has "理由にディスクの空きが出る" 'ディスク|空き|disk'
  eq "何も変えていない" "$before" "$after"
  assert_lock_gone "ディスクの空きが足りない"
  rsh 'umount /mnt/diskcheck' >/dev/null 2>&1
}

# T-41 箱を作り直してもつながる（身分証の食いちがいで止まらない）
t_41() {
  to_s3 || return
  local d1 d2
  d1=$(mktemp -d /tmp/acp.XXXXXX)
  d2=$(mktemp -d /tmp/acp.XXXXXX)
  PB_ENV=(ANSIBLE_SSH_CONTROL_PATH_DIR="$d1")
  run_pb --check
  eq "作り直す前：つながる（--check）" 0 "$PB_RC"
  # 箱を作り直した代わりに、サーバーの身分証（ホスト鍵）を作り直して sshd を起こし直す
  rsh 'rm -f /etc/ssh/ssh_host_*; ssh-keygen -A >/dev/null; (sleep 1; systemctl restart sshd) >/dev/null 2>&1 &' >/dev/null 2>&1
  sleep 5
  PB_ENV=(ANSIBLE_SSH_CONTROL_PATH_DIR="$d2")
  run_pb --check
  PB_ENV=()
  eq "身分証が変わったあと：つながる（--check）" 0 "$PB_RC"
  out_lacks "身分証の食いちがいの文言が出ない" 'REMOTE HOST IDENTIFICATION HAS CHANGED|Host key verification failed'
  check "--check は札を作らない" lock_absent
  rm -rf "$d1" "$d2"
}

# T-42 入口の台本の鍵の確かめ：合いことばあり＋agent なし→ssh-add を出して止まる／agent あり→流れる／合いことばなし→流れる
t_42() {
  to_s3 || return
  local kp=$WORK/id_pass kn=$WORK/id_nopass pw=practice-fake-passphrase ask sock pubp pubn before
  ssh-keygen -q -t ed25519 -N "$pw" -f "$kp" >/dev/null 2>&1 || { fail "合いことば付きの鍵を作れない"; return; }
  ssh-keygen -q -t ed25519 -N '' -f "$kn" >/dev/null 2>&1 || { fail "合いことばなしの鍵を作れない"; return; }
  pubp=$(cat "$kp.pub")
  pubn=$(cat "$kn.pub")
  rsh "echo '$pubp' >> /home/ec2-user/.ssh/authorized_keys; echo '$pubn' >> /home/ec2-user/.ssh/authorized_keys" >/dev/null
  before=$(snap)
  # (1) 合いことばあり・agent なし（端末なし＝合いことばを聞かれても答えられない）
  PB_ENV=(-u SSH_AUTH_SOCK)
  PB_NOTTY=1
  PB_KEY=$kp
  run_pb --check
  check "(1) agent なし：終わりの数字が 0 以外" test "$PB_RC" != 0
  out_has "(1) agent なし：ssh-add が出る" 'ssh-add'
  out_lacks "(1) agent なし：手順書は始まっていない（PLAY が出ない）" 'PLAY \['
  out_lacks "(1) 合いことばが記録に出ない" "$pw"
  eq "(1) 何も変えていない" "$before" "$(snap)"
  # (2) agent はあるが、別の鍵（合いことばなし）しか載っていない
  sock=$WORK/agent.sock
  ssh-agent -a "$sock" >/dev/null 2>&1
  SSH_AUTH_SOCK=$sock ssh-add "$kn" >/dev/null 2>&1
  PB_ENV=(SSH_AUTH_SOCK="$sock")
  PB_NOTTY=1
  PB_KEY=$kp
  run_pb --check
  check "(2) 別の鍵だけが載っている：終わりの数字が 0 以外" test "$PB_RC" != 0
  out_has "(2) 別の鍵だけが載っている：ssh-add が出る" 'ssh-add'
  # (3) その鍵を agent に載せる。合いことばは偽の値で、askpass の台本に持たせる（画面に出さない）
  ask=$WORK/askpass.sh
  printf '#!/bin/sh\necho %s\n' "$pw" >"$ask"
  chmod +x "$ask"
  SSH_AUTH_SOCK=$sock SSH_ASKPASS="$ask" SSH_ASKPASS_REQUIRE=force DISPLAY=:0 setsid -w ssh-add "$kp" </dev/null >/dev/null 2>&1
  PB_ENV=(SSH_AUTH_SOCK="$sock")
  PB_NOTTY=1
  PB_KEY=$kp
  run_pb --check
  eq "(3) agent に載せると流れる（--check の終わりの数字）" 0 "$PB_RC"
  SSH_AUTH_SOCK=$sock ssh-agent -k >/dev/null 2>&1
  # (4) 合いことばのない鍵は、agent がなくても流れる
  PB_ENV=(-u SSH_AUTH_SOCK)
  PB_NOTTY=1
  PB_KEY=$kn
  run_pb --check
  eq "(4) 合いことばなしの鍵は、agent なしでも流れる（--check の終わりの数字）" 0 "$PB_RC"
  # 足した公開鍵を箱から外す
  rsh "grep -vxF '$pubp' /home/ec2-user/.ssh/authorized_keys | grep -vxF '$pubn' > /tmp/ak.new; cat /tmp/ak.new > /home/ec2-user/.ssh/authorized_keys; rm -f /tmp/ak.new" >/dev/null
  check "--check は札を作らない" lock_absent
}

# T-43 資格が切れていると最初で止まる（練習では -e credential_check_cmd=false で代わりにする）
t_43() {
  to_s3 || return
  local before after
  before=$(snap)
  run_pb -e credential_check_cmd=false
  after=$(snap)
  check "終わりの数字が 0 以外" test "$PB_RC" != 0
  out_has "理由に資格が出る" '資格|credential|sts'
  eq "何も変えていない" "$before" "$after"
  check "最初（0 段）で止まる＝札を取っていない" lock_absent
}

# T-50 値を渡さないと、何も変えずに止まる（在庫表の値は消せないので、db_host・db_secret_arn を空にして渡す）
t_50() {
  to_s3 || return
  PB_NOVALUES=1
  expect_stop "値なし" 'db_host|db_secret_arn'
}

# T-51 db_host が空・前後に空白・番号なし、のそれぞれで、何も変えずに止まる
t_51() {
  to_s3 || return
  local v
  for v in '' ' practice-db:5432 ' 'practice-db' 'practice-db:' ':5432'; do
    expect_stop "db_host=[$v]" 'db_host' -e "$(jv db_host "$v")"
  done
}

# T-52 db_secret_arn が空・rds!db- で始まらない・別のリージョン、のそれぞれで、何も変えずに止まる
t_52() {
  to_s3 || return
  local v
  for v in '' \
    'arn:aws:secretsmanager:ap-southeast-2:123456789012:secret:other-AbCdEf' \
    'arn:aws:secretsmanager:us-east-1:123456789012:secret:rds!db-practice-AbCdEf' \
    'arn:aws:secretsmanager:ap-southeast-2:abcdefghijkl:secret:rds!db-practice-AbCdEf'; do
    expect_stop "db_secret_arn=[$v]" 'db_secret_arn' -e "$(jv db_secret_arn "$v")"
  done
}

# T-53 jar が 0 個（-plain.jar だけ、もふくむ）で、何も変えずに止まる
t_53() {
  to_s3 || return
  expect_stop "jar が -plain.jar だけ" 'jar' -e "src_jar_dir=$WORK/jar0plain"
  expect_stop "jar が 0 個（空の置き場）" 'jar' -e "src_jar_dir=$WORK/jar0empty"
}

# T-54 jar が 2 個以上で、何も変えずに止まる（ファイル名を全部出す）
t_54() {
  to_s3 || return
  expect_stop "jar が 2 個" 'jar' -e "src_jar_dir=$WORK/jar2"
  out_has "ファイル名 backend-1.0.0.jar が出る" 'backend-1\.0\.0\.jar'
  out_has "ファイル名 backend-1.0.1.jar が出る" 'backend-1\.0\.1\.jar'
}

# T-55 dist/ がないと、何も変えずに止まる
t_55() {
  to_s3 || return
  expect_stop "dist がない" 'dist' -e "src_dist_dir=$WORK/no-such-dist"
}

# T-56 dist/ はあるが index.html がないと、何も変えずに止まる
t_56() {
  to_s3 || return
  expect_stop "index.html がない" 'index\.html' -e "src_dist_dir=$WORK/distNoIndex"
  expect_stop "dist が空" 'dist|index\.html' -e "src_dist_dir=$WORK/distEmpty"
}

# T-57 -v・--diff で流しても、記録に app.env の中身（住所・金庫の場所）が出ない
t_57() {
  to_s3 || return
  dirty
  local pat
  # app.env が変わる流し方（住所 B）で -v --diff、元に戻す流し方で -vvv --diff。変わる回に中身が出ないことを見る
  pat="DB_HOST=|DB_SECRET_ARN=|rds!db-practice|${DB_B//./\\.}"
  run_pb -v --diff -e "db_host=$DB_B"
  eq "-v --diff（app.env が変わる回）の終わりの数字" 0 "$PB_RC"
  check "-v --diff：app.env が実際に変わった（試験が効いている）" test "$(recap changed)" -ge 1
  out_lacks "-v --diff：住所・金庫の場所・DB_HOST= が記録に出ない" "$pat"
  pat="DB_HOST=|DB_SECRET_ARN=|rds!db-practice|${DB_A//./\\.}"
  run_pb -vvv --diff
  eq "-vvv --diff（元に戻す回）の終わりの数字" 0 "$PB_RC"
  out_lacks "-vvv --diff：住所・金庫の場所・DB_HOST= が記録に出ない" "$pat"
}

# T-60 仕上げ済みの印がないと、changed がなくても再起動する
t_60() {
  to_s3 || return
  dirty
  local s0 w0
  rsh "rm -f $DONE" >/dev/null
  s0=$(app_start)
  w0=$(nginx_workers)
  run_pb
  eq "終わりの数字" 0 "$PB_RC"
  check "再起動した（起動時刻が変わった）" test "$(app_start)" != "$s0"
  check "Nginx も reload した（4 段目の決まり。働き手が変わった）" test "$(nginx_workers)" != "$w0"
  check "印が書かれた" rsh "[ -e $DONE ]"
  # 手で印を消されても「1 回再起動するだけ」：次は何もしない
  s0=$(app_start)
  run_pb
  eq "次の回は changed=0" 0 "$(recap changed)"
  eq "次の回は再起動しない" "$s0" "$(app_start)"
}

# T-61 S4a（app.env だけ書いて止めた）のあと流すと、changed がなくても再起動し、新しい値で動く
t_61() {
  to_s3 || return
  dirty
  local envb s0
  run_pb -e "db_host=$DB_B"
  [ "$PB_RC" = 0 ] || { fail "前準備（住所 B で流す）に失敗"; return; }
  envb=$(file_get /etc/taskmanagement/app.env)
  run_pb
  [ "$PB_RC" = 0 ] || { fail "前準備（住所 A に戻す）に失敗"; return; }
  eq "前提：アプリは住所 A で動いている" "$DB_A" "$(proc_env DB_HOST)"
  # S4a：app.env だけ B を書いた形（アプリは A のまま、印なし）
  file_put /etc/taskmanagement/app.env "$envb"
  rsh "rm -f $DONE" >/dev/null
  s0=$(app_start)
  run_pb -e "db_host=$DB_B"
  eq "終わりの数字" 0 "$PB_RC"
  check "app.env は変わらなくても再起動した" test "$(app_start)" != "$s0"
  eq "新しい値（住所 B）で動いている" "$DB_B" "$(proc_env DB_HOST)"
  check "/api/health が UP・印が書かれた" rsh "[ -e $DONE ] && curl -fs http://127.0.0.1/api/health | grep -q UP"
}

# T-62 S4b（unit だけ書いて止めた）のあと流すと、daemon-reload して再起動し、新しい unit で動く
t_62() {
  to_s3 || return
  dirty
  local u s0
  u=$(base64 -w0 "$WORK/deploy/v2.service")
  file_put /etc/systemd/system/taskmanagement.service "$u"
  rsh "rm -f $DONE" >/dev/null
  eq "前提：unit を書いたが daemon-reload していない" yes "$(rsh 'systemctl show -p NeedDaemonReload --value taskmanagement')"
  s0=$(app_start)
  run_pb -e "src_unit=$WORK/deploy/v2.service"
  eq "終わりの数字" 0 "$PB_RC"
  eq "daemon-reload された" no "$(rsh 'systemctl show -p NeedDaemonReload --value taskmanagement')"
  check "再起動した" test "$(app_start)" != "$s0"
  eq "新しい unit で動いている（環境変数の印）" v2 "$(proc_env PRACTICE_MARK)"
}

# T-63 画面のファイルの入れかえの途中で止めたあと流すと、中身がそろう
t_63() {
  to_s3 || return
  dirty
  # 途中：B の index.html だけ入り、古い A のファイルが残っている形
  rsh "echo '<html><body>practice dist B</body></html>' > /usr/share/nginx/html/index.html; rm -f $DONE" >/dev/null
  run_pb -e "src_dist_dir=$WORK/distB"
  eq "終わりの数字" 0 "$PB_RC"
  eq "中身が dist B とそろった（古いファイルもない）" "$(tree_local "$WORK/distB")" "$(tree_remote /usr/share/nginx/html)"
  eq "ディレクトリは全部 755（外れ 0 件）" "" "$(rsh 'find /usr/share/nginx/html -type d ! -perm 755')"
  eq "ファイルは全部 644（外れ 0 件）" "" "$(rsh 'find /usr/share/nginx/html -type f ! -perm 644')"
}

# T-64 S4d（Nginx の設定だけ置いて止めた）のあと流すと、reload して新しい設定で返事をする
t_64() {
  to_s3 || return
  dirty
  local conf
  conf=$(sed 's|${BACKEND_ORIGIN}|http://127.0.0.1:8080|g' "$WORK/nginx/v2.template" | base64 -w0)
  file_put /etc/nginx/conf.d/default.conf "$conf"
  rsh "rm -f $DONE" >/dev/null
  eq "前提：置いただけでまだ読まれていない（404）" 404 "$(rsh "curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1/practice-marker")"
  run_pb -e "src_nginx_template=$WORK/nginx/v2.template"
  eq "終わりの数字" 0 "$PB_RC"
  eq "reload されて新しい設定で返事をする" v2 "$(rsh 'curl -s http://127.0.0.1/practice-marker')"
}

# T-65 S4c（jar だけ置いた）・再起動の途中で止めたあと流すと、再起動して新しい jar で動く
t_65() {
  to_s3 || return
  dirty
  local jb start mtime
  jb=$WORK/jarB/backend-1.0.1.jar
  # 新しい jar だけ置いた形（アプリは古い jar のまま、印なし）
  sleep 2
  rsh "rm -f /opt/taskmanagement/app.jar" >/dev/null
  rssh 'cat > /tmp/new.jar' <"$jb"
  rsh 'install -m 644 /tmp/new.jar /opt/taskmanagement/app.jar; rm -f /tmp/new.jar; rm -f '"$DONE" >/dev/null
  start=$(rsh 'date -d "$(systemctl show -p ActiveEnterTimestamp --value taskmanagement)" +%s')
  mtime=$(rsh 'stat -c %Y /opt/taskmanagement/app.jar')
  check "前提：アプリの起動が jar より古い" test "$start" -lt "$mtime"
  run_pb -e "src_jar_dir=$WORK/jarB"
  eq "終わりの数字" 0 "$PB_RC"
  start=$(rsh 'date -d "$(systemctl show -p ActiveEnterTimestamp --value taskmanagement)" +%s')
  mtime=$(rsh 'stat -c %Y /opt/taskmanagement/app.jar')
  check "再起動した（起動が jar の更新より新しい）" test "$start" -ge "$mtime"
  check "新しい jar が入っていて UP" rsh "[ \"\$(sha256sum /opt/taskmanagement/app.jar | cut -d' ' -f1)\" = '$(lsha "$jb")' ] && curl -fs http://127.0.0.1/api/health | grep -q UP"
}

# T-66 仕上げ済みの印を書く前に止めたあと流すと、もう一度再起動し、最後に印を書く（再起動の直後で本当に止める）
t_66() {
  to_s3 || return
  dirty
  local base s_kill
  base=$(app_start)
  pb_bg "$WORK/t66.log" -e "src_jar_dir=$WORK/jarB"
  # 新しい起動が始まった（起動時刻が変わった）が、まだ印がない間に止める
  if wait_remote "[ -s $LOCK ] && [ ! -e $DONE ] && [ \"\$(systemctl show -p ActiveEnterTimestampMonotonic --value taskmanagement)\" != '$base' ]" 120; then
    kill_bg
    pass "再起動のあと・印の前で止めた"
  else
    kill_bg
    fail "止めどきが来なかった"
    return
  fi
  check "止めたあと印がない" rsh "[ ! -e $DONE ]"
  s_kill=$(app_start)
  rsh "rm -f $LOCK" >/dev/null
  run_pb -e "src_jar_dir=$WORK/jarB"
  eq "終わりの数字" 0 "$PB_RC"
  check "もう一度再起動した" test "$(app_start)" != "$s_kill"
  check "最後に印が書かれ、札が外れている" rsh "[ -e $DONE ] && [ ! -e $LOCK ]"
  check "/api/health が UP" wait_health 60
}

# T-67 S3 に --check で流すと予定が 0 件
t_67() {
  to_s3 || return
  local before after
  before=$(snap)
  run_pb --check
  after=$(snap)
  eq "終わりの数字" 0 "$PB_RC"
  eq "予定が 0 件（changed=0）" 0 "$(recap changed)"
  eq "相手を変えていない" "$before" "$after"
  # どの状態でも相手を変えない：S1 では予定が出るが、何も作らない
  reset_s1
  before=$(snap)
  run_pb --check
  after=$(snap)
  eq "S1 の --check：終わりの数字" 0 "$PB_RC"
  check "S1 の --check：変わる予定が 1 以上出る" test "$(recap changed)" -ge 1
  eq "S1 の --check：相手を何も変えていない" "$before" "$after"
  check "S1 の --check：利用者も app.jar も作られていない" rsh '! id taskmanagement >/dev/null 2>&1 && [ ! -e /opt/taskmanagement/app.jar ]'
  check "S1 の --check：札が作られていない" lock_absent
}

# T-68 --check で流しても札が作られず、仕上げ済みの印も消えない。札があると --check も止まる
t_68() {
  to_s3 || return
  local before after content
  before=$(snap)
  run_pb --check
  after=$(snap)
  eq "終わりの数字" 0 "$PB_RC"
  check "札が作られていない" lock_absent
  check "仕上げ済みの印が消えていない" rsh "[ -e $DONE ]"
  eq "相手を何も変えていない" "$before" "$after"
  # 札があると止まる（札は外されない）
  rsh "echo 'practice-test-holder' > $LOCK" >/dev/null
  content=$(rsh "cat $LOCK")
  run_pb --check
  check "札がある：--check も止まる（終わりの数字が 0 以外）" test "$PB_RC" != 0
  out_has "札がある：札の場所が出る" '/run/lock/taskmanagement-deploy'
  eq "札がある：札は外されず、中身もそのまま" "$content" "$(rsh "cat $LOCK")"
  clear_lock
  # 印がない相手（S4）でも、--check は印を書かない・消さない
  dirty
  rsh "rm -f $DONE" >/dev/null
  run_pb --check
  eq "印なし：終わりの数字" 0 "$PB_RC"
  check "印なし：--check は印を書かない" rsh "[ ! -e $DONE ]"
  check "印なし：札が作られていない" lock_absent
  run_pb
  eq "立て直し：普通に流すと成功する" 0 "$PB_RC"
}

# T-70 利用者のシェルを手で変えると nologin に戻る
t_70() {
  to_s3 || return
  dirty
  rsh 'usermod -s /bin/bash taskmanagement' >/dev/null
  run_pb
  eq "終わりの数字" 0 "$PB_RC"
  check "changed が 1 以上" test "$(recap changed)" -ge 1
  check "シェルが nologin に戻った" rsh 'getent passwd taskmanagement | cut -d: -f7 | grep -q nologin'
}

# T-71 新しい jar で再起動し、新しい起動時刻になる
t_71() {
  to_s3 || return
  dirty
  local s0
  s0=$(app_start)
  run_pb -e "src_jar_dir=$WORK/jarB"
  eq "終わりの数字" 0 "$PB_RC"
  check "再起動した（起動時刻が変わった）" test "$(app_start)" != "$s0"
  eq "app.jar が新しい jar（B）" "$(lsha "$WORK/jarB/backend-1.0.1.jar")" "$(rsha /opt/taskmanagement/app.jar)"
  check "起動時刻が jar・app.env・unit の更新時刻より新しい" rsh '
s=$(date -d "$(systemctl show -p ActiveEnterTimestamp --value taskmanagement)" +%s)
for f in /opt/taskmanagement/app.jar /etc/taskmanagement/app.env /etc/systemd/system/taskmanagement.service; do
  [ "$s" -ge "$(stat -c %Y "$f")" ] || exit 1
done'
  check "/api/health が UP" wait_health 60
}

# T-72 jar を送っている途中で止めても、壊れた app.jar が残らない
t_72() {
  to_s3 || return
  dirty
  local big=$WORK/jarBig/backend-1.0.2.jar sha_a sha_big sha_now
  cp "$WORK/jarB/backend-1.0.1.jar" "$big"
  truncate -s "${BIG_MB}M" "$big"
  sha_a=$(lsha "$WORK/jarA/backend-1.0.0.jar")
  sha_big=$(lsha "$big")
  pb_bg "$WORK/t72.log" -e "src_jar_dir=$WORK/jarBig"
  # 送りかけの一時ファイル（箱の中の 10MB 以上のファイル）が見えたら止める
  if wait_remote "find /home/ec2-user /opt/taskmanagement /tmp -type f -size +10M 2>/dev/null | grep -q ." 180; then
    kill_bg
    pass "送っている途中で止めた"
  else
    kill_bg
    if grep -Eqi 'ディスク|空き|disk' "$BG_LOG"; then
      fail "ディスクの空きで止まり、送りかけを作れなかった（PRACTICE_BIG_MB を小さくする）"
    else
      fail "送りかけを見つけられないまま終わった（止めどきが来なかった）"
    fi
  fi
  sha_now=$(rsha /opt/taskmanagement/app.jar)
  check "app.jar は元の jar か、完全な新しい jar のどちらか（壊れた中途半端な物ではない）" \
    test "$sha_now" = "$sha_a" -o "$sha_now" = "$sha_big"
  # 立て直し：札を消して普通の材料で流すと、元どおり動く
  rsh "rm -f $LOCK; find /home/ec2-user /tmp -type f -size +10M -delete" >/dev/null 2>&1
  run_pb
  eq "立て直し：終わりの数字" 0 "$PB_RC"
  eq "立て直し：app.jar が材料（A）と同じ" "$sha_a" "$(rsha /opt/taskmanagement/app.jar)"
  check "立て直し：/api/health が UP" wait_health 60
}

# T-73 権限を手で変えると戻る
t_73() {
  to_s3 || return
  dirty
  local s0
  rsh 'chmod 777 /opt/taskmanagement; chmod 600 /opt/taskmanagement/app.jar; chown ec2-user /opt/taskmanagement/start.sh; chmod 700 /opt/taskmanagement/start.sh' >/dev/null
  s0=$(app_start)
  run_pb
  eq "終わりの数字" 0 "$PB_RC"
  check "changed が 1 以上" test "$(recap changed)" -ge 1
  eq "/opt/taskmanagement が 755 root:root に戻った" "755 root:root" "$(rsh 'stat -c "%a %U:%G" /opt/taskmanagement')"
  eq "app.jar が 644 root:root に戻った" "644 root:root" "$(rsh 'stat -c "%a %U:%G" /opt/taskmanagement/app.jar')"
  eq "start.sh が 755 root:root に戻った" "755 root:root" "$(rsh 'stat -c "%a %U:%G" /opt/taskmanagement/start.sh')"
  check "6 段目で変わったので再起動した（4 章の表）" test "$(app_start)" != "$s0"
}

# T-74 DB の値を変えると app.env が変わり再起動する
t_74() {
  to_s3 || return
  dirty
  local s0
  s0=$(app_start)
  run_pb -e "db_host=$DB_B"
  eq "終わりの数字" 0 "$PB_RC"
  check "app.env が新しい住所になった" rsh "grep -qxF 'DB_HOST=$DB_B' /etc/taskmanagement/app.env"
  check "再起動した" test "$(app_start)" != "$s0"
  eq "新しい住所で動いている" "$DB_B" "$(proc_env DB_HOST)"
  check "/api/health が UP" wait_health 60
}

# T-75 app.env を手で書きかえると戻して再起動する
t_75() {
  to_s3 || return
  dirty
  local orig s0
  orig=$(rsha /etc/taskmanagement/app.env)
  rsh "echo 'DB_HOST=tampered:1' > /etc/taskmanagement/app.env" >/dev/null
  s0=$(app_start)
  run_pb
  eq "終わりの数字" 0 "$PB_RC"
  eq "app.env の中身が元に戻った" "$orig" "$(rsha /etc/taskmanagement/app.env)"
  check "再起動した" test "$(app_start)" != "$s0"
  eq "元の住所で動いている" "$DB_A" "$(proc_env DB_HOST)"
}

# T-76 unit を直すと daemon-reload して再起動する
t_76() {
  to_s3 || return
  dirty
  local s0
  s0=$(app_start)
  run_pb -e "src_unit=$WORK/deploy/v2.service"
  eq "終わりの数字" 0 "$PB_RC"
  eq "unit が新しい中身になった" "$(lsha "$WORK/deploy/v2.service")" "$(rsha /etc/systemd/system/taskmanagement.service)"
  eq "daemon-reload された" no "$(rsh 'systemctl show -p NeedDaemonReload --value taskmanagement')"
  check "再起動した" test "$(app_start)" != "$s0"
  eq "新しい unit で動いている（環境変数の印）" v2 "$(proc_env PRACTICE_MARK)"
}

# T-77 手で disable にすると enable に戻る
t_77() {
  to_s3 || return
  dirty
  rsh 'systemctl disable taskmanagement' >/dev/null 2>&1
  eq "前提：disable にした" disabled "$(rsh 'systemctl is-enabled taskmanagement 2>&1')"
  run_pb
  eq "終わりの数字" 0 "$PB_RC"
  check "changed が 1 以上" test "$(recap changed)" -ge 1
  eq "enable に戻った" enabled "$(rsh 'systemctl is-enabled taskmanagement 2>&1')"
  check "/api/health が UP" wait_health 60
}

# T-78 新しい dist で入れかわり、古いファイルが消え、アプリは再起動しない
t_78() {
  to_s3 || return
  dirty
  local s0 w0
  s0=$(app_start)
  w0=$(nginx_workers)
  run_pb -e "src_dist_dir=$WORK/distB"
  eq "終わりの数字" 0 "$PB_RC"
  eq "中身が dist B とそろった" "$(tree_local "$WORK/distB")" "$(tree_remote /usr/share/nginx/html)"
  check "古いファイル（assets/old.txt）が消えた" rsh '[ ! -e /usr/share/nginx/html/assets/old.txt ]'
  eq "アプリは再起動しない" "$s0" "$(app_start)"
  eq "Nginx も reload しない（読み直し不要）" "$w0" "$(nginx_workers)"
  check "新しい画面を返す" rsh "curl -fs http://127.0.0.1/ | grep -q 'dist B'"
}

# T-79 html に手で足したファイルが消える
t_79() {
  to_s3 || return
  dirty
  rsh 'echo x > /usr/share/nginx/html/extra.txt; mkdir -p /usr/share/nginx/html/hand; echo y > /usr/share/nginx/html/hand/y.txt' >/dev/null
  run_pb
  eq "終わりの数字" 0 "$PB_RC"
  check "changed が 1 以上" test "$(recap changed)" -ge 1
  check "手で足したファイル・ディレクトリが消えた" rsh '[ ! -e /usr/share/nginx/html/extra.txt ] && [ ! -e /usr/share/nginx/html/hand ]'
  eq "中身が dist A とそろった" "$(tree_local "$WORK/distA")" "$(tree_remote /usr/share/nginx/html)"
}

# T-80 ひな形に文法まちがいを入れると、前の設定に戻して止まり、Nginx は前の設定のまま返事をする
t_80() {
  to_s3 || return
  local before after w0
  before=$(snap_files)
  w0=$(nginx_workers)
  run_pb -e "src_nginx_template=$WORK/nginx/bad.template"
  after=$(snap_files)
  check "終わりの数字が 0 以外" test "$PB_RC" != 0
  out_has "理由に nginx が出る" 'nginx'
  # 仕上げ済みの印は比べない：10 段目は 4 段目（印を消す）より後なので、印がないのが正しい（設計書 4 章）
  eq "default.conf など全ファイルが前のまま（印を除く）" "$(grep -v '^done-' <<<"$before")" "$(grep -v '^done-' <<<"$after")"
  check "4 段目より後で止まったので仕上げ済みの印がない（次の回は必ず再起動・reload）" rsh "[ ! -e $DONE ]"
  check "前の設定のまま nginx -t が通る" rsh 'nginx -t >/dev/null 2>&1'
  eq "Nginx は前の設定のまま返事をする（/ が 200）" 200 "$(rsh "curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1/")"
  check "/api/health が UP のまま" health_up
  eq "Nginx は reload されていない" "$w0" "$(nginx_workers)"
  # 10 段目は 4 段目より後なので、札は残る（4 章）
  check "10 段目で止まったので札が残る" rsh "[ -s $LOCK ]"
  clear_lock
}

# T-81 ひな形を直すと reload する
t_81() {
  to_s3 || return
  dirty
  local s0 w0
  s0=$(app_start)
  w0=$(nginx_workers)
  run_pb -e "src_nginx_template=$WORK/nginx/v2.template"
  eq "終わりの数字" 0 "$PB_RC"
  check "changed が 1 以上" test "$(recap changed)" -ge 1
  check "Nginx が reload された（働き手が変わった）" test "$(nginx_workers)" != "$w0"
  eq "新しい設定で返事をする" v2 "$(rsh 'curl -s http://127.0.0.1/practice-marker')"
  eq "アプリは再起動しない（reload だけ）" "$s0" "$(app_start)"
}

# T-82 default.conf を手で書きかえると戻して reload する
t_82() {
  to_s3 || return
  dirty
  local orig w0 s0
  orig=$(rsha /etc/nginx/conf.d/default.conf)
  rsh "echo '# tampered' >> /etc/nginx/conf.d/default.conf" >/dev/null
  w0=$(nginx_workers)
  s0=$(app_start)
  run_pb
  eq "終わりの数字" 0 "$PB_RC"
  eq "default.conf が元の中身に戻った" "$orig" "$(rsha /etc/nginx/conf.d/default.conf)"
  check "Nginx が reload された" test "$(nginx_workers)" != "$w0"
  eq "アプリは再起動しない" "$s0" "$(app_start)"
}

# T-83 --tags restart で再起動だけし、ほかは変えない
t_83() {
  to_s3 || return
  dirty
  local before after s0 w0
  before=$(snap_files)
  s0=$(app_start)
  w0=$(nginx_workers)
  run_pb --tags restart
  after=$(snap_files)
  eq "終わりの数字" 0 "$PB_RC"
  check "再起動した" test "$(app_start)" != "$s0"
  eq "ファイル・権限・印は何も変えていない" "$before" "$after"
  eq "Nginx は reload しない" "$w0" "$(nginx_workers)"
  check "/api/health が UP" wait_health 60
  check "札が外れている" lock_absent
}

# T-84 アプリを手で止めると起こす
t_84() {
  to_s3 || return
  dirty
  rsh 'systemctl stop taskmanagement' >/dev/null
  run_pb
  eq "終わりの数字" 0 "$PB_RC"
  check "changed が 1 以上" test "$(recap changed)" -ge 1
  check "アプリが起きている" rsh 'systemctl is-active taskmanagement >/dev/null'
  check "/api/health が UP" wait_health 60
}

# T-85 アプリが起きない（偽の金庫が失敗を返す）と、2 分で止まり記録を出す（待ちを短くして流す）
t_85() {
  to_s3 || return
  dirty
  rsh "touch $FAKE_FAIL" >/dev/null
  run_pb -e "src_jar_dir=$WORK/jarB" -e health_wait_seconds=30
  rsh "rm -f $FAKE_FAIL" >/dev/null
  check "終わりの数字が 0 以外" test "$PB_RC" != 0
  out_has "記録の見方（journalctl）が出る" 'journalctl'
  check "待ちの上限（30 秒）をこえるまで待った" test "$PB_SECS" -ge 30
  # 12 段目は 4 段目より後なので、札は残る（4 章）
  check "12 段目で止まったので札が残る" rsh "[ -s $LOCK ]"
  clear_lock
}

# T-86 古いアプリのまま（再起動を抜いた作りにした場合）を、起動時刻の確かめで見つける
t_86() {
  to_s3 || return
  dirty
  local f past
  for f in /opt/taskmanagement/app.jar /etc/taskmanagement/app.env /etc/systemd/system/taskmanagement.service; do
    # ファイルの更新時刻を未来にする＝「アプリの起動より新しいファイル」＝再起動が抜けた形。手順書は同じ中身なので書きかえない
    rsh "touch -d '+1 hour' $f" >/dev/null
    run_pb
    check "$f が起動より新しい：終わりの数字が 0 以外" test "$PB_RC" != 0
    out_has "$f が起動より新しい：古いアプリのまま（記録の見方が出る）" '古い|journalctl'
    # 元に戻す：更新時刻を起動より前にする
    past=$(rsh 'echo $(( $(date -d "$(systemctl show -p ActiveEnterTimestamp --value taskmanagement)" +%s) - 3600 ))')
    rsh "touch -d @$past $f; rm -f $LOCK" >/dev/null
  done
}

# T-87 待ちの上限を短くして、ちょうどで止まる（上限 20 秒と 50 秒の所要時間の差で見る）
t_87() {
  to_s3 || return
  dirty
  local t20 t50
  rsh "touch $FAKE_FAIL; systemctl restart taskmanagement" >/dev/null 2>&1
  run_pb -e health_wait_seconds=20
  t20=$PB_SECS
  check "上限 20 秒：止まった（終わりの数字が 0 以外）" test "$PB_RC" != 0
  clear_lock
  run_pb -e health_wait_seconds=50
  t50=$PB_SECS
  check "上限 50 秒：止まった（終わりの数字が 0 以外）" test "$PB_RC" != 0
  rsh "rm -f $FAKE_FAIL" >/dev/null
  clear_lock
  check "上限の差 30 秒が所要時間の差に出る（15〜45 秒。20 秒=${t20}秒・50 秒=${t50}秒）" test $((t50 - t20)) -ge 15 -a $((t50 - t20)) -le 45
}

# T-88 仕上げ済みの印がない相手（S0・S1・S2・S4）に --tags restart で流すと、何も変えずに止まり、--tags なしで流すよう出る
t_88() {
  local before after
  # S0：2 段目（user_data の終わり待ち）が終わるまで待ってから、印がなくて止まる
  reset_s1
  rsh "touch $USERDATA_MARK" >/dev/null
  before=$(snap)
  pb_bg "$WORK/t88-s0.log" --tags restart
  sleep 20
  check "S0：2 段目で終わるまで待っている（restart でも 2 段目が動く＝決めたこと 11）" kill -0 "$BG_PID"
  rsh "rm -f $USERDATA_MARK" >/dev/null
  if wait_bg 300; then
    after=$(snap)
    check "S0：終わりの数字が 0 以外" test "$PB_RC" != 0
    out_has "S0：「途中で止まっています」が出る" '途中で止まっています'
    out_has "S0：「--tags」なしで流すよう出る" '\-\-tags'
    eq "S0：何も変えていない" "$before" "$after"
    assert_lock_gone "S0（restart・印なし）"
  else
    fail "S0：印が消えても手順書が終わらなかった"
  fi
  # S1
  reset_s1
  before=$(snap)
  run_pb --tags restart
  after=$(snap)
  check "S1：終わりの数字が 0 以外" test "$PB_RC" != 0
  out_has "S1：「途中で止まっています」が出る" '途中で止まっています'
  out_has "S1：「--tags」なしで流すよう出る" '\-\-tags'
  eq "S1：何も変えていない" "$before" "$after"
  assert_lock_gone "S1（restart・印なし）"
  # S2
  build_s2 || return
  before=$(snap)
  run_pb --tags restart
  after=$(snap)
  check "S2：終わりの数字が 0 以外" test "$PB_RC" != 0
  out_has "S2：「途中で止まっています」が出る" '途中で止まっています'
  eq "S2：何も変えていない（再起動もしない）" "$before" "$after"
  assert_lock_gone "S2（restart・印なし）"
  # S4（S3 から印を消した形。S4a〜S4d は印がない点で同じ）
  dirty
  to_s3 || return
  dirty
  rsh "rm -f $DONE" >/dev/null
  before=$(snap)
  run_pb --tags restart
  after=$(snap)
  check "S4（印なし）：終わりの数字が 0 以外" test "$PB_RC" != 0
  out_has "S4：「途中で止まっています」が出る" '途中で止まっています'
  eq "S4：何も変えていない（印も書かれない）" "$before" "$after"
  assert_lock_gone "S4（restart・印なし）"
}

# T-89 Nginx を手で止めると起こす（--tags restart のときは Nginx の状態を出して止まる）
t_89() {
  to_s3 || return
  dirty
  rsh 'systemctl stop nginx' >/dev/null
  run_pb --tags restart
  check "S8 に --tags restart：終わりの数字が 0 以外（12 段で止まる）" test "$PB_RC" != 0
  out_has "S8 に --tags restart：Nginx の状態が出る" 'nginx'
  clear_lock
  run_pb
  eq "全部流す：終わりの数字" 0 "$PB_RC"
  check "changed が 1 以上" test "$(recap changed)" -ge 1
  check "Nginx が起きている" rsh 'systemctl is-active nginx >/dev/null'
  check "/api/health が UP" wait_health 60
}

# T-90 箱を再起動した直後（つながるまで待って）流すと、アプリと Nginx が自動で起きていて changed=0
t_90() {
  to_s3 || return
  dirty
  restart_box || return
  local s0
  # つながったらすぐ流す（アプリがまだ起動の途中でも、12 段目が待つ）。アプリの起動が始まった時刻を控える
  wait_remote 'systemctl is-active taskmanagement >/dev/null' 120
  s0=$(app_start)
  run_pb
  eq "終わりの数字" 0 "$PB_RC"
  eq "changed=0" 0 "$(recap changed)"
  check "アプリと Nginx が自動で起きている" rsh 'systemctl is-active taskmanagement >/dev/null && systemctl is-active nginx >/dev/null'
  eq "手順書はアプリを再起動しない" "$s0" "$(app_start)"
  check "/api/health が UP" wait_health 60
}

# T-91 taskmanagement の利用者で app.env に書けない・/opt に書けない
t_91() {
  to_s3 || return
  check "app.env は読める" rsh 'runuser -u taskmanagement -- cat /etc/taskmanagement/app.env >/dev/null'
  check "app.env に書けない" rsh '! runuser -u taskmanagement -- sh -c ": >> /etc/taskmanagement/app.env" 2>/dev/null'
  check "/opt/taskmanagement に書けない" rsh '! runuser -u taskmanagement -- touch /opt/taskmanagement/x 2>/dev/null && [ ! -e /opt/taskmanagement/x ]'
}

# T-92 箱の SSH が 172.31.240.1 だけで待ち、パスワードと root で入れない
t_92() {
  local sshd
  sshd=$(rsh 'sshd -T 2>/dev/null | grep -E "^(passwordauthentication|permitrootlogin|kbdinteractiveauthentication|pubkeyauthentication) "')
  check "パスワードでの認証が no" test "$(echo "$sshd" | grep -c '^passwordauthentication no')" = 1
  check "root のログインが no" test "$(echo "$sshd" | grep -c '^permitrootlogin no')" = 1
  check "対話式の認証が no" test "$(echo "$sshd" | grep -c '^kbdinteractiveauthentication no')" = 1
  check "鍵では入れる" rssh true </dev/null
  check "root では鍵でも入れない" test "$(ssh "${SSH_OPTS[@]}" root@"$HOST" true </dev/null >/dev/null 2>&1; echo $?)" != 0
  check "パスワードだけの方式では入れない" test "$(ssh "${SSH_OPTS[@]}" -o PubkeyAuthentication=no -o PreferredAuthentications=password ec2-user@"$HOST" true </dev/null >/dev/null 2>&1; echo $?)" != 0
  if [ "$HOST" != 127.0.0.1 ]; then
    check "別の入口（127.0.0.1:$PORT）では待っていない" test "$(timeout 5 bash -c "exec 3<>/dev/tcp/127.0.0.1/$PORT" >/dev/null 2>&1; echo $?)" != 0
  fi
}

# T-93 git check-ignore ansible/inventory/ec2.yml が当たる
t_93() {
  check "ec2.yml は Git に入らない（check-ignore が当たる）" git -C "$REPO" check-ignore -q ansible/inventory/ec2.yml
  check "ec2.yml.example は Git に入る（無視されない）" test "$(git -C "$REPO" check-ignore ansible/inventory/ec2.yml.example >/dev/null 2>&1; echo $?)" = 1
}

# T-95 ansible-lint が 0 件（CI の infra）
t_95() {
  if ! command -v ansible-lint >/dev/null 2>&1; then
    fail "ansible-lint が入っていない"
    return
  fi
  PB_OUT=$WORK/lint.log
  (cd "$ANS_DIR" && env -u ANSIBLE_CONFIG ansible-lint deploy.yml) >"$PB_OUT" 2>&1
  eq "ansible-lint の終わりの数字" 0 "$?"
}

# T-96 利用者 taskmanagement だけがある箱（S4 の手前で止まった）に流すと、続きを入れて動く
t_96() {
  reset_s1
  rsh 'useradd --system --no-create-home --shell /sbin/nologin taskmanagement' >/dev/null
  run_pb
  eq "終わりの数字" 0 "$PB_RC"
  check "/api/health が UP" wait_health 60
  dirty
}

# T-97 ちがう鍵で流すと、最初で止まり、何も変えていない
t_97() {
  to_s3 || return
  local before after
  before=$(snap)
  ssh-keygen -q -t ed25519 -N '' -f "$WORK/id_other" >/dev/null 2>&1
  # 箱が知らない鍵（合いことばなし）。agent の鍵・ふだんの鍵を使わせない
  PB_ENV=(-u SSH_AUTH_SOCK)
  PB_KEY=$WORK/id_other
  run_pb --check -e 'ansible_ssh_common_args=-o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=/dev/null'
  PB_ENV=()
  after=$(snap)
  check "箱が知らない鍵：終わりの数字が 0 以外" test "$PB_RC" != 0
  eq "箱が知らない鍵：何も変えていない" "$before" "$after"
  check "箱が知らない鍵：札を取っていない" lock_absent
  # 鍵のファイルがない（入口の台本が止める。3.7 の 3）
  PB_KEY=/nonexistent/key
  run_pb --check
  check "鍵のファイルがない：終わりの数字が 0 以外" test "$PB_RC" != 0
  out_lacks "鍵のファイルがない：手順書は始まっていない（PLAY が出ない）" 'PLAY \['
  eq "鍵のファイルがない：何も変えていない" "$before" "$(snap)"
}

# T-98 ちがう住所で流すと、最初で止まり、何も変えていない
t_98() {
  to_s3 || return
  local before after
  before=$(snap)
  run_pb --check -T 5 -e ansible_host=192.0.2.1
  after=$(snap)
  check "終わりの数字が 0 以外" test "$PB_RC" != 0
  eq "何も変えていない" "$before" "$after"
  check "札を取っていない（つながらないので取れない）" lock_absent
}

# T-99 git ls-files --eol で、3.5 のファイルが LF（i/lf）になっている
t_99() {
  local f v out bad
  # 属性：3.5 の一覧（*.yml・*.cfg・*.template・fake-aws・fake-cloud-init・Dockerfile）が eol=lf
  for f in ansible/deploy.yml ansible/ansible.cfg ansible/inventory/practice.yml ansible/practice/compose.yml \
    nginx/default.conf.template ansible/practice/fake-aws ansible/practice/fake-cloud-init ansible/practice/Dockerfile ansible/deploy.sh; do
    v=$(git -C "$REPO" check-attr eol -- "$f" | awk '{print $NF}')
    eq "$f は eol=lf" lf "$v"
  done
  # 実際の改行：索引（i/）と作業ツリー（w/）が LF（まだ git に入れていない新しいファイルは i/ が空）
  out=$(git -C "$REPO" ls-files -c -o --exclude-standard --eol -- 'ansible/*.yml' 'ansible/*.cfg' 'ansible/inventory/*.yml' \
    'ansible/practice/*.yml' ansible/practice/fake-aws ansible/practice/fake-cloud-init ansible/practice/Dockerfile \
    nginx/default.conf.template ansible/deploy.sh)
  check "対象のファイルが 1 つ以上ある" test -n "$out"
  bad=$(echo "$out" | awk '($1 !~ /^i\/(lf|none)?$/) || ($2 !~ /^w\/(lf|none)$/) {print $NF}')
  eq "LF でないファイルが 0 件（i/lf・w/lf）" "" "$bad"
}

# T-100 ひな形に文法まちがいを入れても --check は通る（見えないことを確かめ、文書の注意書きと合っていること）
t_100() {
  to_s3 || return
  local before after
  before=$(snap)
  run_pb --check -e "src_nginx_template=$WORK/nginx/bad.template"
  after=$(snap)
  eq "--check は文法まちがいを見つけない（終わりの数字 0）" 0 "$PB_RC"
  eq "相手を何も変えていない" "$before" "$after"
  check "--check は札を作らない" lock_absent
  check "設計書に「文法まちがいは --check では見えない」の注意書きがある" grep -q '文法まちがいは `--check` では見えない' "$DOC"
}

# T-101 入口の台本で流したとき、ansible --version の config file = が ansible/ansible.cfg を指す
t_101() {
  # 台本側では ANSIBLE_CONFIG を指さない（run_pb が外す）。入口の台本が指すことを確かめる
  run_pb --version
  eq "終わりの数字" 0 "$PB_RC"
  out_has "config file = …/ansible/ansible.cfg が出る" 'config file = .*ansible/ansible\.cfg'
}

# T-102 箱の systemd が動いている（running か degraded）。動いていないと、台本の最初でも箱の作りの失敗として止まる
t_102() {
  check "systemctl is-system-running が running か degraded" box_systemd_ok
}

# T-103 S5（アプリが落ちている）に --tags restart で流すと、アプリが起きる
t_103() {
  to_s3 || return
  dirty
  rsh 'systemctl stop taskmanagement' >/dev/null
  run_pb --tags restart
  eq "終わりの数字" 0 "$PB_RC"
  check "アプリが起きている" rsh 'systemctl is-active taskmanagement >/dev/null'
  check "/api/health が UP" wait_health 60
  check "札が外れている" lock_absent
}

# T-104 S7（default.conf を手で書きかえた）に --tags restart で流すと、アプリは再起動するが default.conf は手で変えたまま
t_104() {
  to_s3 || return
  dirty
  local tampered s0
  rsh "echo '# tampered' >> /etc/nginx/conf.d/default.conf" >/dev/null
  tampered=$(rsha /etc/nginx/conf.d/default.conf)
  s0=$(app_start)
  run_pb --tags restart
  eq "終わりの数字" 0 "$PB_RC"
  check "アプリは再起動した" test "$(app_start)" != "$s0"
  eq "default.conf は手で変えたまま（restart は戻すための手順ではない）" "$tampered" "$(rsha /etc/nginx/conf.d/default.conf)"
  rsh "sed -i '/^# tampered\$/d' /etc/nginx/conf.d/default.conf" >/dev/null
}

# T-105 S9（箱を再起動した直後）に --tags restart で流すと、再起動して起動時刻が新しくなる
t_105() {
  to_s3 || return
  dirty
  restart_box || return
  wait_remote 'systemctl is-active taskmanagement >/dev/null' 120
  local s0
  s0=$(app_start)
  run_pb --tags restart
  eq "終わりの数字" 0 "$PB_RC"
  check "再起動した（起動時刻が新しくなった）" test "$(app_start)" != "$s0"
  check "/api/health が UP" wait_health 60
}

# T-106 S3 に --tags restart で流して、アプリが起きずに止まると、印が消え、札が残る。
#       直して札を消し、ふつうに流すと、必ず再起動して印を書く（12-19 に練習用の箱で見つけた穴）
t_106() {
  to_s3 || return
  dirty
  local s0
  rsh "touch $FAKE_FAIL" >/dev/null
  run_pb --tags restart -e health_wait_seconds=20
  check "restart：終わりの数字が 0 以外（12 段で止まる）" test "$PB_RC" != 0
  check "restart：仕上げ済みの印が消えている" rsh "[ ! -e $DONE ]"
  check "restart：札が残る" rsh "[ -s $LOCK ]"
  rsh "rm -f $FAKE_FAIL" >/dev/null
  clear_lock
  # アプリが自分で起き直す（Restart=on-failure）のを待ってから流す＝変更が何もない回でも、再起動が要ることを確かめる
  wait_health 60
  s0=$(app_start)
  run_pb
  eq "ふつうに流す：終わりの数字" 0 "$PB_RC"
  check "必ず再起動した（起動時刻が変わった）" test "$(app_start)" != "$s0"
  check "仕上げ済みの印が書かれた" rsh "[ -e $DONE ]"
  check "札が外れている" lock_absent
}

# ============================================================================
# 流す係
# ============================================================================
main() {
  local ids=() id fn c
  while [ $# -gt 0 ]; do
    case "$1" in
      --host) HOST=$2; shift 2 ;;
      --port) PORT=$2; shift 2 ;;
      --key) KEY=$2; shift 2 ;;
      -h | --help) sed -n '2,12p' "${BASH_SOURCE[0]}"; exit 0 ;;
      *) ids+=("$1"); shift ;;
    esac
  done
  # --host・--port・--key を受けたあとで、つなぎ方を組み立て直す
  mk_ssh_opts

  for c in ssh git bash; do
    command -v "$c" >/dev/null 2>&1 || { echo "$c が見つかりません" >&2; exit 2; }
  done
  [ -f "$ANS_DIR/deploy.sh" ] || { echo "$ANS_DIR/deploy.sh がありません（入口の台本。設計書 3.7）" >&2; exit 2; }
  [ -f "$KEY" ] || { echo "鍵 $KEY がありません（PRACTICE_SSH_KEY か --key で指定）" >&2; exit 2; }
  if ! rssh true </dev/null >/dev/null 2>&1; then
    echo "練習用の箱 $HOST:$PORT につながりません" >&2
    exit 2
  fi
  # 台本の最初の確かめ：箱の systemd が動いていないのは、箱の作りの失敗（T-102）
  if ! box_systemd_ok; then
    echo "箱の作りの失敗：systemd が動いていません（running・degraded 以外）" >&2
    exit 2
  fi
  make_materials || exit 2
  trap cleanup EXIT INT TERM

  if [ ${#ids[@]} -eq 0 ]; then
    mapfile -t ids < <(declare -F | awk '{print $3}' | grep -E '^t_[0-9]+$' | sort | sed -E 's/^t_/T-/')
  fi
  for id in "${ids[@]}"; do
    fn=$(echo "$id" | tr '[:upper:]' '[:lower:]' | tr '-' '_')
    echo "== $id"
    if ! declare -F "$fn" >/dev/null; then
      echo "    NG: $id の確かめはこの台本にない"
      TOTAL_NG=$((TOTAL_NG + 1))
      continue
    fi
    T_NG=0
    "$fn"
    if [ "$T_NG" -eq 0 ]; then
      echo "  → 合格 $id"
      TOTAL_OK=$((TOTAL_OK + 1))
    else
      echo "  → 不合格 $id（NG ${T_NG} 件）"
      TOTAL_NG=$((TOTAL_NG + 1))
    fi
  done
  echo
  echo "合格 $TOTAL_OK 件・不合格 $TOTAL_NG 件"
  [ "$TOTAL_NG" -eq 0 ]
}

main "$@"
