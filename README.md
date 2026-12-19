# Task Management
Task Management Project
要件を定義をする際は小さく段階的に進める
AIが先に進めようとする場合も止めて計画を立てることのほうが重要
顧客の求めるものを汲んでモノを作ろうとするがもともとシステム的に意味がない場合もある
Javaとspringbootを使えると企業が採用しやすい。データにもあらわれている

## 技術スタック

詳しい要件は [要件定義書.md](要件定義書.md) を参照。

## 設計書・ドキュメント

| ドキュメント | 内容 | 状態 |
| --- | --- | --- |
| [要件定義書.md](要件定義書.md) | 作るものの要件、API の一覧、後回しの記録 | 実装済み |
| [backend/DB設計書.md](backend/DB設計書.md) | テーブルの定義、入力チェック、Flyway の記録 | 実装済み |
| [backend/構成表.md](backend/構成表.md) | ファイルの一覧、API の一覧 | 実装済み |
| [docs/二重送信の設計書.md](docs/二重送信の設計書.md) | 2 回届いた・同時に届いた通信の扱い（番号札・削除・書き込みの順番）と、確かめる場面の一覧（イシュー #69） | 実装済み |
| [docs/Ansible の設計書.md](docs/Ansible%20の設計書.md) | EC2 の中の準備（利用者・置き場所・設定・起動）を Ansible で行う決まり（札・仕上げ済みの印・再起動だけの印）と、練習用の箱で確かめる場面の一覧（イシュー #73） | 実装済み（練習用の箱で 80 本合格。本物の EC2 でも T-01・T-03・T-33・T-83 が合格〔PR 前のレビューの直しのあとに確かめ直した〕） |
| [docs/同時編集の設計書.md](docs/同時編集の設計書.md) | 2 つの画面で同じカード・列を変えたときの扱い（版の番号で古い画面からの書き込みを止める・ボードの番号）と、確かめる場面の一覧（イシュー #71） | 実装済み |

### フロントエンド（`frontend/`）

| 区分 | 技術 | バージョン |
| --- | --- | --- |
| 実行環境 | Node.js | 24.22.0（LTS） |
| フレームワーク | React（画面を作る `react`・ブラウザに表示する `react-dom`） | 19.3.1 |
| 言語 | TypeScript | 7.0.2 |
| ビルドツール | Vite | 8.3.5 |
| ビルドツールの部品 | @vitejs/plugin-react（Vite で React を動かす） | 6.1.2 |
| パッケージ管理 | npm | 11.19.1 |
| ドラッグ＆ドロップ | dnd-kit（@dnd-kit/core・@dnd-kit/sortable） | 6.3.1・10.0.0 |
| スタイリング | Tailwind CSS（`tailwindcss`・Vite で使うための `@tailwindcss/vite`） | 4.3.3 |
| 静的解析 | oxlint | 1.89.0 |
| 本番で画面を配る | Nginx（ビルドした画面のファイルを配り、`/api` をバックエンドに回す。設定は `nginx/default.conf.template`。手元では Docker の `nginx:1.30`（公式の安定版）で試す。EC2 に入る版は、EC2 を作るときに確かめてそろえる） | 1.30 |

### バックエンド（`backend/`）

| 区分 | 技術 | バージョン |
| --- | --- | --- |
| 言語 | Java | 21（Eclipse Temurin 21.0.12.1、LTS） |
| フレームワーク | Spring Boot | 4.1.1 |
| ビルドツール | Gradle | 9.8.2（`gradlew`ラッパー経由） |
| ビルドツールの部品 | io.spring.dependency-management（Spring Boot が決めた組み合わせで部品を取り寄せる Gradle のプラグイン。`build.gradle` で直接指定） | 1.1.7 |
| API形式 | REST API | - |
| 静的解析 | PMD（Gradle の `pmd` プラグイン、規則は quickstart） | 7.28.0 |
| 書き方のチェック | Checkstyle（Gradle の `checkstyle` プラグイン、規則は `config/checkstyle/checkstyle.xml`） | 14.3.0 |

主要な部品（ライブラリ）。Spring Boot 4.1.1 が組み合わせを決めて自動で取り寄せているもの。

