# Ansible の設計書（イシュー #73）

EC2 の中の準備（アプリの利用者・置き場所・設定・起動）を、シェルの台本 `deploy/install.sh` から **Ansible（アンシブル）** の手順書（playbook。プレイブック）に置きかえるための決まりと、確かめる場面の一覧。

たとえ：Terraform は**家を建てる大工さん**（EC2・RDS・門番）、Ansible は**建った家に荷物を入れる引っ越し屋さん**。引っ越し屋さんは「部屋をこの形にしてください」という**できあがりの形**を書いた紙（playbook）を持っていて、もうその形になっている所には手を出さない。だから**何回頼んでも同じ部屋になる**（冪等性。べきとうせい）。2 回目に頼んだとき「動かした荷物 0 個（changed=0）」と出るのが、その印。

## 1. 今の手順と、困っていること

`deploy/install.sh`（root で実行。`sudo bash install.sh <db_endpoint> <db_master_secret_arn>`）は次の 7 段で動く。

| 段 | していること |
| --- | --- |
| 1 | アプリ専用の利用者 `taskmanagement` を作る（ログイン不可・ホームなし） |
| 2 | `backend-*.jar`（`-plain.jar` でないもの）を `/opt/taskmanagement/app.jar` に、`start.sh` を同じ所に置く |
| 3 | `/etc/taskmanagement/app.env` に `DB_HOST`・`DB_SECRET_ARN` を書く（`root:taskmanagement` `640`） |
| 4 | `/usr/share/nginx/html` の中身を消して `dist/` を入れ、だれでも読めるようにする |
| 5 | `nginx/default.conf.template` の `${BACKEND_ORIGIN}` を `http://127.0.0.1:8080` で埋めて `/etc/nginx/conf.d/default.conf` に置き、`nginx -t` → reload |
| 6 | `taskmanagement.service` を置き、daemon-reload → enable → **毎回 restart** |
| 7 | `http://127.0.0.1/api/health` が返事をするまで最大 2 分待つ |

困っていること：

1. **5 段目が壊れている**。53 行目が `sed's|...'` と、`sed` のあとの空白が抜けている（#63 のコミット 749f6d8 で入った）。シェルは `seds|...` という命令を探して見つからず止まるが、その前に `> /etc/nginx/conf.d/default.conf` が動くので、**Nginx の設定が空のファイルになる**。
2. **jar が 2 つ以上あると、最後の 1 つを黙って選ぶ**（古い版を置くことがある）。
3. **毎回再起動する**ので、何も変えていなくても「変わった」のか分からない。

## 2. 決めたこと（2026-12-18 にユーザーが決定）

| # | 決めたこと | 理由 |
| --- | --- | --- |
| 1 | `deploy/install.sh` は**消す** | 手順が 2 つあると片方だけ直して食いちがう（今も install.sh だけ壊れていた）。決まりの本体は 1 か所 |
| 2 | swap・Java・Nginx を入れるのは **Terraform の user_data のまま**。Ansible は「入っているか」を最初に確かめるだけ | user_data を変えると EC2 が止まる・作り直しになり、範囲が広がる。入っていなければ理由を言って止まる |
| 3 | ansible-lint を **CI の必須のチェック `infra` に入れる** | 手元だけだと、かけ忘れたまま master に入る。TFLint・Trivy・ShellCheck と同じ扱い |
| 4 | 練習用の箱でも **systemd を動かす**（本物と同じ `taskmanagement.service`） | 「アプリを起こし直す」所を練習で確かめられる。守りの設定（`ProtectSystem` など）が効くかも分かる |
| 5 | 練習用の箱にだけ**偽の金庫**（偽の `aws` コマンド）と手元の DB を用意し、**health が UP になるまで**確かめる | 「設定を変えたのに古いアプリのまま成功と出る」穴（場面 N-1・N-2）を練習で確かめられる。偽物は箱の設計図にだけ入れ、playbook には入れない |
| 6 | 本物の EC2 へは**今と同じ SSH＋Session Manager の通路**でつなぐ（リージョン `ap-southeast-2`・プロファイル `dothething` を決め打ち） | ポート 22 を開けない作りのまま。動いている通路を使う。Ansible 専用の SSM のつなぎ方は S3 のバケットが別に要る |
| 7 | **変更があるときだけ再起動**し、それとは別に**「再起動だけ」の印**（`--tags restart`）を用意する | 2 回目を changed=0 にするため。金庫の合いカギは 7 日ごとに変わり、アプリは起動のときしか受け取らないので、手で押す再起動が要る |
| 8 | 相手のサーバーに**「使用中」の札**（ロック）を置き、同時に 2 本目が来たら止める | 2 本が同時に動くと jar や画面のファイルが混ざる。手順書に「しない」と書くだけでは防げない |
| 9 | `.gitattributes` で **Nginx のひな形と Ansible のファイルを LF にそろえる** | 手元で CRLF のままだと、どこから流すかで中身がちがって見え、毎回「変わった」と出る |

### 2.1 あとで決めたこと（2026-12-18、設計書だけを見た担当が test.sh を書いて見つけた分かれ道。ユーザーが決定）

| # | 決めたこと | 理由 |
| --- | --- | --- |
| 10 | 古い install.sh で入れた状態（S2）は、**test.sh の中に持たせた古い手順**（53 行目の空白だけ直したもの）で作る。別のファイルにはしない | 使うのはテストのときだけ。install.sh を消したあと「これは何？」と迷うファイルを増やさない |
| 11 | `--tags restart` でも **2 段目（前提の検査）を動かす** | ディスクがいっぱい・立ち上げの途中のまま再起動するのを防ぐ。数秒しかかからない |
| 12 | **2〜3 段目（と restart の印の確かめ）で止まったときは、札を外す**。外すのは、この回が取った札だけ（中の「いつ・だれが」が合うもの） | まだ何も変えていないので安全。入力のまちがいのたびに手で札を消さなくてよい。SSH が切れた・Ctrl+C のときは外せないので、今までどおり消し方を出す |
| 13 | `--check` は**札を作らない**。札があれば止まる。0〜3 段目の検査は動く | 下見は相手を変えないので、札は要らない。ほかの回が流している途中なら、下見の結果も当てにならないので止まる |
| 14 | 流すときは**入口の台本 `ansible/deploy.sh`** を通す（3.7） | 鍵の合いことばを agent に載せ忘れたときに、SSH のわかりにくいエラーではなく理由を出せる。`ANSIBLE_CONFIG` の指し忘れ（3.6）も防げる |

## 3. 作り

### 3.1 ファイルの置き場所

