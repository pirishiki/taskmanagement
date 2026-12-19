#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2029
# ↑ わざと：この台本は、箱の中で展開させる命令を単一引用符で送る（SC2016）・ssh の引数を手元で組み立てて送る（SC2029）
# ============================================================================
# Ansible 手順書の確かめの台本（練習用の箱向け）
#   元：docs/Ansible の設計書.md の 7 章（T-01〜T-115）。設計書だけを読んで作った（テスト先行）。
#   T-106〜T-115 は PR 前のレビュー（12-19）の直しで足した。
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
#     偽の cloud-init（/etc/taskmanagement-practice-userdata-running がある間は待つ。
#     /etc/taskmanagement-practice-userdata-rc があると、終わりの数字をその中身にする）。/run・/run/lock は tmpfs。
#  7. 練習用の DB は 2 つの住所で同じ DB に届く：PRACTICE_DB_HOST_A（既定 practice-db:5432）と
#     PRACTICE_DB_HOST_B（既定 practice-db.:5432）。DB の値が変わる場面（T-61・T-74）で使う。
#  8. 箱の再起動は docker restart $PRACTICE_CONTAINER（既定 practice-app）。WSL で docker が使えなければ docker.exe。
#  9. 箱の中で tmpfs のマウント・sshd の再起動・コマンドの退避（mv）ができる（systemd を動かす箱なので持つ）。
# [手順書の動き]
# 10. 札 /run/taskmanagement-deploy.lock、仕上げ済みの印 /var/lib/taskmanagement-deploy/done、
#     確かめ済みの Nginx の設定 /var/lib/taskmanagement-deploy/default.conf.good（4 章）。
#     持ち主・権限は設計書 3.9 の表のとおり。
# 11. 札の扱い：2〜3 段目と restart の印の確かめで止まったときは札が外れている（決めたこと 12）。
#     4 段目より後で止まったとき・SSH 切れ・Ctrl+C は札が残り、札の場所と消し方（rm …）が出る。--check は札を作らず、あれば止まる（決めたこと 13）。
# 12. 止まったときの文言のキーワード（大文字小文字を区別しない。設計書が文言を決めている所は設計書のまま）：
#       札      … 「/run/taskmanagement-deploy.lock」と「rm 」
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

LOCK=/run/taskmanagement-deploy.lock
# 記録の中から札の場所を探すときの形（. を文字の . として探す）
LOCK_RE='/run/taskmanagement-deploy\.lock'
DONE=/var/lib/taskmanagement-deploy/done
GOOD=/var/lib/taskmanagement-deploy/default.conf.good
USERDATA_MARK=/etc/taskmanagement-practice-userdata-running
USERDATA_RC=/etc/taskmanagement-practice-userdata-rc
# 12 段の確かめ（T-86）で、systemctl の restart だけを何もしない形にする仕掛け
SYSTEMCTL_REAL=/usr/local/lib/practice-systemctl.real
SYSTEMCTL_NOOP=/usr/local/lib/practice-systemctl-noop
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
# 最後に流した手順書が、最初に失敗した段（TASK の名前）に、正規表現が合う
failed_at() {
  local t
  t=$(awk '/^TASK \[/ { t = $0 } /^fatal:/ { print t; exit }' "$PB_OUT")
  if grep -Eq -- "$2" <<<"$t"; then pass "$1"; else fail "$1（最初に失敗した段：[${t:-なし}]）"; fi
}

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
# 1 つ前の版を残す決まり（決めたこと 23）で、相手にあるはずの中身：前の版の上に今の版を重ねたもの（同じ名前は今の版）
tree_union() {
  local u
  u=$(mktemp -d "$WORK/union.XXXXXX")
  cp -r "$1/." "$u/"
  cp -r "$2/." "$u/"
  tree_local "$u"
  rm -rf "$u"
}
dirty() { S3_VALID=0; }
# 箱の systemd が動いているか（running か degraded）。
# 立てた直後の「starting」（起動の途中）は失敗ではないので、終わるまで最大 120 秒待ってから見る（--wait）
box_systemd_ok() {
  local s
  s=$(rsh 'timeout 120 systemctl is-system-running --wait 2>&1' | tr -d '\r\n')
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
         /etc/systemd/system/taskmanagement.service /etc/nginx/conf.d/default.conf \
         /var/lib/taskmanagement-deploy/default.conf.good; do
  if [ -e "$f" ]; then stat -c "%n %a %U:%G %Y" "$f"; sha256sum "$f" | cut -d" " -f1; else echo "$f -"; fi
done
# 手順書の一時ファイル（札の書きかけ・Nginx の確かめの写し）が残っていないか
echo "leftovers: $(ls -d /run/taskmanagement-deploy.lock.* /tmp/taskmanagement-nginx-check.* 2>/dev/null | wc -l)"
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
rm -f /run/taskmanagement-deploy.lock /etc/taskmanagement-practice-userdata-running /etc/taskmanagement-practice-fake-aws-fail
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

# 入口の台本を通さずに、ansible-playbook で手順書を直接流す（決めた流し方の外を、手順書の側でも止めるかを見る。T-108）
#   引数は入口の台本と同じ形（在庫表・鍵・設定ファイル）にして、ちがいは「台本の確かめがない」ことだけにする
run_pb_direct() {
  PB_N=$((PB_N + 1))
  PB_OUT=$WORK/pb-$PB_N.log
  pb_base
  # PB_BASE の先頭 3 つ（practice --key 鍵）は入口の台本だけが受け取るので外す
  local rest=("${PB_BASE[@]:3}") start=$SECONDS
  (
    cd "$REPO" || exit 99
    env ANSIBLE_CONFIG="$ANS_DIR/ansible.cfg" ANSIBLE_NOCOLOR=1 ANSIBLE_FORCE_COLOR=0 \
      ansible-playbook -i "$ANS_DIR/inventory/practice.yml" --private-key "${PB_KEY:-$KEY}" "$ANS_DIR/deploy.yml" "${rest[@]}" "$@"
  ) >"$PB_OUT" 2>&1 </dev/null
  PB_RC=$?
  PB_SECS=$((SECONDS - start))
  PB_NOVALUES=0
  PB_NOADDR=0
  PB_KEY=""
}

# 箱の中で、どの道にも {"status":"UP"} と返す偽のサーバーを動かす／止める（T-86・T-111）
#   fake_up_start 番号 [待つ住所（既定 127.0.0.1）]
fake_up_start() {
  local py
  py=$(printf '%s\n' \
    'import sys, http.server' \
    'class H(http.server.BaseHTTPRequestHandler):' \
    '    def do_GET(self):' \
    '        b = b"{\"status\":\"UP\"}"' \
    '        self.send_response(200)' \
    '        self.send_header("Content-Type", "application/json")' \
    '        self.send_header("Content-Length", str(len(b)))' \
    '        self.end_headers()' \
    '        self.wfile.write(b)' \
    '    def log_message(self, *a):' \
    '        pass' \
    'http.server.HTTPServer((sys.argv[2], int(sys.argv[1])), H).serve_forever()' | base64 -w0)
  rsh "echo '$py' | base64 -d > /usr/local/lib/practice-fake-up.py
setsid nohup python3 /usr/local/lib/practice-fake-up.py $1 ${2:-127.0.0.1} >/dev/null 2>&1 </dev/null &
echo \$! > /run/practice-fake-$1.pid" >/dev/null 2>&1
  wait_remote "ss -Hltn 'sport = :$1' | grep -q ." 20
}
fake_up_stop() { rsh "[ -f /run/practice-fake-$1.pid ] && kill \$(cat /run/practice-fake-$1.pid); rm -f /run/practice-fake-$1.pid; true" >/dev/null 2>&1; }

# systemctl の「restart」だけを、何もせずに成功と答える形にする／戻す（起こし直しが抜けた作りの代わり。T-86）
#   本物の systemctl を写して、上から写した台本をかぶせる（mount --bind）。restart 以外は本物にそのまま渡す
noop_restart_on() {
  local w
  w=$(printf '#!/bin/bash\n# T-86：restart だけ何もしない（ほかは本物へ）\nif [ "${1:-}" = restart ]; then exit 0; fi\nexec %s "$@"\n' "$SYSTEMCTL_REAL" | base64 -w0)
  rsh "cp /usr/bin/systemctl $SYSTEMCTL_REAL && echo '$w' | base64 -d > $SYSTEMCTL_NOOP && chmod 755 $SYSTEMCTL_NOOP && mount --bind $SYSTEMCTL_NOOP /usr/bin/systemctl" >/dev/null 2>&1
}
noop_restart_off() { rsh "umount /usr/bin/systemctl 2>/dev/null; rm -f $SYSTEMCTL_NOOP $SYSTEMCTL_REAL; true" >/dev/null 2>&1; }

# /run をいっぱいにする／戻す（札の中身を書けない場面。T-113）
#   /run の大きさを「いま使っている分＋64KB」に小さくしてから埋める（箱のメモリを大きく使わないため）。戻すときは元の大きさに
#   ・箱の /run は既定の大きさ（メモリの半分）で、findmnt の設定には size が出ない。元の大きさは df の大きさ（バイト）で控える
#     （size=0 は「制限なし」で、systemd が「空きが 0」とみなして daemon-reload を断る。いちど制限なしにすると、
#       制限ありに戻せず、箱を作り直すしかなくなる。12-19 にこれで箱をこわしたので、0 は決して使わない）
#   ・1 回埋めるだけだと、ssh のつなぎ終わりに systemd がその回の記録（/run/systemd/sessions など）を消して空きができ、
#     手順書の札が書けてしまう（12-19 に見つけた）。そこで、空いたらすぐ埋め直す係を systemd-run で動かし続ける
#   ・埋めたあと、空きが 4KB 未満かを確かめる。埋まっていなければ 1 を返す（テストの前準備の失敗として出す）
run_full_on() {
  rsh 'set -u
size=$(df -B1 --output=size /run | tail -1 | tr -d " ")
[ "$size" -gt 0 ] || exit 1
printf "size=%s\n" "$size" > /etc/practice-run-size
used=$(df -B1 --output=used /run | tail -1 | tr -d " ")
mount -o remount,size=$(( used + 65536 )) /run || exit 1
systemd-run --quiet --unit=practice-run-fill /bin/bash -c "while :; do cat /dev/zero >> /run/practice-fill 2>/dev/null; sleep 0.05; done" || exit 1
sleep 2
avail=$(df -B1 --output=avail /run | tail -1 | tr -d " ")
[ "$avail" -lt 4096 ]' >/dev/null 2>&1
}
run_full_off() {
  rsh 'systemctl stop practice-run-fill 2>/dev/null
rm -f /run/practice-fill
s=$(cat /etc/practice-run-size 2>/dev/null)
[ -n "$s" ] && mount -o remount,"$s" /run
rm -f /etc/practice-run-size
true' >/dev/null 2>&1
}

# 置き場のフォルダーをリンクに作りかえる／戻す（T-109）。中身は「名前.practice-real」に移し、元の名前はそこを指すリンクにする
link_dir_on() { rsh "mv '$1' '$1.practice-real' && ln -s '$1.practice-real' '$1'" >/dev/null 2>&1; }
link_dir_off() { rsh "if [ -L '$1' ] && [ -d '$1.practice-real' ]; then rm -f '$1' && mv '$1.practice-real' '$1'; fi; true" >/dev/null 2>&1; }
LINK_DIRS=(/opt/taskmanagement /etc/taskmanagement /var/lib/taskmanagement-deploy /usr/share/nginx/html /etc/nginx/conf.d)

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
  # 画面のファイル C（1 つ前の版を残す決まりで、2 つ前の A が消えることを確かめる。T-78）
  mkdir -p "$WORK/distC/assets"
  echo '<html><body>practice dist C</body></html>' >"$WORK/distC/index.html"
  echo 'c' >"$WORK/distC/assets/c.js"
  # ひな形・unit・start.sh（CRLF の取りこみ違いを避けるため、ここでは LF にそろえて渡す。LF の確かめは T-99）
  tr -d '\r' <"$REPO/nginx/default.conf.template" >"$WORK/nginx/default.conf.template"
  tr -d '\r' <"$REPO/deploy/taskmanagement.service" >"$WORK/deploy/taskmanagement.service"
  tr -d '\r' <"$REPO/deploy/start.sh" >"$WORK/deploy/start.sh"
  # ひな形 v2（目印の場所を足す。起こし直されたかを curl で見分ける）、ひな形 bad（文法まちがい）
  sed 's|^    index index.html;$|&\n    location = /practice-marker { return 200 "v2"; }|' \
    "$WORK/nginx/default.conf.template" >"$WORK/nginx/v2.template"
  sed 's|^    index index.html;$|&\n    practice_invalid_directive on;|' \
    "$WORK/nginx/default.conf.template" >"$WORK/nginx/bad.template"
  # unit v2（環境変数の印を足す。daemon-reload・再起動されたかを見分ける）
  sed 's|^StateDirectory=taskmanagement$|&\nEnvironment=PRACTICE_MARK=v2|' \
    "$WORK/deploy/taskmanagement.service" >"$WORK/deploy/v2.service"
  # ひな形 8081（文法は正しいが、8081 番がふさがっていると Nginx が起きられない。T-111）
  sed 's|^    listen 80;$|    listen 8081;|' "$WORK/nginx/default.conf.template" >"$WORK/nginx/port8081.template"
  # 台本が前提にしているひな形の形（これが崩れると v2・bad・8081 の細工が効かない）
  grep -q 'practice-marker' "$WORK/nginx/v2.template" || { echo "ひな形に index index.html; の行がない（細工できない）" >&2; return 1; }
  grep -q 'listen 8081;' "$WORK/nginx/port8081.template" || { echo "ひな形に listen 80; の行がない（細工できない）" >&2; return 1; }
  grep -q 'PRACTICE_MARK' "$WORK/deploy/v2.service" || { echo "unit に StateDirectory= の行がない（細工できない）" >&2; return 1; }
  JAVA_BIN=$(rsh 'command -v java' 2>/dev/null)
  NGINX_BIN=$(rsh 'command -v nginx' 2>/dev/null)
  return 0
}

