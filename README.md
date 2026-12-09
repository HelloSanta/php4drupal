# PHP4Drupal

## 簡介
由於在開發網頁的過程當中，環境實在是太重要了。為了省很多麻煩，所以統一由Docker來統一全部的開發與正式的環境。而我主要在開發的程式Drupal，所以期望建構一個好用的映像檔，可以針對不同版本（Nginx、Apache、Php）版本進行切換環境，並且搭配Docker-compose達到非常好的使用效果。若由任何適合改進的地方，可以一起改進，讓整個系統完善

## 適用對象
如果是在開發Drupal的網站，可以直接使用這個影像檔。我在這個影像檔裡面會加入一些Drupal需要用的設定（例如：Drush、Nginx設定）。

另外，這個影像檔會需要使用者自行把網頁程式同步進去到容器內，因此並非安裝完畢之後，Drupal或其他的CMS立刻就安裝好了，這個Image比較偏向具備一些Docker知識的人使用。

## 主要功能
1. Tag來區分版本:
這個影像檔會根據Tag來區分不同的環境，主要包含Nginx+Php-FPM 跟 Apache這兩類，可以看各自的需求進行版本的切換，搭配docker-compose會有很好的效果

2. SSH支援
由於開發的需要或某一些特殊的需求，我們會需要連進入容器進行處理，因此這個影像檔有提供SSH的支援，只需要將Public key當作參數丟進來，就可以使用Private Key連到容器內。

3. id_ed25519 支援
由於有些時候會需要對應的id_ed25519才能進行一些操作，所以這裡有加入這個功能

4. 調整Apache的環境
由於每個容器可能會需要調整上傳檔案大小、記憶體、Max_input_vars等重要的變數，因此這個部分將可以直接寫在environment的變數中，直接做調整。

5. 調整Web根目錄
可以根據個人需求調整網頁的根目錄，如果沒有設定根目錄，則這裡的會預設到 /var/www/html

6. Composer支援
由於在D8上面需要composer來執行眾多的指令並且更新很多元件，因此，這裡預設安裝composer進來

7. Healthy Check支援
已經原生將Healthy Check加入影像檔之中，可以通過status看到容器的狀態

## 支援環境變數
1. SSH_KEY
2. SSH_ID
2. UPLOAD_MAX_FILESIZE
3. POST_MAX_SIZE
4. MEMORY_LIMIT
5. MAX_INPUT_VARS

## Docker-Compose使用方法
如果你想要用的是docker-compose的方法來使用這個Image的話，可以參考下面的範例

```
version: "2"
services:
  web:
    image: hellosanta/php4drupal:php7.0-apache
    ports:
      - "8888:80"
      - "2338:22"   # 這個欄位可以自行決定是什麼port要對應到容器的22port
    volumes:
      - ./www:/var/www/html/
    environment:
       SSH_KEY: {這裡放你的公鑰 public key}
       SSH_ID: {這裡放你的私鑰 private key}
       UPLOAD_MAX_FILESIZE: 10
       POST_MAX_SIZE: 10
       MEMORY_LIMIT： 128
       MAX_INPUT_VARS： 1000
    restart: always
    links:
      - db
  db:
    image: mysql:5.7.18
    volumes:
      - ./mysql/db:/var/lib/mysql
    environment:
      - MYSQL_USER=drupal
      - MYSQL_PASSWORD=drupal
      - MYSQL_DATABASE=drupal
      - MYSQL_ROOT_PASSWORD=drupal
```

備註：如果參數太長，是可以考慮使用env_file來解決參數問題

## php8.5-apache、php8.6-apache 的定位（TG-5253，2026-12-09）