```
ansible/
  ansible.cfg            … Ansible の設定（読ませ方は 3.6）
  deploy.sh              … 流すときの入口（3.7）
  deploy.yml             … 手順書の本体（4 章の順番）
  inventory/
    practice.yml         … 練習用の箱の在庫表（Git に入れる。値は練習用の偽物だけ）
    ec2.yml.example      … 本物の EC2 の在庫表のひな形（Git に入れる）
    ec2.yml              … 本物の値（Git に入れない）
  .gitignore             … ec2.yml を Git に入れない
  practice/
    Dockerfile           … 練習用の箱（Amazon Linux 2023＋systemd＋sshd＋Java＋Nginx＋偽の金庫）
    fake-aws             … 偽の金庫（練習用の箱にだけ置く）
    fake-cloud-init      … 偽の cloud-init（練習用の箱にだけ置く。3.3）
    practice-pubkey.service … 起動のたびに ec2-user の公開鍵を置く（練習用の箱にだけ置く。3.3）
    compose.yml          … 練習用の箱と練習用の DB（PostgreSQL 17）を立てる
    test.sh              … 確かめの台本（6 章の場面を順に流す）
```

`deploy/start.sh`・`deploy/taskmanagement.service`・`nginx/default.conf.template` はそのまま使う（ひな形は手元の Docker の Nginx と共有なので、`${BACKEND_ORIGIN}` の形を変えない）。

### 3.2 相手の種類（練習用の箱か、本物の EC2 か）

在庫表に `target_kind: practice` か `target_kind: ec2` を書く。練習用の箱には目印のファイル `/etc/taskmanagement-practice` がある。

- 手順書の最初に、目印と `target_kind` が合っているかを確かめる。合わなければ、何も変えずに止まる（練習用の在庫表で本物を指した・その逆、を防ぐ。場面 N-7）。
- 練習用の箱と本物で手順書の動きがちがうのは **swap の確かめだけ**（コンテナには swap を作れない）。ほかに「練習では飛ばす」印は作らない。
- 資格の確かめ（0 段目）は、在庫表の値 `credential_check_cmd` の命令を手元で動かす（3.8）。本物は `aws sts get-caller-identity --profile dothething`、練習用は `true`（いつも成功）。「飛ばす印」ではなく、相手ごとの値のちがい。
- user_data の終わりを待つ（2 段目）は、どちらも `cloud-init status --wait` を動かす。練習用の箱には偽の `cloud-init` を置く（3.3）。

### 3.3 練習用の箱

- `amazonlinux:2023` から作る。systemd を最初のプログラムとして動かす。compose.yml に `privileged: true`・`cgroup: private`・`/run`・`/run/lock`・`/tmp` の tmpfs・`stop_signal: SIGRTMIN+3` を書く（9 章で確かめた。`privileged` がないと、systemd が「cgroup が読み取り専用」で起動できずに箱が終わる）。
  - `privileged` は、箱の中の root が Docker Desktop の中の仮想機械を広く触れる強い権限。それでも使う理由：代わりの `cgroup: host`＋`/sys/fs/cgroup` の書きこみは、RaiseChat などほかの箱と同じ cgroup の木を書きかえうるので、そちらのほうが困る。箱は手元の練習だけ・入口は 172.31.240.1 だけ・中で動かすのは自分の手順書だけなので、権限の強さは外から使われない。
- user_data と同じものを入れる：Java 21（Amazon Corretto）・Nginx 1.30（nginx.org の配り場）。ほかに sshd・sudo・python3。rsync は入れない（本物の user_data も入れないので、箱にだけあると「練習では通るのに本物で失敗する」。9 段は Ansible に最初からある部品だけでそろえる）。
- 利用者 `ec2-user`（パスワードなしで sudo できる。本物の EC2 と同じ）。SSH は鍵だけ・root は入れない。
- 公開鍵は人ごとにちがうので箱の設計図に入れず、立てるときに環境変数 `PRACTICE_PUBKEY` で渡す。systemd は箱の環境変数をサービスに渡さないので、`practice-pubkey.service` が最初のプログラム（`/proc/1/environ`）から読んで置く。
- `systemd-networkd-wait-online` は止めておく（mask）。箱の通信は Docker が用意するので、この係が 2 分待ち続け、Nginx とアプリ（`network-online.target` のあと）の起動が遅れるため。本物の EC2 では止めない（手順書では触らない）。
- 画面の前で「ログイン：」と聞く係 `getty@tty1` も止めておく（mask）。privileged の箱では `/dev/tty1` が Docker Desktop の仮想機械の画面なので、起き直しをくり返して失敗し（systemd が degraded になる）、ほかの環境の画面にも触れてしまうため（12-19 に作り直したときに見つけた）。本物の EC2 では止めない。
- 練習用の鍵は WSL の `~/.ssh/id_practice`（合いことばなし・練習専用）。
- 練習用の在庫表は、箱の身分証（ホスト鍵）を覚えない（`StrictHostKeyChecking=no`・`UserKnownHostsFile=/dev/null`）。箱は作り直すたびに身分証が変わり、同じ住所なので、覚えると作り直しのたびに止まるため（T-41）。手元だけの箱で、入口も 172.31.240.1 だけなので、なりすましの心配がない。本物の EC2 は 3.4 のとおり覚える。
- SSH の入口は `172.31.240.1:2222` だけに開ける（WSL から見た Windows の住所。家の外からは届かない。場面 N-24）。住所は WSL を起動し直すと変わることがあるので、在庫表には書かず、流すときに渡す。
- 偽の金庫 `/usr/local/bin/aws`：`secretsmanager get-secret-value` と聞かれたら、練習用の DB の利用者名とパスワードを `{"username":"…","password":"…"}` の形で返す。`/etc/taskmanagement-practice-fake-aws-fail` があると失敗を返す（T-85・T-87）。
- 偽の cloud-init `/usr/local/bin/cloud-init`：`status --wait` と聞かれたら、`/etc/taskmanagement-practice-userdata-running` がある間は待ち、なくなったら `status: done` を返す（T-30）。
- `/run`・`/run/lock` は tmpfs（箱を再起動すると札が消える。本物と同じ。T-22）。
- 練習用の DB は別の箱（`postgres:17`、DB 名 `taskdb`）。アプリの箱から名前でつなぐ。

### 3.4 本物の EC2

- WSL の `~/.ssh/config` に、Windows と同じ `Host i-*` の設定を書く（`ProxyCommand aws ssm start-session … --profile dothething --region ap-southeast-2`）。WSL に AWS CLI と session-manager-plugin を入れる。
- この PC の WSL の `~/.aws` は、Windows の `.aws` を指すリンク（ログインの控えも共用なので、Windows で `aws login` すれば WSL もログイン済みになる）。ただし設定の `ca_bundle` は Windows の書き方（`C:\…`）なので、WSL の aws は「SSL validation failed … No such file or directory」で止まる。設定は Windows と共用で書きかえられないので、WSL では環境変数 `AWS_CA_BUNDLE=/mnt/c/Users/pirishik/.aws/ca-bundle-with-avast.pem` で同じ束を指す（環境変数が設定より勝つ。`~/.bashrc` に書いた。12-19 に見つけた）。0 段目の資格の確かめが失敗したときは、aws のエラーの文も出す（資格切れと証明書の問題を見分けるため）。
- 鍵は WSL の `~/.ssh` に置き、権限を 600 にする（`/mnt/c` に置くと、ssh が「守られていない鍵」として拒む）。鍵にはパスワードがあるので、流す前に `ssh-agent` に載せる。パスワードを変数やファイルに書かない。
- EC2 は作り直すたびにホスト鍵（サーバーの身分証）が変わる。`HostKeyAlias` をインスタンスの名前（`i-…`）にして、`StrictHostKeyChecking accept-new` にする（名前が毎回ちがうので、前の EC2 の身分証と食いちがわない）。
- 値（`db_endpoint`・`db_master_secret_arn`・`ec2_instance_id`）は `terraform output` で見て、`inventory/ec2.yml` に書く（Git に入れない。`!` が入るので必ず引用符で囲む）。