| 区分 | 技術 | バージョン |
| --- | --- | --- |
| Web（REST API） | Spring Web MVC | 7.0.9 |
| Webサーバー（組み込み） | Apache Tomcat | 11.0.24 |
| JSON変換 | Jackson | 3.1.5 |
| DBアクセス | Spring Data JPA | 4.1.1 |
| DBアクセス（ORM） | Hibernate ORM | 7.4.5 |
| DBアクセス（決まりの本体） | Jakarta Persistence（`@Entity`・`@Column` など） | 3.2.0 |
| DB接続プール | HikariCP | 7.0.2 |
| DBドライバ | PostgreSQL JDBC Driver | 42.7.13 |
| 入力チェック | Hibernate Validator | 9.1.3 |
| 入力チェック（決まりの本体） | Jakarta Validation（`@NotNull`・`@Valid` など） | 3.1.1 |
| テーブルの変更の記録 | Flyway（`spring-boot-starter-flyway` 4.1.1・`flyway-database-postgresql`） | 12.4.0 |
| ヘルスチェック | Spring Boot Actuator（`spring-boot-starter-actuator`。入口は `/api/health`。外に見せるのは health だけ） | 4.1.1 |
| ログ | SLF4J（書く窓口）・Logback（実際に書き出す） | 2.0.18・1.5.38 |
| テスト | JUnit Jupiter | 6.0.3 |
| テスト（結果の確かめ） | AssertJ（`assertThat`） | 3.27.7 |
| テスト（API を呼ぶ道具） | Spring Test（`MockMvcTester`） | 7.0.9 |
| テスト（使い捨ての DB） | Testcontainers（`testcontainers-postgresql`・`testcontainers-junit-jupiter`） | 2.0.5 |
| テスト（Testcontainers と Spring Boot をつなぐ） | `spring-boot-testcontainers` | 4.1.1 |

### データベース

| 区分 | 技術 | バージョン |
| --- | --- | --- |
| RDBMS | PostgreSQL（Dockerコンテナ、ポート5432） | 17.11（`docker-compose.yml`・テストの指定は `postgres:17`。コンテナを作り直すと、17 系の最新になる） |

### 開発ツール

| 区分 | 技術 | バージョン |
| --- | --- | --- |
| バージョン管理 | Git | 2.56.0 |
| コンテナ | Docker（Docker Desktop。DB と、テストの Testcontainers と、本番の形を試す Nginx が使う） | 29.8.0 |
| リポジトリホスティング | GitHub | - |
| 自動チェック（CI） | GitHub Actions（`.github/workflows/ci.yml`。PR と master へのプッシュで、フロントの lint・build と、バックエンドの `./gradlew check`（コンパイル・PMD・Checkstyle・テスト）と、AWS の設計図とデプロイの手順の品質チェック（`terraform fmt`・`validate`・TFLint・Trivy・ShellCheck・ansible-lint）を動かす） | actions/checkout v7・actions/setup-node v7・actions/setup-java v6・gradle/actions/setup-gradle v6・Docker イメージ hashicorp/terraform 1.17.0・ghcr.io/terraform-linters/tflint v0.64.0（AWS のルール 0.49.0）・aquasec/trivy 0.76.1・ansible-lint 26.1.1 |
| AWS の操作 | AWS CLI（`aws login --profile dothething` でログインする。リージョンは ap-southeast-2） | 2.37.9 |
| IaC（設計図で AWS を作る） | Terraform（`infra/`。`main.tf`：provider の設定・`variables.tf`：変数・`vpc.tf`：VPC・`outputs.tf`：作ったあとに見せる値。台帳（state）はこの PC の中に置き、Git に入れない。AWS 用の provider は hashicorp/aws。バージョンは `infra/.terraform.lock.hcl` に固定） | 1.17.0・hashicorp/aws 6.67.0 |
| EC2 の中の準備 | Ansible（アンシブル。`ansible/`。WSL の Ubuntu から流す。入口は `ansible/deploy.sh practice\|ec2`。練習は手元の Docker の箱 `ansible/practice/`。決まりは [docs/Ansible の設計書.md](docs/Ansible%20の設計書.md)） | ansible-core 2.20.1・ansible-lint 26.1.1 |

## 起動方法

- DB・バックエンド：[backend/構成表.md](backend/構成表.md) の「起動手順」
- フロントエンド：[frontend/README.md](frontend/README.md) の「起動手順」
- 本番（AWS）と同じ形で試す：DB とバックエンドを起動してから、`frontend` で `npm run build` → ルートで `docker compose --profile nginx up -d` → `http://localhost` を開く。Vite の代わりに Nginx（80 番）が画面を配り、`/api` をバックエンドに回す（[nginx/default.conf.template](nginx/default.conf.template)）。コードを変えたら、もう一度ビルドする。止めるときは `docker compose --profile nginx stop nginx`

