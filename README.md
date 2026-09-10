<div align="center">
    <a href="https://teddysun.com/700.html" target="_blank">
        <img alt="LCMP" src="https://github.com/teddysun/lcmp/raw/master/conf/lcmp.png" width="600">
    </a>
    <h3>🚀 LCMP - Linux + Caddy + MariaDB + PHP</h3>
    <p>A powerful bash script for automated installation of Caddy2 + MariaDB + PHP stack</p>
    <p>
        <img src="https://img.shields.io/badge/Caddy-2-00ADD8?style=flat-square&logo=caddy&logoColor=white" alt="Caddy 2">
        <img src="https://img.shields.io/badge/MariaDB-10.11|11.4|11.8-003545?style=flat-square&logo=mariadb&logoColor=white" alt="MariaDB">
        <img src="https://img.shields.io/badge/PHP-7.4~8.5-777BB4?style=flat-square&logo=php&logoColor=white" alt="PHP">
        <img src="https://img.shields.io/badge/License-GPLv3-blue.svg?style=flat-square" alt="License">
    </p>
</div>

---

## 📋 Table of Contents

- [Description](#description)
- [Supported System](#supported-system)
- [System Requirements](#system-requirements)
- [Supported Software](#supported-software)
- [Supported Architecture](#supported-architecture)
- [Installation](#installation)
  - [Enterprise Linux 8 / 9 / 10](#enterprise-linux-8--9--10)
  - [Debian 11 ~ 13 / Ubuntu 22.04 ~ 24.04](#debian-11--13--ubuntu-2204--2404)
  - [Alpine Linux 3.19+](#alpine-linux-319)
- [Upgrade](#upgrade)
  - [Enterprise Linux 8 / 9 / 10](#enterprise-linux-8--9--10-1)
  - [Debian 11 ~ 13 / Ubuntu 22.04 ~ 24.04](#debian-11--13--ubuntu-2204--2404-1)
  - [Alpine Linux 3.19+](#alpine-linux-319-1)
- [Uninstall](#uninstall)
  - [Enterprise Linux 8 / 9 / 10](#enterprise-linux-8--9--10-2)
  - [Debian 11 ~ 13 / Ubuntu 22.04 ~ 24.04](#debian-11--13--ubuntu-2204--2404-2)
  - [Alpine Linux 3.19+](#alpine-linux-319-2)
- [Default Location](#default-location)
- [Process Management](#process-management)
- [lcmp Command](#lcmp-command)
- [Notes for Alpine Linux](#notes-for-alpine-linux)
- [Bugs & Issues](#bugs--issues)
- [License](#license)

---

## Description

**LCMP** (Linux + Caddy + MariaDB + PHP) is a powerful bash script for the installation of **Caddy2** + **MariaDB** + **PHP** stack.

**Key Features:**
- One-command installation - just input numbers to select components
- Optimized for small memory VPS (512 MiB+ RAM)
- Supports `dnf` (RHEL-based), `apt-get` (Debian-based) and `apk` (Alpine Linux) package managers
- Complete installation in just a few minutes
- Automatic support for both `systemd` (RHEL / Debian / Ubuntu) and `OpenRC` (Alpine Linux)

---

## Supported System

| Distribution | Versions |
|-------------|----------|
| **Enterprise Linux** | 8 / 9 / 10 (CentOS Stream, RHEL, Rocky Linux, AlmaLinux, Oracle Linux) |
| **Debian** | 11 / 12 / 13 |
| **Ubuntu** | 22.04 / 24.04 |
| **Alpine Linux** | 3.19 / 3.20 / 3.21 / 3.22+ |

---

## System Requirements

| Requirement | Minimum |
|-------------|---------|
| Disk Space | 5 GiB |
| RAM | 512 MiB |
| Network | Internet connection required |
| Repository | Correct system repository |
| User | root |

> **Note for Alpine Linux:** This script is a `bash` script. Alpine Linux uses BusyBox `ash` by default, so you **must install `bash` first** before running the script. See [Alpine Linux 3.19+](#alpine-linux-319) below.

---

## Supported Software

| Software | Versions | Package Source |
|----------|----------|----------------|
| **Caddy** | 2 | [Teddysun Repository](https://dl.lamp.sh/shadowsocks/) (RPM/DEB) / Alpine `community` |
| **MariaDB** | 10.11, 11.4, 11.8 | [MariaDB Repository](https://dlm.mariadb.com/browse/mariadb_server/) (RPM/DEB) / Alpine `main` |
| **PHP** | 7.4, 8.0, 8.1, 8.2, 8.3, 8.4, 8.5 | [Remi Repository](https://rpms.remirepo.net/) (RPM) / [deb.sury.org](https://deb.sury.org/) (DEB) / Alpine `community` |

> **Note for Alpine Linux:** The MariaDB and PHP versions available on Alpine depend on the Alpine release itself (Alpine only provides the versions in its own repositories). The MariaDB version selection menu is skipped on Alpine, and PHP version availability is checked at install time.

---

## Supported Architecture

- `x86_64` (amd64)
- `aarch64` (arm64)

---

## Installation

### Enterprise Linux 8 / 9 / 10

```bash
dnf -y install wget git
git clone https://github.com/teddysun/lcmp.git
cd lcmp
chmod +x *.sh
./lcmp.sh
```

### Debian 11 ~ 13 / Ubuntu 22.04 ~ 24.04

```bash
apt-get -y install wget git
git clone https://github.com/teddysun/lcmp.git
cd lcmp
chmod +x *.sh
./lcmp.sh
```

### Alpine Linux 3.19+

On Alpine Linux, install `bash` first because this script is a `bash` script:

```bash
# Alpine requires bash (the script uses bash-specific features)
apk add --no-cache bash

# Optional but recommended tools
apk add --no-cache git wget curl

git clone https://github.com/teddysun/lcmp.git
cd lcmp
chmod +x *.sh
bash lcmp.sh
```

The script will automatically:
- Detect Alpine Linux version
- Enable the `community` repository in `/etc/apk/repositories`
- Run `apk update`
- Install Caddy, MariaDB and PHP from the Alpine repositories
- Manage services with OpenRC (`rc-service` / `rc-update`)

---

## Upgrade

### Enterprise Linux 8 / 9 / 10

```bash
# Upgrade individual components
dnf update -y caddy
dnf update -y MariaDB-*
dnf update -y php-*

# Important: Fix PHP directory permissions after PHP version upgrade
chown root:caddy /var/lib/php/{session,wsdlcache,opcache}
```

#### Upgrade PHP Major Version (e.g., 8.3 → 8.4)

```bash
dnf module switch-to php:remi-8.4
```

### Debian 11 ~ 13 / Ubuntu 22.04 ~ 24.04

```bash
# Upgrade individual components
apt-get install --only-upgrade -y caddy
apt-get install --only-upgrade -y mariadb-*

# Upgrade PHP (replace 8.4 with your version: 7.4|8.0|8.1|8.2|8.3|8.4|8.5)
php_ver="8.4"
apt-get install --only-upgrade -y php${php_ver}-*
```

### Alpine Linux 3.19+

```bash
# Upgrade all installed packages
apk upgrade --no-cache

# Or upgrade only LCMP-related packages
apk upgrade --no-cache caddy mariadb mariadb-client
apk upgrade --no-cache 'php84*'

# Important: Fix PHP directory ownership and permission after PHP upgrade
chown -R caddy:caddy /var/lib/php84
chmod -R 770 /var/lib/php84

# Restart services
rc-service php-fpm84 restart
rc-service caddy restart
rc-service mariadb restart
```

> Note: Alpine does not provide side-by-side PHP versions. The available PHP version is determined by the Alpine release. For example, Alpine 3.24 provides `php84` only.

---

## Uninstall

### Enterprise Linux 8 / 9 / 10

```bash
dnf remove -y caddy
dnf remove -y MariaDB-*
dnf remove -y php-*
```

### Debian 11 ~ 13 / Ubuntu 22.04 ~ 24.04

```bash
apt-get remove -y caddy
apt-get remove -y mariadb-*

# Remove PHP (replace 8.4 with your version: 7.4|8.0|8.1|8.2|8.3|8.4|8.5)
php_ver="8.4"
apt-get remove -y php${php_ver}-*
```

### Alpine Linux 3.19+

```bash
# Remove services from default runlevel
rc-update del caddy default 2>/dev/null
rc-update del mariadb default 2>/dev/null
rc-update del php-fpm84 default 2>/dev/null

# Stop services
rc-service caddy stop 2>/dev/null
rc-service mariadb stop 2>/dev/null
rc-service php-fpm84 stop 2>/dev/null

# Remove packages
apk del caddy caddy-openrc
apk del mariadb mariadb-client mariadb-openrc
apk del 'php84*'
apk del phpmyadmin

# Optional: remove data and configuration
rm -rf /etc/caddy /var/log/caddy /data/www
rm -rf /var/lib/mysql /etc/my.cnf.d
rm -rf /etc/php84 /var/lib/php84 /run/php-fpm84
```

---

## Default Location

### Caddy

| Item | Path |
|------|------|
| Web root | `/data/www/default` |
| Main config | `/etc/caddy/Caddyfile` |
| Sites config | `/etc/caddy/conf.d/` |

### MariaDB

| Item | Path |
|------|------|
| Data directory | `/var/lib/mysql` |
| Config (RPM) | `/etc/my.cnf` |
| Config (DEB) | `/etc/mysql/my.cnf` |
| Config (Alpine) | `/etc/my.cnf.d/server.cnf` |

### PHP

| Item | Path |
|------|------|
| php-fpm (RPM) | `/etc/php-fpm.d/www.conf` |
| php-fpm (DEB) | `/etc/php/${php_ver}/fpm/pool.d/www.conf` |
| php-fpm (Alpine) | `/etc/php84/php-fpm.d/www.conf` |
| php.ini (RPM) | `/etc/php.ini` |
| php.ini (DEB) | `/etc/php/${php_ver}/fpm/php.ini` |
| php.ini (Alpine) | `/etc/php84/php.ini` |
| PHP-FPM socket (Alpine) | `/run/php-fpm84/php-fpm.sock` |

> On Alpine, replace `84` with your actual PHP version short code (`74`, `80`, `81`, `82`, `83`, `84`, `85`).

---

## Process Management

| Service | Systemd (RHEL / Debian / Ubuntu) | OpenRC (Alpine) |
|---------|----------------------------------|------------------|
| Caddy | `systemctl [start\|stop\|status\|restart] caddy` | `rc-service caddy [start\|stop\|status\|restart]` |
| MariaDB | `systemctl [start\|stop\|status\|restart] mariadb` | `rc-service mariadb [start\|stop\|status\|restart]` |
| PHP (RPM) | `systemctl [start\|stop\|status\|restart] php-fpm` | — |
| PHP (DEB) | `systemctl [start\|stop\|status\|restart] php${php_ver}-fpm` | — |
| PHP (Alpine) | — | `rc-service php-fpm84 [start\|stop\|status\|restart]` |
| Enable at boot | `systemctl enable <service>` | `rc-update add <service> default` |

---

## lcmp Command

| Command | Description |
|---------|-------------|
| `lcmp start` | Start all LCMP services |
| `lcmp stop` | Stop all LCMP services |
| `lcmp restart` | Restart all LCMP services |
| `lcmp status` | Check all LCMP services status |
| `lcmp version` | Print all LCMP software versions |
| `lcmp vhost add` | Create a new Caddy virtual host |
| `lcmp vhost list` | List all Caddy virtual hosts |
| `lcmp vhost del` | Delete a Caddy virtual host |
| `lcmp db add` | Create a MariaDB database and user |
| `lcmp db list` | List all MariaDB databases |
| `lcmp db del` | Delete a MariaDB database and user |
| `lcmp db edit` | Update a MariaDB user's password |

> On Alpine Linux, `lcmp` also works out of the box. It automatically detects OpenRC and uses `rc-service` / `rc-update` instead of `systemctl`.

---

## Notes for Alpine Linux

1. **Install `bash` before running the script**

   Alpine Linux ships with BusyBox `ash` by default. This project is a `bash` script and uses bash-specific features such as `local -n`, associative arrays, `[[ ]]`, etc.

   ```bash
   apk add --no-cache bash
   ```

2. **Package manager: `apk`**

   Instead of `dnf` / `apt-get`, Alpine uses `apk`:

   ```bash
   apk update
   apk add --no-cache <package>
   apk del <package>
   apk upgrade --no-cache
   ```

3. **Service manager: OpenRC**

   Instead of `systemd`, Alpine uses OpenRC:

   ```bash
   rc-service <service> start|stop|restart|status
   rc-update add <service> default
   rc-update del <service> default
   ```

4. **Repository configuration**

   The script enables the `community` repository automatically, because Caddy, PHP and phpMyAdmin are provided by the `community` repository on Alpine.

   If you need to enable it manually, ensure `/etc/apk/repositories` contains both `main` and `community`:

   ```
   https://dl-cdn.alpinelinux.org/alpine/v3.24/main
   https://dl-cdn.alpinelinux.org/alpine/v3.24/community
   ```

5. **MariaDB version**

   Alpine does not offer version selection for MariaDB. The installed version is whatever is provided by the current Alpine release. The installation script will show `MariaDB version: alpine-repo`.

6. **PHP version**

   Alpine only provides PHP versions that are available in its own repositories. For example:
   - Alpine 3.19 / 3.20: `php83`
   - Alpine 3.21: `php83`, `php84`
   - Alpine 3.22+: `php84`

   If your chosen PHP version is not available, the script will exit with an error. Please choose an available version.

7. **PHP extensions**

   Common PHP extensions are installed automatically, including:
   `mysqli`, `pdo_mysql`, `pdo_sqlite`, `pdo_pgsql`, `pdo_odbc`, `pdo_dblib`, `mysqlnd`, `sqlite3`,
   `gd`, `exif`, `imap`, `ldap`, `snmp`, `soap`, `sockets`, `ftp`,
   `bcmath`, `gmp`, `sodium`, `intl`, `gettext`,
   `zip`, `bz2`, `lz4`, `zstd`, `zlib`,
   `posix`, `pcntl`, `shmop`, `sysvsem`, `sysvshm`, `sysvmsg`,
   `calendar`, `enchant`, `xsl`, `tidy`, `ffi`, `xmlreader`, `xmlwriter`, etc.

   Optional PECL extensions (`imagick`, `apcu`, `igbinary`, `redis`, `yaml`, `uuid`, `memcached`, `grpc`, `protobuf`) are installed on a best-effort basis; missing ones are skipped automatically.

8. **PHP-FPM session directory permission**

   On Alpine, PHP-FPM workers run as the `caddy` user. The PHP session / wsdlcache / opcache directories are set to `caddy:caddy` with `770` permission. If you upgrade PHP manually via `apk upgrade`, remember to fix these:

   ```bash
   chown -R caddy:caddy /var/lib/php84
   chmod -R 770 /var/lib/php84
   rc-service php-fpm84 restart
   ```

9. **Firewall**

   Alpine does not enable `firewalld` or `ufw` by default. The script will not configure firewall rules on Alpine. If you are using `iptables`, `nftables` or `awall`, please open the following ports manually:

   - `80/tcp`
   - `443/tcp`
   - `443/udp`

10. **phpMyAdmin**

    phpMyAdmin on Alpine is installed from the `community` repository and is located at `/usr/share/webapps/phpmyadmin`. The script creates a symbolic link at `/data/www/default/pma`.

---

## Bugs & Issues

Please feel free to report any bugs or issues:

- Email: [i@teddysun.com](mailto:i@teddysun.com)
- GitHub: [Open an Issue](https://github.com/teddysun/lcmp/issues)

---

## License

Copyright (C) 2023 - 2026 [Teddysun](https://teddysun.com/)

Licensed under the [GPLv3](LICENSE) License.