### 3.5 Git に入れないもの・改行

- `ansible/.gitignore`：`inventory/ec2.yml`。
- `.gitattributes` に足す：`*.yml`・`*.cfg`・`*.template`・`ansible/practice/fake-aws`・`ansible/practice/fake-cloud-init`・`Dockerfile` を `eol=lf`（`*.sh` はもう入っている）（場面 N-23）。

### 3.6 Ansible の設定の読ませ方

リポジトリは Windows のフォルダー（WSL から見ると `/mnt/c/...`）にある。WSL から見ると「だれでも書ける場所」なので、Ansible はそこの `ansible.cfg` を**警告を出して読まない**。そこで、流すときに環境変数 `ANSIBLE_CONFIG` で場所をはっきり指す。読まれたかは `ansible --version` の `config file =` で確かめる（9 章で、指せば読まれることを確かめた）。`ANSIBLE_CONFIG` は入口の台本（3.7）が必ず指すので、手で打たない。

### 3.7 流すときの入口 `ansible/deploy.sh`

使い方：`ansible/deploy.sh practice|ec2 [--key 鍵のパス] [ansible-playbook に渡すほかの引数]`（例：`ansible/deploy.sh ec2 --tags restart`）。`--key` は 1 つ目の引数のすぐあとにだけ書ける（`--key 鍵` の形。`--key=鍵` は使わない）。

1. 1 つ目の引数で在庫表を選ぶ（`practice` → `inventory/practice.yml`、`ec2` → `inventory/ec2.yml`）。ほかの値・なしは使い方を出して止まる。`ec2.yml` がなければ「`ec2.yml.example` を写して値を書く」と出して止まる。
2. `ANSIBLE_CONFIG` を `ansible/ansible.cfg` の場所にして、`ansible/` から流す。
3. 鍵の確かめ：使う鍵（`--key` か、既定＝本物 `~/.ssh/taskmanagement-ec2`・練習 `~/.ssh/id_practice`）について、
   - 鍵のファイルがない → 止まる。
   - 合いことばがある鍵（`ssh-keygen -y -P '' -f 鍵` が失敗する）で、その鍵の `.pub` の指紋が `ssh-add -l` にない（agent が動いていない・別の鍵だけ載っている、もふくむ） → 「`ssh-add 鍵` で agent に載せてから流してください」と出して止まる（T-42）。合いことばを聞いたり、書いたりはしない。
4. そのあと `ansible-playbook -i <在庫表> deploy.yml <ほかの引数>` を動かし、終わりの数字をそのまま返す。

台本は鍵の中身・合いことばを画面に出さない。test.sh も、この入口を通して流す。

### 3.8 手順書が受け取る値

| 名前 | 意味 | 既定 | どこで決める |
| --- | --- | --- | --- |
| `target_kind` | `practice` か `ec2` | なし（ないと 0 段目で止まる） | 在庫表 |
| `db_host` | DB の `住所:番号` | なし（ないと 3 段目で止まる） | 本物は在庫表（`ec2.yml`）、練習は在庫表 |
| `db_secret_arn` | 金庫の場所 | なし（同上） | 同上 |
| `credential_check_cmd` | 手元で動かす資格の確かめ | なし | 在庫表（本物：`aws sts get-caller-identity --profile dothething`、練習：`true`） |
| `src_jar_dir` | `backend-*.jar` の置き場（`-plain.jar` は数えない） | `backend/build/libs` | 試すときに `-e` で差しかえ |
| `src_dist_dir` | 画面のファイル | `frontend/dist` | 同上 |
| `src_nginx_template` | Nginx のひな形 | `nginx/default.conf.template` | 同上 |
| `src_unit` | unit | `deploy/taskmanagement.service` | 同上 |
| `src_start_sh` | 起動の台本 | `deploy/start.sh` | 同上 |
| `health_wait_seconds` | 12 段目の待ちの上限（秒） | 120 | 同上（T-87 で短くする） |
| `disk_check_path` | ディスクの空きを測る場所 | `/opt` | 同上（T-35 で tmpfs を指す） |
| `java_required_major` | Java の版 | 21 | 同上（T-31） |
| `nginx_required_version` | Nginx の版（頭がこれで始まればよい） | `1.30` | 同上（T-32） |
| `python_supported_min` | 相手の Python の下限 | `3.9`（9 章で動くことを確かめた） | 同上（T-34） |

材料のパスは、リポジトリの一番上からの場所か、絶対パス（`/` で始まる）。試し用の値は「本番の動きを変える印」ではなく、確かめる上限・場所を変えるだけ。

### 3.9 持ち主と権限

| もの | 持ち主 | 権限 |
| --- | --- | --- |
| `/opt/taskmanagement` | root:root | 755 |
| `/opt/taskmanagement/app.jar` | root:root | 644 |
| `/opt/taskmanagement/start.sh` | root:root | 755 |
| `/etc/taskmanagement` | root:taskmanagement | 750 |
| `/etc/taskmanagement/app.env` | root:taskmanagement | 640 |
| `/etc/systemd/system/taskmanagement.service` | root:root | 644 |
| `/usr/share/nginx/html` の中（ディレクトリ・ファイル） | root:root | 755・644 |
| `/etc/nginx/conf.d/default.conf` | root:root | 644 |
| `/var/lib/taskmanagement-deploy`・`done`・`default.conf.prev`（Nginx の設定の控え） | root:root | 755・644・644 |
| `/run/lock/taskmanagement-deploy`（札） | root:root | 644 |

前の install.sh と同じ形（install.sh が書いていなかった所は root:root）。

## 4. 手順書の順番