## 品質チェックで見つかった問題（2026-09-27）

要件定義書・各種ドキュメントを踏まえて、React／Spring Boot の標準から外れる所や、良くない実装を洗い出した（イシュー #17）。
「こんな問題があった」という記録として残し、あとで同じ間違いをしないための振り返りに使う。

重さの目安：**高**＝データがおかしくなる・500 エラーになる／**中**＝標準のやり方から外れる・条件によっては困る／**低**＝小さな改善

### この PR で直したもの

| # | 重さ | 場所 | どんな問題だったか | 起きていたこと | 直し方 |
|---|---|---|---|---|---|
| 1 | 高 | `ReorderRequest.java`、`TaskController.reorder` | 並び替え API に入力チェック（`@Valid`）がなかった | `"status": "abc"` がそのまま DB に入り、どの列にも出ない行方不明のタスクになる。`orderedIds` を省くと 500 | `@NotNull`・`@Pattern` を付け、Controller に `@Valid` を付けた（400 を返す） |
| 2 | 高 | `TaskRequest.java`、`TaskPatchRequest.java`、画面の入力欄 | タスク名の長さに上限がなかった | DB の列は `varchar(255)` なので、256 文字以上だと DB への保存で失敗し 500 | `@Size(max = 255)`（400 を返す）と、画面の `maxLength={255}` |
| 3 | 高 | `TaskService.java` | `@Transactional` がなかった | 並び替えの途中で失敗すると、一部のカードだけ番号が書き換わった状態が残りうる | クラスに `@Transactional`、読み取りに `readOnly = true` |
| 4 | 中 | `TaskController.java` | 削除だけ Controller が Repository を直接呼んでいた | Service の `@Transactional` などの決まりが、削除にだけ効かない | Service に `deleteTask` を作り、Controller は Service だけを使う |
| 7 | 中 | `application.properties` | 不要な設定（dialect・driverClassName）があり、open-in-view が未設定 | 起動するたびに WARN が2件出ていた | 不要な設定を消し、`spring.jpa.open-in-view=false` を明示（WARN 0 件） |
| 8 | 中 | `application.properties` | DB のパスワードをファイルに直書きしていた | 本番で使うと、公開されるファイルにパスワードが載る | `${DB_PASSWORD:postgres}`（環境変数があればそれを使う） |
| 12 | 中 | `App.tsx` | 検索の結果が、頼んだ順に届く前提になっていた | 検索を続けて押すと、先に頼んだ古い結果があとから届いて、新しい結果を上書きしうる | 取得ごとに番号を付け、最後に頼んだものの結果だけを使う |
| 13 | 中 | `TaskCard.tsx` | カード全体に dnd-kit のキーボード操作が付いていた | ○・✎・× にフォーカスして Enter／Space を押すと、ボタンが押されずドラッグが始まった（**ブラウザで起きることを確認済み**） | ボタンで押したキーを `stopPropagation()` でカードに伝えない |
| 14 | 低 | `TaskService.java`、`TaskRepository.java` | 新しいカードの番号を決めるのに列の全件を読み、並び替えは二重ループだった | 列のカードが増えるほど、むだな読み込みと計算が増える | 一番下の1件だけを取る（`findTopByStatusOrderBySortOrderDesc`）。並び替えは ID → タスクの Map |
| 17 | 低 | `AddTaskForm.tsx`、`Column.tsx`、`Board.tsx` | セレクトの値を `as` で決めつけていた | 選択肢を書き間違えても、TypeScript が気づけない | 選択肢の一覧から探して型を決める。dnd-kit の id の `as` は、理由をコメントに書いて残した |
| 18 | 低 | `backend/DB設計書.md` | 並び順を計算するのを「TaskController」と書いていた。入力チェックの表が足りなかった | ドキュメントがコードと食い違っていた | TaskService に訂正し、API ごとの入力チェックを全部書いた |
| 19 | 低 | `build.gradle`、`BackendApplicationTests.java` | 字下げがタブとスペースで混ざっていた | ファイルによって見た目がそろわない | 4スペースにそろえた |

あわせて、同じことが起きにくいように仕組みを入れた。

- oxlint に React 定番の規則（effect の依存の書き漏れ）を足し、警告でも失敗にした（`App.tsx` の書き漏れを1件見つけて直した）
- バックエンドに PMD を入れた（空のメソッドの理由の書き漏れなど3件を見つけ、2件を直し、的外れな1件は理由を書いて止めた）
- GitHub Actions で、PR ごとにこれらのチェックが自動で動くようにした