# 台本が箱に仕掛けたものを必ず元に戻す
cleanup() {
  trap - EXIT INT TERM
  kill_bg
  for p in "$JAVA_BIN" "$NGINX_BIN" "$PRACTICE_MARK" /usr/bin/python3 /usr/bin/flock; do
    [ -n "$p" ] && unhide "$p"
  done
  local d
  for d in "${LINK_DIRS[@]}"; do link_dir_off "$d"; done
  noop_restart_off
  run_full_off
  fake_up_stop 8080
  fake_up_stop 8081
  rsh "umount /mnt/diskcheck 2>/dev/null; mountpoint -q /usr/share/nginx/html && umount /usr/share/nginx/html; rm -rf /root/practice-html-save
systemctl stop practice-hold-nginx-check practice-hold-nginx-lock 2>/dev/null; rm -rf /tmp/taskmanagement-nginx-check.practice* /root/practice-link-target
rm -f $USERDATA_MARK $USERDATA_RC $FAKE_FAIL /etc/nginx/conf.d/zz-practice-broken.conf
systemctl enable nginx >/dev/null 2>&1; true" >/dev/null 2>&1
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
  eq "確かめ済みの Nginx の設定は 644 root:root" "644 root:root" "$(rsh "stat -c '%a %U:%G' $GOOD")"
  eq "確かめ済みの Nginx の設定は、いまの default.conf と同じ" "$(rsha /etc/nginx/conf.d/default.conf)" "$(rsha $GOOD)"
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
  eq "Nginx も起こし直さない（働き手が同じ）" "$w0" "$(nginx_workers)"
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
  out_has "札がある：札の場所が出る" "$LOCK_RE"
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
    out_has "2 本目：札の場所が出る" "$LOCK_RE"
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
  out_has "札の場所が出る" "$LOCK_RE"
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

# T-34 相手の Python が対応の範囲の外・ないと、最初で（Python を使わずに）止まる
t_34() {
  to_s3 || return
  expect_stop "Python が範囲の外（python_supported_min を 3.99 にして代わりにする）" 'Python' -e python_supported_min=3.99
  # Python がない（ansible.cfg が指す /usr/bin/python3 を見えなくする）。0 段は Python を使わずに版を聞くので、理由を出して止まる
  local before after
  before=$(snap)
  hide /usr/bin/python3
  run_pb
  unhide /usr/bin/python3
  after=$(snap)
  check "Python がない：終わりの数字が 0 以外" test "$PB_RC" != 0
  out_has "Python がない：理由に Python が動かないと出る" 'Python.*動きません'
  eq "Python がない：何も変えていない" "$before" "$after"
  assert_lock_gone "Python がない（0 段で止まる＝札を取っていない）"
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
  # 失敗の回（12 段で止まる）：アプリの記録（DB の住所・金庫の場所が入る）を手順書の記録に出さない（I4）
  #   偽の金庫が失敗を返すと、start.sh の aws が金庫の場所をふくむエラーを、アプリの記録に出す
  rsh "touch $FAKE_FAIL" >/dev/null
  run_pb -v -e "src_jar_dir=$WORK/jarB" -e health_wait_seconds=20
  rsh "rm -f $FAKE_FAIL" >/dev/null
  check "失敗の回（-v）：止まった（終わりの数字が 0 以外）" test "$PB_RC" != 0
  check "失敗の回：アプリの記録には金庫の場所が出ている（試験が効いている）" rsh "journalctl -u taskmanagement -n 200 --no-pager | grep -q 'rds!db-practice'"
  out_lacks "失敗の回（-v）：住所・金庫の場所・アカウント番号が記録に出ない" "$pat|123456789012"
  out_has "失敗の回：見る命令（journalctl）を案内する" 'journalctl -u taskmanagement'
  clear_lock
  # 資格の確かめの失敗：aws のエラーの文（アカウント番号が入ることがある）を記録に出さない（I4）
  #   命令の文そのものに番号が入らないよう、sh の中で "" をはさんでつなげて 123456789012 を作る
  local cc
  cc=$(printf '{"credential_check_cmd":"sh -c %secho arn:aws:iam::1234\\"\\"5678\\"\\"9012:user/practice >&2; exit 1%s"}' "'" "'")
  run_pb -v -e "$cc"
  check "資格の失敗（-v）：止まった" test "$PB_RC" != 0
  out_has "資格の失敗：資格の理由が出る" '資格'
  out_lacks "資格の失敗（-v）：アカウント番号が記録に出ない" '123456789012'
  assert_lock_gone "資格の失敗（0 段で止まる）"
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
  check "Nginx も起こし直した（4 段目の決まり。働き手が変わった）" test "$(nginx_workers)" != "$w0"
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
  eq "中身が「A の上に B」とそろった（手で置いた途中の形ではなく、1 つ前の A が残る形）" \
    "$(tree_union "$WORK/distA" "$WORK/distB")" "$(tree_remote /usr/share/nginx/html)"
  eq "ディレクトリは全部 755（外れ 0 件）" "" "$(rsh 'find /usr/share/nginx/html -type d ! -perm 755')"
  eq "ファイルは全部 644（外れ 0 件）" "" "$(rsh 'find /usr/share/nginx/html -type f ! -perm 644')"
  # 置く順番（置く → 最後に index.html → 古いものを消す）：A だけの形に戻したあと、B の index.html を置く所で止める。
  #   読めない材料は 3 段で止まるので、相手の置き場を小さな tmpfs（メモリの上の小さなディスク）にして、
  #   小さな b.js は入り、大きな index.html は入らない（いっぱい）形で、「9 最後に index.html を置く」で止める
  reset_s1
  run_pb
  [ "$PB_RC" = 0 ] || { fail "前準備（A だけに戻す）に失敗"; return; }
  rm -rf "$WORK/distB-big"
  cp -r "$WORK/distB" "$WORK/distB-big"
  { echo '<html><body>practice dist B</body></html>'; head -c 262144 /dev/zero | tr '\0' ' '; } >"$WORK/distB-big/index.html"
  if ! rsh 'set -e
h=/usr/share/nginx/html
mkdir -p /root/practice-html-save && cp -a "$h/." /root/practice-html-save/
used=$(du -sk "$h" | cut -f1)
mount -t tmpfs -o size=$(( used + 64 ))k,mode=755 practice-html "$h"
cp -a /root/practice-html-save/. "$h/"' >/dev/null 2>&1; then
    fail "前準備（html を小さな tmpfs にする）に失敗"
    rsh 'umount /usr/share/nginx/html 2>/dev/null; rm -rf /root/practice-html-save' >/dev/null 2>&1
    return
  fi
  run_pb -e "src_dist_dir=$WORK/distB-big"
  check "index.html を置く所で止まった（終わりの数字が 0 以外）" test "$PB_RC" != 0
  failed_at "止まったのは 9 段の index.html を置く所" '9 最後に index\.html を置く'
  eq "止まったとき：index.html は古い A のまま" "$(lsha "$WORK/distA/index.html")" "$(rsha /usr/share/nginx/html/index.html)"
  check "止まったとき：古い A のファイルが全部残っている（古い画面がそのまま動く）" rsh \
    '[ -f /usr/share/nginx/html/assets/a.js ] && [ -f /usr/share/nginx/html/assets/old.txt ] && [ -f /usr/share/nginx/html/sub/deep/x.txt ]'
  check "止まったとき：新しい B のファイルはもう置いてある" rsh '[ -f /usr/share/nginx/html/assets/b.js ]'
  check "止まったとき：古い画面を返し続けている" rsh "curl -fs http://127.0.0.1/ | grep -q 'dist A'"
  # 次の回：置き場を広げて（中身はそのまま）流すと、B の上で仕上がる
  clear_lock
  rsh 'mount -o remount,size=4m /usr/share/nginx/html' >/dev/null 2>&1
  run_pb -e "src_dist_dir=$WORK/distB-big"
  eq "次の回：終わりの数字" 0 "$PB_RC"
  eq "次の回：中身が「A の上に B」とそろった" "$(tree_union "$WORK/distA" "$WORK/distB-big")" "$(tree_remote /usr/share/nginx/html)"
  # 片づけ：tmpfs を外す（下にある元の html が出てくる。この形は S3 ではないので、次の試験は作り直す）
  rsh 'umount /usr/share/nginx/html; rm -rf /root/practice-html-save' >/dev/null 2>&1
  dirty
}

# T-64 S4d（Nginx の設定だけ置いて止めた）のあと流すと、起こし直して新しい設定で返事をする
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
  eq "起こし直されて新しい設定で返事をする" v2 "$(rsh 'curl -s http://127.0.0.1/practice-marker')"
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
  out_has "札がある：札の場所が出る" "$LOCK_RE"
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

# T-78 新しい dist で入れかわり、アプリは再起動しない。1 つ前の版のファイルは次の版まで残り、2 つ前の版は消える（決めたこと 23）
t_78() {
  to_s3 || return
  dirty
  local s0 w0
  s0=$(app_start)
  w0=$(nginx_workers)
  # A → B：B がそろい、1 つ前の A のファイル（古い画面が読むかもしれない）は残る
  run_pb -e "src_dist_dir=$WORK/distB"
  eq "A→B：終わりの数字" 0 "$PB_RC"
  eq "A→B：中身が「A の上に B」とそろった（1 つ前の A は残る）" "$(tree_union "$WORK/distA" "$WORK/distB")" "$(tree_remote /usr/share/nginx/html)"
  check "A→B：1 つ前の版のファイル（assets/old.txt）は残る" rsh '[ -f /usr/share/nginx/html/assets/old.txt ]'
  eq "A→B：アプリは再起動しない" "$s0" "$(app_start)"
  eq "A→B：Nginx も起こし直さない（読み直し不要）" "$w0" "$(nginx_workers)"
  check "A→B：新しい画面を返す" rsh "curl -fs http://127.0.0.1/ | grep -q 'dist B'"
  # B → B（同じ dist の 2 回目）：何も消さず、changed=0
  run_pb -e "src_dist_dir=$WORK/distB"
  eq "B→B：終わりの数字" 0 "$PB_RC"
  eq "B→B：changed=0" 0 "$(recap changed)"
  eq "B→B：中身は変わらない（A はまだ残る）" "$(tree_union "$WORK/distA" "$WORK/distB")" "$(tree_remote /usr/share/nginx/html)"
  # B → C：2 つ前の A は消え、1 つ前の B は残る
  run_pb -e "src_dist_dir=$WORK/distC"
  eq "B→C：終わりの数字" 0 "$PB_RC"
  eq "B→C：中身が「B の上に C」とそろった（2 つ前の A は消えた）" "$(tree_union "$WORK/distB" "$WORK/distC")" "$(tree_remote /usr/share/nginx/html)"
  check "B→C：2 つ前の版のファイル（assets/old.txt・sub）は消えた" rsh '[ ! -e /usr/share/nginx/html/assets/old.txt ] && [ ! -e /usr/share/nginx/html/sub ]'
  eq "B→C：ディレクトリは全部 755（外れ 0 件）" "" "$(rsh 'find /usr/share/nginx/html -type d ! -perm 755')"
  eq "B→C：ファイルは全部 644（外れ 0 件）" "" "$(rsh 'find /usr/share/nginx/html -type f ! -perm 644')"
  check "B→C：新しい画面を返す" rsh "curl -fs http://127.0.0.1/ | grep -q 'dist C'"
}

# T-79 html に手で足したファイルが消える
t_79() {
  to_s3 || return
  dirty
  rsh 'echo x > /usr/share/nginx/html/extra.txt; mkdir -p /usr/share/nginx/html/hand; echo y > /usr/share/nginx/html/hand/y.txt' >/dev/null
  # 中のリンク（html の外を指す）と、種類のちがうもの 2 つの向き
  #   （dist ではフォルダーの sub が、ファイルになっている／dist ではファイルの assets/a.js が、フォルダーになっている）
  local outside_sum
  rsh 'mkdir -p /root/practice-outside && echo keep > /root/practice-outside/keep.txt
ln -s /root/practice-outside /usr/share/nginx/html/linkdir
ln -s /root/practice-outside/keep.txt /usr/share/nginx/html/assets/link.js
rm -rf /usr/share/nginx/html/sub && echo file > /usr/share/nginx/html/sub
rm -f /usr/share/nginx/html/assets/a.js && mkdir -p /usr/share/nginx/html/assets/a.js && echo z > /usr/share/nginx/html/assets/a.js/z.txt' >/dev/null
  outside_sum=$(rsha /root/practice-outside/keep.txt)
  run_pb
  eq "終わりの数字" 0 "$PB_RC"
  check "changed が 1 以上" test "$(recap changed)" -ge 1
  check "手で足したファイル・ディレクトリが消えた" rsh '[ ! -e /usr/share/nginx/html/extra.txt ] && [ ! -e /usr/share/nginx/html/hand ]'
  check "中のリンクが消えた（リンクそのものだけ）" rsh '[ ! -L /usr/share/nginx/html/linkdir ] && [ ! -L /usr/share/nginx/html/assets/link.js ]'
  eq "リンクの先（html の外）は消えず、書きかわってもいない" "$outside_sum" "$(rsha /root/practice-outside/keep.txt)"
  check "種類のちがうもの（ファイルの sub）が、フォルダーに置き直された" rsh '[ -d /usr/share/nginx/html/sub ] && [ -f /usr/share/nginx/html/sub/deep/x.txt ]'
  check "種類のちがうもの（フォルダーの assets/a.js）が、ファイルに置き直された" rsh '[ -f /usr/share/nginx/html/assets/a.js ] && [ ! -L /usr/share/nginx/html/assets/a.js ]'
  eq "中身が dist A とそろった" "$(tree_local "$WORK/distA")" "$(tree_remote /usr/share/nginx/html)"
  rsh 'rm -rf /root/practice-outside' >/dev/null
}

# T-80 ひな形に文法まちがいを入れると、本番に置く前（3 段の写し）で見つけて、何も変えずに止まる。
#      ほかの設定ファイルの誤りは、ひな形の誤りと分けて出す。Nginx は前の設定のまま返事をする
t_80() {
  to_s3 || return
  local before w0
  before=$(snap)
  w0=$(nginx_workers)
  run_pb -e "src_nginx_template=$WORK/nginx/bad.template"
  check "ひな形の誤り：終わりの数字が 0 以外" test "$PB_RC" != 0
  out_has "ひな形の誤り：ひな形に誤りと出る" 'ひな形.*誤り'
  out_has "ひな形の誤り：nginx -t の答え（誤りの行）が出る" 'practice_invalid_directive'
  failed_at "ひな形の誤り：3 段（写しで確かめる所）で止まった" '3 新しい Nginx の設定が通らなければ止まる'
  eq "ひな形の誤り：何も変えていない（印・確かめ済みの設定・一時ファイルもふくむ）" "$before" "$(snap)"
  assert_lock_gone "ひな形の誤り（3 段で止まる）"
  eq "ひな形の誤り：Nginx は前の設定のまま返事をする（/ が 200）" 200 "$(rsh "curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1/")"
  eq "ひな形の誤り：Nginx は起こし直されていない" "$w0" "$(nginx_workers)"
  # ほかの設定ファイルの誤り（手で置いた conf.d の別のファイル）：ひな形ではない、と分けて出す
  rsh "echo 'practice_broken_directive on;' > /etc/nginx/conf.d/zz-practice-broken.conf" >/dev/null
  before=$(snap)
  run_pb
  check "ほかのファイルの誤り：終わりの数字が 0 以外" test "$PB_RC" != 0
  out_has "ほかのファイルの誤り：ひな形ではないと出る" 'ひな形ではなく'
  out_has "ほかのファイルの誤り：誤りのファイルの本当の場所が出る" '/etc/nginx/conf\.d/zz-practice-broken\.conf'
  eq "ほかのファイルの誤り：何も変えていない" "$before" "$(snap)"
  assert_lock_gone "ほかのファイルの誤り（3 段で止まる）"
  rsh 'rm -f /etc/nginx/conf.d/zz-practice-broken.conf' >/dev/null
  check "片づけたあと nginx -t が通る" rsh 'nginx -t >/dev/null 2>&1'
}

# T-81 ひな形を直すと Nginx を起こし直す
t_81() {
  to_s3 || return
  dirty
  local s0 w0
  s0=$(app_start)
  w0=$(nginx_workers)
  run_pb -e "src_nginx_template=$WORK/nginx/v2.template"
  eq "終わりの数字" 0 "$PB_RC"
  check "changed が 1 以上" test "$(recap changed)" -ge 1
  check "Nginx が起こし直された（働き手が変わった）" test "$(nginx_workers)" != "$w0"
  eq "新しい設定で返事をする" v2 "$(rsh 'curl -s http://127.0.0.1/practice-marker')"
  eq "アプリは再起動しない（Nginx だけ）" "$s0" "$(app_start)"
}

# T-82 default.conf を手で書きかえると戻して Nginx を起こし直す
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
  check "Nginx が起こし直された" test "$(nginx_workers)" != "$w0"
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
  eq "Nginx には触らない（働き手が同じ）" "$w0" "$(nginx_workers)"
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
  out_has "アプリの状態（決めた項目）が出る" 'taskmanagement：ActiveState='
  out_has "Nginx の状態（決めた項目）が出る" 'nginx：ActiveState='
  check "待ちの上限（30 秒）をこえるまで待った" test "$PB_SECS" -ge 30
  # 12 段目は 4 段目より後なので、札は残る（4 章）
  check "12 段目で止まったので札が残る" rsh "[ -s $LOCK ]"
  clear_lock
}