| 順 | 名前 | していること | 変わったとき | 止まるとき |
| --- | --- | --- | --- | --- |
| 0 | 相手の確かめ | 目印と `target_kind` が合うか。資格の確かめ（手元で `credential_check_cmd`。3.8） | — | 合わない・資格が切れている |
| 1 | 札を取る | `/run/lock/taskmanagement-deploy` を作る（中に「いつ・だれが」を書く）。もうあれば止まる。`--check` のときは作らず、あるかを見るだけ（決めたこと 13） | — | 札がある（2 本目）。古い札の消し方を出す |
| 2 | 前提の検査 | user_data が終わったか（`cloud-init status --wait`）。Java 21・Nginx 1.30 があるか。swap（本物だけ）。ディスクの空き（`disk_check_path` で `df -B1 --output=avail` の値が、送る jar（3 段目で選んだ 1 つ）の大きさの **2 倍以上なら通る**。どちらもバイトで比べ、ちょうど 2 倍も通る）。相手の Python | — | 足りないものの名前を出して止まる（何も変えていない。**札を外す**＝決めたこと 12） |
| 3 | 値の確かめ | `db_host`（`住所:番号`）・`db_secret_arn`（`arn:aws:secretsmanager:ap-southeast-2:<数字>:secret:rds!db-` で始まる）。jar が 1 つだけ（`-plain.jar` を除く）。`dist/index.html` がある | — | 形がちがう・空・jar が 0 個か 2 個以上・dist がない（何も変えていない。**札を外す**） |
| 4 | 工事中の印 | 「前回の仕上げ済みの印」`/var/lib/taskmanagement-deploy/done` がなければ、この回は**必ず再起動・reload する**と覚える。印を消す（消す・13 段で書くのは工事の記録で、相手の形を変えたわけではないので changed にしない＝2 回目を changed=0 にするため。下見では消さない） | — | — |
| 5 | 利用者 | `taskmanagement`（system・nologin・ホームなし） | — | — |
| 6 | アプリの置き場所 | `/opt/taskmanagement`（755）、`app.jar`（644）、`start.sh`（755）。持ち主・権限は全部書く（3.9。場面 N-8） | 再起動 | — |
| 7 | 値のファイル | `/etc/taskmanagement`（750・`root:taskmanagement`）、`app.env`（640）。**中身を記録に出さない**（`diff: false`・`no_log`。場面 N-9） | 再起動 | — |
| 8 | systemd の設定 | `taskmanagement.service`（644）。daemon-reload・enable を**毎回**（場面 N-3） | 再起動 | — |
| 9 | 画面のファイル | `dist/` を `/usr/share/nginx/html` に**中身をそろえる**（余分な古いファイルは消す。ディレクトリ 755・ファイル 644。場面 N-19）。rsync は使わず Ansible に最初からある部品で、手元と相手の一覧を比べ、相手にだけあるもの・種類のちがうもの・リンクを消してから置く | なし（Nginx は読み直し不要） | — |
| 10 | Nginx の設定 | ひな形の `${BACKEND_ORIGIN}` を `http://127.0.0.1:8080` にした中身で `default.conf` を置く（前の中身を `/var/lib/taskmanagement-deploy/default.conf.prev` に控える。控えは工事の記録なので changed にしない。ひな形に CR があっても消す）。そのあと `nginx -t` を**毎回**。だめなら控えに戻して止まる（前の設定がなかったときは、置いたものを消す） | reload | 文法まちがい（前の設定に戻す） |
| 11 | 再起動・reload | 6〜8 で変わった、または 4 で「必ず」になった、または `--tags restart` → アプリを再起動。10 で変わった、または 4 で「必ず」→ Nginx を reload。どちらも、それ以外のときは「動いている」にそろえるだけ（手で止めたものを起こす。T-84・T-89）。`--tags restart` では Nginx に手を付けない（止まっていれば 12 段で止まり、Nginx の状態を出す。6.2 の S8）。`--tags restart` のときは、再起動の前に仕上げ済みの印を消す（4 段が動かないため。下の箇条書き）。**次の 12 より前に済ませる**（場面 N-1） | — | 起動の失敗 |
| 12 | 起きるのを待つ | Nginx 経由で `/api/health` が `UP` を返すまで最大 2 分。あわせて、**アプリの起動時刻が jar・start.sh・app.env・unit の更新時刻と同じか新しい**ことを確かめる（場面 N-2。同じ 1 秒の中で置いて起こした場合も見分けられるよう、マイクロ秒で比べる。1 回の問い合わせも残りの時間で打ち切り、上限を越えて待たない）。毎回聞くだけなので changed にしない。**changed が 0 件の回でも毎回動く**（相手の再起動の直後など、アプリがまだ起きている途中なら UP まで待つ） | — | 2 分で UP にならない・古いアプリのまま → `journalctl -u taskmanagement -n 100` と Nginx の状態（`systemctl status nginx`）を出して止まる |
| 13 | 仕上げ | 「仕上げ済みの印」を書く。札を外す | — | — |

- **2〜3 段目で止まったとき**：まだ何も変えていないので、この回が取った札を外してから止まる（決めたこと 12。外すのは、札の中の「いつ・だれが」がこの回のものと合うときだけ）。次の回は、値を直してそのまま流せる（T-23）。
- **4 段目より後で止まったとき**（`nginx -t` の失敗・起動の失敗・待ちの上限など手順書自身の失敗、SSH が切れた・Ctrl+C）：どれも札は残り（手順書自身の失敗でも外さない。もう相手を変えたあとなので、人が様子を見てから消す）、仕上げ済みの印がない。次の回は、札の消し方が出る → 消して流すと、4 で「必ず再起動」になる。**再起動が抜けたまま「変わったもの 0 件」にはならない**（force_handlers は SSH が切れたとき・Ctrl+C では効かないので使わない）。2〜3 段目の途中で SSH が切れたときも、外せないので札は残る（消し方が出る）。
- **`--tags restart`**：0・1・2・11・12・13 だけ動く（金庫の合いカギが変わったとき用。2 段目も動かす＝決めたこと 11）。2 段目のあとに**仕上げ済みの印を確かめ、印がないときは札を外して、何もせずに止まり**「前の回が途中で止まっています。`--tags` を付けずに流してください」と出す（印がないまま restart だけ流して印を書くと、抜けていた Nginx の reload や設定の置き直しが、もう二度と起きなくなるため）。印があるときは、11 段で再起動の前に印を消す（4 段が動かないので、消さないと、起きずに止まったときも印が残り、次の回が「必ず再起動」にならない。12-19 に練習用の箱で見つけた穴）。
- **再起動の決め方**：handler（最後にまとめて動く係）は使わない。handler は play の終わりに回されるので、12 段の待ちが再起動より先に走る（場面 N-1）。6〜8 段の結果（changed）と 4 段の「必ず」を覚えておき、11 段ではっきり決める。
- **`--check`（試しだけ）**：札は作らない（あれば止まる）。できたての相手（利用者・unit がまだない）では、グループを使う所（5 段の利用者・7 段）と 8 段の enable は「予定を出せない」と知らせて飛ばす（下見ではグループも unit も本当には作らないので、そのまま動かすと「ない」で失敗するため）。0〜3 段目の検査は動く。6〜10 の「変わる予定」は出るが、`nginx -t`・再起動・待ちは動かない。4 段目の印も消さない。文法まちがいは `--check` では見えない（場面 N-30。T-100）。

## 5. 場面の一覧の作り方（証拠）

2026-12-18。見方 A〜G に、関係する I・J・L を足して当てた。第 1 版を作ったあと、一覧を作っていない担当が「軸が足りないか」を見て、部品 4・観点 6・状態 5・出来事 9 と、場面 30（N-1〜N-30）を足した。