### あとの PR で直したもの

| # | 重さ | 場所 | どんな問題だったか | 直し方 | イシュー |
|---|---|---|---|---|---|
| 5 | 中 | `TaskController.java` | DB の形（エンティティ `Task`）をそのまま API の返事にしていた。DB の形を変えると、画面への返事の形も勝手に変わってしまう | 返事専用の型（DTO）`TaskResponse` を作り、Controller はそれに詰め替えて返す。返事の中身は変わらないことを、変更の前後で比べて確かめた | #21 |
| 6 | 中 | `Task.java`、各 Request | status・priority を文字列＋正規表現で持っていた。Java のコードの中では `"tood"` のような書き間違いも作れてしまう | enum（`TaskStatus`・`TaskPriority`）にした。JSON と DB では今までどおり小文字（`@JsonValue`・`@JsonCreator` と AttributeConverter） | #21 |
| 10 | 低 | バックエンド全体 | エラーの返事の形がばらばらで、どの項目がなぜだめかが書かれていなかった。Controller の 404 は中身が空だった。エラーを1か所で受け止める仕組みがなかった | グローバル例外ハンドラー（`GlobalExceptionHandler`）で、すべてのエラーを ProblemDetail の形にそろえた。入力チェック違反は `errors` に理由を入れる。Controller は 404 を自分で作らず `TaskNotFoundException` を投げる | #23 |
| 16 | 低 | `App.tsx`、`taskApi.ts` | どの失敗でも「バックエンドが起動しているか確認」と出ていた（入力ミスの 400 でも） | 失敗を `ApiError`（status と ProblemDetail）で受け取り、つながらない・入力ミス（理由つき）・見つからない・サーバーのエラーでメッセージを分けた。見つからないときはカードを一覧から外す | #23 |
| 11 | 中 | `BackendApplicationTests.java` | テストが起動中の Docker の DB に依存していた。テストも起動を確かめる1件だけだった | Testcontainers で、テストのたびに使い捨ての PostgreSQL を用意する（開発用の DB は使わない）。API のテスト（`TaskApiTest`）を9件足した（登録・並び替え・削除と、入力ミスの 400・見つからない 404）。GitHub Actions でも `./gradlew check` でテストを流す | #24 |
| （19 の再発防止） | 低 | バックエンド全体 | 字下げなどの「書き方の決まり」を自動でチェックしていなかった（#19 は目で見て見つけた。PMD では見つけられない） | Checkstyle を入れた（タブ文字、1行120文字まで、import、名前の付け方、`{ }` の付け忘れなど）。今のコードに違反は0件 | #24 |
| 9 | 中 | `application.properties` | 起動のたびに Hibernate がテーブルを自動で直していた（`ddl-auto=update`）。いつ何を変えたかが残らず、本番では思わぬ変更が起きる危険があった | Flyway を入れ、今のテーブルを最初の SQL ファイル（`V1__create_tasks_table.sql`）として記録した。Hibernate は確かめるだけ（`ddl-auto=validate`）。今あるデータ入りの DB は baseline で「V1 まで済み」とみなし、データを消さずに切り替えた | #25 |
| 15 | 低 | `TaskCard.tsx` | 編集画面を、開いた時点のカードの位置に固定して表示していた。スクロールや画面サイズの変更でずれる | React の `createPortal` で編集画面を body の直下に出し、編集中はスクロール・画面サイズの変更のたびにカードの位置を測り直す | #26 |
| （B の作業中に発見） | 低 | `App.tsx` | 並び替えの保存に失敗すると、DB の状態を取り直した `loadTasks` がエラーのメッセージを消してしまい、赤い字が一瞬で消えた | `loadTasks` はメッセージを消さず、検索を始めたときだけ消すようにした | #26 |

### 今後の候補（別の PR で直す）

品質チェックで別の PR にしたものは、すべて直した（上の「あとの PR で直したもの」）。

※ 読み上げソフトへの対応（jsx-a11y の指摘）と、削除の確認に `window.confirm` を使うことは、このアプリの方針として決めているので、問題として扱っていない。

## 品質チェックで見つかった問題（2回目・2026-10-02）

1回目のあとに入った大きな変更（#35 検索・絞り込みと並び順の小数化、#36 書き出し・読み込み、#38 列の追加・削除）を、まとめて見直した（イシュー #47）。番号は1回目の続き（#20 から）。重さの目安は1回目と同じ。「高」はなかった。

