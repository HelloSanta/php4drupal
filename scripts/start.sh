#!/bin/bash

FLAG_FILE="/initialized"

# root 一律沒有可用的密碼（#5093；每次啟動都設，已初始化過的容器也一樣）
usermod -p '*' root

if [ ! -e "$FLAG_FILE" ]; then
  ## 備註 如果有設定SSH key，就會自動啟動服務，並且把key寫入，讓外部可以通過ip跟port連到container裡面
  ## settings SSH
  if [ ! -z "$SSH_KEY" ]; then
    # root 不設可用的密碼（#5093）：以前這裡把 root 設成固定密碼，容器裡的網頁程序可以用 su 變成 root。
    # 密碼欄設成 *（任何密碼都比對不到，但不是鎖定的 !，sshd 的金鑰登入照常可用）。
    usermod -p '*' root
    #sed [-OPTION] [ADD1][,ADD2] [COMMAND] [/PATTERN][/REPLACEMENT]/[FLAG] [FILE]
    #s/樣板(PATTERN)/取代(REPLACEMENT)/
    sed -i 's/^#\?PermitRootLogin .*/PermitRootLogin prohibit-password/' /etc/ssh/sshd_config # root 只允許金鑰登入
    # 這個設定就是讓密碼登入無效
    echo 'PasswordAuthentication no' >> /etc/ssh/sshd_config
    # 只有 root 能用 ssh 登入（#5377）：網站帳號（myuser、www-data）就算家目錄被寫了 authorized_keys 也登不進來。
    # 部署、CI、n8n 都是用 root 金鑰登入，要用網站帳號跑的指令在裡面用 su。這段可能重跑（容器重啟），所以先檢查、不重複加。
    grep -qx 'AllowUsers root' /etc/ssh/sshd_config || echo 'AllowUsers root' >> /etc/ssh/sshd_config

    mkdir /var/run/sshd && chmod 0755 /var/run/sshd
    mkdir -p /root/.ssh/
    # 將 etc/pam.d/sshd 裡面設定為session optional pam_loginuid.so，為了支援可以使用ssh連到container
    sed 's@session\s*required\s*pam_loginuid.so@session optional pam_loginuid.so@g' -i /etc/pam.d/sshd
    echo "$SSH_KEY" > /root/.ssh/authorized_keys
  else
    sed -i '/^\[program:sshd\]/,/^command=\/usr\/sbin\/sshd -D/ s/^/;/' /etc/supervisord.conf
  fi

  ## Add id_ed25519 if exists.
  if [ ! -z "$SSH_ID" ]; then
    mkdir -p /root/.ssh/
    echo "$SSH_ID" > /root/.ssh/id_ed25519
    sed -i 's/\\n/\/g' /root/.ssh/id_ed25519 /root/.ssh/id_ed25519
    sed -i "s/\"//g" /root/.ssh/id_ed25519

    chmod 400 /root/.ssh/id_ed25519
  fi

  if [ ! -z "$UPLOAD_MAX_FILESIZE" ];then
    sed -i "s@upload_max_filesize = 10M@upload_max_filesize = ${UPLOAD_MAX_FILESIZE}M@g" /usr/local/etc/php/php.ini
  fi

  if [ ! -z "$POST_MAX_SIZE" ];then
    sed -i "s@post_max_size = 10M@post_max_size = ${POST_MAX_SIZE}M@g" /usr/local/etc/php/php.ini
  fi

  if [ ! -z "$MEMORY_LIMIT" ];then
    sed -i "s@memory_limit = 128M@memory_limit = ${MEMORY_LIMIT}M@g" /usr/local/etc/php/php.ini
  fi

  if [ ! -z "$MAX_INPUT_VARS" ];then
    sed -i "s@max_input_vars = 2000@max_input_vars = ${MAX_INPUT_VARS}@g" /usr/local/etc/php/php.ini
  fi

  if [ ! -z "$WEB_ROOT" ];then
    sed -i "s@DocumentRoot /var/www/html@DocumentRoot ${WEB_ROOT}@g" /etc/apache2/sites-available/000-default.conf
    sed -i "s@Directory /var/www/html@Directory ${WEB_ROOT}@g" /etc/apache2/apache2.conf
  fi

  # Set up UID and GID
  if [ ! -z "$HELLOSANTA_UID" ]; then
    usermod -u "$HELLOSANTA_UID" myuser
  fi

  if [ ! -z "$HELLOSANTA_GID" ]; then
    groupmod -g "$HELLOSANTA_GID" myuser
  fi

  git config --global --add safe.directory /var/www/html
  touch $FLAG_FILE
fi

# Start supervisord and services
exec /usr/bin/supervisord -n -c /etc/supervisord.conf