依據 Drupal 官方的 [PHP requirements](https://www.drupal.org/docs/getting-started/system-requirements/php-requirements)，以及 Drupal 11.4.14、12.0.0-rc1 的 `composer.json` 與 `core/includes/bootstrap.inc`／`SystemRequirementsHooks`：

| tag | 給誰用 | 說明 |
|---|---|---|
| `php8.5-apache` | Drupal 11 與 Drupal 12 共用 | PHP 8.5 是 Drupal 11.3、11.4、12.0 都支援的版本。兩邊需求取聯集；兩邊衝突時以 Drupal 11 為準（2026-12-09 檢查沒有衝突）。擴充和 `php8.4-apache` 完全相同，另外多了 PHP 8.5 內建的 `lexbor`、`uri`。 |
| `php8.6-apache` | Drupal 12 | 2026-12-09 為止，還沒有任何 Drupal 版本正式支援 PHP 8.6（[#3608511](https://www.drupal.org/project/drupal/issues/3608511)）。實測 Drupal 12.0.0-rc1 與 Drupal 11.4.14 都能裝、能跑。**還沒有 memcached、APCu**：最新的穩定版（memcached 3.4.0、APCu 5.1.28）在 PHP 8.6 編不過，上游 master 已經修好但還沒發版，這個映像不放 dev 版。等穩定版出來再加回去（Dockerfile 裡有寫）。 |

Drupal 11／12 對 PHP 的需求，以及這兩個 tag 的對照：

| 項目 | Drupal 11.4 | Drupal 12.0 | php8.5-apache | php8.6-apache |
|---|---|---|---|---|
| PHP 版本 | ≥ 8.3（建議 8.4；8.5 從 11.3 起支援） | ≥ 8.5（建議 8.5.13） | 8.5.13 | 8.6.0（Drupal 尚未支援） |
| 必要擴充 | date、dom、filter、gd、hash、json、pcre、PDO、session、SimpleXML、SPL、tokenizer、xml、zlib | 同左 | 全部都有 | 全部都有 |
| 資料庫驅動 | pdo_mysql／pdo_pgsql／pdo_sqlite 擇一 | 同左 | 三種都有 | 三種都有 |
| mbstring（狀態報告 Unicode 檢查） | 要有 | 要有 | 有 | 有（官方 php:8.6 映像沒有，另外編） |
| 密碼雜湊 argon2 | — | 官方文件：從 Drupal 12 起 PHP 要支援 argon2 | 有（`PASSWORD_ARGON2ID`） | 有 |
| OPcache | 建議 | 建議 | PHP 8.5 起內建，已開 | 內建，已開 |
| `memory_limit` 最低 | 64M | 64M | 128M（`MEMORY_LIMIT` 可調） | 128M |
| ext-zip | composer `suggest` | 沒列 | 有 | 有 |
| APCu（ChainedFastBackend，選用） | 有就用 | 有就用 | 5.1.28 | **沒有**（見上） |
| 資料庫最低版本 | MySQL 8.0、MariaDB 10.6、PostgreSQL 16、SQLite 3.45 | MySQL 8.0、MariaDB **10.11**、PostgreSQL **18**、SQLite 3.45 | （映像不含 DB） | （映像不含 DB） |
| Composer | 2.x | 2.x | 2.11.3 | 2.11.3 |
| Drush（裝在專案裡，不在映像裡） | 13.x | 2026-12-09 為止沒有穩定版：Drush 13 要 Symfony 6／7，Drupal 12 是 Symfony 8；只有 15.x-dev 能裝（指令改名為 `dr`，`si` 改成 `install`） | — | — |

`php8.4-apache` 有、但 Drupal 11／12 核心不需要的擴充（全部保留，沒有拿掉）：apcu、memcached（選用快取）、bcmath、exif、ldap、soap、mysqli（舊程式或 contrib 用）、sqlite3、readline、posix、sodium、ctype、iconv（有 polyfill）、fileinfo、xmlreader、xmlwriter、zip。curl、openssl、phar、mysqlnd 雖然不在 Drupal 的必要清單裡，但 Composer、Guzzle、pdo_mysql 會用到，實際上不能拿掉。

ini 設定和 `php8.4-apache` 相同（關 JIT、關錯誤顯示、OPcache 設定、`apc.shm_size` 等），只是 PHP 8.5 起多了預設 `fatal_error_backtraces=On`。

驗證（2026-12-09，本機）：template07（現有的 Drupal 11.4.14 專案）、全新安裝的 Drupal 11.4.14、全新安裝的 Drupal 12.0.0-rc1，在 8.5、8.6 上檢查首頁、登入、後台、狀態報告、cron。兩個 Drupal 11 站也在 8.4 上跑同一套當對照（Drupal 12 需要 PHP ≥ 8.5）。E_ALL 下 Deprecated 都是 0。狀態報告剩下的警告都和 PHP 無關，在 8.4 上也一樣：template07 的模組有更新、Drupal 11 沒設 `enable_html5_validation`、測試資料庫的 transaction isolation。
