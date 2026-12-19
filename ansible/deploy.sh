#!/usr/bin/env bash
# Ansible の手順書（deploy.yml）を流すときの入口（設計書 3.7・決めたこと 14。イシュー #73）
#
# 使い方（WSL の Ubuntu から）：
#   ansible/deploy.sh practice|ec2 [--key 鍵のパス] [ansible-playbook に渡すほかの引数]
#   例：ansible/deploy.sh ec2                   … 本物の EC2 に流す
#       ansible/deploy.sh ec2 --tags restart    … アプリの再起動だけ（金庫の合いカギが変わったとき）
#       ansible/deploy.sh practice --check      … 練習用の箱に下見だけ
#
# この台本がすること：
#   1. 在庫表を選ぶ（practice → inventory/practice.yml、ec2 → inventory/ec2.yml）
#   2. 設定ファイル ansible/ansible.cfg を ANSIBLE_CONFIG で必ず指す
#      （リポジトリは Windows のフォルダーにあり、WSL から見ると「だれでも書ける場所」なので、指さないと読まれない）
#   3. 鍵の確かめ：合いことばのある鍵が ssh-agent に載っていなければ、理由を出して止まる
#   4. ansible-playbook を動かし、終わりの数字をそのまま返す
#
# 鍵の中身・合いことばは、画面にも記録にも出さない（聞かない・書かない）
set -euo pipefail

ANS_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

usage() {
  echo "使い方：ansible/deploy.sh practice|ec2 [--key 鍵のパス] [ansible-playbook に渡すほかの引数]" >&2
  exit 2
}

# ---------------------------------------------------------------- 1. 在庫表を選ぶ
[ $# -ge 1 ] || usage
kind=$1
shift
case "$kind" in
  practice)
    inventory=$ANS_DIR/inventory/practice.yml
    default_key=$HOME/.ssh/id_practice
    ;;
  ec2)
    inventory=$ANS_DIR/inventory/ec2.yml
    default_key=$HOME/.ssh/taskmanagement-ec2
    if [ ! -f "$inventory" ]; then
      echo "inventory/ec2.yml がありません。inventory/ec2.yml.example を写して、terraform output の値を書いてください（設計書 3.4）" >&2
      exit 2
    fi
    ;;
  *)
    usage
    ;;
esac

# --key は 1 つ目の引数のすぐあとにだけ書ける（`--key 鍵` の形。設計書 3.7）
key=$default_key
if [ "${1:-}" = "--key" ]; then
  [ $# -ge 2 ] || usage
  key=$2
  shift 2
fi

# ---------------------------------------------------------------- 2. 設定ファイルを必ず指す
export ANSIBLE_CONFIG=$ANS_DIR/ansible.cfg

# ---------------------------------------------------------------- 2.5 ansible-playbook に渡す引数を確かめる（設計書 3.7）
# 決めた流し方（タグなし・--tags restart、それぞれ --check をつけてもよい）だけを通す。
# 「断る引数」を並べるのではなく「許す引数」を並べ、それ以外は全部断る（新しい引数が増えても、すり抜けない）。
#   --skip-tags・--start-at-task・--step・ほかの --tags は、札・確かめ・再起動の決まりを外れて相手を変えられるので許さない
#   （手順書の 0 段目でも同じ決まりを確かめる。入口で断るのは、早く・わかりやすく知らせるため。設計書 4 章）
want_version=0
i=1
while [ "$i" -le $# ]; do
  arg=${!i}
  case "$arg" in
    --version)
      want_version=1
      ;;
    --check | -C | --diff | -D | -v | -vv | -vvv | -vvvv | --verbose)
      ;;
    --tags=restart | --extra-vars=* | --timeout=*)
      ;;
    -e?* | -T?*)
      # -e値・-T値（すき間なし）の形
      ;;
    --tags)
      # --tags は restart だけ（タグなし＝ふつうの回）
      i=$((i + 1))
      if [ "${!i:-}" != "restart" ]; then
        echo "--tags は restart だけ使えます（ふつうの回は --tags を付けません。設計書 4 章）" >&2
        exit 2
      fi
      ;;
    -e | --extra-vars | -T | --timeout)
      # 値を 1 つ受け取る引数
      i=$((i + 1))
      [ "$i" -le $# ] || usage
      ;;
    *)
      echo "引数 $arg はこの入口では使えません（使えるもの：--tags restart・--check・--diff・-v・-e・-T・--version。設計書 3.7）" >&2
      exit 2
      ;;
  esac
  i=$((i + 1))
done

# 「--version」だけは相手につながないので、鍵の確かめをせずにそのまま渡す（設定が読まれたかを見る用。T-101）
#   （ほかの引数のあとに書かれていてもよい）
if [ "$want_version" = 1 ]; then
  exec ansible-playbook --version
fi

# ---------------------------------------------------------------- 3. 鍵の確かめ
if [ ! -f "$key" ]; then
  echo "鍵のファイル $key がありません。--key で場所を渡してください" >&2
  exit 2
fi

# 合いことばを空として、鍵から公開鍵を取り出せるかを試す。
#   取り出せる → 合いことばのない鍵（agent は要らない）
#   「守られていない（UNPROTECTED）」→ 鍵の権限が広すぎる。ssh も使わないので、先に理由を出す
#   それ以外の失敗 → 合いことばのある鍵とみなす
if probe=$(ssh-keygen -y -P '' -f "$key" 2>&1 >/dev/null); then
  :
elif printf '%s' "$probe" | grep -q 'UNPROTECTED'; then
  echo "鍵 $key の権限が広すぎて、ssh が使いません。chmod 600 で、自分だけが読めるようにしてください（/mnt/c の下には置かない。設計書 3.4）" >&2
  exit 2
else
  # 合いことばのある鍵：同じ鍵の .pub の指紋が、agent に載っているかを見る（別の鍵だけが載っている・agent がない、も止める）
  if [ ! -f "$key.pub" ]; then
    echo "鍵 $key に合いことばがあり、公開鍵 $key.pub がないので、agent に載っているかを確かめられません。$key.pub を同じ場所に置いてください" >&2
    exit 2
  fi
  want=$(ssh-keygen -l -f "$key.pub" | awk '{print $2}')
  have=$(ssh-add -l 2>/dev/null | awk '{print $2}' || true)
  if ! printf '%s\n' "$have" | grep -qxF -- "$want"; then
    echo "鍵 $key に合いことばがあり、ssh-agent に載っていません。先に「ssh-add $key」で agent に載せてから流してください" >&2
    exit 2
  fi
fi

# ---------------------------------------------------------------- 4. 手順書を流す
# 呼んだ場所のまま流す（cd しない）。--key・-e @ファイル などの相対パスが、打った人の思う場所のまま効くようにするため。
# ansible/ の中のものは全部、絶対パス（$ANS_DIR）で指す
exec ansible-playbook -i "$inventory" --private-key "$key" "$ANS_DIR/deploy.yml" "$@"