# T-86 古いアプリ・古い設定のまま「成功」にしない（12 段の②③）。時計は使わない
#   (a) ほかのプロセスが 8080 番を持っていて、それが UP を返す → 持ち主がアプリ本人でないので止まる
#   (b) 起こし直しが抜けた（restart が何もしない形にする）→ 起動の番号が変わらないので止まる（アプリと Nginx）
t_86() {
  to_s3 || return
  dirty
  # (a) アプリを止め、偽のサーバーに 8080 番を持たせる。手順書がアプリを起こしても、8080 番を取れずに起き直しをくり返す
  rsh 'systemctl stop taskmanagement' >/dev/null
  fake_up_start 8080 || { fail "(a) 偽のサーバーが 8080 番で待たない"; return; }
  check "(a) 前提：Nginx 経由の /api/health は、偽のサーバーから UP が返る" health_up
  run_pb -e health_wait_seconds=30
  fake_up_stop 8080
  check "(a) 終わりの数字が 0 以外" test "$PB_RC" != 0
  out_has "(a) 8080 番の持ち主がアプリでないと出る" '8080 番で返事をしているのは、このアプリ'
  clear_lock
  rsh 'systemctl restart taskmanagement' >/dev/null
  wait_health 120
  # (b) restart だけ何もしない形にして、アプリ（新しい jar）と Nginx（新しいひな形）を起こし直すはずの回を流す
  run_pb
  [ "$PB_RC" = 0 ] || { fail "(b) 前準備（ふつうに流す）に失敗"; return; }
  noop_restart_on
  run_pb -e "src_jar_dir=$WORK/jarB"
  check "(b) アプリ：終わりの数字が 0 以外" test "$PB_RC" != 0
  out_has "(b) アプリ：起こし直されていないと出る" 'アプリが起こし直されていません'
  # Nginx だけ起こし直すはずの回（jar は A のまま・印あり）を作る：restart を戻してふつうに流し、もう一度何もしない形にする
  noop_restart_off
  clear_lock
  run_pb
  [ "$PB_RC" = 0 ] || { fail "(b) 前準備（A に戻す）に失敗"; return; }
  noop_restart_on
  run_pb -e "src_nginx_template=$WORK/nginx/v2.template"
  noop_restart_off
  check "(b) Nginx：終わりの数字が 0 以外" test "$PB_RC" != 0
  out_has "(b) Nginx：起こし直されていないと出る" 'Nginx が起こし直されていません'
  clear_lock
}