あわせて、今後の課題で AWS に置く（デプロイする）可能性があるため、「AWS に置くときに困る所」も探した。

### この PR で直したもの

| # | 重さ | 場所 | どんな問題だったか | 起きていたこと | 直し方 |
|---|---|---|---|---|---|
| 20 | 中 | `TaskCard.tsx`、`types/task.ts` | ✎ の保存（PUT）で、画面が覚えている列（columnId）も送っていた | 別のタブ・端末でカードを動かしたあとに編集を保存すると、カードが元の列に戻された | タスクの中身だけの型 `TaskContent` を作り、編集では列を送らない（サーバーは今の列のまま残す）。この動きを確かめるテストを足した |
| 22 | 低 | `columnApi.ts` | 列の削除で、404（もうない）を失敗として扱っていた | 別のタブで先に消した列の × を押すと、「見つかりません」と出るのに列が画面に残った | タスクの削除と同じく、404 も成功として扱う |
| 23 | 低 | `GlobalExceptionHandler.java` | JSON を読めないときのメッセージが、columnId・priority の話だけだった | 壊れたファイルを読み込むと、関係ない項目の話が出て、何を直せばよいか分かりにくかった | JSON の形と項目の値を確かめるよう案内する文にした。テストで文も確かめる |
| 24 | 低 | `BoardColumnService.java` | 列の 404 を、その場で `ResponseStatusException` で作っていた（タスクは専用の例外） | 404 を作る場所がタスクと列でばらばらだった（返事の中身は同じ） | `ColumnNotFoundException` を作り、`GlobalExceptionHandler` の1か所で 404 にする（リファクタリング。前からある 404 のテストで、返事が変わらないことを確かめた） |
| 25 | 低 | `BoardColumnService.java` | 列の削除で、「タスクがないか確かめる」と「消す」の間のすき間を考えていなかった（レースコンディション） | そのすき間にほかの端末がタスクを足すと、DB の外部キーに止められて 500 になった（データは壊れない） | 消す命令をその場で DB に送り（`flush`）、止められたら同じ 409 を返す。確かめの手順を一時的に外して、既存の 409 のテストが通ることも確かめた |
| 26 | 低 | `要件定義書.md` | 9節に「キーボードだけでのカード移動には対応しない」とあったが、実際は動かせた。5.2節の最後の「v2以降は未着手」も古かった | ドキュメントがコードと食い違っていた | 今の動き（Space でつかむ → 矢印キー → Space で置く）に合わせて書き直した（ブラウザで動くことを確かめた） |
| 27 | 低 | `DataButtons.tsx` | 読み込みの確認文が、タスクのことしか言っていなかった | #38 から列も置き換わるのに、それが伝わらなかった | 「今の列とタスクは全部消え…」にした |
| 28 | 低 | `TaskCard.tsx` | 空白だけの行があった | 動きには関係ない | 空にした |

### 今後の候補（別の PR で直す）

イシューはまだ作らず、[要件定義書.md](要件定義書.md) 5.2節に残した。取りかかるときにイシューを作る。

| # | 重さ | どんな問題か | いつ直すか |
|---|---|---|---|
| 21 | 中 | 2つの端末で同じものを同時に変えると、あとから保存したほうが黙って上書きする（後勝ち） | **直した**（イシュー #71）：版の番号で、古い画面からの書き込みを 409 で止める（ボードの番号で、DB の作り直しのあとの書き込みも止める。[docs/同時編集の設計書.md](docs/同時編集の設計書.md)） |
| 29 | — | 本番には Vite がないので、画面のファイルの配り方と、`/api` の届け方を決める必要がある | **直した**（イシュー #53）：Nginx が画面を配り、`/api` を Spring Boot に回す |
| 30 | — | 「今日」をサーバーの時計で決めている。AWS のサーバーはふつう世界標準時なので、日本の朝9時まで「今日」がずれる | **直した**（イシュー #55）：日本時間の時計 `ClockConfig` で「今日」を決める |
| 31 | — | DB の接続先・パスワードを、どの環境変数で渡すかが決まっていない | **直した**（イシュー #55）：環境変数 `DB_URL`・`DB_USERNAME`・`DB_PASSWORD` で渡す |
| 32 | — | サーバーが動いているかを外から確かめる入り口（ヘルスチェック）がない | **直した**（イシュー #55）：`GET /api/health`（Spring Boot Actuator） |