- A（コード）：`install\.sh|start\.sh|taskmanagement\.service|deploy/` → 9 ファイル（install.sh・start.sh・taskmanagement.service・infra/main.tf 4 行・infra/outputs.tf 25・30 行・.github/workflows/ci.yml 56・83 行・.claude/skills/infra-check/SKILL.md・~/.claude/skills/infra-check/SKILL.md・要件定義書.md No.25）。`/opt/taskmanagement|/etc/taskmanagement|app\.env` → 13 行。`BACKEND_ORIGIN|default\.conf` → install.sh・docker-compose.yml・nginx/default.conf.template・README・要件定義書
- B（環境）：素の `amazonlinux:2023` に systemd・sshd・sudo・rsync がない（箱の中で `rpm -q` で確かめた）。python3 は 3.9。WSL のネットワークは NAT（Windows の住所 172.31.240.1、http で届くのを確かめた）。`nginx/default.conf.template` は手元で CRLF
- E（設計書）：要件定義書 No.25 の決まり（127.0.0.1 だけで待つ・22 を開けない・合いカギをファイルに書かない・専用の利用者・何度実行してもよい・毎日 destroy）

## 6. 場面の表

### 6.1 部品 × 観点（C）

部品：P0 つなぎ方／P1 札／P2 前提の検査／P3 値の確かめ／P4 工事中の印／P5 利用者／P6 jar・start.sh／P7 app.env／P8 unit／P9 画面のファイル／P10 Nginx の設定／P11 再起動・reload／P12 待つ／P13 仕上げ／P14 練習用の箱／P15 文書・CI・スキル

観点：①2 回流す ②同時に 2 本 ③失敗のあと流し直す ④自動の処理と重なる（user_data・dnf の自動更新）⑤遅い ⑥失敗 ⑦途中で値が変わる ⑧途中で止まる（Ctrl+C・SSH 切れ）⑨境目 ⑩相手の取りちがえ ⑪手で書きかえられていた ⑫記録に値が出る ⑬相手の再起動 ⑭ディスクの空き ⑮ホスト鍵・鍵のパスワード ⑯資格の期限切れ

「—」はその部品に関係しない（理由を右に書く）。

| 部品 | ① | ② | ③ | ④ | ⑤ | ⑥ | ⑦ | ⑧ | ⑨ | ⑩ | ⑪ | ⑫ | ⑬ | ⑭ | ⑮ | ⑯ |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| P0 | 何もしない | 両方つながる（P1 で止める） | 同じ | — | 待ち時間（SSH の既定） | 住所・鍵ちがい→最初で止まる（T-97・T-98） | 住所が変わった→最初で止まる（T-98） | 何も変えていない | — | 目印で止まる（T-10） | — | — | 再起動の直後→つながるまで待つ（T-90） | — | 身分証が変わった→accept-new（T-41）、鍵のパスワード→入口の台本が止める（T-42） | 最初で止まる（T-43） |
| P1 | 取って外す | 2 本目が止まる（T-20） | 2〜3 段目で止まった→札は外れている（T-23）。それより後→札が残る→消し方を出す（T-21） | — | — | — | — | 札が残る（T-21） | — | — | 手で札を消した→流せる（T-21） | — | `/run` は再起動で消える→流せる（T-22） | — | — | — |
| P2 | 毎回確かめるだけ | — | 同じ | user_data の途中→終わるまで待つ（T-30） | 待つ（上限あり） | 足りない物の名前で止まる（T-31〜T-34） | — | 何も変えていない | 空きちょうど jar の 2 倍→通る（T-35） | — | 手で Nginx を消した→止まる（T-32） | — | — | 足りない→止まる（T-35） | — | — |
| P3 | 確かめるだけ | — | 同じ | — | — | 形ちがい・空・jar 0/2・dist なし→止まる（T-50〜T-56） | — | 何も変えていない | 上限・空白・番号なし（T-51） | — | — | 値は出さない（T-57） | — | — | — | — |
| P4 | 印あり→「必ず」にならない | — | 印なし→必ず再起動（T-60） | — | — | — | — | 印なし（T-60） | — | — | 手で印を消した→1 回再起動するだけ | — | — | — | — | — |
| P5 | 0 | P1 で 1 本だけ | 同じ | — | — | — | — | 利用者だけある→続き（T-96） | — | — | 手でシェルを変えた→nologin に戻す（T-70） | — | — | — | — | — |
| P6 | 0 | P1 | 同じ | — | 大きいファイル | — | 新しい jar→再起動（T-71） | 送りかけ→一時ファイルなので壊れた jar は残らない（T-72） | — | — | 権限を手で変えた→戻す（T-73） | — | — | 足りない→P2 で止まる（T-35） | — | — |
| P7 | 0 | P1 | 同じ | — | — | — | DB の値が変わった→再起動（T-74） | 書いたあと止まる→次の回に再起動（T-61） | — | — | 手で書きかえ→戻して再起動（T-75） | 中身を出さない（T-57） | — | — | — | — |
| P8 | 0 | P1 | 同じ | — | — | — | unit を直した→daemon-reload・再起動（T-76） | 書いたあと止まる→毎回 daemon-reload（T-62） | — | — | 手で disable→enable に戻す（T-77） | — | 再起動のあと自動で起きる（T-90） | — | — | — |
| P9 | 0 | P1 | 同じ | — | ファイルが多い→そろえ方は数によらない（T-01 の本物の dist で足りる。下の注） | dist なし→P3 で止まる | 新しい dist→入れかえ・再起動なし（T-78） | 入れかえの途中→次の回にそろう（T-63） | 空の dist→P3 で止まる | — | 手で足したファイル→消える（T-79） | — | — | — | — | — |
| P10 | 0 | P1 | 同じ | user_data の途中→P2 で待つ | — | 文法まちがい→前の設定に戻して止まる（T-80） | ひな形を直した→reload（T-81） | 置いたあと止まる→次の回に reload（T-64） | — | — | 手で書きかえ→戻して reload（T-82） | — | — | — | — | — |
| P11 | 変更なし→しない | P1 | 同じ | 合いカギが変わった→`--tags restart`（T-83） | Java の起動が遅い→P12 が待つ（T-01） | 起動の失敗→P12 で止まる | — | 再起動の途中で切れた→印なし→次の回に再起動（T-65） | — | — | 手で止めた→started に戻す（T-84） | — | — | — | — | — |
| P12 | 聞くだけ（changed にしない） | — | 同じ | — | 2 分ちょうど | UP にならない・古いアプリ→記録を出して止まる（T-85・T-86） | — | — | 2 分の境目（T-87） | — | — | — | — | — | — | — |
| P13 | 印を書く | — | 同じ | — | — | — | — | 印を書く前に切れた→次の回に再起動（T-66） | — | — | — | — | — | — | — | — |
| P14 | 立て直しても同じ形 | — | — | — | — | systemd が起きない→箱の作りの失敗として止まる（T-102） | 住所が変わった→流すときに渡す | — | — | 目印がある | — | — | 箱の再起動（T-90） | — | 箱を作り直した→身分証が変わる→accept-new（T-41） | — |
| P15 | — | — | — | — | — | CI の ansible-lint が落ちる（T-95） | — | — | — | — | — | — | — | — | — | — |