# T-87 待ちの上限ちょうどで止まる。12 段の命令にかかった時間（-v の記録の delta）が、上限以上・上限＋1 秒未満
t_87() {
  to_s3 || return
  dirty
  local d
  rsh "touch $FAKE_FAIL; systemctl restart taskmanagement" >/dev/null 2>&1
  run_pb -v -e health_wait_seconds=20
  rsh "rm -f $FAKE_FAIL" >/dev/null
  check "上限 20 秒：止まった（終わりの数字が 0 以外）" test "$PB_RC" != 0
  # 12 段の TASK の行のあとに出る、最初の "delta": "0:00:20.012345" を秒にする
  d=$(awk '/^TASK \[12 health が UP になるのを待ち/ { f = 1 } f && match($0, /"delta": "[0-9:.]+"/) {
        split(substr($0, RSTART + 10, RLENGTH - 11), a, ":"); print a[1] * 3600 + a[2] * 60 + a[3]; exit }' "$PB_OUT")
  check "12 段の待ちが 20 秒以上・21 秒未満（ちょうどで打ち切る。実際=${d:-なし}秒）" \
    awk -v d="${d:-0}" 'BEGIN { exit !(d >= 20 && d < 21) }'
  clear_lock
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
  # CI と同じ対象（deploy.yml と練習用の在庫表）。WSL では ansible/ が「だれでも書ける場所」なので、設定は ANSIBLE_CONFIG で指す
  # （CI の ansible/ はそうではないので、そこにある ansible.cfg がそのまま読まれる＝同じ設定）
  (cd "$ANS_DIR" && env ANSIBLE_CONFIG="$ANS_DIR/ansible.cfg" ansible-lint deploy.yml inventory/practice.yml) >"$PB_OUT" 2>&1
  eq "ansible-lint の終わりの数字" 0 "$?"
  check "CI も同じ対象に ansible-lint をかけている（ci.yml）" grep -q 'ansible-lint" deploy.yml inventory/practice.yml' "$REPO/.github/workflows/ci.yml"
  # コメントの行に合わないよう、pip で入れる行そのものに合わせる。行の終わりは [[:space:]]* にする
  # （Windows で取り出した ci.yml は改行が CRLF のことがあり、WSL の grep では行末の \r が残るため）
  check "CI は依存の版を constraints で固定している（ci.yml の pip の行）" \
    grep -qE '^ *"\$RUNNER_TEMP/ansible-lint/bin/pip" install .*-c constraints-lint\.txt ansible-core ansible-lint[[:space:]]*$' "$REPO/.github/workflows/ci.yml"
  # 手元の ansible-lint・ansible-core の版が、CI と同じ（constraints の版）か
  local v want
  v=$(ansible-lint --version 2>/dev/null | head -1 | sed 's/\x1b\[[0-9;]*m//g')
  for want in "ansible-lint $(sed -nE 's/^ansible-lint==//p' "$ANS_DIR/constraints-lint.txt")" \
    "ansible-core:$(sed -nE 's/^ansible-core==//p' "$ANS_DIR/constraints-lint.txt")"; do
    check "手元の版が CI と同じ（$want）" grep -qF -- "$want" <<<"$v"
  done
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
    nginx/default.conf.template ansible/practice/fake-aws ansible/practice/fake-cloud-init ansible/practice/Dockerfile ansible/deploy.sh \
    ansible/.ansible-lint ansible/inventory/ec2.yml.example ansible/constraints-lint.txt; do
    v=$(git -C "$REPO" check-attr eol -- "$f" | awk '{print $NF}')
    eq "$f は eol=lf" lf "$v"
  done
  # 実際の改行：索引（i/）と作業ツリー（w/）が LF（まだ git に入れていない新しいファイルは i/ が空）
  out=$(git -C "$REPO" ls-files -c -o --exclude-standard --eol -- 'ansible/*.yml' 'ansible/*.cfg' 'ansible/inventory/*.yml' \
    'ansible/practice/*.yml' ansible/practice/fake-aws ansible/practice/fake-cloud-init ansible/practice/Dockerfile \
    nginx/default.conf.template ansible/deploy.sh ansible/.ansible-lint 'ansible/inventory/*.example' ansible/constraints-lint.txt)
  check "対象のファイルが 1 つ以上ある" test -n "$out"
  bad=$(echo "$out" | awk '($1 !~ /^i\/(lf|none)?$/) || ($2 !~ /^w\/(lf|none)$/) {print $NF}')
  eq "LF でないファイルが 0 件（i/lf・w/lf）" "" "$bad"
}

