# 練習用の箱（設計書 3.3）
#   本物の EC2（Amazon Linux 2023）に、user_data が入れるもの（Java 21・Nginx 1.30）と同じものを入れた箱。
#   Ansible の手順書を、本物の EC2 を作らずに何度でも試すために使う。手順書が入れるもの（利用者・jar・設定）は入れない。
#   立て方・止め方は compose.yml の先頭を見る
FROM amazonlinux:2023

# systemd（アプリと Nginx を動かし続ける係）・sshd（Ansible の入口）・sudo（ec2-user が root になる）・
# python3（Ansible が相手で動かす）と、本物の EC2 に最初からある道具（iproute の ss は 12 段が 8080 番の持ち主を見るのに使う）
#   rsync は入れない（本物の user_data も入れない。箱にだけあると「練習では通るのに本物で失敗する」ため）
RUN dnf -y install systemd openssh-server sudo python3 shadow-utils \
      procps-ng util-linux findutils tar gzip unzip which iproute \
 && dnf clean all

# user_data の 2. と同じ：Java 21（Amazon Corretto）
RUN dnf -y install java-21-amazon-corretto-headless && dnf clean all

# user_data の 3. と同じ：Nginx 1.30（nginx.org の公式の配り場から）
RUN printf '%s\n' \
      '[nginx-stable]' \
      'name=nginx stable repo' \
      'baseurl=https://nginx.org/packages/amzn/2023/$basearch/' \
      'gpgcheck=1' \
      'enabled=1' \
      'gpgkey=https://nginx.org/keys/nginx_signing.key' \
      'module_hotfixes=true' > /etc/yum.repos.d/nginx.repo \
 && dnf -y install 'nginx-1.30.*' \
 && dnf clean all \
 && systemctl enable nginx

# 本物の EC2 と同じ利用者：ec2-user はパスワードなしで sudo できる。ログインは鍵だけ
RUN useradd -m ec2-user \
 && echo 'ec2-user ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/90-ec2-user \
 && chmod 440 /etc/sudoers.d/90-ec2-user \
 && install -d -o ec2-user -g ec2-user -m 700 /home/ec2-user/.ssh

# SSH の守り：鍵だけ・root は入れない（T-92）
RUN printf '%s\n' \
      'PasswordAuthentication no' \
      'KbdInteractiveAuthentication no' \
      'PermitRootLogin no' > /etc/ssh/sshd_config.d/10-practice.conf \
 && systemctl enable sshd

# 偽の金庫・偽の cloud-init（練習用の箱にだけ置く）。目印のファイル（設計書 3.2）
COPY fake-aws /usr/local/bin/aws
COPY fake-cloud-init /usr/local/bin/cloud-init
COPY practice-pubkey.service /etc/systemd/system/practice-pubkey.service
RUN chmod 755 /usr/local/bin/aws /usr/local/bin/cloud-init \
 && systemctl enable practice-pubkey \
 && echo 'この箱は Ansible の練習用です（設計書 3.2）' > /etc/taskmanagement-practice

# 箱の通信は Docker が用意するので、systemd-networkd は箱の線を知らない。
# 「通信がつながるまで待つ」係がいつまでも待ち（2 分）、Nginx やアプリ（network-online.target のあと）の起動が遅れるので、この係だけ止める
RUN systemctl mask systemd-networkd-wait-online.service

# 箱には画面がないので、画面の前で「ログイン：」と聞く係（getty）も止める。
# privileged の箱では /dev/tty1 が Docker Desktop の仮想機械の画面なので、動かすと起き直しをくり返して失敗し（degraded）、
# ほかの環境の画面にも触れてしまうため。本物の EC2 では止めない（手順書では触らない）
RUN systemctl mask getty@tty1.service

# systemd を最初のプログラムとして動かす。止めるときの合図も systemd の決まりに合わせる
STOPSIGNAL SIGRTMIN+3
CMD ["/sbin/init"]