「—」の理由：P0〜P13 の ④ は、自動の処理と関わるのが P2（user_data）・P10（Nginx が入る前）・P11（合いカギ）だけのため。⑫ は値を扱うのが P3・P7 だけのため。⑭ は書きこむのが P6・P9 で、P2 でまとめて確かめるため（P9 は jar よりずっと小さいので、jar の 2 倍の確かめに含まれる）。P15 は手順書を流す場面ではなく、PR のときの場面のため（P15 の ① 以外の観点：改行のそろえ方は T-99、設定の読ませ方は T-101）。

注（P9 ⑤）：画面のファイルのそろえ方は「余分を消し、ちがうものを置く」で、数が増えても動きは変わらない。今の dist（数十のファイル）で T-01・T-78 が通れば足りるので、数を増やす確かめは作らない。

### 6.2 相手の状態 × 出来事（D）

状態：
- S0 できたて（user_data が動いている途中）
- S1 user_data 済み・アプリなし
- S2 古い install.sh で入れた（**今は EC2 を消してあるので実物はない**。練習用の箱で、test.sh の中に持たせた古い手順＝53 行目の空白だけ直したもの、を先に流して作る。決めたこと 10）
- S3 Ansible で入れて動いている（仕上げ済みの印あり）
- S4a 途中で止まった：app.env だけ書いた ／ S4b unit だけ書いた ／ S4c jar だけ置いた ／ S4d Nginx の設定だけ置いた
- S5 入っているが、アプリが落ちている
- S6 user_data が途中で失敗した（Java か Nginx がない）
- S7 手で書きかえられた（だれかが設定を変えた）
- S8 Nginx が止まっている
- S9 相手を再起動した直後

出来事：
- E1 同じ材料で流す
- E2 新しい jar
- E3 新しい dist
- E4 DB の値が変わった（RDS を作り直した）
- E5 値の形がちがう・空・jar 0/2 個・dist なし（入力の誤り）
- E6 同時に 2 本
- E7 `--check`
- E8 `--tags restart`（合いカギが 7 日で変わった）
- E9 流している途中で切れる（Ctrl+C・SSH・SSM）
- E10 playbook かひな形を直した

**E5（入力の誤り）は、どの状態でも同じ**：3 段目（値の確かめ）で、何も変えずに止まる。値の確かめは、どの状態でも、相手に何かを書く前に動くため。テストは、いちばん困る S3（動いているサーバー）で行い、何も変わっていないことを確かめる（T-50〜T-56）。

**E6（同時に 2 本）は、どの状態でも同じ**：2 本目は 1 段目（札）で止まる。札は相手に何かを書く前に取るため（T-20）。

**E7（`--check`）は、どの状態でも同じ**：相手を変えない（札も作らない。札があれば止まる）。予定だけ出る。S3 では予定が 0 件（T-67・T-68）。

**E9（途中で切れる）**：どこで切れても、仕上げ済みの印がないまま終わる。次の回は S4 として扱われる（T-61〜T-66）。

残りの出来事：

| 状態 ＼ 出来事 | E1 同じ材料 | E2 新しい jar | E3 新しい dist | E4 DB の値 | E8 `--tags restart` | E10 手順書を直した |
| --- | --- | --- | --- | --- | --- | --- |
| S0 | 終わるまで待ってから全部入れる（T-30） | 同じ | 同じ | 同じ | 2 段目で終わるまで待つ→印がない→何もせず止まる（T-88） | 同じ |
| S1 | 全部入れて起きる（T-01） | 同じ（材料が新しいだけ） | 同じ | 同じ | 印がない→何もせず止まる（T-88） | 同じ |
| S2 | 権限の差などを直す。印がない→1 回必ず再起動。default.conf が空なら作る（T-02） | 入れかえて再起動（T-02 と同じ流れ） | 同じ | 同じ | 印がない→何もせず止まる（T-88） | 同じ |
| S3 | **changed=0・再起動なし**（T-03） | 再起動（T-71） | 入れかえ・再起動なし（T-78） | 書きかえて再起動（T-74） | 再起動だけ（T-83）。再起動のあと起きずに止まったら、印が消えているので、次のふつうの回で必ず再起動・reload（T-106） | 変わった所だけ（T-81・T-76） |
| S4a | 印なし→必ず再起動（T-61） | 同じ | 同じ | 同じ | 印がない→何もせず止まる（T-88） | 同じ |
| S4b | 毎回 daemon-reload＋再起動（T-62） | 同じ | 同じ | 同じ | 印がない→何もせず止まる（T-88） | 同じ |
| S4c | 印なし→再起動（T-65） | 同じ | 同じ | 同じ | 印がない→何もせず止まる（T-88） | 同じ |
| S4d | 印なし→reload（T-64） | 同じ | 同じ | 同じ | 印がない→何もせず止まる（T-88） | 同じ |
| S5 | started にして起こす（changed=1）（T-84） | 再起動で起きる | 起こす | 再起動 | 再起動で起きる（T-103） | 同じ |
| S6 | 足りない物の名前で止まる（T-31・T-32） | 同じ | 同じ | 同じ | 同じ（前提の検査は restart でも動く＝決めたこと 11。T-31） | 同じ |
| S7 | 決めた形に戻す（changed として出る）（T-73・T-75・T-79・T-82） | 同じ | 同じ | 同じ | 再起動（手で変えた所は戻さない＝restart は戻すための手順ではない）（T-104） | 同じ |
| S8 | Nginx を started にして起こす（T-89） | 同じ | 同じ | 同じ | 12 段で止まる→Nginx の状態を出す（T-89） | 同じ |
| S9 | changed=0（アプリも Nginx も自動で起きている）（T-90） | 同じ | 同じ | 同じ | 再起動（T-105） | 同じ |

「同じ」は、左の E1 と同じ動きに、その出来事の分（再起動・入れかえ）が足されるだけ、の意味。E8 で印がないと止まる理由：`--tags restart` はアプリの再起動だけの手順なので、途中で止まった回の残り（Nginx の reload・設定の置き直し）をしない。それなのに最後に印を書くと、残りが二度と起きなくなるため（4 章）。S3・S5・S7・S8・S9 は印があるので、restart が動く。

### 6.3 誰が（F）

| 立場 | 場面 | テスト |
| --- | --- | --- |
| 流す人（WSL の pirishik） | ec2-user で入り、sudo で root になる | T-01 |
| アプリの利用者 `taskmanagement` | app.env を読めるが書けない。`/opt/taskmanagement` に書けない | T-91 |
| 手で触った人 | S7 | T-73 ほか |
| 家の外の人 | 練習用の箱の SSH に届かない（172.31.240.1 だけで待つ）。鍵だけ・root 不可 | T-92 |
| 値を見たい人 | `inventory/ec2.yml` が Git に入らない。記録に app.env の中身が出ない | T-57・T-93 |