# T-100 ひな形に文法まちがいを入れると、--check（下見）でも 3 段の写しの確かめで見つけて止まる（相手は変えない）
t_100() {
  to_s3 || return
  local before after
  before=$(snap)
  run_pb --check -e "src_nginx_template=$WORK/nginx/bad.template"
  after=$(snap)
  check "--check でも文法まちがいで止まる（終わりの数字が 0 以外）" test "$PB_RC" != 0
  out_has "--check でも理由にひな形の誤りが出る" 'ひな形.*誤り'
  eq "相手を何も変えていない（一時ファイルも残っていない）" "$before" "$after"
  check "--check は札を作らない" lock_absent
  check "設計書に「文法まちがいは --check でも見える」と書いてある" grep -q '文法まちがいは `--check` でも 3 段で見つかる' "$DOC"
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
  local tampered s0 good0
  good0=$(rsha $GOOD)
  rsh "echo '# tampered' >> /etc/nginx/conf.d/default.conf" >/dev/null
  tampered=$(rsha /etc/nginx/conf.d/default.conf)
  s0=$(app_start)
  run_pb --tags restart
  eq "終わりの数字" 0 "$PB_RC"
  check "アプリは再起動した" test "$(app_start)" != "$s0"
  eq "default.conf は手で変えたまま（restart は戻すための手順ではない）" "$tampered" "$(rsha /etc/nginx/conf.d/default.conf)"
  eq "確かめ済みの設定は書きかえない（手で変えた設定を「確かめ済み」にしない）" "$good0" "$(rsha $GOOD)"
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

# 手順書の中の名前を、種類ごとに 1 行ずつ出す（play＝外から渡せる名前／fact・task＝中で作る値／reg＝結果とループの名前）
names_in_playbook() {
  awk '
    function ind(s) { match(s, /^ */); return RLENGTH }
    {
      i = ind($0)
      # 下の段（キーの並び）が終わったら、読むのをやめる
      if (mode != "" && $0 !~ /^ *$/ && $0 !~ /^ *#/ && i <= base) mode = ""
      if (mode != "" && i == base + 2 && match($0, /^ *[A-Za-z_][A-Za-z0-9_]*:/)) {
        k = substr($0, RSTART, RLENGTH); gsub(/[ :]/, "", k); print mode, k
      }
      if ($0 ~ /^ *ansible\.builtin\.set_fact: *$/) { mode = "fact"; base = i }
      else if ($0 ~ /^ *vars: *$/) { mode = (i == 2 ? "play" : "task"); base = i }
      if ($0 ~ /^ *(register|loop_var): *[A-Za-z_]/) {
        v = $0; sub(/^ *(register|loop_var): */, "", v); sub(/[ #].*/, "", v); print "reg", v
      }
    }' "$ANS_DIR/deploy.yml"
}

# T-107 名前の決まり：中で作る名前は全部 _tm_ で始まり、外から渡せる名前は設計書 3.8 の表だけ。
#       中の名前を -e で渡すと、0 段で何も変えずに止まる。ansible.cfg の Python と 0 段が確かめる Python が同じ
t_107() {
  local names bad play want py_cfg py_yml
  names=$(names_in_playbook)
  check "名前を読めた（中で作る値・結果がそれぞれ 1 つ以上）" test "$(grep -c '^fact ' <<<"$names")" -ge 1 -a "$(grep -c '^reg ' <<<"$names")" -ge 1
  bad=$(grep -E '^(fact|task|reg) ' <<<"$names" | awk '$2 !~ /^_tm_/ { print $2 }' | sort -u | tr '\n' ' ')
  eq "中で作る名前（set_fact・task の vars・register・loop_var）が全部 _tm_ で始まる（外れ）" "" "$bad"
  play=$(grep '^play ' <<<"$names" | awk '{ print $2 }' | sort | tr '\n' ' ')
  want=$(printf '%s\n' src_jar_dir src_dist_dir src_nginx_template src_unit src_start_sh health_wait_seconds \
    disk_check_path java_required_major nginx_required_version python_supported_min | sort | tr '\n' ' ')
  eq "手順書の vars は設計書 3.8 の表の名前だけ" "$want" "$play"
  py_cfg=$(sed -nE 's/^interpreter_python *= *//p' "$ANS_DIR/ansible.cfg")
  py_yml=$(sed -nE 's/^ *_tm_python: *//p' "$ANS_DIR/deploy.yml")
  eq "ansible.cfg の Python と、0 段が確かめる Python が同じ" "$py_cfg" "$py_yml"
  # 外から中の名前を渡す（key=value の形と JSON の形）
  to_s3 || return
  expect_stop "-e _tm_restart_only=false" '_tm_restart_only' -e _tm_restart_only=false
  expect_stop '-e {"_tm_checked": true}' '_tm_checked' -e '{"_tm_checked": true}'
  # 部品を動かす Python を -e で変えると、確かめた Python と使う Python が分かれるので、0 段の最初で断る
  #   （確かめた Python 3 と同じものを渡しても断る＝値ではなく「渡したこと」で決める）
  local py
  for py in /usr/bin/practice-no-python /usr/bin/python3; do
    expect_stop "-e ansible_python_interpreter=$py" "ansible_python_interpreter（${py//./\\.}）は渡せません" \
      -e "ansible_python_interpreter=$py"
    failed_at "-e ansible_python_interpreter=$py：0 段の最初で止まった" '0 ansible_python_interpreter が渡されていれば止まる'
  done
  # 調整値の形（設計書 3.8 の表）。形がちがえば 0 段で、何も変えずに止まる
  local spec
  for spec in "health_wait_seconds=0" "health_wait_seconds=abc" "health_wait_seconds=-5" "java_required_major=21.0" \
    "python_supported_min=x" "python_supported_min=3" "nginx_required_version=1.30;x" "nginx_required_version=1.30.0" \
    "disk_check_path=opt" "java_required_major=0" "java_required_major=000"; do
    expect_stop "-e $spec" "値の形がちがいます（${spec%%=*}" -e "$spec"
  done
  # 途中・終わりの改行（正規表現の $ は終わりの改行の前にも合うので、手順書は \Z で比べる）
  expect_stop "disk_check_path の途中に改行" '値の形がちがいます（disk_check_path' -e "$(jv disk_check_path '/op\nt')"
  expect_stop "db_host の終わりに改行" 'db_host の形がちがいます' -e "$(jv db_host 'practice-db:5432\n')"
  expect_stop "src_dist_dir が空" '値の形がちがいます（src_dist_dir' -e "$(jv src_dist_dir '')"
  expect_stop "前後に空白のある値" '前後に空白か改行のある値' -e "$(jv health_wait_seconds ' 120')"
  # 形が正しい値は通る（上限ちょうどの 5 けた・版の 3 つ組）
  run_pb -e health_wait_seconds=99999 -e python_supported_min=3.9.0
  eq "形が正しい値（99999・3.9.0）：終わりの数字" 0 "$PB_RC"
  out_lacks "形が正しい値（99999・3.9.0）：形がちがうとは出ない" '値の形がちがいます'
}

# T-108 引数の組み合わせ：決めた流し方（タグなし・--tags restart）の外は、入口の台本が断り、
#       入口を通さずに直接流しても、手順書が相手を変えずに止まる
t_108() {
  to_s3 || return
  local before args
  # (a) 入口の台本が断る（手順書は始まらない）
  for args in "--skip-tags deploy" "--start-at-task 6_jar" "--step" "--tags deploy,restart" "--tags deploy" "--tags=all" "--limit practice"; do
    before=$(snap)
    # shellcheck disable=SC2086
    # ↑ わざと：args は空白で区切って、別々の引数として渡す
    run_pb $args
    check "入口 $args：終わりの数字が 0 以外" test "$PB_RC" != 0
    out_lacks "入口 $args：手順書は始まっていない（PLAY が出ない）" 'PLAY \['
    out_has "入口 $args：使えないと出る" '使えません|restart だけ使えます'
    eq "入口 $args：何も変えていない" "$before" "$(snap)"
    check "入口 $args：札がない" lock_absent
  done
  # (b) 入口を通さずに直接流す
  #   --tags の組み合わせ：0 段（deploy と restart の両方の札がつく）が動き、止める
  for args in "--tags deploy,restart" "--tags deploy"; do
    before=$(snap)
    # shellcheck disable=SC2086
    run_pb_direct $args
    check "直接 $args：終わりの数字が 0 以外" test "$PB_RC" != 0
    out_has "直接 $args：決めた流し方でないと出る" '流し方は'
    eq "直接 $args：何も変えていない" "$before" "$(snap)"
    assert_lock_gone "直接 $args"
  done
  #   --skip-tags restart：0〜3 段も飛ぶ（restart の札がつく）。相手を変える 4 段の頭の確かめが止める
  before=$(snap)
  run_pb_direct --skip-tags restart
  check "直接 --skip-tags restart：終わりの数字が 0 以外" test "$PB_RC" != 0
  out_has "直接 --skip-tags restart：0〜3 段を通っていないと出る" '0〜3 段（札を取る・確かめ）を通っていません'
  eq "直接 --skip-tags restart：何も変えていない" "$before" "$(snap)"
  check "直接 --skip-tags restart：札がない（取っていない）" lock_absent
  #   --skip-tags deploy：全部の段に deploy の札がつくので、どの段も動かない（相手を変えない）
  run_pb_direct --skip-tags deploy
  eq "直接 --skip-tags deploy：何も変えていない（どの段も動かない）" "$before" "$(snap)"
  check "直接 --skip-tags deploy：札がない" lock_absent
  # (c) 直接 --start-at-task で 0〜3 段を飛ばす：段の頭から → 確かめが止める／段の途中から → 中の値がなく止まる
  before=$(snap)
  run_pb_direct --start-at-task '4 0〜3 段を通ったか'
  check "直接 --start-at-task（段の頭）：終わりの数字が 0 以外" test "$PB_RC" != 0
  out_has "直接 --start-at-task（段の頭）：0〜3 段を通っていないと出る" '0〜3 段（札を取る・確かめ）を通っていません'
  eq "直接 --start-at-task（段の頭）：何も変えていない" "$before" "$(snap)"
  check "直接 --start-at-task（段の頭）：札がない（取っていない）" lock_absent
  run_pb_direct --start-at-task '6 jar を置く（app.jar）' -e "src_jar_dir=$WORK/jarB"
  check "直接 --start-at-task（段の途中）：終わりの数字が 0 以外" test "$PB_RC" != 0
  # 名前の付け直しで「その task はない」と止まっても合格しないよう、その task から始まったことを確かめる
  out_lacks "直接 --start-at-task（段の途中）：task が見つからないで止まったのではない" 'No matching task|ERROR! .*start.at.task'
  # 段の途中を指すと、その段のまとまりごと飛ばされ（0 段の (d) と同じ）、次の段の頭の確かめで止まる
  failed_at "直接 --start-at-task（段の途中）：その段は飛ばされ、次の 7 段の頭の確かめで止まった" '7 0〜3 段を通ったか'
  eq "直接 --start-at-task（段の途中）：何も変えていない（jar も A のまま）" "$before" "$(snap)"
  check "直接 --start-at-task（段の途中）：札がない（取っていない）" lock_absent
  # (d) 0 段の途中から始め（名前の確かめを飛ばす）、--tags restart（4〜10 段が動かない）で「restart ではない」と -e でだます：
  #     --start-at-task で 0 段の途中を指すと、0 段のまとまりごと飛ばされ（ansible-core 2.20.1 で確かめた）、
  #     決まった値（札の場所など）がないので、1 段で札を作る前に止まる。印を消さず、何も変えない
  before=$(snap)
  run_pb_direct --tags restart --start-at-task '0 中で使う決まった値を作る' -e _tm_restart_only=false
  check "直接 0 段の途中から restart をだます：終わりの数字が 0 以外" test "$PB_RC" != 0
  failed_at "直接 0 段の途中から restart をだます：札を作る前に止まる" 'TASK \[1 '
  eq "直接 0 段の途中から restart をだます：印を消さず・何も変えていない" "$before" "$(snap)"
  check "直接 0 段の途中から restart をだます：札がない" lock_absent
  clear_lock
  # (e) Ansible が決める値（ansible_run_tags・ansible_skip_tags・ansible_check_mode）を -e で渡しても、決まりは外れない
  #     （0 段の確かめと 1・13 段の「下見か」は、この値が -e より強いことに頼っているので、その前提を確かめる）
  before=$(snap)
  run_pb_direct --tags deploy -e '{"ansible_run_tags": ["all"]}'
  check "(e) ansible_run_tags をだます：終わりの数字が 0 以外" test "$PB_RC" != 0
  out_has "(e) ansible_run_tags をだます：決めた流し方でないと出る" '流し方は'
  eq "(e) ansible_run_tags をだます：何も変えていない" "$before" "$(snap)"
  assert_lock_gone "(e) ansible_run_tags をだます"
  run_pb_direct --skip-tags restart -e '{"ansible_skip_tags": []}'
  check "(e) ansible_skip_tags をだます：終わりの数字が 0 以外" test "$PB_RC" != 0
  out_has "(e) ansible_skip_tags をだます：0〜3 段を通っていないと出る" '0〜3 段（札を取る・確かめ）を通っていません'
  eq "(e) ansible_skip_tags をだます：何も変えていない" "$before" "$(snap)"
  check "(e) ansible_skip_tags をだます：札がない" lock_absent
  # 下見のふりをして札を取らずに相手を変える、ができないこと：本当に流れ、札を取って外し、印を書いて終わる
  dirty
  run_pb -e ansible_check_mode=true -e "src_jar_dir=$WORK/jarB"
  eq "(e) ansible_check_mode をだます：ふつうの回として終わる" 0 "$PB_RC"
  eq "(e) ansible_check_mode をだます：本当に置いた（jar が B）" "$(lsha "$WORK/jarB/backend-1.0.1.jar")" "$(rsha /opt/taskmanagement/app.jar)"
  check "(e) ansible_check_mode をだます：仕上げ済みの印があり、札は外れている" rsh "[ -e $DONE ] && [ ! -e $LOCK ]"
}

# T-109 置き場のフォルダーが手でリンクにされていると、書く前に（3 段の前に）止まり、リンクの先を変えない
t_109() {
  to_s3 || return
  local d before
  before=$(snap)
  for d in "${LINK_DIRS[@]}"; do
    link_dir_on "$d"
    run_pb
    check "$d がリンク：終わりの数字が 0 以外" test "$PB_RC" != 0
    out_has "$d がリンク：フォルダーではないと出る" "${d//./\\.}.*フォルダーではありません"
    assert_lock_gone "$d がリンク"
    link_dir_off "$d"
    eq "$d がリンク：何も変えていない（戻したあと）" "$before" "$(snap)"
  done
  # --tags restart でも見る（印の置き場がリンク）
  link_dir_on /var/lib/taskmanagement-deploy
  run_pb --tags restart
  check "restart で印の置き場がリンク：終わりの数字が 0 以外" test "$PB_RC" != 0
  assert_lock_gone "restart で印の置き場がリンク"
  link_dir_off /var/lib/taskmanagement-deploy
  eq "restart で印の置き場がリンク：何も変えていない（戻したあと）" "$before" "$(snap)"
}

# T-110 user_data の終わりの数字では決めず、できあがったもので決める（②）。Nginx の自動起動も確かめる
t_110() {
  to_s3 || return
  local before
  # (a) 警告つきで終わった（2）が、全部そろっている → 知らせを出して進む
  rsh "echo 2 > $USERDATA_RC" >/dev/null
  run_pb
  eq "(a) 終わりの数字 2・全部そろっている：手順書は成功" 0 "$PB_RC"
  out_has "(a) 終わりの数字を知らせる" '終わりの数字は 2'
  eq "(a) changed=0" 0 "$(recap changed)"
  # (b) 失敗（1）で、Nginx の自動起動がない → 足りないものの名前で止まる
  rsh "echo 1 > $USERDATA_RC; systemctl disable nginx" >/dev/null 2>&1
  before=$(snap)
  run_pb
  check "(b) 終わりの数字 1・自動起動なし：止まる" test "$PB_RC" != 0
  out_has "(b) 自動起動になっていないと出る" '自動起動になっていません'
  out_has "(b) 終わりの数字も知らせる" '終わりの数字は 1'
  eq "(b) 何も変えていない" "$before" "$(snap)"
  assert_lock_gone "(b) 自動起動なし"
  # (c) 終わりの数字は 0 でも、自動起動がない → 止まる
  rsh "rm -f $USERDATA_RC" >/dev/null
  run_pb
  check "(c) 終わりの数字 0・自動起動なし：止まる" test "$PB_RC" != 0
  out_has "(c) 自動起動になっていないと出る" '自動起動になっていません'
  assert_lock_gone "(c) 自動起動なし"
  rsh 'systemctl enable nginx' >/dev/null 2>&1
}

# T-111 新しい設定で Nginx が起きない（文法は正しいが、8081 番がふさがっている）と、
#       前に確かめ済みの設定に戻して起こし直してから止まる。確かめ済みの設定がなければ、そのことを出す
t_111() {
  to_s3 || return
  dirty
  local conf0
  conf0=$(rsha /etc/nginx/conf.d/default.conf)
  fake_up_start 8081 0.0.0.0 || { fail "偽のサーバーが 8081 番で待たない"; return; }
  run_pb -e "src_nginx_template=$WORK/nginx/port8081.template"
  check "控えあり：終わりの数字が 0 以外" test "$PB_RC" != 0
  out_has "控えあり：戻して起こし直したと出る" '確かめ済みの設定に戻して起こし直しました'
  eq "控えあり：default.conf は確かめ済みの設定に戻った" "$conf0" "$(rsha /etc/nginx/conf.d/default.conf)"
  check "控えあり：Nginx は動いている" rsh 'systemctl is-active nginx >/dev/null'
  eq "控えあり：画面は前の設定で出ている（/ が 200）" 200 "$(rsh "curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1/")"
  check "控えあり：仕上げ済みの印がない（次の回は必ず起こし直す）・札が残る" rsh "[ ! -e $DONE ] && [ -s $LOCK ]"
  clear_lock
  # 確かめ済みの設定がない（まだ一度も仕上がっていない相手と同じ）
  rsh "rm -f $GOOD" >/dev/null
  run_pb -e "src_nginx_template=$WORK/nginx/port8081.template"
  check "控えなし：終わりの数字が 0 以外" test "$PB_RC" != 0
  out_has "控えなし：戻せないと出る" 'まだ確かめ済みの設定がないので、戻せません'
  out_has "控えなし：いまの Nginx の状態を出す" 'いまの Nginx の状態：'
  clear_lock
  # 控えに戻すこと自体が失敗する（控えの場所がフォルダーにされている）：元の理由と、戻せなかったことの両方を出す
  rsh "mkdir -p $GOOD && echo x > $GOOD/x" >/dev/null
  run_pb -e "src_nginx_template=$WORK/nginx/port8081.template"
  check "戻せない：終わりの数字が 0 以外" test "$PB_RC" != 0
  out_has "戻せない：元の理由（新しい設定で起きなかった）が出る" '新しい設定で Nginx が起きませんでした'
  out_has "戻せない：戻すことにも失敗したと出る" '確かめ済みの設定に戻すことにも失敗しました'
  # 状態は思いこみで書かず、実際に聞いた答えを出す（箱で聞いた答えと同じ語が出ているか）
  out_has "戻せない：いまの Nginx の状態を、聞いた答えで出す" "いまの Nginx の状態：$(rsh 'systemctl is-active nginx')"
  clear_lock
  rsh "rm -rf $GOOD" >/dev/null
  fake_up_stop 8081
  # 8081 番をあけて、ふつうの材料で流すと、元に戻って仕上がる
  run_pb
  eq "直したあと：終わりの数字" 0 "$PB_RC"
  eq "直したあと：default.conf が元に戻った" "$conf0" "$(rsha /etc/nginx/conf.d/default.conf)"
  eq "直したあと：確かめ済みの設定も書かれた" "$conf0" "$(rsha $GOOD)"
  check "直したあと：/api/health が UP" wait_health 60
}

# T-112 材料（ひな形・unit・start.sh）がない・ふつうのファイルでないと、何も変えずに止まる（3 段）
t_112() {
  to_s3 || return
  # 理由は「材料のファイルがありません」と、渡した場所の両方で確かめる（ほかの「ありません」で合格しないため）
  expect_stop "ひな形がない" '材料のファイルがありません.*no-such\.template' -e "src_nginx_template=$WORK/no-such.template"
  expect_stop "unit がない" '材料のファイルがありません.*no-such\.service' -e "src_unit=$WORK/no-such.service"
  expect_stop "start.sh がない" '材料のファイルがありません.*no-such\.sh' -e "src_start_sh=$WORK/no-such.sh"
  expect_stop "unit がフォルダー" "材料のファイルがありません.*${WORK//./\\.}/deploy" -e "src_unit=$WORK/deploy"
  # 読めない材料・dist の中のリンク（ある、だけでなく読めるかも 3 段で見る。4 段より後で止まらないため）
  rm -rf "$WORK/unread" && mkdir -p "$WORK/unread"
  cp "$WORK/deploy/start.sh" "$WORK/unread/start.sh" && chmod 000 "$WORK/unread/start.sh"
  expect_stop "start.sh が読めない" '読めないもの.*読めない：[^、]*unread/start\.sh' -e "src_start_sh=$WORK/unread/start.sh"
  failed_at "start.sh が読めない：3 段で止まった" '3 読めない材料'
  rm -rf "$WORK/distRO" && cp -r "$WORK/distA" "$WORK/distRO" && chmod 000 "$WORK/distRO/assets/a.js"
  expect_stop "dist のファイルが読めない" '読めない：[^、]*distRO/assets/a\.js' -e "src_dist_dir=$WORK/distRO"
  chmod 000 "$WORK/distRO/sub"
  chmod 644 "$WORK/distRO/assets/a.js"
  expect_stop "dist のフォルダーが読めない" '読めない：[^、]*distRO/sub' -e "src_dist_dir=$WORK/distRO"
  chmod 755 "$WORK/distRO/sub"
  rm -rf "$WORK/distLink" && cp -r "$WORK/distA" "$WORK/distLink" && ln -s ../index.html "$WORK/distLink/assets/link.html"
  expect_stop "dist の中にリンク" 'リンク：[^、]*distLink/assets/link\.html' -e "src_dist_dir=$WORK/distLink"
  # 名前に改行のあるファイル（9 段の記録は 1 行 1 つなので、3 段で断る。名前は行を壊すので、入っているフォルダーを出す）
  rm -rf "$WORK/distNL" && cp -r "$WORK/distA" "$WORK/distNL" && printf 'n' >"$WORK/distNL/assets/a$(printf '\nb').js"
  expect_stop "dist の中に名前に改行のあるファイル" '名前に改行などの文字があるものが入っているフォルダー：[^、]*distNL/assets' -e "src_dist_dir=$WORK/distNL"
  chmod 644 "$WORK/unread/start.sh"
}

# T-113 札を作れない（札の置き場 /run がいっぱい）と、「札がある」とはちがう理由を出して止まり、書きかけの札を残さない
t_113() {
  to_s3 || return
  local before
  before=$(snap)
  if ! run_full_on; then
    run_full_off
    fail "前準備（/run をいっぱいにする）に失敗した"
    return
  fi
  run_pb
  run_full_off
  check "終わりの数字が 0 以外" test "$PB_RC" != 0
  out_has "札の中身を書けないと出る" '札の中身を書けませんでした'
  out_lacks "「札があります」とは出ない" '札 /run/taskmanagement-deploy\.lock があります'
  check "札がない" lock_absent
  eq "何も変えていない（書きかけの札も残っていない）" "$before" "$(snap)"
}

# T-114 動いている回の札を手で消され、ほかの回が札を取ると、その回は次の段の頭で止まり、
#       印・確かめ済みの設定・ほかの回の札に触らない（決めたこと 22）
#       回を「2 段の user_data 待ち」で止めておき（札はもう取っている）、その間に札を入れかえる
lock_swap_run() {
  local log=$1 how=$2
  shift 2
  rsh "touch $USERDATA_MARK" >/dev/null
  pb_bg "$log" "$@"
  if ! wait_remote "grep -q '^id=' $LOCK" 90; then
    kill_bg
    rsh "rm -f $USERDATA_MARK" >/dev/null
    return 1
  fi
  if [ "$how" = other ]; then
    rsh "printf 'id=practiceOTHERrun\nwho=other@practice\n' > $LOCK.swap && mv -f $LOCK.swap $LOCK; rm -f $USERDATA_MARK" >/dev/null
  else
    rsh "rm -f $LOCK $USERDATA_MARK" >/dev/null
  fi
  wait_bg 300
}
t_114() {
  # 機械の確かめ：相手を変える 4〜13 段の全部で、block: のすぐあとの 3 つの部品が
  #   「N 0〜3 段を通ったか」（12 段は「12 0〜3 段と 11 段を通ったか」、13 段は「13 12 段の確かめを通ったか」）→「N 札がまだこの回のものか」→「N 札がこの回のものでなければ止まる」の順にあり、
  #   止まる部品の when が「札がこの回のものでない（rc != 0）」になっている（名前があるかだけでは、頭にあるか・止まるかがわからない）
  local n missing="" before s0
  for n in 4 5 6 7 8 9 10 11 12 13; do
    awk -v n="$n" '
      # 段の見出し（「- name: N 段 …」）のあとの block: を見つけ、その中の最初の 3 つの部品の名前と、3 つ目の when を集める
      $0 ~ "^    - name: " n " 段 " { in_stage = 1; next }
      in_stage && /^      block:$/ { in_block = 1; next }
      in_block && /^        - name: / { k++; sub(/^        - name: /, ""); name[k] = $0; next }
      in_block && k == 3 && /^          when: / { w = $0; in_block = 0; in_stage = 0 }
      END {
        ok = name[1] ~ ("^" n " (0〜3 段|12 段の確かめ)") && name[2] == n " 札がまだこの回のものか" &&
             name[3] == n " 札がこの回のものでなければ止まる" && w ~ /_tm_lock_mine\.rc != 0/
        exit ok ? 0 : 1
      }' "$ANS_DIR/deploy.yml" || missing="$missing $n"
  done
  eq "4〜13 段の全部の頭に札の確かめがあり、ちがえば止まる（そうでない段）" "" "$missing"
  to_s3 || return
  # (a) ふつうの回：札がほかの回のものに入れかわる → 4 段の頭で止まる
  before=$(snap)
  lock_swap_run "$WORK/bg-114a.log" other -e "src_jar_dir=$WORK/jarB" || { fail "(a) 前準備（札を待つ）に失敗"; return; }
  check "(a) 終わりの数字が 0 以外" test "$PB_RC" != 0
  failed_at "(a) 4 段の頭で止まった" '4 札がこの回のものでなければ止まる'
  out_has "(a) 札がこの回のものではないと出る" 'この回のものではなくなっています'
  eq "(a) ほかの回の札はそのまま（外していない）" practiceOTHERrun "$(rsh "sed -n 's/^id=//p' $LOCK")"
  eq "(a) 何も変えていない（jar も A のまま・印も残る）" "$before" "$(snap)"
  clear_lock
  # (b) ふつうの回：札が消されたまま → 4 段の頭で止まり、札を作り直さない
  lock_swap_run "$WORK/bg-114b.log" gone -e "src_jar_dir=$WORK/jarB" || { fail "(b) 前準備（札を待つ）に失敗"; return; }
  check "(b) 終わりの数字が 0 以外" test "$PB_RC" != 0
  failed_at "(b) 4 段の頭で止まった" '4 札がこの回のものでなければ止まる'
  check "(b) 札は作り直していない" lock_absent
  eq "(b) 何も変えていない" "$before" "$(snap)"
  # (c) --tags restart：11 段の頭で止まり、再起動しない・印を消さない
  s0=$(app_start)
  lock_swap_run "$WORK/bg-114c.log" other --tags restart || { fail "(c) 前準備（札を待つ）に失敗"; return; }
  check "(c) 終わりの数字が 0 以外" test "$PB_RC" != 0
  failed_at "(c) 11 段の頭で止まった" '11 札がこの回のものでなければ止まる'
  eq "(c) 再起動していない" "$s0" "$(app_start)"
  eq "(c) ほかの回の札はそのまま" practiceOTHERrun "$(rsh "sed -n 's/^id=//p' $LOCK")"
  eq "(c) 何も変えていない（印も残る）" "$before" "$(snap)"
  clear_lock
}

# T-115 つなぎが切れて残った Nginx の確かめの写しは、次の回の 3 段で片づける。
#       作りかけで止まった写し（.inuse がない）も消す。使っている最中の写し（.inuse をつかんでいる）・root のものでない・リンクは消さない。
#       flock がない相手は、2 段で道具の名前を出して止まる
t_115() {
  to_s3 || return
  local p=/tmp/taskmanagement-nginx-check.practice
  rsh "set -e
mkdir -m 700 ${p}OLD ${p}BUSY ${p}NEW
touch ${p}OLD/.inuse ${p}BUSY/.inuse
sudo -u ec2-user mkdir -m 700 ${p}USER && sudo -u ec2-user touch ${p}USER/.inuse
mkdir -m 700 /root/practice-link-target && touch /root/practice-link-target/.inuse && ln -s /root/practice-link-target ${p}LINK
systemd-run --quiet --unit=practice-hold-nginx-check flock ${p}BUSY/.inuse sleep 600
sleep 1" >/dev/null 2>&1 || { fail "前準備（残った写しを作る）に失敗"; return; }
  run_pb
  eq "終わりの数字" 0 "$PB_RC"
  check "残った写し（つかまれていない）は消えた" rsh "[ ! -e ${p}OLD ]"
  check "使っている写し（つかまれている）は残る" rsh "[ -d ${p}BUSY ]"
  check "作りかけで止まった写し（.inuse がない）は消えた（順番の札を持って片づけるので、作りかけは前の回の残りと決まる）" rsh "[ ! -e ${p}NEW ]"
  check "root のものでない写しは消さない" rsh "[ -d ${p}USER ]"
  check "リンクは消さず、リンクの先も消さない" rsh "[ -L ${p}LINK ] && [ -e /root/practice-link-target/.inuse ]"
  rsh "systemctl stop practice-hold-nginx-check; rm -rf ${p}* /root/practice-link-target" >/dev/null 2>&1
  eq "この回の写しは残っていない" 0 "$(rsh 'ls -d /tmp/taskmanagement-nginx-check.* 2>/dev/null | wc -l')"
  # 順番の札をほかが持ち続けている：60 秒待って、何も変えずに止まる（ほかの回の作りかけの写しを消さない）
  local before
  rsh "mkdir -m 700 ${p}HELD && systemd-run --quiet --unit=practice-hold-nginx-lock flock /run/taskmanagement-nginx-check.lock sleep 600 && sleep 1" \
    >/dev/null 2>&1 || { fail "前準備（順番の札を持ち続ける）に失敗"; return; }
  before=$(snap)
  run_pb
  check "順番の札が取れない：終わりの数字が 0 以外" test "$PB_RC" != 0
  out_has "順番の札が取れない：待っても取れないと出る" '60 秒待っても取れません'
  check "順番の札が取れない：作りかけの写しを消していない" rsh "[ -d ${p}HELD ]"
  eq "順番の札が取れない：何も変えていない" "$before" "$(snap)"
  assert_lock_gone "順番の札が取れない"
  rsh "systemctl stop practice-hold-nginx-lock; rm -rf ${p}*" >/dev/null 2>&1
  # flock がない相手
  before=$(snap)
  hide /usr/bin/flock
  run_pb
  unhide /usr/bin/flock
  check "flock がない：終わりの数字が 0 以外" test "$PB_RC" != 0
  out_has "flock がない：道具の名前を出す" 'flock がありません'
  eq "flock がない：何も変えていない" "$before" "$(snap)"
  assert_lock_gone "flock がない"
}

# T-116 画面の記録（html-state.list）がない・形がちがう・「済み」でないときは、どの版が動いているかわからないので多めに残し、
#       動いている版のファイルを消さない（決めたこと 23。記録の形は設計書 3.9）。わかる形に戻ったあとの次の版で、古いものが消える
REC=/var/lib/taskmanagement-deploy/html-state.list
# 記録の見出し（手順書の _tm_rec_head と同じ文。2 か所に書かず、手順書から読む）
rec_head() { sed -nE 's/^ *_tm_rec_head: "(.*)"$/\1/p' "$ANS_DIR/deploy.yml"; }
# 記録を書く（引数は 1 行ずつ）
rec_put() { file_put "$REC" "$(printf '%s\n' "$@" | base64 -w0)"; }
# dist の中のファイルを「<頭の文字> 名前」の行にする
rec_lines() { (cd "$2" && find . -type f -printf "$1 %P\n" | sort); }
t_116() {
  local v
  [ -n "$(rec_head)" ] || { fail "手順書から記録の見出しを読めない"; return; }
  # (a) 記録がない（記録を入れる前の手順書・install.sh で置いた相手と同じ）：A のファイルを残す
  to_s3 || return
  dirty
  rsh "rm -f $REC" >/dev/null
  run_pb -e "src_dist_dir=$WORK/distB"
  eq "(a) 記録なし：終わりの数字" 0 "$PB_RC"
  eq "(a) 記録なし：動いていた A のファイルは残る（A の上に B）" "$(tree_union "$WORK/distA" "$WORK/distB")" "$(tree_remote /usr/share/nginx/html)"
  eq "(a) 記録なし：記録が書かれ、最後の行が「済み」" "# done" "$(rsh "tail -n 1 $REC")"
  run_pb -e "src_dist_dir=$WORK/distC"
  eq "(a) 次の版：終わりの数字" 0 "$PB_RC"
  eq "(a) 次の版：多めに残した A は消え、B は残る（B の上に C）" "$(tree_union "$WORK/distB" "$WORK/distC")" "$(tree_remote /usr/share/nginx/html)"
  # (b) 記録の形がちがう 4 通り：どれも A のファイルを残す
  for v in empty head-only bad-line no-c; do
    to_s3 || return
    dirty
    case "$v" in
      empty) rsh ": > $REC" >/dev/null ;;
      head-only) rec_put "$(rec_head)" >/dev/null ;;
      bad-line) rec_put "$(rec_head)" "c index.html" "x assets/a.js" "# done" >/dev/null ;;
      no-c) rec_put "$(rec_head)" "p index.html" "# done" >/dev/null ;;
    esac
    run_pb -e "src_dist_dir=$WORK/distB"
    eq "(b) 記録が $v：終わりの数字" 0 "$PB_RC"
    eq "(b) 記録が $v：A のファイルは残る（A の上に B）" "$(tree_union "$WORK/distA" "$WORK/distB")" "$(tree_remote /usr/share/nginx/html)"
  done
  # (c) 前の回が「済み」でない（B を置く途中、index.html の前で止まった形：記録は「今の版 B・残す前の版 A」、相手は A のまま）。
  #     C を流すと、動いていた A も、途中の B の記録の分も残す
  to_s3 || return
  dirty
  local lines=()
  mapfile -t lines < <(rec_lines c "$WORK/distB"; rec_lines p "$WORK/distA")
  rec_put "$(rec_head)" "${lines[@]}" >/dev/null
  run_pb -e "src_dist_dir=$WORK/distC"
  eq "(c) 済みでない：終わりの数字" 0 "$PB_RC"
  eq "(c) 済みでない：動いていた A のファイルは残る（A の上に C）" "$(tree_union "$WORK/distA" "$WORK/distC")" "$(tree_remote /usr/share/nginx/html)"
  eq "(c) 済みでない：記録の最後の行が「済み」になった" "# done" "$(rsh "tail -n 1 $REC")"
  # (d) A → B → A（前の版に戻す）：B が残り、A の画面が出る
  to_s3 || return
  dirty
  run_pb -e "src_dist_dir=$WORK/distB"
  run_pb
  eq "(d) B→A：終わりの数字" 0 "$PB_RC"
  eq "(d) B→A：1 つ前の B は残る（B の上に A）" "$(tree_union "$WORK/distB" "$WORK/distA")" "$(tree_remote /usr/share/nginx/html)"
  check "(d) B→A：A の画面を返す" rsh "curl -fs http://127.0.0.1/ | grep -q 'dist A'"
  dirty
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
