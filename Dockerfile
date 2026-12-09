FROM php:8.6-apache-trixie

# Fail the build if the official base image is older than the latest release
# of PHP 8.6 when this tag was added: 8.6.0 (2026-11-19, TG-5253). Raise this
# floor together with php8.4-apache whenever a security release comes out.
RUN php -r 'exit(version_compare(PHP_VERSION, "8.6.0", "<") ? 1 : 0);'

# Upgrade Apache to the newest packaged build available for Debian 13 (trixie),
# pulling apache2 from trixie-proposed-updates when it carries a higher version
# than trixie / trixie-security.
#
# CVE-2026-49975 (mod_http2 HTTP/2 Bomb) is already fixed in trixie-security's
# 2.4.67-1~deb13u3 via DSA-6323-1 — but that is a backport that keeps the
# 2.4.67 version string. Vulnerability scanners that match on version string
# alone still flag 2.4.67 and demand apache2 >= 2.4.68, so we ship the real
# 2.4.68-1~deb13u1 Debian build that is staged in trixie-proposed-updates for
# the next trixie point release.
#
# The proposed-updates source is added only for this layer and removed before
# the layer ends, so no later apt layer sees it. No exact version is pinned:
# apt picks the highest available apache2 (priority 500), so this keeps working
# once 2.4.68 reaches trixie proper, and falls back to security's build if
# proposed-updates ever lacks apache2.
RUN set -eux; \
	echo 'deb http://deb.debian.org/debian trixie-proposed-updates main' \
		> /etc/apt/sources.list.d/proposed-updates.list; \
	apt-get update; \
	apt-get install -y --only-upgrade --no-install-recommends \
		apache2 \
		apache2-bin \
		apache2-data \
		apache2-utils \
	; \
	rm -f /etc/apt/sources.list.d/proposed-updates.list; \
	rm -rf /var/lib/apt/lists/*

# Upgrade every base package to the trixie-security builds (TG-5128, 2026-12-09:
# glibc 2.41-12+deb13u6 for CVE-2026-136270, together with OpenSSL and whatever
# else Debian has fixed since the official php image was last rebuilt). The
# official php:*-apache-trixie image is only rebuilt every few weeks, so without
# this layer a rebuild keeps the base image's old libc6 / libssl3t64. No version
# pin: every rebuild tracks the newest security builds from the default sources.
# (Replaces the OpenSSL-only --only-upgrade layer of TG-4913 / DSA-6465-1.)
RUN set -eux; \
	apt-get update; \
	DEBIAN_FRONTEND=noninteractive apt-get upgrade -y --no-install-recommends; \
	rm -rf /var/lib/apt/lists/*

# install the PHP extensions we need
RUN set -eux; \
	\
	if command -v a2enmod; then \
		a2enmod rewrite; \
		a2enmod headers; \
		a2enmod expires; \
	fi; \
	\
	savedAptMark="$(apt-mark showmanual)"; \
	\
	apt-get update; \
	apt-get install -y --no-install-recommends \
		libfreetype6-dev \
		libjpeg62-turbo-dev \
		libjpeg-dev \
		libpng-dev \
		libwebp-dev \
		libavif-dev \
		libxpm-dev \
		libpq-dev \
		libzip-dev \
		libsodium-dev \
		libldap2-dev \
		libxml2-dev \
		libonig-dev \
	; \
	\
	docker-php-ext-configure gd \
		--with-freetype \
		--with-jpeg=/usr \
		--with-webp=/usr \
		--with-xpm=/usr \
		--with-avif \
	; \
	\
# opcache is not in this list: since PHP 8.5 OPcache is compiled into PHP
# itself (always available, `php -m` lists "Zend OPcache"), so
# docker-php-ext-install opcache fails with "cp: cannot stat 'modules/*'".
# The opcache-recommended.ini settings below still apply (TG-5253).
# mbstring: the official php:8.6 image no longer builds it in (8.4 / 8.5
# do). Drupal 11 / 12 status report warns "Operations on Unicode strings are
# emulated" without it, so build it here (libonig-dev for the regex part).
# mysqli: Backup and Migrate connects to the database with mysqli. It was
# added for B&M in 2018 (052903b) and dropped when the Dockerfile was
# rewritten (c4af8a4).
	docker-php-ext-install -j "$(nproc)" \
		gd \
		pdo_mysql \
		mysqli \
		pdo_pgsql \
		zip \
		bcmath \
		exif \
		sodium \
		ldap \
		soap \
		mbstring \
	; \
	\
# reset apt-mark's "manual" list so that "purge --auto-remove" will remove all build dependencies
	apt-mark auto '.*' > /dev/null; \
	apt-mark manual $savedAptMark; \
	ldd "$(php -r 'echo ini_get("extension_dir");')"/*.so \
		| awk '/=>/ { print $3 }' \
		| sort -u \
		| xargs -r readlink -f \
		| sort -u \
		| xargs -r dpkg-query -S \
		| cut -d: -f1 \
		| sort -u \
		| xargs -rt apt-mark manual; \
	\
	apt-get purge -y --auto-remove -o APT::AutoRemove::RecommendsImportant=false; \
	rm -rf /var/lib/apt/lists/*

# set recommended PHP.ini settings
# see https://secure.php.net/manual/en/opcache.installation.php
RUN { \
	echo 'opcache.memory_consumption=128'; \
	echo 'opcache.interned_strings_buffer=16'; \
	echo 'opcache.max_accelerated_files=4000'; \
	echo 'opcache.revalidate_freq=60'; \
	echo 'opcache.fast_shutdown=1'; \
	} > /usr/local/etc/php/conf.d/opcache-recommended.ini

# Enable output_buffering
RUN echo 'output_buffering=4096' > /usr/local/etc/php/conf.d/output_buffering.ini


# Install the PECL extensions memcached and APCu.
# The official php:8.6 image no longer ships pecl / pear (8.4 and 8.5 still
# do), so download the newest *stable* release of each from pecl.php.net
# (same version `pecl install` would pick: rest/r/<ext>/stable.txt) and build
# it with docker-php-ext-install (TG-5253).
# memcached is configured with the same choices as the pecl prompts on the
# other tags: libmemcached in /usr, sessions and SASL on, igbinary / msgpack /
# json serializers off. libssl-dev is required because libmemcached.pc
# declares Requires: libcrypto.
# APCu：Drupal core 偵測到 APCu 就會把 bootstrap、config、discovery 快取放在 APCu（ChainedFastBackend），
# 每個請求少查很多次資料庫。沒有它的話這些快取全部走 MySQL（2026-10-10 量到 gogriffins 9 天查了 179 萬次 cache_config）。
RUN set -eux; \
	apt-get update; \
	apt-get install -y libmemcached-dev libssl-dev zlib1g-dev; \
	docker-php-source extract; \
	for ext in memcached apcu; do \
		v="$(curl -fsSL "https://pecl.php.net/rest/r/${ext}/stable.txt")"; \
		mkdir -p "/usr/src/php/ext/${ext}"; \
		curl -fsSL "https://pecl.php.net/get/${ext}-${v}.tgz" \
			| tar -xz --strip-components=1 -C "/usr/src/php/ext/${ext}"; \
		echo "${ext} ${v}"; \
	done; \
	docker-php-ext-configure memcached --with-libmemcached-dir=/usr --enable-memcached-session --enable-memcached-sasl; \
	docker-php-ext-install -j "$(nproc)" memcached apcu; \
	docker-php-source delete; \
	{ echo 'apc.shm_size=64M'; echo 'apc.enable_cli=0'; } > /usr/local/etc/php/conf.d/apcu.ini; \
	php -m | grep -qx memcached; php -m | grep -qx apcu

# Install openssh && nano && supervisor && git && unzip
RUN apt-get update && apt-get install -y openssh-server nano supervisor git unzip

# Install mysql-clients && rsync. In order to sync database with the container
RUN apt-get install -y rsync default-mysql-client

# Disable SSL by default for the bundled MariaDB client.
#
# Trixie's default-mysql-client is MariaDB 11.8+, whose mysql / mysqldump enable
# `--ssl-verify-server-cert` and TLS-PREFERRED by default. Every Hello Santa
# Drupal stack runs an internal MySQL / Percona server without an SSL listener,
# so the new default breaks `drush sql-dump`, `mysqldump` backups, and any CI
# `Backup Process` job with "TLS/SSL error: SSL is required, but the server
# does not support it".
#
# A simple `/etc/mysql/conf.d/disable-ssl.cnf` is NOT enough — drush invokes
# `mysqldump --defaults-file=/tmp/drush_XXX` which explicitly bypasses all
# system config files. The only universal fix is to wrap the binaries so the
# `--ssl=0` flag is appended unconditionally. Appended (not prepended) because
# `mariadb-dump` requires `--defaults-file` as the very first arg.
#
# Trixie's `default-mysql-client` is MariaDB 11.8+, which ships the canonical
# binaries as `mariadb` / `mariadb-dump` while `mysql` / `mysqldump` are kept
# only as compatibility symlinks. Drush 13 on Trixie picks the `mariadb*`
# names first (verified via the error trace
# `The command "mariadb --defaults-file=/tmp/drush_xxx ..."`), so wrapping
# only `mysql`/`mysqldump` leaves real `mariadb`/`mariadb-dump` exposed and
# defeats the fix when targeting a server with TLS + self-signed cert (e.g.
# MySQL 8.4 default). Wrap all four binaries.
RUN set -eux; \
	for bin in mysqldump mysql mariadb-dump mariadb; do \
		real="/usr/bin/${bin}.upstream"; \
		mv "/usr/bin/${bin}" "${real}"; \
		printf '#!/bin/sh\nexec %s "$@" --ssl=0\n' "${real}" > "/usr/bin/${bin}"; \
		chmod +x "/usr/bin/${bin}"; \
	done; \
	printf '[client]\nssl=0\n' > /etc/mysql/conf.d/disable-ssl.cnf

# Add a non-root user for apache server user
RUN useradd -ms /bin/bash myuser

# Install Composer In order to use compose
# CVE-2026-45793 fixed in Composer 2.9.8 (May 2026). Pinning to 2.9 minor
# auto-tracks security patches without risking 3.x major bumps. Moved to the
# 2.11 minor (current stable) in 2026-11.
COPY --from=composer:2.11 /usr/bin/composer /usr/local/bin/

# Install Node.js and npm
RUN curl -fsSL https://deb.nodesource.com/setup_22.x | bash - \
    && apt-get install -y nodejs

# Set the PATH to include ./vendor/bin
ENV PATH="./vendor/bin:${PATH}"

# ADD Configuration to the Container
ADD conf/supervisord.conf /etc/supervisord.conf
ADD conf/apache2.conf /etc/apache2/apache2.conf
# 上傳目錄（sites/*/files、私有檔目錄）禁止執行 PHP、不提供程式類副檔名的檔（#5093；說明在設定檔開頭）
ADD conf/upload-dirs-no-php.conf /etc/apache2/conf-available/upload-dirs-no-php.conf
RUN a2enconf -q upload-dirs-no-php && apache2ctl -t
ADD conf/php.ini /usr/local/etc/php/

# Add Scripts
ADD scripts/start.sh /start.sh
# 設定檔與啟動腳本一律 root 擁有、群組與其他人不可寫（#5093）：GitLab Runner 以 umask 0000 checkout，
# ADD／COPY 進來的 php.ini、apache2.conf、supervisord.conf 原本是 666，網頁程序（www-data）改得到、容器重啟就生效。
# start.sh 以 root 執行，啟動時用 sed -i 改寫這些檔不受影響（sed -i 保留原權限）。
# 最後檢查 /etc、/usr/local/etc、/start.sh 沒有其他人可寫、或 www-data 擁有的檔，有就建置失敗。
RUN chown root:root /start.sh && chmod 755 /start.sh \
	&& find /etc /usr/local/etc -xdev -type f -perm /022 -exec chmod go-w {} + \
	&& ! find /etc /usr/local/etc /start.sh -xdev ! -type l \( \( -type f -perm /022 \) -o -user www-data -o -group www-data \) | grep .

EXPOSE 443 80

CMD ["/start.sh"]