### 6.4 時間（G）

| 場面 | どうなるか | テスト |
| --- | --- | --- |
| 合いカギが 7 日で変わる | `--tags restart` で受け取り直す | T-83 |
| EC2 のできたて | user_data が終わるまで待つ | T-30 |
| 起きるのを待つ 2 分ちょうど | 2 分をこえたら止まる | T-87 |
| 資格（AWS・SSM）が途中で切れる | E9 と同じ（次の回に必ず再起動） | T-43・T-65 |
| WSL の住所が変わる | 流すときに渡すので、在庫表を直さなくてよい | T-04 |
| EC2 の stop/start で公開 IP が変わる | SSM はインスタンスの名前でつなぐので影響しない。ブラウザの住所だけ `terraform output` で見直す | （手順書に書くだけ） |

### 6.5 入力の形と量（I）

| 場面 | テスト |
| --- | --- |
| `db_host` が空・前後に空白・番号なし（`:5432` がない） | T-51 |
| `db_secret_arn` が空・形がちがう（`rds!db-` で始まらない・別のリージョン） | T-52 |
| jar が 0 個・2 個以上（`-plain.jar` は数えない） | T-53・T-54 |
| dist がない・`index.html` がない | T-55・T-56 |

## 7. テストの一覧（練習用の箱で `ansible/practice/test.sh` が流す）

test.sh は、手順書を入口の台本 `ansible/deploy.sh practice …`（3.7）を通して流す。「何も変えずに止まる」は、2〜3 段目で止まる場面では「札も残っていない」をふくむ（決めたこと 12）。

| 番号 | 確かめること |
| --- | --- |
| T-01 | S1 に流すと全部入り、`/api/health` が UP。権限が 4 章の表のとおり |
| T-02 | S2（test.sh の中の古い手順で入れた箱）に流すと、1 回目は再起動あり、2 回目は changed=0 |
| T-03 | S3 に同じ材料で流すと changed=0 で、アプリの起動時刻が変わらない |
| T-04 | 練習用の箱の住所を流すときに渡せる（在庫表に住所がない） |
| T-10 | 練習用の在庫表で目印のない相手を指すと、何も変えずに止まる。その逆も |
| T-20 | 札があると 2 本目は何も変えずに止まり、札の消し方が出る |
| T-21 | 途中で止めたあと札が残り、消し方のとおりに消すと流せる |
| T-22 | 箱を再起動すると札が消えている |
| T-23 | 2 段目（前提の検査）・3 段目（値の確かめ）・restart の印の確かめで止まったあと、札が残っていない。ほかの回の札（中身がちがう）は外さない |
| T-30 | user_data の途中（練習では「終わっていない」印で代わりにする）だと、終わるまで待つ |
| T-31 | Java がないと、「Java 21」と名前を出して止まる（何も変えていない） |
| T-32 | Nginx がない（または 1.30 でない）と、名前を出して止まる（何も変えていない） |
| T-33 | swap がないと止まる（本物の EC2 だけ。練習用の箱では確かめない＝3.2） |
| T-34 | 相手の Python が対応の範囲の外だと、最初で止まる |
| T-35 | ディスクの空きが足りないと止まる。ちょうど 2 倍なら通る |
| T-41 | 箱を作り直してもつながる（身分証の食いちがいで止まらない） |
| T-42 | 鍵に合いことばがあり agent に載せていないと、入口の台本が「ssh-add」を出して、手順書を流さずに止まる。載せていれば流れる。合いことばのない鍵はそのまま流れる |
| T-43 | 資格が切れていると最初で止まる（練習では `-e credential_check_cmd=false` で代わりにする。何も変えていない） |
| T-50 | 値（`db_host`・`db_secret_arn`）がどちらも空だと、何も変えずに止まる（在庫表の値を `-e` で空にして渡す。S3 で、アプリの起動時刻とファイルが変わらない） |
| T-51 | `db_host` が空・前後に空白・番号なし、のそれぞれで、何も変えずに止まる |
| T-52 | `db_secret_arn` が空・`rds!db-` で始まらない・別のリージョン、のそれぞれで、何も変えずに止まる |
| T-53 | jar が 0 個（`-plain.jar` だけ、もふくむ）で、何も変えずに止まる |
| T-54 | jar が 2 個以上で、何も変えずに止まる（ファイル名を全部出す） |
| T-55 | `dist/` がないと、何も変えずに止まる |
| T-56 | `dist/` はあるが `index.html` がないと、何も変えずに止まる |
| T-57 | `-v`・`--diff` で流しても、記録に app.env の中身（住所・金庫の場所）が出ない |
| T-60 | 仕上げ済みの印がないと、changed がなくても再起動する |
| T-61 | S4a（app.env だけ書いて止めた）のあと流すと、changed がなくても再起動し、新しい値で動く |
| T-62 | S4b（unit だけ書いて止めた）のあと流すと、daemon-reload して再起動し、新しい unit で動く |
| T-63 | 画面のファイルの入れかえの途中で止めたあと流すと、中身がそろう |
| T-64 | S4d（Nginx の設定だけ置いて止めた）のあと流すと、reload して新しい設定で返事をする |
| T-65 | S4c（jar だけ置いた）・再起動の途中で止めたあと流すと、再起動して新しい jar で動く |
| T-66 | 仕上げ済みの印を書く前に止めたあと流すと、もう一度再起動し、最後に印を書く |
| T-67 | S3 に `--check` で流すと予定が 0 件 |
| T-68 | `--check` で流しても札が作られず、仕上げ済みの印も消えない。札があると `--check` も止まる |
| T-70 | 利用者のシェルを手で変えると nologin に戻る |
| T-71 | 新しい jar で再起動し、新しい起動時刻になる |
| T-72 | jar を送っている途中で止めても、壊れた app.jar が残らない |
| T-73 | 権限を手で変えると戻る |
| T-74 | DB の値を変えると app.env が変わり再起動する |
| T-75 | app.env を手で書きかえると戻して再起動する |
| T-76 | unit を直すと daemon-reload して再起動する |
| T-77 | 手で disable にすると enable に戻る |
| T-78 | 新しい dist で入れかわり、古いファイルが消え、アプリは再起動しない |
| T-79 | html に手で足したファイルが消える |
| T-80 | ひな形に文法まちがいを入れると、前の設定に戻して止まり、Nginx は前の設定のまま返事をする |
| T-81 | ひな形を直すと reload する |
| T-82 | default.conf を手で書きかえると戻して reload する |
| T-83 | `--tags restart` で再起動だけし、ほかは変えない |
| T-84 | アプリを手で止めると起こす |
| T-85 | アプリが起きない（偽の金庫が失敗を返す）と、2 分で止まり記録を出す |
| T-86 | 古いアプリのまま（再起動を抜いた作りにした場合）を、起動時刻の確かめで見つける |
| T-87 | 待ちの上限を短くして、ちょうどで止まる |
| T-88 | 仕上げ済みの印がない相手（S0・S1・S2・S4a〜S4d）に `--tags restart` で流すと、何も変えずに止まり、`--tags` なしで流すよう出る |
| T-89 | Nginx を手で止めると起こす |
| T-90 | 箱を再起動した直後（つながるまで待って）流すと、アプリと Nginx が自動で起きていて changed=0 |
| T-91 | `taskmanagement` の利用者で app.env に書けない・/opt に書けない |
| T-92 | 箱の SSH が 172.31.240.1 だけで待ち、パスワードと root で入れない |
| T-93 | `git check-ignore ansible/inventory/ec2.yml` が当たる |
| T-95 | ansible-lint が 0 件（CI の infra） |
| T-96 | 利用者 `taskmanagement` だけがある箱（S4 の手前で止まった）に流すと、続きを入れて動く |
| T-97 | ちがう鍵で流すと、最初で止まり、何も変えていない |
| T-98 | ちがう住所で流すと、最初で止まり、何も変えていない |
| T-99 | `git ls-files --eol` で、3.5 のファイルが LF（`i/lf`）になっている |
| T-100 | ひな形に文法まちがいを入れても `--check` は通る（見えないことを確かめ、文書の注意書きと合っていること） |
| T-101 | 入口の台本で流したとき、`ansible --version` の `config file =` が `ansible/ansible.cfg` を指す |
| T-102 | 箱の systemd が動いている（`systemctl is-system-running` が running か degraded）。台本の最初にも同じ確かめを置き、ちがえば箱の作りの失敗として止まる（止まる側は、動いていない箱を台本から作れないので流して確かめない。PR 前のレビューで台本の文を読んで確かめる） |
| T-103 | S5（アプリが落ちている）に `--tags restart` で流すと、アプリが起きる |
| T-104 | S7（default.conf を手で書きかえた）に `--tags restart` で流すと、アプリは再起動するが default.conf は手で変えたまま |
| T-105 | S9（箱を再起動した直後）に `--tags restart` で流すと、再起動して起動時刻が新しくなる |
| T-106 | S3 に `--tags restart` で流して、アプリが起きずに止まる（偽の金庫が失敗）と、仕上げ済みの印が消え、札が残る。直して札を消し、ふつうに流すと、必ず再起動して印を書く |

本物の EC2 では、T-01・T-03・T-83 だけを 1 回ずつ流し、片づける（費用。毎日 destroy の決まり）。本物でしか確かめられない T-33 も、swap を一時的に外せば EC2 を壊さずに試せるので、同じ回に流す。

**結果（2026-12-19）**：練習用の箱で全 70 本が合格したあと、`terraform apply` で作った EC2（t4g.micro）と RDS に、WSL から入口の台本（`ansible/deploy.sh ec2`）で流した。

| テスト | 結果 |
| --- | --- |
| T-01 | 合格。終わりの数字 0・changed=16・165 秒（user_data の終わりを待つ時間をふくむ）。持ち主・権限は 3.9 の表のとおり、html の外れ 0 件、dist と同じ中身、swap 1GB、`/api/health` が UP（本物の RDS につながっている）、札なし・印あり。家の PC から `http://<EC2>/` が 200。`-v` なしの記録に DB の住所・金庫の場所は 0 行 |
| T-03 | 合格。changed=0、アプリの起動時刻が変わらない |
| T-83 | 合格。changed=1（再起動だけ）、起動時刻が新しくなり UP、印あり・札なし。そのあとのふつうの回は changed=0。置いたあとの下見も changed=0 |
| T-33 | 合格。`swapoff -a` で swap を一時的に外して流すと、終わりの数字 0 以外で「swap がありません」と出て止まり、何も変えず（jar・app.env・default.conf・起動時刻・印が同じ）、札も外れた。`swapon -a` で戻したあとの回は changed=0 |

Session Manager の通路・ホスト鍵（accept-new）・合いことばつきの鍵（ssh-agent）は、どれもこの回で通った。

## 8. ほかに直すもの（同じ PR）

| ファイル | 直すこと |
| --- | --- |
| `deploy/install.sh` | 消す（S2 を作る古い手順は test.sh の中に持つ。決めたこと 10） |
| `ansible/deploy.sh` | 新しく作る（3.7）。CI の ShellCheck の対象に足す |
| `.github/workflows/ci.yml` | infra ジョブに ansible-lint を足す。56 行のコメントを直す。ShellCheck は `deploy/start.sh` だけになる。**ジョブの名前 `infra（Terraform・TFLint・Trivy・ShellCheck）` は変えない**（変えると、ルールセット `protect-master` の必須チェックが来なくなり、どの PR もマージできなくなる） |
| `.claude/skills/infra-check/SKILL.md`・`~/.claude/skills/infra-check/SKILL.md` | ansible-lint を足す。install.sh の説明を直す |
| `infra/main.tf` 4 行・`infra/outputs.tf` 25・30 行 | 「deploy/install.sh に渡す」を「ansible/inventory/ec2.yml に書く」に |
| `.gitattributes` | 3.5 のとおり |
| `要件定義書.md` No.25 | 置き方の段落を、Ansible の手順に書きかえる |
| `README.md` | 設計書の一覧にこの設計書を足す。使っている道具に Ansible を足す |

## 9. 作る前に確かめたこと（2026-12-18、使い捨ての箱で確かめ、片づけ済み）

| 確かめたこと | 結果 | 設計書への影響 |
| --- | --- | --- |
| ansible-core 2.20.1 が、相手の Python 3.9（Amazon Linux 2023 の 3.9.25）で動くか | **動く**。ping・setup・file・systemd・dnf が通り、古い版の注意も出ない。Python は `/usr/bin/python3.9` が自動で選ばれる | `python_supported_min` は 3.9 のまま |
| `ANSIBLE_CONFIG` で指せば、Windows のフォルダーの `ansible.cfg` が読まれるか | **読まれる**（`config file =` にその場所が出て、書いた値が効く）。指さないと「だれでも書ける場所」の警告が出て `config file = None` | 3.6・3.7 のとおり（入口の台本で必ず指す） |
| Docker Desktop の上で、systemd と守りの設定が効くか | `privileged` なしでは systemd が起動できない。`privileged`＋`cgroup: private` で `running` になり、`ProtectSystem=full`（/etc に書けない）・`ProtectHome`（/home が見えない）・`PrivateTmp`（/tmp が自分だけ）・`StateDirectory`（書ける）が**全部効く** | 3.3 に箱の起動の設定と、`privileged` を使う理由を書いた |
| Avast が WSL からの通信を邪魔しないか | WSL から AWS の入口（SSM・STS）へ https が証明書のエラーなしで届く | 本物の SSM の通路（`aws ssm start-session`）は、WSL に AWS CLI と session-manager-plugin を入れて、本物の EC2 を作ったとき（T-01）に確かめる。WSL にはまだ入っていない（3.4） |
